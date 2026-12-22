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

1. **Wheel rays:** a ray goes from each suspension mount straight down along
   the car's up axis, with length `rest_length + wheel_radius`.
2. **Contact velocity:** measured *relative to the ground body*. If a wheel is
   on another car or the trailer, that body's point velocity is subtracted.
   This is what will let a car ride the moving trailer (M2).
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
  turns tire forces into damping, so parked cars don't creep and you avoid
  divide-by-zero.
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

- **Wheel shape cast:** rays miss curbs and lips that a real tire would ride
  up. Switching to a shape cast is planned with the trailer ramp in M2.
- **Damage:** it doesn't affect handling yet (M3).
- **AI:** `bot_driver.gd` is a benchmark placeholder, not real AI.
