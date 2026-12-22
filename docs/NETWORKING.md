# Networking

Demo Hill uses a **listen server**: one player hosts, everyone else joins.
The host runs the only real simulation; clients send inputs and draw what
the host tells them. This is a casual game, so there's no anti-cheat beyond
the host never trusting client data.

## Pieces

| Piece | Where | Job |
| --- | --- | --- |
| `Net` (autoload) | `game/scripts/net/net_session.gd` | ENet host/join/leave, roster of `{name, paint}`, round start RPC, raw packets on separate channels, lag/loss simulator |
| `Game` (autoload) | `game/scripts/autoload/game.gd` | Menu ↔ round flow; turns the roster into a list of car specs; validates a round start from the network |
| `JoinAddress` | `game/scripts/net/join_address.gd` | Finds the host's addresses friends can reach (VPN first), shown in the lobby |
| Main menu | `game/scenes/menu/` | Name, offline play, host (optional UPnP), join by address, LAN list, lobby |
| `HillRound` | `game/scenes/hill/hill_round.gd` | Builds the round from the car specs in OFFLINE, HOST or CLIENT mode |
| `RoundNet` | `game/scripts/net/round_net.gd` | Snapshots, input, interpolation, prediction, impact events |
| `NetInputDriver` | `game/scripts/net/net_input_driver.gd` | Host: drives a remote player's car from their inputs |
| `DHSnapshotCodec` | `native/core/src/net/snapshot_codec.cpp` | Packs body states into 28 bytes each |

## Wire format

Every packet is one kind byte (`SNAPSHOT`, `INPUT`, `EVENT`) and a payload.
Snapshots go out unreliable-ordered on channel 1, inputs on channel 2, and
impact events and RPCs reliably.

**Snapshot** (host → each client, 30 Hz):

```
u8  version (2)
u32 host physics tick
u16 last input sequence the host applied from *this* client
u8  phase: 255 waiting for players, 1-254 countdown tenths left, 0 racing
f32 truck lap total
u8  finished, i8 winner, i8 second, u8 car count
per car: u8 hold progress (0-255), u8 bits (holding, lapped, alive, on trailer)
u8  has damage; if set, 10 bytes per car (every 10th snapshot)
bodies: truck, trailer, cars in id order (DHSnapshotCodec)
```

**Body** (28 bytes): position as int16 at 1/128 m (±256 m), rotation as a
"smallest three" quaternion in 4 bytes, linear and angular velocity as half
floats, and 6 extra bytes (gear and rpm/40 so far).

**Input** (client → host, 60 Hz, 6 bytes): u16 sequence, u8 throttle, u8
brake, i8 steer, u8 flags (handbrake, reset).

Bandwidth for the host's upload is about 0.5 Mbit/s with 8 players and about
2 Mbit/s with 16, which a home connection can handle. Each client downloads
about 70 kbit/s.

## Clients

- **Remote cars** are frozen kinematic bodies drawn 100 ms in the past,
  interpolated between snapshots. If snapshots stop arriving they
  extrapolate for up to 250 ms. A frozen `DHVehicle` still probes the ground
  so its wheels sit on the dirt and roll, but it applies no forces.
- **The truck and trailer** are drawn *ahead*, at the host's time plus half
  the round trip. The deck you drive onto is then roughly where the host
  has it, which makes boarding work under lag. Cars on the trailer are drawn
  on the same clock so they stay on the deck.
- **Your own car** is predicted: it runs the real vehicle physics locally on
  your input. Each snapshot says which input the host had applied. The
  client compares the host's state with its own state from that input
  (history keyed by sequence). It then shifts the car by 20% of the
  difference, or all of it beyond 4 m, and shifts the stored history by the
  same amount so the next snapshot doesn't correct the same error twice.
  There's no rollback or replay: our physics isn't deterministic, and soft
  correction looks smoother.
- **On the trailer** (or wrecked) your own car stops predicting and follows
  the host like a remote car. This was the top risk in the plan. Riding is
  mostly holding still on a moving body, and prediction there fights the
  host, so we don't predict it. It switches back to prediction three
  snapshots after you leave the deck.
- **Damage** is only simulated on the host. Clients get the zone health
  bytes every third of a second and each impact as an event, so dents,
  smoke and handling effects match.

## Host

- A remote player's input is clamped and range-checked when it arrives.
  Packets that arrive late or twice are dropped by sequence (16-bit,
  wrapping). After 0.5 s without input the car lets go of the controls.
- Reset requests are rate-limited to one per 2 s per car.
- Before the countdown the host waits for every client in the round to
  load and send its first input (at most 10 s), so slow loaders don't
  start behind. Everyone is braked until GO.
- A round start from the network is checked field by field: types, kinds,
  name sanitizing, and at most 16 cars. A client that isn't in the car list
  (it joined mid-round) stays in the lobby until the next round.

## Testing

- `game/tests/test_network.gd`: sequence wraparound, name sanitizing,
  round start validation, codec round trip, garbage rejection, out-of-order
  input.
- `native/core/tests/test_snapshot_codec.cpp`: codec precision and bounds.
- `scripts/net-smoke-test.sh GODOT [lag] [loss] [max_error]`: starts a
  headless host and a headless client on localhost. The client's car is
  driven by the chaser bot, so it has to board the trailer through
  prediction. The script checks snapshot and input counts, prediction error
  and boarding. CI runs it at 50 ms lag and 2% loss.
- Manual runs:
  `godot --path game -- --host --bots=3 --net-lag=100 --net-loss=2` and
  `godot --path game -- --join=127.0.0.1`.

Results (localhost, simulated 100 ms each way and 2% loss, 1 host and 7
clients driven by bots): every client got about 30 snapshots/s. Mean
prediction correction was 0.03-0.43 m with no hard snaps. One client
boarded, held for the full lap and won, and all 8 processes agreed on the
result.

## Not done yet

- Delta compression and per-client relevance (unnecessary at 16 cars).
- Relay or NAT punch-through; hosting over the internet needs UDP 27015
  forwarded, or UPnP.
- Engine sound for remote cars (rpm is already in the extras).
- Host migration: if the host leaves, the round ends.
