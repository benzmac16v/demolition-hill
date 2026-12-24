# Networking

Demo Hill uses a **listen server**: one player hosts, everyone else joins.
The host runs the only real simulation; clients send inputs and draw what
the host tells them. This is a casual game, so there's no anti-cheat beyond
the host never trusting client data.

## Pieces

| Piece | Where | Job |
| --- | --- | --- |
| `Net` (autoload) | `game/scripts/net/net_session.gd` | ENet host/join/leave, roster of `{name, paint, style, number, ready}`, round start RPC, raw packets on separate channels, lag/loss simulator |
| `Game` (autoload) | `game/scripts/autoload/game.gd` | Menu ↔ round flow; turns the roster into a list of car specs; validates a round start from the network |
| `JoinAddress` | `game/scripts/net/join_address.gd` | Finds the host's addresses friends can reach (VPN first), shown in the lobby |
| Main menu | `game/scenes/menu/` | Name, offline play, host (optional UPnP), join by address, LAN list, lobby |
| `HillRound` | `game/scenes/hill/hill_round.gd` | Builds the round from the car specs in OFFLINE, HOST or CLIENT mode |
| `RoundNet` | `game/scripts/net/round_net.gd` | Snapshots, input, interpolation, prediction, impact events |
| `NetInputDriver` | `game/scripts/net/net_input_driver.gd` | Host: drives a remote player's car from their inputs |
| `DHSnapshotCodec` | `native/core/src/net/snapshot_codec.cpp` | Packs body states into 28 bytes each |

## Wire format

Every packet is one kind byte (`SNAPSHOT`, `INPUT`, `EVENT`) and a payload.
Snapshots go out unreliable-ordered on channel 1, inputs and
impact events on channel 2. RPCs, and impacts that dent, go reliably.

**Snapshot** (host → each client, 30 Hz):

```
u8  version (5)
u8  round of the session (0-255, wrapping)
u32 host physics tick
u16 last input sequence the host applied from *this* client
u8  phase: 255 waiting for players, 1-254 countdown tenths left, 0 racing
f32 truck lap total
u8  finished, i8 winner, i8 second, u8 car count
per car: u8 hold progress (0-255), u8 bits (holding, lapped, alive, on trailer, done),
         u8 place in the running order (255 = none)
u8  has damage; if set, 10 bytes per car (every 10th snapshot)
bodies: truck and trailer (king of the hill only), cars in id order (DHSnapshotCodec)
```

**Body** (28 bytes): position as int16 at 1/128 m (±256 m), rotation as a
"smallest three" quaternion in 4 bytes, linear and angular velocity as half
floats, and 6 extra bytes (gear and rpm/40 so far).

**Input** (client → host, 60 Hz, 8 bytes): u8 round, u16 sequence, u8 throttle, u8
brake, i8 steer, u8 flags (handbrake, reset), i8 gear asked for (manual
transmission). The host ignores any other length.

**Impact event** (host → each client; reliable if it dents, since rubs that
only mark the paint come ten times a second): u8 event (1), u8 round, u8
car, f32 × 3 point and f32 × 3 normal in the car's space, f32 impulse, f32
damage.

Every packet names its round. While the next round loads, packets of the
last one are still arriving, and ticks and input sequences start over; before
packets were labelled, those leftovers locked players' controls and froze the
other cars for most of the second round.

Bandwidth for the host's upload is about 0.5 Mbit/s with 8 players and about
2 Mbit/s with 16, which a home connection can handle. Each client downloads
about 70 kbit/s.

## Clients

- **The clock** (`SnapshotClock`) estimates the host's tick from the fastest
  arrivals of the last three seconds. It forgets older ones because a host
  that stutters falls behind for good. It then runs forward one tick per
  physics step and is only nudged toward the estimate, so steps that share a
  drawn frame stay evenly spaced.
- **Everything is shown at one moment**: the host's time plus a round trip,
  which is where your predicted car already is. Other cars, the truck and the
  trailer are carried forward from the newest snapshot along their speed and
  turn (cars up to 300 ms), so you hit cars where you see them. When a new
  snapshot shows the guess was off, the difference is eased out over about
  90 ms. At a 100 ms round trip the cars are shown within about 10 cm of
  where the host has them.
- **Your own car** is predicted: it runs the real vehicle physics locally on
  your input. Each snapshot is compared with where the car was when the clock
  showed that tick, and the car shifts by 20% of the difference, or all of it
  beyond 4 m. The stored history shifts by the same amount so the next
  snapshot doesn't correct the same error twice. This has to happen in the
  physics step: as a packet arrives, a body's node still has the transform
  from before the last step, and correcting from it loses a tick of movement
  every time. There's no rollback or replay: our physics isn't
  deterministic, and soft correction looks smoother.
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
  load and send its first input (at most 30 s), so slow loaders don't
  start behind. Everyone is braked until GO.
- A round start from the network is checked field by field: types, kinds,
  name sanitizing, and at most 16 cars. A client that isn't in the car list
  (it joined mid-round) stays in the lobby until the next round.

- Only the same version may join; others are told which side to update.
  A silent connection is kept for 25 s, since loading can take that long.
- The host's Esc (twice) takes everyone back to the lobby without ending the
  session. Enter (twice) restarts an unfinished round, which also lets in
  anyone waiting in the lobby.

## Testing

- `game/tests/test_network.gd`: sequence wraparound, name sanitizing,
  round start validation, codec round trip, garbage rejection, out-of-order
  input.
- `native/core/tests/test_snapshot_codec.cpp`: codec precision and bounds.
- `scripts/net-smoke-test.sh GODOT [lag] [loss] [max_error]`: starts a
  headless host and a headless client on localhost. The client's car is
  driven by the chaser bot, so it has to board the trailer through
  prediction. The host restarts the round after 25 s and the second round is
  the one measured. The script checks snapshot and input counts, prediction error
  and boarding. CI runs it at 50 ms lag and 2% loss.
- Manual runs:
  `godot --path game -- --host --bots=3 --net-lag=100 --net-loss=2` and
  `godot --path game -- --join=127.0.0.1`.

Results in the second round (localhost, two clients driven by bots):

| Link, each way | Own car corrected by (mean) | Other cars shown off by (mean) |
| --- | --- | --- |
| 40 ms, 1% loss | 0.01-0.02 m | 0.11 m |
| 90 ms + up to 40 ms jitter, 3% loss | 0.04-0.09 m | 0.35 m |

`--net-jitter=` adds random delay. The test also passes with a 1280-byte MTU,
which is what Tailscale uses.

## Not done yet

- Delta compression and per-client relevance (unnecessary at 16 cars).
- Relay or NAT punch-through; hosting over the internet needs UDP 27015
  forwarded, or UPnP.
- Engine sound for remote cars (rpm is already in the extras).
- Host migration: if the host leaves, the round ends.
