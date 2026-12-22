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
| 13 | P2 | Bots | ~~Bots don't try to knock riders off~~: superseded by #27. | Superseded |
| 14 | P2 | Damage | The truck and trailer are indestructible (but they do damage what they hit). | In code |
| 15 | P3 | Damage | Detachable parts and scrape/dent textures are deferred to the M6 art pass; M3 has mesh crush, grime tint, smoke and steam. | Deferred |
| 5 | P2 | Trailer | Deck is 12 m x 3.0 m (widened from 2.6 m so a car can actually stay on through turns); ramp is a 3.4 m wedge dropping 0.75 m. | In code |
| 6 | P2 | Bots | Bots stuck for 4 s (flipped, wedged) respawn behind the rig. The player respawns with the reset button. | In code |
| 7 | P2 | Bots | Bots only attack the ramp on a fairly straight run and lined up with the trailer; bots that end up ahead of the rig pull 6 m to the side and slow so the truck can pass. | In code |
| 8 | P2 | Physics | Static tire friction (bristle model) added to the core so cars can park on slopes or ride a cornering trailer. Applies to every car. | In code |
| 9 | P2 | Truck | The AI truck eases off the throttle when its rear tires spin (a driver feeling wheelspin), on top of the personality behavior. | In code |
| 10 | P3 | Truck | ~~Truck bogs down with riders~~: the wheelspin limiter misread slip ratio near a standstill and choked the throttle. Fixed in M5; the truck still slows when cars pin the trailer, and the 6 s stuck recovery handles that. | Fixed |
| 16 | P1 | Network | Listen server only: if the host quits, the round ends for everyone (no host migration). Internet hosting needs UDP 27015 forwarded or UPnP; there's no relay. | In code |
| 17 | P1 | Network | While your car is on the trailer it follows the host's copy instead of being predicted. Steering input still reaches the host, so you can still drive off, but the response is one round trip late while aboard. | In code |
| 18 | P2 | Network | Players who join during a round wait in the lobby until the host starts the next one. A player who disconnects leaves their car parked on the track for the rest of the round. | In code |
| 19 | P2 | Network | Network rounds start from the host's lobby with the host's bot count (bots fill in up to 16 cars). The host restarts with Enter / X once a round ends. | In code |
| 20 | P2 | Menu | Pause (Esc) in a round goes straight back to the menu and leaves the session; there's no pause menu yet. | In code |
| 21 | P3 | Network | No delta compression or relevance filtering: about 2 Mbit/s host upload at 16 players is fine for a casual LAN/home game. | Deferred |
| 22 | P1 | Rules | **Knocking riders off is hard.** A braked rider on a 3 m deck needs a side hit of about 9 m/s, or a chain of shoves, to come off. I lowered the steel deck's grip from 0.70 to 0.50 (dusty, greasy county-fair steel) so it can be done at all. Bot rounds see about one knock-off per round. This is the core tactic and needs a real playtest to tune: deck grip, deck width, and how much of a hit reaches the rider. | Needs playtest |
| 23 | P1 | Physics | Holding the brake on the trailer never selects reverse, even when the rig is stopped. Before this, a stalled truck made braking riders back down the ramp. The cost: you can't reverse off the deck; you drive off the side or front. | In code |
| 24 | P2 | Game loop | Cars start in a grid of up to 4 abreast, 14 m behind the ramp, in an order shuffled by the round seed so the front row rotates. Single file made whoever started first win almost every round. | In code |
| 25 | P2 | Game loop | 3 s countdown with every vehicle braked. Network rounds first wait (up to 10 s) for every client to load and start sending input. | In code |
| 26 | P2 | Scoring | Session standings: 2 points for 1st, 1 for 2nd, shown on the end-of-round banner. The host keeps the tally and sends it with each round start. It resets when you leave to the menu. | In code |
| 27 | P2 | Bots | Each bot has a random aggression (0.2-1.0). When another car's hold passes a threshold (85% for timid bots down to 30% for the most aggressive), the bot charges the ramp harder and with a sloppier line, comes alongside to ram the rider's flank, or keeps shoving from the deck. Bots reverse out when nose-first into a wall and slow down for turns. | In code |
| 28 | P3 | Spectate | A wrecked player watches the trailer and can cycle through running cars with left/right. | In code |
| 29 | P1 | Art | All art and audio is procedural for now (no asset files): six body styles shaped from a deformable box, mismatched primer and rust panels, painted numbers, and synthesized engine, skid and crash sounds. It reads as a stylized low-poly look. Hand-made models and recorded sounds can replace it later, and the builder keeps the deformable-mesh contract the dent system needs. | In code |
| 30 | P1 | Art | Body styles are cosmetic only: every car has the sedan's colliders, mass and handling, so nobody gets an advantage from the look they pick. | In code |
| 31 | P2 | Art | A single setting, the night county fair: light towers (no shadows, for performance), a grandstand with a crowd, booths, string lights and a Ferris wheel. A daytime option and other tracks come later. | In code |
| 32 | P2 | Menu | Players pick paint, body style and a number (0-99) in the menu; it's saved to `user://settings.cfg` with their name. Bots get random looks and numbers that don't clash with players'. Two players may pick the same number. | In code |
| 33 | P3 | Perf | Measured 145 fps (display-capped) at 1440p with 16 cars and the full fair on the reference rig. 716 draw calls; batching car details is the first thing to try if the Deck needs it. | Measured |
| 34 | P1 | Deck | **Not measured on a Deck yet.** Estimate from this rig with a 16-car round: Deck preset GPU 0.37 ms × ~30 ≈ 11 ms, CPU (physics 2.7 + process 1.6 + render 1.4 ms) × ~2.5 ≈ 14 ms, so 60 fps should hold with CPU as the limit. If it doesn't, cap bots at 7 on a Deck host. The Deck preset (60 fps cap, FSR at 77%, hard shadows, no SSAO, half the tower lights, no booth lights) is chosen automatically on first launch on SteamOS. Please run a round on the Deck and report. | Needs check |
| 35 | P2 | Release | Releases are zips built by a tag-triggered Forgejo workflow (`v*` tags), attached as run artifacts. itch.io and Flathub publishing need accounts and tokens I don't have, so they're left for you; the zips are ready to upload as they are. The Linux export was tested by running a bot round. The Windows export builds but **hasn't been run**: Wine is broken on the build machine. Please try it on a Windows PC. | Needs check |
| 11 | P3 | Physics | Physics isn't deterministic across runs for the same seed. Fine for now; needed for M4 networking (server-authoritative design means clients needn't replay exactly). | Known issue |
