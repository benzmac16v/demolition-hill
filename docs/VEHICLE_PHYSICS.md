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
- **Steering give** (`front_give`): side force bends the front wheels a little
  out of the turn, through worn bushings and a soft steering box. Most of the
  understeer of an old American car comes from this.
- **Weight and drive** (`front_weight`, `front_drive`): each axle's springs and
  dampers follow the weight on it. The engine drives the rear wheels, the front
  ones, or all four through an open centre differential.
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

Cars get exactly this: `grip_scale` is 1. (Until 0.6.0-beta.6 it was 1.18,
because playtesters wanted cars that feel planted.) The truck and trailer keep
1.4, so that a junk pickup can tow a trailer full of cars.

Snow and ice follow [SAE 960657](https://saemobilus.sae.org/content/960657),
which measured 0.35-0.38 on packed snow and 0.09 on bare ice at -6 °C.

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
estimates from how each tread is built. Tires don't
heat up, wear or clog as they go.

**Measured on the sedan:** stopping from 40 km/h with the pedal down and driving
help on, and the most it corners at (`proving_ground.gd --sets
--tests=stop,corner --help-driver`).

| | All-terrain | Dirt | Mud | Slicks | Rain | Snow |
| --- | --- | --- | --- | --- | --- | --- |
| Packed clay | 9.6 m, 0.60 g | 8.7 m, 0.65 g | 10.0 m, 0.58 g | 10.6 m, 0.54 g | 9.8 m, 0.58 g | 10.1 m, 0.57 g |
| Loose dirt | 11.4 m, 0.50 g | 10.5 m, 0.54 g | 11.0 m, 0.52 g | 13.8 m, 0.41 g | 12.2 m, 0.46 g | 11.4 m, 0.50 g |
| Mud | 15.5 m, 0.36 g | 16.1 m, 0.34 g | 10.8 m, 0.53 g | 29.9 m, 0.18 g | 17.1 m, 0.32 g | 14.2 m, 0.40 g |
| Grass | 13.7 m, 0.42 g | 13.1 m, 0.44 g | 11.4 m, 0.49 g | 19.8 m, 0.29 g | 14.4 m, 0.39 g | 13.0 m, 0.43 g |
| Asphalt | 8.3 m, 0.69 g | 8.9 m, 0.66 g | 9.0 m, 0.63 g | 7.2 m, 0.79 g | 8.9 m, 0.66 g | 9.3 m, 0.63 g |
| Asphalt, 2 mm of water | 11.7 m, 0.51 g | 13.3 m, 0.45 g | 12.8 m, 0.46 g | 21.8 m, 0.25 g | 9.4 m, 0.62 g | 12.0 m, 0.48 g |
| Packed snow | 17.9 m, 0.33 g | 19.6 m, 0.30 g | 18.5 m, 0.32 g | 34.6 m, 0.17 g | 20.7 m, 0.28 g | 15.1 m, 0.39 g |
| Ice | 63 m, 0.10 g | 74 m, 0.09 g | 74 m, 0.09 g | 94 m, 0.07 g | 66 m, 0.10 g | 37 m, 0.17 g |

**A bot's flying lap of the oval, in seconds:**

| | All-terrain | Dirt | Mud | Slicks | Rain | Snow |
| --- | --- | --- | --- | --- | --- | --- |
| Dry dirt | 25.5 | **25.2** | 25.6 | 27.1 | 26.1 | 26.0 |
| Wet dirt | 27.2 | 26.6 | **26.0** | 30.0 | 28.0 | 27.3 |
| Dry pavement | 22.9 | 23.4 | 23.9 | **21.5** | 23.5 | 24.0 |
| Wet pavement | 26.2 | 27.3 | 27.0 | 31.7 | **24.3** | 26.6 |
| Snow | 36.1 | 36.3 | 35.5 | over 50 | 39.2 | **32.4** |

The menus and the bots ask the physics for all of this through `tires.gd`,
which holds only the names, the prices and what each track is made of.

## Road tests

`car_specs.gd` describes each body style; the bare scene is the sedan.
`game/tests/proving_ground.gd` puts all fourteen through the tests car magazines
use, on dry asphalt, and prints this table. Run it after any change to the cars
or the physics:

```
godot --headless --fixed-fps 120 --path game --script res://tests/proving_ground.gd
```

| Car | Weight | On the front | Driven wheels | 0-60 mph | Quarter mile | 60-0 mph | Skidpad | Understeer | Lean |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sedan | 1900 kg | 55% | rear | 9.5 s | 17.3 s at 85 mph | 155 ft | 0.74 g | 5.5°/g | 4.3°/g |
| Coupe | 1720 kg | 56% | rear | 8.9 s | 16.9 s at 88 mph | 151 ft | 0.75 g | 4.3°/g | 3.4°/g |
| Wagon | 2100 kg | 51% | rear | 10.1 s | 17.6 s at 82 mph | 156 ft | 0.66 g | 3.7°/g | 4.2°/g |
| Hatch | 1300 kg | 54% | rear | 12.1 s | 18.9 s at 76 mph | 144 ft | 0.76 g | 4.2°/g | 3.3°/g |
| Van | 2300 kg | 54% | rear | 11.2 s | 18.4 s at 78 mph | 163 ft | 0.63 g | 4.0°/g | 4.1°/g |
| Muscle | 1800 kg | 57% | rear | 8.5 s | 16.4 s at 93 mph | 152 ft | 0.74 g | 4.6°/g | 3.1°/g |
| Fleet | 1780 kg | 55% | rear | 9.2 s | 17.0 s at 86 mph | 151 ft | 0.71 g | 5.6°/g | 3.8°/g |
| Wedge | 1420 kg | 53% | rear | 8.2 s | 16.3 s at 90 mph | 144 ft | 0.80 g | 2.8°/g | 2.7°/g |
| Econobox | 1250 kg | 62% | front | 12.2 s | 18.9 s at 76 mph | 148 ft | 0.76 g | 3.9°/g | 3.8°/g |
| Cruiser | 1850 kg | 55% | rear | 9.1 s | 17.0 s at 87 mph | 154 ft | 0.71 g | 2.6°/g | 3.4°/g |
| Compact | 1200 kg | 62% | front | 10.7 s | 18.0 s at 80 mph | 147 ft | 0.79 g | 3.1°/g | 3.1°/g |
| Minivan | 1800 kg | 58% | front | 11.2 s | 18.4 s at 79 mph | 158 ft | 0.69 g | 4.5°/g | 4.8°/g |
| Midsize | 1500 kg | 63% | front | 8.9 s | 16.8 s at 87 mph | 152 ft | 0.76 g | 3.8°/g | 3.3°/g |
| SUV | 2200 kg | 52% | all four | 9.9 s | 17.5 s at 82 mph | 159 ft | 0.68 g | 4.6°/g | 4.5°/g |

Stops are with driving help on, as a good driver would brake; sliding all the
way takes about 10 ft more. Understeer is how much more the driver has to steer
for each g, in degrees at the road, and repeats to within about 1°/g.

**Against real cars:**

| Figure | Real | Here |
| --- | --- | --- |
| 1977 full-size police sedan, 0-60 | [9.6 s](https://code3garage.com/articles/1977-chevrolet-impala-9c1-tested) | fleet car 9.1 s |
| Five 1992 minivans, 0-60 | [9.5-12.8 s](https://autos.yahoo.com/tested-five-1992-4wd-minivans-130000343.html) | 11.2 s |
| The same, 70-0, worked out for 60-0 | 144-154 ft | 158 ft |
| The same, skidpad | 0.67-0.72 g | 0.69 g |
| 1990 luxury 4x4, skidpad | [0.70 g](https://autos.yahoo.com/tested-1990-luxury-off-road-220000382.html) | SUV 0.68 g |
| 1977 sports coupes, skidpad | [0.74 and 0.80 g](https://autos.yahoo.com/1977-chevrolet-camaro-z-28-120000576.html) | muscle 0.74 g, wedge 0.80 g |
| Understeer, 1980s American and European cars | 4.4 and 2.6°/g on average (SAE 840561, quoted second-hand) | 2.7-5.6°/g |

No good source turned up for body lean, centre of mass or drag of these cars;
those are typical values, not measured ones. The economy cars' and coupes'
acceleration is set by judgement for the same reason.

*Body* (`body_strength`) scales both how hard the metal is to fold and how
little health a hit costs, and is scaled down again for light cars, which the
same hit throws harder. Colliders, wheelbase and track are the same for
all, so every car fits the ramp and trailer.

## Tuning knobs (Inspector on any `DHVehicle`)

| Group | Property | Feel |
| --- | --- | --- |
| Tires | `grip_scale` | Overall grip on every surface. 1 = real tires. |
| Tires | `peak_slip_angle_deg` | Simple tire only: larger = lazier, more progressive turn-in. |
| Tires | `cornering_stiffness` | Measured tire only: 7 = lazy, like a bias-ply; 10 = default; 13 = sharp. The modern radial we have measurements for is about 12. |
| Tires | `sliding_grip` | Multiplies what each surface keeps when sliding. Lower = snappier breakaway and harder to catch slides. |
| Drivetrain | `engine_torque_scale` | Straight-line punch. |
| Drivetrain | `wheelspin_limit` | How far full throttle can spin the wheels with driving help on. Higher = wilder; 0 = no limit. |
| Drivetrain | `front_drive` | Share of the engine at the front wheels: 0 rear, 1 front, 0.5 all four. |
| Geometry | `front_weight` | Share of the springs at the front. Match it to the weight there, or the car sits nose up or down. |
| Geometry | `front_give` | Steering that bends under load, rad per g. More = more understeer. |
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
- **Driving help** (settings, on by default; `set_driving_help`): eases off the
  engine when the driven wheels spin and the brakes when a wheel locks, as a
  practised foot would. It never adds grip. Bots always have it. Off, a floored
  brake locks the wheels and the car won't steer.
- **Steering lock** shrinks with speed, but steering *into* a skid gets as much
  as it takes to point the wheels along the slide. (Until 0.6.0-beta.6 a
  swapped sign gave that to the wrong direction, which helped cars spin.)
- **Brakes** are split so that the front wheels always lock first.
- **Keyboard throttle:** ramps open over about 0.3 s, so tapping isn't
  required to avoid wheelspin.

## Known gaps (next)

- **Determinism:** the same round seed doesn't replay identically (Jolt
  threading / frame timing). Needed before networking (M4); tests avoid
  relying on exact replays.
- **One chassis:** every style has the same wheelbase, track, gear ratios and
  wheel size. Small cars were shorter, narrower and lower geared.
- **Open differentials:** real derby cars often have theirs welded
  (`locked_differential`); ours spin one wheel on a muddy bank.
- **No lift, tire heat or tire wear.**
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
