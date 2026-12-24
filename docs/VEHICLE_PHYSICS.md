# Vehicle Physics

How cars work in Demo Hill, and which settings to change when tuning.

## Layers

| Layer | Where | What it does |
| --- | --- | --- |
| `dh::vehicle` | `native/core/…/vehicle/` | Pure C++, engine-independent, unit tested. Tires, suspension, engine, gearbox, steering, wheel spin. |
| `DHVehicle` | `native/extension/src/vehicle_body.*` | A Jolt `RigidBody3D`. It casts the wheel rays, builds the contact frames, calls the sim and applies forces. |
| `Car` | `game/scripts/vehicle/car.gd` | Visuals only: wheel meshes, paint, respawn. |
| Drivers | `game/scripts/vehicle/*_driver.gd` | Player input or bots call `set_driver_input()`. |

## Each physics tick (120 Hz)

1. **Wheel shape casts:** a cylinder the size of the tire is swept from each
   suspension mount down the car's up axis, so tires ride up lips, curbs and
   the trailer ramp toe instead of snagging. Near-vertical contacts
   (`normal·up < 0.35`) are ignored; walls are the body's job.
2. **Contact velocity:** measured *relative to the ground body*. If a wheel is
   on another car or the trailer, that body's point velocity is subtracted.
   This is what lets a car ride the moving trailer.
3. **The sim:**
   - suspension force (spring + bump/rebound damping + bump stop);
   - anti-roll transfer;
   - engine through a torque converter and 3-speed auto;
   - wheel spin integration with 2 substeps (240 Hz) per tick;
   - combined-slip tire forces.
4. **Forces:** applied at each contact point. **Equal and opposite** forces
   go to dynamic ground bodies. Aero drag is applied at the center of mass.

### Notes on the tire and wheel model

- **Combined slip:** longitudinal and lateral slip are normalized by their
  peak values and combined into one slip magnitude. That magnitude goes
  through one grip curve: a rise to the peak, then a falloff to
  `sliding_grip`. This gives a friction circle, so braking in a corner costs
  you lateral grip.
- **Two tire models** (`tire_model`): *Simple*, above, puts the peak at a
  fixed slip whatever the load or ground; the truck and trailer use it. The
  cars use *Measured*: starting slope, peak and sliding grip are set
  separately, and slope and peak depend on load and ground. Slope and load
  behaviour follow a
  Virginia Tech road-rig test of one passenger tire on asphalt, dirt and
  gravel (B. Hopkins, MS thesis, 2009, figs 4.12-4.13).
- **Contact point:** the probe is as wide as the tire and leans with the body,
  so it touches at the tire's edge. Forces act at the *middle* of the tire,
  or the edges prop the body up and hide most of its lean.
- **Axles** (`front_`/`rear_roll_center`, `front_`/`rear_roll_steer`): links
  pass part of the side force to the body above the ground. That share of the
  weight shifts at once; the rest leans on the springs. Lean also turns each
  axle slightly, toward understeer.
- **Low-speed handling:** below 1 m/s, slip is measured against 1 m/s. That
  turns tire forces into damping and avoids divide-by-zero.
- **Static lateral friction (bristle model):** damping alone lets a parked car
  creep sideways under a steady load (a slope, or a trailer going round a
  turn). When a wheel is nearly stationary over its ground (< 1.5 m/s travel,
  fully on below 0.3 m/s) its contact patch deflects like a stiff spring
  (`static_stiffness`, `static_damping`), capped at the friction limit. A
  rolling tire lays down fresh rubber, so it fades out with travel speed and
  never changes cornering at speed.
- **Shift governor:** the automatic shifts on *road speed* (ground-relative
  forward speed through the gearing), not engine rpm. The converter holds the
  engine near stall under load, so rpm alone never downshifted while climbing
  onto the trailer, and wheel rpm made wheelspin hunt between gears.
- **Wheel spin:** uses a *linearized implicit* step for tire torque, so it's
  stable at any speed. Explicit integration explodes below about 10 m/s.
  Brakes act as Coulomb friction, so they hold a wheel at exactly zero
  instead of chattering.
- **Tire lag:** side force builds over about half a metre of travel
  (`relaxation_length`) instead of instantly, which softens turn-in.
- **Pedal to pull:** drive torque is proportional to the pedal. It used to be
  looked up at an engine speed that also rose with the pedal, which counted
  it twice and left most of the pull for the end of the trigger.
- **Wheelspin limit:** past the grip limit the engine eases off so the drive
  wheels outrun the road by at most about `wheelspin_limit` × pedal, plus a
  little. The last part of the pedal sets how far the tail steps out instead
  of how fast the car spins round. Cars use 0.2; the truck has none.
- **Catching a slide:** steering the way the tail is sliding turns the wheel
  faster and allows enough lock to point the front wheels along the slide,
  plus about 8 degrees, whatever the speed. That extra lock shrinks as the
  car straightens, so holding the stick over doesn't flick it the other way.
- **Lifting off:** engine braking (which fades out over the first 15% of the
  pedal) loads the front tires and tightens the line.
- **No engine damping:** Godot slows every body by 10% of its speed a second
  by default. `DHVehicle` turns that off; it was a hidden 0.1 g brake.

### Surfaces

Set by collider metadata `dh_surface` (see `surface.hpp`), or by a
`DHGroundMap` in `dh_ground_map` when grip varies from place to place.

| Surface | Peak μ | Kept when sliding | Peak slip | Plowing | Rolling | Bite | Load loss |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Asphalt (paved track) | 0.85 | 88% | ×1.0 | – | 0.012 | ×1.00 | 14% |
| Concrete | 0.85 | 86% | ×1.0 | – | 0.013 | ×1.00 | 14% |
| Packed clay | 0.72 | 92% | ×1.5 | 0.04 | 0.022 | ×0.69 | 2% |
| Wood | 0.65 | 85% | ×1.1 | – | 0.015 | ×0.90 | 10% |
| Loose dirt, gravel | 0.60 | 95% | ×2.0 | 0.12 | 0.045 | ×0.60 | 6% |
| Steel deck (greasy) | 0.50 | 80% | ×1.0 | – | 0.012 | ×0.90 | 12% |
| Grass | 0.50 | 82% | ×1.6 | 0.06 | 0.050 | ×0.50 | 4% |
| Mud | 0.45 | 88% | ×2.4 | 0.15 | 0.090 | ×0.35 | 2% |

The dry pavement, earth and gravel rows follow a
[published table](https://hpwizard.com/tire-friction-coefficient.html) of peak
and sliding friction. The other rows, and the slip, plowing and rolling
columns, are estimates. *Bite* (how sharply force builds, against asphalt)
and *load loss* (grip lost per extra 4600 N on a tire) are measured for
asphalt, dirt and gravel and estimated for the rest. *Plowing* is extra side force from shoving loose
ground aside, so a car sliding broadside through the cushion slows down more
than friction alone would manage.

A track's shape is a `DHTrackPath` (`track_path.hpp`): straights and arcs
that close into a loop, which may cross itself. The collider, the ground map,
the drivers and the scenery all ask it where things are. Turns lean in by
`RaceTrack.BANKING_DEGREES` (9° on dirt, 12° paved) times the layout's
`BANKING_SHARE`, easing in over about 20 m either side of a turn's ends. Bots
plan on 70% of what the banking gives them.

`TrackGround` builds the map from the same numbers and noise as
`track_dirt.gdshader`: a packed groove, loose dirt toward both walls and
slick damp patches (part-way to mud), with grass inside and gravel outside.
The paved track (`RaceTrack.paving`) is asphalt from wall to wall, which makes
it the cleaner place to test handling and bots: run with `--paving=paved`.
**If you change the look in the shader, change `track_ground.gd` too.**

Cars then multiply all of it by `grip_scale` 1.18 (truck and trailer 1.4):
more than real tires give, because playtesters wanted cars that feel planted.

## Tires

`DHVehicle.tires` picks one of six sets. The surface table above is for the
all-terrains every car comes on. The others change six things about each
surface (`tire_change` in `surface.cpp`): peak grip, bite, grip kept when
sliding, plowing, rolling resistance and load loss. On water, each also has a
speed at which it starts to float. The trailer's steel and wood are the same
for all of them.

**Water** (`water_grip`): grip falls by half at a speed set by the tread, and
that speed drops as the water gets deeper (to the power 0.4). This fits the 18
figures in Bosch's *Automotive Handbook* for new and worn tread, at 50, 90 and
130 km/h in 0.2, 1 and 2 mm of water, to within 0.17 (0.04 on average). On
1 mm, slicks are at half grip by 58 km/h, all-terrains by 88, rain tires by
115. A wet track carries a film of about half a millimetre, and up to 2 mm in
the middle of the puddles.

**What's measured and what isn't**

| Figure | Published | Here |
| --- | --- | --- |
| Smooth tread on dry pavement, against new | [+18%](https://hpwizard.com/tire-friction-coefficient.html) (Bosch, worn tread) | slicks +18% |
| Smooth tread on a wet film at 50 km/h | -23% (same) | slicks about -30%; they're balder than worn tread |
| Studs on smooth ice | [0 to +100%](https://libraryarchives.metro.net/DPGTL/usdot/2002-overview-of-studded-and-studless-tire-traction-and-safety-october.pdf) (Swedish tests) | +60% |
| Studs on packed snow | level to a fifth better (Alaskan tests, same report) | +18% |
| Studs on bare pavement | level on asphalt, up to 40% longer stops elsewhere (same) | -10% asphalt, -20% concrete |
| Mud tires in mud, against a road tire | [almost double](https://www.tyrereviews.com/Article/Whats-the-best-type-of-tire-for-your-SUV-or-Pickup-truck-HT-AT-MT.htm) | +45% against all-terrains |
| Mud tires on pavement | longer stops, wet and dry; loose at the rear on gravel (same) | -8% dry, -14% wet |
| Smooth tires on slick clay | [can't cut through to grip](https://apps.dtic.mil/sti/pdfs/AD0747099.pdf) (US Army tests; no figure found) | slicks -45% in mud |

No published figures turned up for dirt-track tires on clay, or for rain tires
anywhere but on wet pavement. Those, and every column but peak grip, are
estimates from how each tread is built. Real snow and ice also grip less than
half as well as they do here, for every tire (see `surface_grip`). Tires don't
heat up, wear or clog as they go.

**Measured on the sedan:** stopping from 40 km/h with the brakes full on, and
the most it corners at.

| | All-terrain | Dirt | Mud | Slicks | Rain | Snow |
| --- | --- | --- | --- | --- | --- | --- |
| Packed clay | 8.2 m, 0.80 g | 7.3 m, 0.85 g | 8.2 m, 0.78 g | 9.4 m, 0.74 g | 8.5 m, 0.79 g | 8.6 m, 0.77 g |
| Loose dirt | 9.6 m, 0.69 g | 8.7 m, 0.73 g | 9.0 m, 0.72 g | 12.0 m, 0.61 g | 10.3 m, 0.66 g | 9.6 m, 0.70 g |
| Mud | 13.1 m, 0.56 g | 13.9 m, 0.54 g | 8.7 m, 0.71 g | 25.7 m, 0.38 g | 14.6 m, 0.52 g | 11.7 m, 0.59 g |
| Grass | 13.3 m, 0.62 g | 12.4 m, 0.63 g | 10.6 m, 0.69 g | 20.7 m, 0.49 g | 14.0 m, 0.59 g | 12.6 m, 0.64 g |
| Asphalt | 7.3 m, 0.88 g | 7.7 m, 0.84 g | 7.7 m, 0.83 g | 6.4 m, 1.02 g | 7.7 m, 0.85 g | 8.3 m, 0.81 g |
| Asphalt, 2 mm of water | 10.3 m, 0.60 g | 11.6 m, 0.52 g | 11.9 m, 0.59 g | 18.9 m, 0.24 g | 8.3 m, 0.77 g | 11.0 m, 0.61 g |
| Packed snow | 11.8 m, 0.64 g | 13.2 m, 0.61 g | 12.1 m, 0.63 g | 24.0 m, 0.43 g | 13.9 m, 0.58 g | 9.7 m, 0.70 g |
| Ice | 26.7 m, 0.34 g | 31.4 m, 0.31 g | 31.4 m, 0.32 g | 40.1 m, 0.26 g | 28.1 m, 0.34 g | 15.5 m, 0.47 g |

**A bot's lap of the oval, in seconds:**

| | All-terrain | Dirt | Mud | Slicks | Rain | Snow |
| --- | --- | --- | --- | --- | --- | --- |
| Dry dirt | 24.7 | **23.8** | 24.7 | 25.4 | 24.9 | 24.8 |
| Wet dirt | 25.6 | 25.1 | **24.9** | 28.2 | 26.3 | 25.7 |
| Dry pavement | 21.6 | 22.0 | 22.5 | **20.2** | 22.1 | 22.6 |
| Wet pavement | 24.6 | 26.0 | 25.8 | 30.1 | **22.8** | 25.2 |
| Snow | 30.5 | 31.1 | 30.0 | 36.8 | 32.7 | **27.0** |

The menus and the bots ask the physics for all of this through `tires.gd`,
which holds only the names, the prices and what each track is made of.

## The six cars

`car_specs.gd` describes each body style against the sedan, which is the bare
scene. Measured on flat ground, asphalt unless noted:

| Car | Weight | 0-60 mph | Cornering | 90% of turn rate | Body | Character |
| --- | --- | --- | --- | --- | --- | --- |
| Sedan | 1900 kg | 8.9 s | 0.85 g | 0.38 s | 1.0 | Steady |
| Coupe | 1720 kg | 7.8 s | 0.88 g | 0.34 s | 0.92 | A tidier sedan |
| Wagon | 2100 kg | 10.2 s | 0.81 g | 0.52 s | 1.15 | Tail-heavy; swings when you lift |
| Hatch | 1300 kg | 9.2 s | 0.93 g | 0.30 s | 0.8 | Nimble and fragile |
| Van | 2300 kg | 9.9 s | 0.77 g | 0.38 s | 1.2 | Tall, heavy, tough |
| Muscle | 1800 kg | 6.9 s | 0.88 g | 0.35 s | 1.25 | Power, and a loose tail |

*Body* (`body_strength`) scales both how hard the metal is to fold and how
little health a hit costs, and is scaled down again for light cars, which the
same hit throws harder. Colliders, wheelbase and track are the same for
all, so every car fits the ramp and trailer.

## Tuning knobs (Inspector on any `DHVehicle`)

| Group | Property | Feel |
| --- | --- | --- |
| Tires | `grip_scale` | Overall grip on every surface. Turn it up first if the car feels like it's on ice. |
| Tires | `peak_slip_angle_deg` | Simple tire only: larger = lazier, more progressive turn-in. |
| Tires | `cornering_stiffness` | Measured tire only: 7 = lazy, like a bias-ply; 10 = default; 13 = sharp. The modern radial we have measurements for is about 12. |
| Tires | `sliding_grip` | Multiplies what each surface keeps when sliding. Lower = snappier breakaway and harder to catch slides. |
| Drivetrain | `engine_torque_scale` | Straight-line punch. |
| Drivetrain | `wheelspin_limit` | How far full throttle can push the tail out. Higher = wilder; 0 = no limit. |
| Drivetrain | `converter_multiplier` | Extra pull from a standstill. |
| Drivetrain | `engine_brake_torque` | How much lifting off slows the car and tucks the nose in. |
| Drivetrain | `locked_differential` | Welded diff (derby classic): more push mid-corner, both rear tires always drive. |
| Drivetrain | `handbrake_torque` | How hard the handbrake rotates the car. |
| Suspension | `spring_rate`, dampers | Body float vs. twitchiness. Soft 70s springs are about 1.5 Hz. |
| Suspension | `front_anti_roll` / `rear_anti_roll` | More rear = more oversteer. |
| Suspension | `rear_roll_center` | Higher = flatter cornering, but the tail steps out more when you lift. Needs soft rear roll stiffness beside it. |
| Geometry | `mount_height`, center of mass (on the body) | Lower center of mass = harder to roll over. |

## Controls

- **Pedals:** hold the brake at a standstill to engage reverse. In reverse,
  the brake pedal drives backward and the throttle brakes.
- **Keyboard throttle:** ramps open over about 0.3 s, so tapping isn't
  required to avoid wheelspin.

## Known gaps (next)

- **Determinism:** the same round seed doesn't replay identically (Jolt
  threading / frame timing). Needed before networking (M4); tests avoid
  relying on exact replays.
- **Heavy towing:** with two cars aboard the truck can bog down to ~5 m/s.
  Plausible for a junk pickup, but worth a look during M5 balancing.
- **AI:** `bot_driver.gd` is the benchmark wanderer; `bot_base.gd` is what the
  events' bots share; `racer_driver.gd` and `derby_driver.gd` drive theirs;
  `chaser_driver.gd` is the
  real bot (follows the racing line, lines up on straights, attacks the ramp,
  rides, gives way when ahead of the rig).

## Damage (M3)

- **Crumple zones** (`dh::damage::Crumple`, `vehicle_crumple.cpp`): the
  collision boxes are only the car's rigid core, 0.6 m short of each bumper
  and 0.2 m inside each side. The metal around it is 20 strips that push back
  with *yield force + stiffness × crush*, the law crash investigators use,
  and stay crushed. Walls, the truck and the trailer are found with short
  rays; other cars are checked against their own dented outlines, and each
  gives about half. Without this a crash was over in one 8 ms step at up to
  200 g. Now a 15 m/s wall crash takes about 80 ms at 46 g or less, with
  about a tenth of the speed given back. Only very hard offset hits still
  reach the core. The truck and trailer have no crumple zones.
- **Input:** a crash is reported at first touch, sized by the momentum it is
  about to stop, so sound and damage don't wait for the metal to fold. More
  is reported later if it turns out harder. Rigid contacts (roof, core) are
  read from Jolt's contact impulses, summed over up to 0.1 s.
- **Online:** the host works out crashes. A client's copy of a car takes its
  dents from the damage state the host sends.
- **Model:** `dh::damage::DamageModel`. Damage = (impulse − 3000 N·s) / 300,
  capped at 60 per hit, applied to the face hit (front/rear/left/right),
  with a share to the engine (front 35%, side 15%, rear 4%), the radiator
  (front 70%) and any wheel within 1.3 m.
- **Effects** (`HandlingModifiers` on `VehicleSim`): engine power fades from
  100% at 60 health to 35% just before death; wheel grip down to 60%; a bent
  front wheel adds steering pull; dead = no drive.
- **Calibration:** a sedan into a wall at ~6 m/s takes ~40 front, ~15 engine.
