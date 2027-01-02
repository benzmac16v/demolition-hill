# AI drivers

What makes the bots differ, and how much. How to pick them is in the
[player's readme](PLAYER_README.md).

- `game/scripts/vehicle/bot_personality.gd`: the seven kinds, as numbers.
- `game/scripts/vehicle/bot_mood.gd`: what comes of them from moment to moment:
  slips, showing off, grudges, nerves, picking fights, the horn.
- `bot_base.gd` and the three drivers built on it ask those at a few points.
- `game/scripts/rules/bot_field.gd`: who is in the next round, and in what.

A personality only changes what a bot does with its wheel and pedals. The cars
and the physics are the same for all, and nothing depends on where the player
is. A bot without one (`mood` is null) drives as bots did before there were any.
Monster truck freestyle has none: `freestyle_driver.gd` never asks for a mood.

## Side by side

```bash
godot --headless --fixed-fps 120 --path game --script res://tests/compare_bots.gd -- --event=race --seeds=1,2,3
```

prints this kind of table (`--event=race`, `hill` or `derby`). It takes many
minutes and isn't part of the test suite; `test_bot_personality.gd` has short
rounds that check what defines each kind. Run it again after changing how cars
handle or how bots drive.

Seven sedans on the dirt oval, all of one kind. Contacts and spins are per car
and minute.

| | Race lap s | km/h | Contacts | Spins | Sideways s/min | Hill contacts | Spins | Derby contacts | Lasted of 300 s |
|---|---|---|---|---|---|---|---|---|---|
| None | 24.54 | 55.2 | 0.19 | 0.00 | 0.18 | 2.01 | 0.03 | 3.96 | 239 |
| Bully | 26.10 | 49.7 | 1.91 | 0.17 | 0.90 | 3.30 | 0.08 | 4.04 | 248 |
| Clean racer | 24.40 | 55.5 | 0.19 | 0.00 | 0.63 | 1.82 | 0.00 | 4.32 | 268 |
| Survivor | 24.62 | 54.8 | 0.02 | 0.00 | 0.08 | 1.26 | 0.00 | 1.79 | 259 |
| Hothead | 27.72 | 48.3 | 1.14 | 0.65 | 1.48 | 1.71 | 0.42 | 3.12 | 230 |
| Rookie | 26.47 | 50.7 | 0.06 | 0.00 | 0.00 | 1.08 | 0.00 | 3.27 | 258 |
| Showman | 25.72 | 51.7 | 0.63 | 0.06 | 3.01 | 1.45 | 0.08 | 4.66 | 264 |
| Old hand | 25.46 | 54.2 | 0.31 | 0.00 | 0.24 | 1.83 | 0.03 | 4.54 | 264 |

Race: 6 seeds of 75 s; hill and derby: 3 each.

In one field with one of each, the order is less clear-cut: they get in each
other's way, and a few rounds say little about one car.

| | Race: contacts made | received | Place | Derby: lasted s | Place |
|---|---|---|---|---|---|
| Bully | 2.54 | 0.40 | 4.5 | 267 | 3.5 |
| Clean racer | 0.80 | 1.07 | 5.2 | 240 | 4.2 |
| Survivor | 0.27 | 0.27 | 3.8 | 220 | 4.0 |
| Hothead | 0.13 | 0.40 | 3.8 | 262 | 3.6 |
| Rookie | 0.13 | 0.67 | 5.2 | 226 | 4.8 |
| Showman | 0.27 | 0.67 | 3.2 | 253 | 4.2 |
| Old hand | 0.13 | 0.80 | 2.3 | 243 | 3.8 |

Race: 6 seeds; derby: 16. Three survivors against three bullies come 3.0 on
average against 4.0 (8 seeds). In the mixed derby the survivor only comes in the
middle: the officials stop whoever goes a minute without a hit, and that's its
way of driving.

Against bots without a personality, the leader of a mixed race gets as far
(1190 m against 1196 in 75 s) and the last one less far (984 against 1105). On
the hill they're equally quick.
