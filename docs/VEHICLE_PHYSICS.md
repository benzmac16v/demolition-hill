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
- **Surfaces:** come from collider metadata `dh_surface` (see
  `surface.hpp`). Each surface has μ, a slip-peak scale (loose surfaces peak
  later) and rolling resistance.

## Tuning knobs (Inspector on any `DHVehicle`)

| Group | Property | Feel |
| --- | --- | --- |
| Tires | `grip_scale` | Overall grip on every surface. Turn it up first if the car feels like it's on ice. |
| Tires | `peak_slip_angle_deg` | Larger = lazier, more progressive turn-in. |
| Tires | `sliding_grip` | Lower = snappier breakaway and harder to catch slides. |
| Drivetrain | `engine_torque_scale` | Straight-line punch. |
| Drivetrain | `locked_differential` | Welded diff (derby classic): more push mid-corner, both rear tires always drive. |
| Drivetrain | `handbrake_torque` | How hard the handbrake rotates the car. |
| Suspension | `spring_rate`, dampers | Body float vs. twitchiness. Soft 70s springs are about 1.5 Hz. |
| Suspension | `front_anti_roll` / `rear_anti_roll` | More rear = more oversteer. |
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
- **Damage:** it doesn't affect handling yet (M3).
- **AI:** `bot_driver.gd` is the benchmark wanderer; `chaser_driver.gd` is the
  real bot (follows the racing line, lines up on straights, attacks the ramp,
  rides, gives way when ahead of the rig).

## Damage (M3)

- **Input:** every tick `DHVehicle` reads the body's contact impulses (Jolt).
  Impulses from one collider are summed over up to 0.1 s (a crash spans a few
  steps) and applied as one impact at the impulse-weighted contact point.
- **Model:** `dh::damage::DamageModel`. Damage = (impulse − 3000 N·s) / 300,
  capped at 60 per hit, applied to the face hit (front/rear/left/right),
  with a share to the engine (front 35%, side 15%, rear 4%), the radiator
  (front 70%) and any wheel within 1.3 m.
- **Effects** (`HandlingModifiers` on `VehicleSim`): engine power fades from
  100% at 60 health to 35% just before death; wheel grip down to 60%; a bent
  front wheel adds steering pull; dead = no drive.
- **Calibration:** a sedan into a wall at ~6 m/s takes ~40 front, ~15 engine.
