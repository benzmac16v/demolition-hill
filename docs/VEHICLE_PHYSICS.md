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
   - suspension force (spring + bump/rebound damping + bump stop, which gives
     back half of what goes in);
   - anti-roll transfer, also from a wheel in the air: it hangs on its spring;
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
- **Which way the ground pushes:** square to itself, not along the car's roof
  axis, and the dampers feel how fast the strut shortens over the ground's
  slope. Both used to go by the car's own up axis, so a leaning car was pushed
  out of its turn (a tenth of its grip), a bent one crept off by itself, and a
  diving one sank onto its stops at speed.
- **Rolling over:** the links hold side force above the ground only as far as
  the inside wheel still has weight to give. Cars tip at about half their track
  over the height of their centre of mass, as they should: 1.1 to 1.5 g.
- **Shaft twist:** the propeller shaft of a rear-driven car leans the body to
  the right under power and takes weight off the right rear wheel, which spins
  first. Front-driven cars have none, and pull straight.
- **Against a wall** the probe can touch only the wall. A ray straight down
  through the hub then finds the ground, or the corner would drop on its belly.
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
- **Static friction (bristle model):** damping alone lets a parked car
  creep sideways under a steady load (a slope, or a trailer going round a
  turn). When a wheel is nearly stationary over its ground (< 1.5 m/s travel,
  fully on below 0.3 m/s) its contact patch deflects like a stiff spring
  (`static_stiffness`, `static_damping`), capped at the friction limit. A
  rolling tire lays down fresh rubber, so it fades out with travel speed and
  never changes cornering at speed. Lengthwise it works for a wheel that its
  brake holds, or a car would creep down a hill against its handbrake. A
  spinning wheel has none: it slides, sideways as well.
- **Shift governor:** the automatic shifts on *road speed* (ground-relative
  forward speed through the gearing), not engine rpm. The converter holds the
  engine near stall under load, so rpm alone never downshifted while climbing
  onto the trailer, and wheel rpm made wheelspin hunt between gears. Only when
  the wheels have spun past the shift point for half a second does it shift up
  on them, as a real governor would.
- **Shift points** follow Chevrolet's and Chrysler's manuals: on a light foot
  into second at 12 mph and third at 22, back down at walking pace, and floored
  into first only below about 30. It used to change gear in and out of every
  turn. In a shift one clutch takes over from the other under power: the pull
  dips by 40% and never stops. A manual's does, for 0.18 s.
- **First gear in Drive freewheels** and second holds the engine back only a
  little, as in the real gearboxes: lifting off on ice doesn't lock the back
  wheels. In manual every gear does.
- **Creep:** in Drive with the feet off the pedals a car rolls off at walking
  pace. The brake or the handbrake holds it.
- **Reverse:** pressing the brake at a standstill selects it after 0.25 s, staying
  on it after stopping after 0.6. Shoved backward, the throttle drives out of it
  below 3 m/s.
- **Engine inertia:** once the converter has caught up, the engine has to be spun
  up with the wheels, so they break loose and grip again more slowly.
- **Brakes** heat up, by about 50 °C a stop from 60 mph, and fade from 300 °C to
  60% at 550. That takes a paved race, not a derby. The curve is an estimate.
- **Handbrake:** back wheels only, 2,600 N·m each on the sedan and in proportion
  to weight on the others, pulled over 0.2 s. That's an estimate for a cable
  brake in good order on self-energizing drums: about twice what it takes to
  lock them on dry asphalt, since the engine may still be pushing. They stop
  in 0.2 to 0.35 s from 20 to 60 mph with the throttle wide open; at half the torque
  a rear-driven car's never did. Only floored in first does a strong engine
  turn them against it. A locked tire slides straight against its travel and
  holds next to nothing sideways, which is what brings the tail round. The
  engine doesn't have to be stopped along with them: oil joins it to the
  gearbox, not a clutch, so it idles on as a stopped wheel's does in a real
  automatic (with a clutch you'd have to press it). Counting its weight in
  took 0.3 s longer to lock them from high revs in first. See "Sliding on
  purpose" for what a pull does to each car.
- **Limited slip:** clutches hold 100 N·m plus a fifth of the drive between the
  back wheels, and slip in a turn. The wagon, fleet car, cruiser, wedge and
  muscle car have them; see "Which end lets go".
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
  of how fast the car spins round. Each car has its own `slip`, from 0.15 to
  0.35; the truck has none. Back tires that are sliding sideways may spin as
  fast again as they slide: they've let go already, so the spin costs no grip
  that's still there, and only what they outrun the slide by pushes the car on.
  Without that, help shut the engine down in the middle of a slide that a
  driver was holding on the throttle.
- **Catching a slide:** steering the way the tail is sliding turns the wheel
  faster and allows enough lock to point the front wheels along the slide,
  plus about 8 degrees, whatever the speed, up to the car's own stops. That
  extra lock shrinks as the car straightens, so holding the stick over doesn't
  flick it the other way.
- **Hands:** the front wheels turn at most 70° a second, which is 1,100 at a
  16:1 steering wheel. NHTSA measured 960 held for a second (DOT HS 809 875).
- **Letting go in a slide:** real front wheels trail the way the axle is going,
  like a shopping trolley's. So with the stick let go they turn into the slide
  by themselves, at up to 120° a second, once the tail is out by 3 to 9 degrees
  and the car does 3 to 5 m/s. After a dab of the handbrake at 65 km/h every car
  comes back straight; they used to spin right round. The light hatch still
  does if it's held for 0.4 s with the wheel turned.
- **Ruts pull at the wheel:** the side of a groove turns the front wheels down
  into it by up to 2 degrees.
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

Snow and ice follow [SAE 960652](https://saemobilus.sae.org/content/960652),
which measured 0.35-0.38 on packed snow and 0.09 on bare ice at -6 °C.

### Ruts

Clay and snow give way under the tires (`dh::vehicle::Ruts`, one per track in
its `DHGroundMap`); pavement doesn't. The map holds how deep the ground lies
under the track as built, in cells of 12.5 cm across by 50 cm along the lap, or
15 cm squares seen from above in an arena, whose turns are too tight for that.

- **Digging:** every pass goes deeper by less (depth³ grows evenly), up to what
  the ground gives: 4.5 cm on packed clay, 10 on loose, 12 in mud, 13 in loose
  snow. A tire goes in with its load to the power of 2/3 (Bekker), and 2.2
  times as far spinning or sliding. Half of what's pushed out heaps up beside.
- **The wheel** follows the ground on the tire's own spring (10 Hz), so slow
  waves carry the car and quick ones shake the wheel: it goes light, and grips
  less, on the far side of a bump. The suspension works from there.
- **Slopes:** a wheel on the side of a groove is pushed down it. That leads a
  car along a groove, and has to be overcome to climb out.
- **Grip:** a driven line is firmer in loose ground, polished towards ice on
  packed snow, and slicker in churned mud. A heap is loose.
- **Rolling resistance** is the table's on fresh ground and falls to half where
  it no longer gives. Mud never gets easier, slowly slides back into its ruts,
  and holds water in the rain, which costs with the square of speed.
- **Locked wheels** push up a wedge on loose ground and stop shorter than
  rolling ones, as in NHTSA's tests on gravel (SAE 1999-01-1287). It holds at
  most a quarter of the ground's grip, or mud would be an anchor.

`track_ruts.gd` hands the map to the track's shader ten times a second, so
what's drawn is what's driven on. The collider stays flat: only wheels go down
into ruts. Where a lap crosses itself the ground stays flat too.
The depths are estimates; the numbers and their reasons are at the top of
`ruts.cpp`. `game/tests/test_ruts.gd` drives real cars through them.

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
| Packed clay | 9.3 m, 0.64 g | 8.3 m, 0.70 g | 9.6 m, 0.62 g | 10.3 m, 0.58 g | 9.7 m, 0.61 g | 9.7 m, 0.61 g |
| Loose dirt | 10.9 m, 0.53 g | 10.2 m, 0.57 g | 10.6 m, 0.55 g | 13.4 m, 0.43 g | 11.8 m, 0.49 g | 11.0 m, 0.53 g |
| Mud | 14.9 m, 0.38 g | 15.6 m, 0.36 g | 10.5 m, 0.56 g | 26.2 m, 0.19 g | 16.5 m, 0.34 g | 13.7 m, 0.42 g |
| Grass | 13.4 m, 0.44 g | 12.7 m, 0.46 g | 11.1 m, 0.53 g | 19.4 m, 0.31 g | 14.2 m, 0.42 g | 12.6 m, 0.46 g |
| Asphalt | 8.2 m, 0.73 g | 8.7 m, 0.70 g | 8.9 m, 0.67 g | 7.1 m, 0.86 g | 8.6 m, 0.70 g | 9.1 m, 0.66 g |
| Asphalt, 2 mm of water | 11.7 m, 0.55 g | 13.1 m, 0.48 g | 12.6 m, 0.49 g | 21.3 m, 0.27 g | 9.2 m, 0.66 g | 11.8 m, 0.52 g |
| Packed snow | 17.6 m, 0.35 g | 19.3 m, 0.32 g | 17.9 m, 0.34 g | 32.8 m, 0.18 g | 20.8 m, 0.30 g | 14.7 m, 0.41 g |
| Ice | 71 m, 0.11 g | 83 m, 0.09 g | 83 m, 0.09 g | 106 m, 0.07 g | 75 m, 0.10 g | 40.6 m, 0.18 g |

**A bot's flying lap of the oval, in seconds:**

| | All-terrain | Dirt | Mud | Slicks | Rain | Snow |
| --- | --- | --- | --- | --- | --- | --- |
| Dry dirt | 22.9 | **22.0** | 23.1 | 24.5 | 23.8 | 23.7 |
| Wet dirt | 25.0 | **24.4** | 24.7 | 27.4 | 25.7 | 25.2 |
| Dry pavement | 20.1 | 20.5 | 21.2 | **18.9** | 20.7 | 21.1 |
| Wet pavement | 23.0 | 24.1 | 23.9 | 28.0 | **21.5** | 23.6 |
| Snow | 32.8 | 34.2 | 34.1 | 42.6 | 35.0 | **29.8** |

The menus and the bots ask the physics for all of this through `tires.gd`,
which holds only the names, the prices and what each track is made of.

## Road tests

`car_specs.gd` describes each body style; the bare scene is the sedan.
`game/tests/proving_ground.gd` puts all sixteen through the tests car magazines
use, on dry asphalt, and prints this table. Run it after any change to the cars
or the physics:

```
godot --headless --fixed-fps 120 --path game --script res://tests/proving_ground.gd
```

| Car | Weight | Wheelbase | Gears × axle | Redline | On the front | Driven wheels | 0-60 mph | Quarter mile | 60-0 mph | Skidpad | Understeer | Lean |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Sedan | 1900 kg | 3.00 m | 3 × 2.73 | 5,000 | 54% | rear | 9.4 s | 17.3 s at 84 mph | 151 ft | 0.73 g | 4.8°/g | 4.2°/g |
| Coupe | 1720 kg | 2.92 m | 3 × 2.73 | 5,200 | 55% | rear | 8.8 s | 16.9 s at 88 mph | 150 ft | 0.76 g | 4.4°/g | 3.6°/g |
| Wagon | 2100 kg | 3.08 m | 3 × 2.73 | 4,600 | 50% | rear | 9.8 s | 17.5 s at 82 mph | 154 ft | 0.75 g | 5.7°/g | 4.3°/g |
| Hatch | 1100 kg | 2.40 m | 4 × 3.20 | 5,700 | 53% | rear | 12.0 s | 18.7 s at 75 mph | 143 ft | 0.79 g | 3.2°/g | 4.4°/g |
| Van | 2300 kg | 3.20 m | 3 × 3.50 | 4,400 | 53% | rear | 11.5 s | 18.6 s at 75 mph | 158 ft | 0.75 g | 6.2°/g | 4.2°/g |
| Muscle | 1800 kg | 2.95 m | 3 × 3.23 | 6,000 | 56% | rear | 7.5 s | 15.5 s at 99 mph | 150 ft | 0.78 g | 3.0°/g | 3.1°/g |
| Fleet | 1780 kg | 2.92 m | 3 × 2.93 | 5,100 | 54% | rear | 9.0 s | 16.9 s at 84 mph | 149 ft | 0.78 g | 4.0°/g | 3.7°/g |
| Wedge | 1420 kg | 2.55 m | 5 × 3.08 | 5,800 | 52% | rear | 8.5 s | 16.7 s at 86 mph | 145 ft | 0.82 g | 2.8°/g | 3.2°/g |
| Econobox | 1150 kg | 2.50 m | 3 × 3.37 | 5,500 | 61% | front | 12.2 s | 19.0 s at 72 mph | 143 ft | 0.84 g | 3.2°/g | 4.8°/g |
| Cruiser | 1850 kg | 2.92 m | 4 × 3.08 | 5,400 | 54% | rear | 9.1 s | 16.9 s at 84 mph | 150 ft | 0.77 g | 4.1°/g | 3.4°/g |
| Compact | 1120 kg | 2.63 m | 5 × 4.06 | 6,800 | 61% | front | 10.6 s | 17.9 s at 80 mph | 141 ft | 0.83 g | 2.6°/g | 4.1°/g |
| Minivan | 1800 kg | 2.96 m | 4 × 3.40 | 5,600 | 57% | front | 11.4 s | 18.4 s at 76 mph | 152 ft | 0.76 g | 4.0°/g | 4.8°/g |
| Midsize | 1500 kg | 2.72 m | 4 × 3.60 | 6,300 | 62% | front | 9.6 s | 17.2 s at 83 mph | 150 ft | 0.80 g | 3.0°/g | 3.6°/g |
| SUV | 2200 kg | 2.85 m | 4 × 3.55 | 5,250 | 51% | all four | 9.9 s | 17.5 s at 78 mph | 157 ft | 0.71 g | 5.0°/g | 4.9°/g |
| Offroader | 2000 kg | 2.85 m | 4 × 4.88 | 4,550 | 51% | all four | 23.5 s | 22.6 s at 59 mph | 152 ft | 0.63 g | 4.4°/g | 8.7°/g |
| Backwoods | 1980 kg | 2.60 m | 5 × 4.11 | 4,150 | 52% | all four | 14.4 s | 19.4 s at 68 mph | 155 ft | 0.66 g | 5.4°/g | 7.4°/g |

Stops are with driving help on, as a good driver would brake; sliding all the
way takes about 10 ft more. Understeer is how much more the driver has to steer
for each g, in degrees at the road, and repeats to within about 1°/g.

**Against real cars:**

| Figure | Real | Here |
| --- | --- | --- |
| 1977 full-size police sedan, 0-60 | [9.6 s](https://code3garage.com/articles/1977-chevrolet-impala-9c1-tested) | fleet car 9.0 s |
| Five 1992 minivans, 0-60 | [9.5-12.8 s](https://autos.yahoo.com/tested-five-1992-4wd-minivans-130000343.html) | 11.4 s |
| The same, 70-0, worked out for 60-0 | 144-154 ft | 152 ft |
| The same, skidpad | 0.67-0.72 g | 0.76 g, a little high |
| 1990 luxury 4x4, skidpad | [0.70 g](https://autos.yahoo.com/tested-1990-luxury-off-road-220000382.html) | SUV 0.71 g |
| 1977 sports coupes, skidpad | [0.74 and 0.80 g](https://autos.yahoo.com/1977-chevrolet-camaro-z-28-120000576.html) | muscle 0.78 g, wedge 0.82 g |
| Understeer, 1980s American and European cars | 4.4 and 2.6°/g on average (SAE 840561, quoted second-hand) | 2.6-6.3°/g, most about 4 |

| 80s five-cylinder diesel off-roader, top speed | 79-81 mph (88 hp; [auto-data.net](https://www.auto-data.net)) | Offroader 80 mph |
| 90s 4.2 l diesel off-roader, gears × axle | 4.84, 2.62, 1.52, 1.00, 0.85 × 4.11 (same) | Backwoods the same |

No 0-60 or skidpad figure was found for either of those two diesels.
No good source turned up for body lean, centre of mass or drag of these cars;
those are typical values, not measured ones. The economy cars' and coupes'
acceleration is set by judgement for the same reason.

**Tall ones.** `--tests=swerve,trip,climb,humps` puts a car through a sudden lane
change at 45 mph, slides it sideways into a 15 cm kerb, sends it up ever steeper
slopes in first and over alternating humps, on dry asphalt:

| Car | Centre of mass | Most lean in the lane change | The kerb puts it over from | Climbs | Humps cleared |
| --- | --- | --- | --- | --- | --- |
| Sedan | 0.55 m | 3.5° | never (to 60 mph) | 30% | 0.30 m |
| SUV | 0.67 m | 4.1° | 30 mph | 50% | 0.35 m |
| Offroader | 0.73 m | 6.1° | 20 mph | 40% | 0.35 m |
| Backwoods | 0.71 m | 6.1° | 25 mph | 60% | 0.40 m |

The two old off-roaders have a live axle in front too (`CarSpecs.SOLID_AXLE`), so
they lean half as far again as the SUV, or more; no wheel lifts in the lane change. Low
range isn't modelled: the real ones climb far steeper with it.

*Body* (`body_strength`) scales both how hard the metal is to fold and how
little health a hit costs, and is scaled down again for light cars, which the
same hit throws harder.

*Size* (`CarBodyBuilder.SIZES`): length, width, wheelbase, track and wheel
radius are each kind of car's own. The body is stretched to fit, and the
colliders and crumple zones follow (`CarCatalog.fit`). The widest still fits
the 3 m trailer.

*Engine and gears* (`idle`, `redline`, `curve`, `ratios`, `final`): every car has
its own. `curve` is how the pull is spread between idle and redline
(`CarSpecs.CURVES`): big V8s are done early, the muscle car and the small modern
engines want revs. The automatic shifts up at 86% of the redline under full
throttle, and the converter's stall speed follows it too. These are typical
values for each kind of car, not measurements. *Power* is the engine's most
torque against the sedan's, set so that 0-60 comes out as its road test says.

**Speed, revs and gears.** The dial shows the engine's revs, the gear it's in
and how fast the car goes over the ground along its nose (not how fast the
wheels turn: spinning or locked ones move the needle, not the number). Speed is
revs / (gear × axle) × the wheel's circumference. Measured on dry asphalt the
three agree to within 1% at a steady speed in every car. They part only when
the wheels spin, during a shift (0.35 s), or when the converter holds the
engine above what the wheels ask for, near idle and below the stall speed
under power. Top gear at 24 mph is really close to idle: about 960 rpm in the
muscle car, which idles at 900. `proving_ground.gd -- --tests=gears` measures
the shifts and the cruising:

| Car | At the redline in each gear, mph | Changes up at, floored, mph | Tops out at, mph | Cruising at 30 / 50 / 70 mph, rpm |
| --- | --- | --- | --- | --- |
| Sedan | 62 / 104 / 154 | 54 / 89 | 122 | 970 / 1,620 / 2,280 |
| Coupe | 63 / 104 / 158 | 54 / 89 | 128 | 990 / 1,650 / 2,310 |
| Wagon | 59 / 97 / 142 | 51 / 83 | 119 | 970 / 1,620 / 2,280 |
| Hatch | 33 / 61 / 88 / 121 | 29 / 53 / 76 | 101 | 1,420 / 2,360 / 3,320 |
| Van | 43 / 73 / 106 | 37 / 62 | 101 | 1,250 / 2,080 / 2,920 |
| Muscle | 62 / 102 / 150 | 46 (wheels spinning) / 87 | 147 | 1,200 / 2,000 / 2,810 |
| Fleet | 57 / 97 / 141 | 49 / 83 | 122 | 1,090 / 1,820 / 2,550 |
| Wedge | 47 / 72 / 104 / 139 / 221 | 41 / 62 / 89 / 118 | 117 | 1,250 (4th) / 1,320 / 1,860 |
| Econobox | 40 / 70 / 113 | 34 / 61 | 102 | 1,460 / 2,440 / 3,430 |
| Cruiser | 50 / 91 / 142 / 202 | 43 / 78 / 120 | 121 | 890 / 1,340 / 1,880 |
| Compact | 36 / 62 / 94 / 129 / 157 | 31 / 53 / 81 / 110 | 113 | 1,300 / 2,170 / 3,060 |
| Minivan | 44 / 80 / 125 / 182 | 38 / 69 / 107 | 106 | 980 / 1,550 / 2,180 |
| Midsize | 48 / 87 / 133 / 193 | 41 / 74 / 114 | 119 | 1,040 / 1,640 / 2,300 |
| SUV | 42 / 80 / 130 / 186 | 37 / 69 / 111 | 112 | 880 / 1,420 / 1,990 |
| Offroader | 22 / 34 / 56 / 81 | 19 / 29 / 48 | 80 | 1,690 / 2,820 / 3,930 |
| Backwoods | 19 / 35 / 60 / 91 / 108 | 16 / 30 / 52 / 78 | 95 | 1,160 / 1,930 / 2,700 |

A real converter slips a few percent at a cruise and more under power; ours
locks up as soon as the wheels catch the engine, so these revs are a little low.

**Which end lets go.** Steady in a turn every car pushes its nose wide, as
nearly all road cars do. What the pedals do then depends on what drives it.
On dry clay, driving help on, at 85% of what each car can corner at and
14 m/s, then floored (lifting off is from 21 m/s):

| Cars | Floored, the tail swings out to | Lifting off, the line tightens by |
| --- | --- | --- |
| Muscle, wedge, fleet | right round within 3 s (were 106°, 80° and 70°) | – and nothing |
| Cruiser | 90° (was 68°) | nothing |
| Wagon | 61° (was 52°) | nothing |
| Coupe, hatch | 70° and 68° (were 45° and 35°) | 23% and 47% |
| Sedan | 52° (was 25°) | 28% |
| Van | 32° (was 14°) | 36% |
| Econobox, compact, minivan, midsize | stays in line: 23-24% wider | 26-44% |
| SUV | stays in line: 20% wider | 33% |

- *Rear-driven:* an open axle spins its light inside wheel and leaves the other
  one with little to push with, so those cars felt stuck to the road. Five now
  have a limited-slip one, which also pulls a little to one side in a straight
  launch; the steady sedan keeps its open one for that.
  Derby rules commonly allow a welded or limited-slip axle, and some
  [recommend it](https://www.yamhillcounty.gov/DocumentCenter/View/325/2023-Import-Class-Rules-PDF).
  Which car has one is our choice. A driver who countersteers 0.2 s late still
  catches all of them, 23° to 52° out. One who keeps the wheel turned and the
  foot down no longer has driving help saving the car: after 0.8.0 it lets
  sliding tires spin (see "Wheelspin limit"), as it takes to hold a slide.
- *Front-driven:* power pushes them wide, on snow very wide, and easing off
  brings them back. That is why they're forgiving, in life as here. Lift off at
  the limit and the nose
  [tucks in](https://en.wikipedia.org/wiki/Lift-off_oversteer). They have a
  light [twist beam](https://en.wikipedia.org/wiki/Twist-beam_rear_suspension)
  behind instead of the others' live axle (`CarSpecs.BEAM_AXLE`): it pivots
  lower, holds more of the lean and doesn't steer. Its numbers are our
  estimate; no measured ones turned up.

**Doughnuts.** With a limited-slip axle (`locked` 0.5) both back
wheels light up together. In the muscle car, full lock and full
throttle from a standstill turn it round in under 6 s on a circle about 5.5 m across, some 40° sideways, with
driving help on or off: help lets the back tires go when a rear-driven car is
floored on full lock below 8 m/s. Cars with an open axle spin one wheel and
just turn tightly; front-driven ones plough on.

**Sliding on purpose.** Nothing in the game slides a car for its driver or
holds it there: no yaw or grip is added, and the steering only ever goes where
the stick or the keys send it (or where caster takes wheels that are let go
of). What the tires, the handbrake and the axle do is enough, as it is in a
car:

- *Starting it:* [turn in, pull the handbrake, let go once the car has
  rotated](https://dirtfish.com/learn/how-to-do-a-handbrake-turn/), foot off
  meanwhile. The locked back tires hold nothing sideways while the front ones
  go on turning the car, so how fast the tail comes round is set by the front
  tires' grip and the car's length: about 100° a second more each second on
  clay. From 60 km/h, half a turn of the stick and 0.6 s of handbrake put the
  tail 29° to 48° out on clay (the light hatch goes right round), 44° to 77° on
  asphalt (the hatch and the off-roader go round), 24° to 41° on packed snow and 17° to 29° in mud, against 5° to 8°
  with no handbrake. It's 20° out 0.7 to 0.95 s after turning in on clay and
  asphalt and after 1.0 to 1.3 s on snow and mud, where less grip turns the car
  more slowly: hold it longer there. 0.3 s is too short anywhere (8° to 14°):
  the brake takes 0.15 s to lock the wheels. A full second with the wheel kept
  turned spins any car round from 60 km/h. That costs 17 to 21 km/h in 2 s on
  clay.
- *Holding it* takes back wheels that push: a slide is a
  [balance that doesn't keep itself](https://ddl.stanford.edu/publications/thesis/dynamics-and-control-drifting-automobiles)
  (Hindiyeh, Stanford 2013: "an open-loop unstable equilibrium"), with the
  back tires past their grip, the front wheels turned against the
  turn and the throttle deciding how much of the back tires' push goes
  sideways. More throttle widens the angle, less narrows it. Cars with a
  limited-slip axle do it best, as
  [in life](https://en.wikipedia.org/wiki/Drifting_(motorsport)); an open one
  spins its inside wheel and gives less to hold it with. Front-driven cars
  can't: their back wheels only follow, so they do a handbrake turn and come
  straight, whatever the throttle. Nor can the four-wheel-drive ones, whose
  open centre differential sends half the engine to the front.
- *Ending it:* ease off and unwind the wheel. From 60 or 90 km/h every
  rear-driven car is straight within 0.3 to 1.4 s and swings at most 11° the
  other way.
- *The automatic* changes up when the wheels spin past its shift point and
  kicks down again, in and out of a long slide at 90 km/h. Hold a gear with
  the manual gearbox, as you'd hold "2" on a real selector.

Seconds out of 12 that a stand-in driver keeps the tail 15° to 60° out, aiming
for 30°, after a handbrake turn at 60 km/h. It drives with keys and driving
help on, sees everything 0.15 s late, taps the steering keys toward where the
front wheels should point and the throttle key for how far out the tail is
(`tests/slide_driver.gd`; it isn't part of the game):

| Ground | Muscle | Cruiser | Wagon | Sedan (open axle) | Hatch (open, small engine) | Econobox (front) | SUV (all four) |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Packed clay | 11.0 (was 2.0) | 10.5 (0.3) | 10.4 (0.3) | 7.7 (0.3) | 10.9 (1.5) | 0.2 | 0.1 |
| Asphalt | 10.8 (3.5) | 10.5 (0.2) | 10.4 (0.2) | 6.7 (0.3) | 1.4 (0.3) | 0.1 | 0.1 |
| Mud | 12.0 (2.2) | 11.6 (0.9) | 10.7 (0.8) | 9.4 (0.9) | 10.7 (1.2) | 0.7 | 0.8 |
| Packed snow | 12.0 (9.7) | 12.0 (8.5) | 11.7 (6.9) | 10.7 (8.0) | 10.5 (3.6) | 0.9 | 1.4 |

Two things stood in the way up to 0.8.0, neither of them the cars. A throttle
key let go of shut the throttle at once, so tapping it averaged next to
nothing (see "Keyboard throttle"). And driving help cut the engine for the
wheelspin a slide is held with: with a stick and help on, the sedan held 1.6 s
on clay and the wagon 4.3 s in mud, and now 8.4 and 10.5. With help off they
always could. Asked for 20°, then 40°, then 20° again, the cars with a
limited-slip axle follow to 10-20°, 29-38° and 10-19°. A driver who sees
things 0.25 s late still doesn't spin, but weaves in and out of the slide,
never more than 2 s at a time in it; at 0.35 s the hatch spins. There is no
more margin than that.

`godot --headless --fixed-fps 120 --path game --script res://tests/drift_ground.gd`
prints all of this for any ground, speed and car (`--surface=2 --speeds=40,60,90
--styles=5 --keys --no-help --monster`).

**Lean, twist and broken springs.** Nothing sets how far a car leans: it follows
from the springs, the dampers and the metal they stand on.

- Each corner's stiffness falls as its end, side and wheel mount are bashed
  (`DamageEffects::corner_stiffness`). The corner settles a little and gives
  more from there.
- The body is a spring between the axles (`body_twist_rate`, 5,500 N·m per
  degree when sound). Bashed sides and ends soften it to as little as a
  twentieth, and it twists visibly over bumps (`BodyTwist`).
- A corner with nothing left, its wheel mount at zero or both the end and the
  side beside it, breaks its spring. The car drops onto that bump stop.
- Lean past 3.7°, what a sound car reaches at its limit, costs 3.5% of the
  axle's grip per degree and adds rolling drag: the tires stand on their edges.

One sedan, bashed further and further, on dry asphalt:

| State | Leans at 0.45 g | Corners at | 0-60 mph |
| --- | --- | --- | --- |
| New | 1.9° | 0.73 g | 9.5 s |
| Everything at 50 | 3.1° | 0.60 g | 13.3 s |
| Everything at 20: a wreck that still runs | 5.4° | 0.47 g | tops out at 50 mph |
| Front right wheel gone and its spring broken, that corner at 60 | sits over on it | 0.61 g | 17.6 s |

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
| Drivetrain | `limited_slip` | Clutches between the back wheels instead: they pull together, but still turn. |
| Drivetrain | `handbrake_torque` | How soon the handbrake locks the back wheels. At 1,300 on the sedan half throttle kept them turning. |
| Suspension | `spring_rate`, dampers | Body float vs. twitchiness. Soft 70s springs are about 1.5 Hz. |
| Suspension | `front_anti_roll` / `rear_anti_roll` | More rear = more oversteer. |
| Suspension | `rear_roll_center` | Higher = flatter cornering, but the tail steps out more when you lift. Needs soft rear roll stiffness beside it. |
| Geometry | `mount_height`, center of mass (on the body) | Lower center of mass = harder to roll over. |

## Controls

- **Pedals:** hold the brake at a standstill to engage reverse. In reverse,
  the brake pedal drives backward and the throttle brakes.
- **Driving help** (settings, on by default; `set_driving_help`): eases off the
  engine when the driven wheels spin and the brakes when a wheel locks, as a
  practised foot would. It never adds grip and never steers. Bots always have
  it. Off, a floored brake locks the wheels and the car won't steer. It leaves
  the handbrake alone, and back tires that are sliding sideways it lets spin.
- **Gamepad:** the light motor trembles as the tires let go (the front ones most),
  and the heavy one knocks when a wheel drops into a hole. Both follow
  *Vibration* in the settings.
- **Steering lock** is 38° for the sedan and 36° for the rest, which gives the
  turning circles Michigan's police measured in 1986: 41 ft for the fleet car
  (a Diplomat: 40.7), 35 for the econobox (a Reliant: 35.2). It shrinks with speed, but steering *into* a skid gets as much
  as it takes to point the wheels along the slide. (Until 0.6.0-beta.6 a
  swapped sign gave that to the wrong direction, which helped cars spin.)
- **Brakes** are split so that the front wheels always lock first. The hatch,
  wedge, coupe and muscle car get a quarter less at the back: engine braking
  comes on top there, and a gentle stop in a turn used to spin them.
  The other rear-driven cars get 85%: with the full share, braking lightly at
  0.55 g in a turn brought their tails round by 32° to 54°.
- **Keyboard throttle:** ramps open over about 0.3 s, so tapping isn't
  required to avoid wheelspin, and shut over 0.17 s, about what lifting a foot
  takes. It used to shut at once, which left a key with all or nothing: taps
  now hold the pedal part-way, which is what holding a slide takes. Triggers
  go through the same two rates.

## Monster trucks

A car recipe with `"monster": true` (see CAR_MODELS.md). `MonsterTruck.tune()`
sets what ordinary cars haven't got:

- **Tires are springs.** 1.68 m tall, 1.09 m wide, 330 kN/m and hardly any
  damping: our estimate for 1.5 bar, as no measurements turned up. Shock and
  tire are solved together each tick (`settle_soft_corner`), so neither needs
  smaller steps. A wheel has no weight of its own between the two: unsprung
  mass isn't modelled.
- **66 cm of travel** on shocks whose gas stiffens as they close, solid axles
  both ends, both differentials locked, four driven wheels, two gears.
- **Both axles steer.** Front 32°, rear 25°. Rear-steer keys, or automatic: the
  rear turns against the front at low speed and straightens as it speeds up.
  Turning circle: 19.5 m on the front alone, 9.6 m automatic, 8.2 m by hand.
- **Centre of mass 1.55 m up.** Turned hard at 18 m/s it goes over.
- **The handbrake doesn't turn one.** Turned hard at 40 km/h a truck stands on
  its outside wheels; the locked back wheel that's still on the ground then
  drags that side and turns it *out* of the bend (2° of slide after a full
  second's pull, where a car has 50° or more). Real ones have no brake on the back
  axle alone either: one transfer case drives both. They're turned with the
  back wheels' steering and the throttle.

**Crushing** (`TopCrush`): where trucks run, a car carries a 9 x 23 map of how
high its metal stands, taken from its drawn mesh (`FlatMetal`). A truck's tires
rest on that, and it gives under them: hood, trunk and roof each at their own
load, neighbouring sheet pulled along, pillars folding sideways. The wheel's
load goes into the car under it. Metal goes down no further than what's under it
(engine, seats, the cage in a car that's raced; 43 to 64 cm in a junk car), and
what has gone flat is drawn and hurts front, rear and engine. Cars in rounds
without trucks have none of this and drive exactly as before.

## Known gaps (next)

- **Determinism:** the same round seed doesn't replay identically (Jolt
  threading / frame timing). Needed before networking (M4); tests avoid
  relying on exact replays.
- **Open differentials:** real derby cars often have theirs welded
  (`locked_differential`), and none of ours has. The sedan, coupe, hatch, van and the
  front-driven cars spin one wheel on a muddy bank.
- **One engine curve:** every engine makes its power at the same revs.
- **No aerodynamic lift or tire heat. No tire wear:** rounds are too short.
- **Heavy towing:** with two cars aboard the truck can bog down to ~5 m/s.
  Plausible for a junk pickup, but worth a look during M5 balancing.
- **AI:** bots know the track and the cars around them, not the rules of
  thumb a person has: they don't defend a place, slipstream or plan a pass.

## Bots

`bot_driver.gd` is only the benchmark wanderer. `bot_base.gd` is what the
events' bots share; `racer_driver.gd`, `derby_driver.gd` and
`chaser_driver.gd` (king of the hill) drive theirs. They use the same inputs
and the same physics as a player.

- **Racing line** (`racing_line`): out wide before a turn, in to the inside,
  and out again: most of the width on pavement, within the packed groove on
  dirt. Long bends are taken nearly in the middle, which measured faster.
- **Feel for the grip** (`trust`): a driver starts from a guess for the track
  and tires, corners a little faster while the front tires hold, and backs off
  after a slide or running wide. So they find the limit of their own car, in
  its present state. One slide costs at most `SLIDE_COST`. They never turn the
  wheel past where the front tires grip best (`BEST_SLIP`), except into a slide.
- **Traffic** (`traffic.gd`) goes by each car's real length and width.
- **Derby:** they aim ahead of the middle of a car, at the front wheel and
  radiator, back into people more as their own nose goes, steer round wrecks,
  leave alone whoever they got nowhere with for 6 s, and rock or roll
  themselves free when pinned.
- **Dug in** on soft ground, they roll back and take a run at the hole's edge.
- **On snow** derby drivers feather the pedal, pull away with the wheels nearly
  straight and give a move 2.5 times as long before they call it stuck.

## Damage (M3)

- **Crumple zones** (`dh::damage::Crumple`, `vehicle_crumple.cpp`): the
  collision boxes are only the car's rigid core, 0.6 m short of each bumper
  and 0.2 m inside each side, 0.35 m at the doors. The metal around it is 20 strips that push back
  with *yield force + stiffness × crush*, the law crash investigators use,
  and stay crushed. Walls, the truck and the trailer are found with short
  rays, three to a strip so that a post can't slip between them; other cars are checked against their own dented outlines, and each
  gives about half. Without this a crash was over in one 8 ms step at up to
  200 g. Now a 15 m/s wall crash takes about 80 ms at 46 g or less, with
  about a tenth of the speed given back. Only very hard offset hits still
  reach the core. The truck and trailer have no crumple zones. Two dents deeper
  than 0.25 m that have met drag on each other with up to 15 kN as they part:
  torn metal catches, but always comes free.
- **What you see** is drawn at first touch by a rule of thumb (`DHCrush.crush`,
  or `DHCrush.fold` for the modelled cars: long, rounded folds that never part),
  then fitted to the metal's real dents 0.3 s later (`DHCrush.fit_outline`), so
  cars touch where they look like touching, within 5 cm. The fit deepens metal
  drawn too shallow up to the real dent and no further, however often it runs.
  No point is ever drawn further than a quarter of the car's length from its
  undamaged place; the log says so if one had to be held back. An online client
  only knows how damaged each side is, so its dents are approximate.
- **Input:** a crash is reported at first touch, sized by the momentum it is
  about to stop, so sound and damage don't wait for the metal to fold. More
  is reported later if it turns out harder. Rigid contacts (roof, core) are
  read from Jolt's contact impulses, summed over up to 0.1 s.
- **Online:** the host works out crashes. A client's copy of a car takes its
  dents from the damage state the host sends.
- **Model:** `dh::damage::DamageModel`. Damage = (impulse − 3000 N·s) / 300,
  applied to the face hit (front/rear/left/right), with a share to the engine
  (front 35%, side 15%, rear 4%), the radiator (front 70%) and any wheel within
  1.3 m (60%, or 120% square on its side). Against a wall it's 1.7 times that,
  from 2.4 m/s lost: bumpers had to take 5 mph. A hit is capped at 250, which
  no fresh engine dies of; at 60 every crash from 22 mph up did the same harm.
- **Effects** (`HandlingModifiers` on `VehicleSim`): engine power fades from
  100% at 60 health to 35% just before death; dead = no drive. The body gets
  softer, leans and twists more, and springs break (see *Lean, twist and broken
  springs*).
- **Bent wheels** point out of line by up to 4° in front and 2° at the back, roll
  harder (up to 0.15 of their load) and grip up to 30% less. The pull to one
  side, the scrubbing and the tail that steps out come from the tires. Below 15
  health the tire goes flat: it stands 4 cm lower and turns three times as far
  before it pulls. Below 10 the bodywork rubs on it.
- **After a hit from a car** the tires hold up to 20% less, for under a second,
  while the car settles on its springs. The spin is what the hit gives it.
- **Calibration:** a sedan square into a wall:

  | Speed | Front | Engine | Radiator | Peak |
  | --- | --- | --- | --- | --- |
  | 5 mph | 100 | 100 | 100 | 7 g |
  | 13 mph | 58 | 86 | 71 | 14 g |
  | 22 mph | 12 | 69 | 38 | 22 g |
  | 35 mph | 0 | 46 | 0 | 51 g |
  | 45 mph | 0 | 14 | 0 | 134 g |

  Coasting, a car with one front wheel at 30 health slows by 0.02 g more and
  drifts 9° in 2 s; with nothing left of it, by 0.09 g. One real car on a flat
  front tire slowed by about 0.05-0.07 g in all
  ([J.S. Held](https://www.jsheld.com/uploads/Deceleration-Rates-of-Vehicles-with-Disabled-Tires.pdf)).
