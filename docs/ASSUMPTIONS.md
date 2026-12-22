# Assumptions & Open Questions

While the owner is away, development continues on assumptions instead of
blocking on questions. Each entry says what was assumed, so it can be
confirmed or reversed. **Priority:** P1 = affects how the game plays or what
gets built next; P2 = noticeable, easy to change later; P3 = minor/tuning.

| # | Pri | Area | Assumption | Status |
| --- | --- | --- | --- | --- |
| 1 | P1 | Rules | A car counts as **on the trailer** when at least 2 of its wheels touch the trailer *and* its centre is over the deck (not the ramp). A car balanced on the edge or half up the ramp doesn't score. | In code (`Trailer.carries`) |
| 2 | P1 | Rules | If the rig jackknifes (> 80° for 1 s) or the truck is stuck for 6 s, the "driver straightens out": the rig is reset on the track where it was, and **riders are carried with it**, keeping their hold progress. | In code |
| 3 | P1 | Process | I merge each milestone to `main` once local tests and the container CI reproduction pass, and push feature branches to Forgejo as I go. | Standing |
| 4 | P1 | Damage | Per-zone health (front, rear, left, right, engine, radiator, 4 wheels) from collision impulse above 3000 N·s; a single hit is capped at 60 so nobody dies to one crash. Engine at 0 kills the car; a destroyed radiator overheats the engine (1.2/s). Rear hits barely touch the engine. Dead cars coast and stay as obstacles; a dead player spectates and can't respawn. | In code |
| 12 | P1 | Damage | Damage persists through a player respawn (reset button) so it can't be used to heal. | In code |
| 13 | P2 | Bots | Bots don't yet try to knock riders off the trailer; they only race to board. Rounds against bots end in ~60 s. Aggression comes with M5 game-loop balancing. | Known gap |
| 14 | P2 | Damage | The truck and trailer are indestructible (but they do damage what they hit). | In code |
| 15 | P3 | Damage | Detachable parts and scrape/dent textures are deferred to the M6 art pass; M3 has mesh crush, grime tint, smoke and steam. | Deferred |
| 5 | P2 | Trailer | Deck is 12 m x 3.0 m (widened from 2.6 m so a car can actually stay on through turns); ramp is a 3.4 m wedge dropping 0.75 m. | In code |
| 6 | P2 | Bots | Bots stuck for 4 s (flipped, wedged) respawn behind the rig. The player respawns with the reset button. | In code |
| 7 | P2 | Bots | Bots only attack the ramp on a fairly straight run and lined up with the trailer; bots that end up ahead of the rig pull 6 m to the side and slow so the truck can pass. | In code |
| 8 | P2 | Physics | Static tire friction (bristle model) added to the core so cars can park on slopes or ride a cornering trailer. Applies to every car. | In code |
| 9 | P2 | Truck | The AI truck eases off the throttle when its rear tires spin (a driver feeling wheelspin), on top of the personality behavior. | In code |
| 10 | P3 | Truck | With two cars aboard, the truck can bog down to ~5 m/s. Left as-is (heavy junk pickup); revisit when balancing. | Known issue |
| 16 | P1 | Network | Listen server only: if the host quits, the round ends for everyone (no host migration). Internet hosting needs UDP 27015 forwarded or UPnP; there's no relay. | In code |
| 17 | P1 | Network | While your car is on the trailer it follows the host's copy instead of being predicted. Steering input still reaches the host, so you can still drive off, but the response is one round trip late while aboard. | In code |
| 18 | P2 | Network | Players who join during a round wait in the lobby until the host starts the next one. A player who disconnects leaves their car parked on the track for the rest of the round. | In code |
| 19 | P2 | Network | Network rounds start from the host's lobby with the host's bot count (bots fill in up to 16 cars). The host restarts with Enter / X once a round ends. | In code |
| 20 | P2 | Menu | Pause (Esc) in a round goes straight back to the menu and leaves the session; there's no pause menu yet. | In code |
| 21 | P3 | Network | No delta compression or relevance filtering: about 2 Mbit/s host upload at 16 players is fine for a casual LAN/home game. | Deferred |
| 11 | P3 | Physics | Physics isn't deterministic across runs for the same seed. Fine for now; needed for M4 networking (server-authoritative design means clients needn't replay exactly). | Known issue |
