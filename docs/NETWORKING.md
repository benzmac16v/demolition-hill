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
| `DHInternetLink` | `native/link/` (Rust), `native/extension/src/internet_link.cpp` | Joining by code over the internet, see below |
| `JoinAddress` | `game/scripts/net/join_address.gd` | Finds the host's addresses friends can reach (VPN first), shown in the lobby |
| Main menu | `game/scenes/menu/` | Name, offline play, host (code, optional UPnP), join by code or address, LAN list, lobby |
| `HillRound` | `game/scenes/hill/hill_round.gd` | Builds the round from the car specs in OFFLINE, HOST or CLIENT mode |
| `RoundNet` | `game/scripts/net/round_net.gd` | Snapshots, input, interpolation, prediction, impact events |
| `NetInputDriver` | `game/scripts/net/net_input_driver.gd` | Host: drives a remote player's car from their inputs |
| `DHSnapshotCodec` | `native/core/src/net/snapshot_codec.cpp` | Packs body states into 28 bytes each |

## Joining by code

The host's lobby shows a code such as `BCDFG-23456`. A friend types it and is
in: no VPN, no open port, no account, and no server of ours.

```
friend's game <-ENet-> link <== QUIC over the internet ==> link <-ENet-> host's game
```

- The link (`native/link`) uses [iroh](https://github.com/n0-computer/iroh). It
  tries to get through both routers directly and falls back to a relay. ENet
  only ever talks to a port on its own machine, so nothing else in the game
  knows the difference.
- **The code is the key.** Both sides run it through Argon2id to get the
  host's secret key; its public half is the address iroh looks up. Nothing has
  to store a list of lobbies. A code is 10 of 28 letters, about 48 bits, and
  each guess costs 64 MiB and three passes. Anyone who has a code can join, and
  could also pose as that lobby, so each lobby gets a new one.
- **Public servers.** Lookup and relays are n0's free public ones. They need no
  account, are meant for development and hobby use, and promise no uptime. They
  see IP addresses and amounts, not contents. Running our own `iroh-relay` is
  possible if the game outgrows them.
- **Relay limits.** The free relays slow a connection that sends too much, and
  packets then queue for seconds. When a relayed round trip grows, the link
  leaves out some of the big packets (positions, which go stale) until it
  recovers (`thinning.rs`). Measured from one host with 550-byte packets, 30 a
  second to each friend:

  | Friends on the relay | Arrived | Delay, median / 95% |
  | --- | --- | --- |
  | 1-2 | 100% | 40-48 / 44-54 ms |
  | 3 | 85-93% | 116-127 / 218-240 ms |
  | 6 | about 30% | about 200 / 700 ms |

  Direct friends don't count toward this: 15 of them got every packet.
- ENet packets of up to 1400 bytes don't always fit a QUIC datagram and then
  travel in two pieces (`pieces.rs`).
- Testing over the real internet: `INTERNET=1 scripts/net-smoke-test.sh GODOT`
  and, in `native/link`, `cargo test --release -- --ignored --nocapture`. Set
  `DEMOHILL_RELAY_ONLY=1` for either to forbid direct paths. CI only runs the
  tests that need no network.

## Wire format

Every packet is one kind byte (`SNAPSHOT`, `INPUT`, `EVENT`) and a payload.
Snapshots go out unreliable-ordered on channel 1, inputs and
impact events on channel 2. RPCs, and impacts that dent, go reliably.

**Snapshot** (host → each client, 30 Hz):

```
u8  version (10)
u8  round of the session (0-255, wrapping)
u32 host physics tick
u16 last input sequence the host applied from *this* client
u8  phase: 255 waiting for players, 1-254 countdown tenths left, 0 racing
f32 truck lap total
u8  finished, i8 winner, i8 second, u8 car count
per car: u8 hold progress (0-255), u8 bits (holding, lapped, alive, on trailer, done,
         braking, on the horn), u8 place in the running order (255 = none)
u8  has damage; if set, 10 bytes per car (every 10th snapshot)
bodies: truck and trailer (king of the hill only), cars in id order (DHSnapshotCodec)
```

**Body** (28 bytes): position as int16 at 1/128 m (±256 m), rotation as a
"smallest three" quaternion in 4 bytes, linear and angular velocity as half
floats, and 6 extra bytes (gear, rpm/40, and freestyle points as a
u16; two are spare).

**Input** (client → host, 60 Hz, 9 bytes): u8 round, u16 sequence, u8 throttle, u8
brake, i8 steer, u8 flags, i8 gear asked for (manual
transmission), i8 rear axle steering (monster trucks). Flags: 1 handbrake, 2
reset, 4 no driving help, 8 and 16 a count of items used (0-3, round again), 32
the last one went backward, 64 on the horn, 128 the rear axle steers by itself. A
count in every packet, so a lost packet doesn't lose a throw. The host ignores any other length.

**Impact event** (host → each client; reliable if it dents, since rubs that
only mark the paint come ten times a second): u8 event (1), u8 round, u8
car, f32 × 3 point and f32 × 3 normal in the car's space, f32 impulse, f32
damage.

**Flattened cars** (host → each client, reliable, up to five times a second):
u8 5, u8 round, u8 car, then 207 bytes: how far each place of its top is
pressed down, 9 across by 23 along (`DHVehicle.get_top_state`). Only for cars a
monster truck has driven over since; somebody who joins late gets all of them.
A remote truck's rear axle is shown straight: its steering isn't sent, like the
front wheels' of any remote car.

**Arcade events** (host → each client, reliable): u8 2, u8 round, u8 what, then

```
1 crate smashed   u8 crate
2 carries         u8 car, u8 item, u8 goes left, u8 hundredths of a second until it's open
3 thing appears   u16 number, u8 kind, u8 owner, i8 target car (-1 none), f32 x 3 place, f32 x 3 velocity
4 thing ends      u16 number, u8 how (gone, hit, bang), f32 x 3 place
5 effect          u8 car, u8 effect, u8 other car (hook) or way round (spin)
6 news            u8 what, u8 car, u8 by whom, u8 item
```

**Ruts** (host → each client, reliable, looked at every 0.1 s): u8 3, u8 round,
then news of one piece of the ground, 8 rows of the rut map, at most 600
bytes: u16 piece, then runs over its cells: u8 how many are unchanged, u8 how
many aren't, and u8 × that many depths in mm + 128. The worst piece goes
first, so a busy track costs about 3 kB/s for each client at most. When
somebody joins the round everything dug so far is told again. Clients don't dig:
they drive on the host's ground, and refuse news that doesn't add up.

**Parts** that came off cars (host → each client, looked at every 0.1 s): u8 4,
u8 round, u32 host tick, then bodies as in a snapshot, 28 bytes each, at most 32.
Their extra bytes say which part it is: u8 car, u8 piece, u8 bits (1 at rest, 2
only scenery now, 4 the car still lacks it). A part that has come to rest is
told of once, reliably, and all of them again when somebody joins. Of those on
the move each client gets the 8 nearest to its car, unreliably: 2.4 kB/s at
most, and nothing while they lie still. Clients refuse a message with a part
that's off the track, that the car hasn't got or that's faster than any car.

The host decides everything. Clients fly the things themselves from where
they started, and put their own car through the effects without waiting for
snapshots. Crates are placed from the track alone, so they need no packets.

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
  the host like a remote car, and the dial shows the revs and gear the host
  has for it. This was the top risk in the plan. Riding is
  mostly holding still on a moving body, and prediction there fights the
  host, so we don't predict it. It switches back to prediction three
  snapshots after you leave the deck.
- **Parts on the track** (`DroppedParts`) come off your copy of a car on their
  own, and are in nobody's way until the host has said where they are. Then
  they're led there and are solid for your car alone, which pushes them at
  once; the host's copy does the same a moment later, and its word settles it.
  If it never comes, the part goes back to where the host has it.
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
- Engine sound for remote cars (rpm is already in the extras).
- Host migration: if the host leaves, the round ends.
