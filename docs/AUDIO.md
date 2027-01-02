# Audio

How the game's sound works, why, and what it was checked against.

## What was wrong

Up to 0.4.0 the engines sounded buzzy, the crowd talked over them and the
tires could hardly be heard. Measuring each part of the mix through a bot
round, as it reaches the player (LUFS, average):

| | 0.4.0 | now |
| --- | --- | --- |
| Your engine | -16.7 | -17.8 |
| Other cars | -35.4 | -28.0 |
| Tires | -34.4 | -22.6 |
| Machinery | none | -34.5 |
| Crowd | -23.6 | -36.1 |

(King of the hill, dirt, nine bots, seen from one of the cars. Rounds differ
by a few dB.)

## Engines

There are three ways to do an engine:

| | Sound | For this game |
| --- | --- | --- |
| **Loops** of a recording at several speeds, cross-faded | The classic way. Pitching a loop drags the exhaust's own resonances with it. | Needs clean recordings on and off the throttle for each engine |
| **Grains**: a recorded pull cut into single firing cycles and re-strung | What big racing games moved to; Forza Horizon 5 uses it for every car | The best sound, but needs a dynamometer session per engine. We found no free ones that good. |
| **Synthesis** from the engine's workings | As good as the model | Every car can differ, damage can change it, nothing to license |

We synthesize. The first synth shaped a pulse per firing and filtered it
through one pipe. The new one (`engine_synth.cpp`) follows the gas:

1. **Cylinder.** Pressure is what's left when the exhaust valve opens: several
   atmospheres on the throttle, below ambient with it shut. Flow through the
   valve empties the cylinder, then the piston pushes out the rest.
2. **Headers and collector.** A pipe per cylinder, waves running both ways.
   A cross-plane V8 has two collectors, each fed at uneven gaps.
3. **Muffler and tailpipe.** Every change in width reflects part of the wave;
   packing eats treble; rust holes leak. Strong waves outrun weak ones, so a
   hard-worked engine turns brassy.
4. **Open end.** Mostly the rate of change of flow, plus the hiss of the jet.
   The far tailpipe is quieter and later than the near one, which is what
   lets the V8's rumble out.
5. **The rest.** Induction, knock, valve gear, gear whine, pops on the overrun.

A diesel (`EngineVoice::diesel`) has no throttle to close, so its cylinders are
always full, and every firing knocks, hardest at idle: the fuel that gathered
while it waited to catch light goes off at once. A five fires every 144°, at 2.5
times the crank's speed, which falls between a four's note and a six's.

With the same pipes at 750 rpm, the knock adds 4 to 7 dB from 250 Hz to 2 kHz
over a petrol engine (`test_engine_synth.cpp`). No recording of a real diesel has
been compared with it.

Damage raises misfires, then kills up to three cylinders and holes the
exhaust. A dead engine winds down over a second.

### Checked against real engines

Share of power in each octave, dB, a drive with idle, blips and a pull:

| from Hz | 30 | 60 | 125 | 250 | 500 | 1k | 2k | 4k |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ford Crown Victoria V8, recorded | -8 | -4 | -6 | -10 | -15 | -15 | -19 | -24 |
| Stock V8, new model | -9 | -5 | -5 | -9 | -13 | -17 | -19 | -23 |
| Stock V8, old synth | -14 | -9 | -5 | -5 | -7 | -18 | -20 | -23 |

The old synth had up to 8 dB too much between 250 Hz and 1 kHz. That is the
buzz. Real V8s also have strong orders *below* the firing note, which the old
one lacked. Other recordings used for comparison: a Chevrolet Caprice, a
Mustang and a V8 hot rod (Freesound 391671, 205509 and 213977, all CC0). None
of them is shipped.

Cost: 0.85 % of a desktop core per V8, about half that for a four. It runs at
half the output rate. Only the nine nearest cars run one.

`dh_engine_render out.wav muffler_ratio=1 lope=0.8 ...` renders any engine to
a file.

## Tires

Rolling noise grows with speed as `30 log10(v)`, the usual result for pass-by
measurements, so loops rise with speed to the power 1.5. Asphalt gets its own
loop with the two features of road noise: a hump around 900 Hz, where tread
meets texture, and the 210 Hz ring of the air in the tire.

Sliding depends on how fast the rubber is dragged over the ground (from the
physics: slip and speed) times how hard the wheel is pressed down. Rubber on
asphalt squeals. The three recorded squeals sit around 800 to 1000 Hz, and
rise in pitch as the drag gets faster. Each car keeps one of the three. On
dirt it scrubs and throws stones, on snow it only hisses.

## Machinery

Suspension clunks when a wheel's load jumps by most of what it normally
carries; panels rattle with every jolt and more as the body is beaten up;
gears clunk; low gears and reverse whine (your car only); a holed radiator
steams; the wind picks up. Everyone turns the starter as the countdown begins.

## Horns

`scripts/build-horns.py` makes them from nothing: sines for the partials, a little
noise for the air. What they should be like was measured in Freesound recordings,
none of which is in the game. Nobody has compared them by ear.

| Recorded | Notes, Hz | Attack, ms | Dies away, ms |
| --- | --- | --- | --- |
| Three old American cars (479995, 438617, 118807) | 301 + 379 | 25 | 180 |
| 1964 sedan (217138) | 312 + 390 | 8 | - |
| Small import (54187), strong at 2-4 kHz | 354 + 415 | 11 | 18 |
| Truck's air horn (131930) | 317 + 385 | 21 | 272 |
| Ahooga (480002) | 216, then 396 after 0.16 s, then down to about 215 | 45 | 250-280 |

| Ours | Notes, Hz | Attack, ms | Release, ms | Against own engine, dB / dB(A) |
| --- | --- | --- | --- | --- |
| Two-tone (sedan, coupe, wagon, muscle, wedge) | 312 + 390 | 26 | 60 | -1 / +9 |
| Land yacht (cruiser, fleet) | 277 + 349 + 440 | 27 | 70 | 0 / +10 |
| Import beep (hatch, econobox, compact, midsize, minivan) | 470, strong at 2.3-3.8 kHz | 14 | 30 | -2 / +8 |
| Air horn (van, suv) | 185 + 233 | 41 | 220 | +1 / +11 |
| Ahooga | 206-222, then 396 after 0.16 s; falls to 214 | 29 | 340 | -3 / +7 |
| Dying | 287 + 352, sagging and cutting out | 30 | 300 | -7 / +2 |
| Five trumpets | a tune of eight notes, 330-523 | 6 | 80 | -2 / +8 |

The last column is what the chase camera hears of the player's own car: the horn
held, against the engine at full throttle. All but the tune repeat a whole second
or two of whole hertz, so the loop ends on the wave it began with: the step over
the seam is smaller than others inside it. None clips.

`CarHorn` plays it behind the grille, on the `Effects` bus and so under the
slider for crashes and tyres. Below 60% health at the front it goes flat (down to
0.8 of its pitch), weak (11 dB) and unsteady. A wreck's is as dead as its engine.
Bots honk one at a time, at a car that stands in their way, with 7 to 16 seconds
of peace after each (`BotHorns`).

## Crowd

The old murmur was a recording of people chatting, close up. Turning it down
isn't enough: speech draws the ear even when it's quiet. So
Rain (`rain.wav`) is synthesised by `build-sounds.py`, not recorded.

`build-sounds.py` smears every crowd recording. It keeps each half second's
spectrum and throws away its phases, which leaves the roar and no syllables.

What makes noise sound like talk is loudness moving three to eight times a
second. Depth of that movement (0 is steady):

| | before | after |
| --- | --- | --- |
| murmur | 0.31 | 0.09 |
| excited | 0.10 | 0.09 |
| cheers | 0.16 to 0.41 | 0.12 to 0.23 |

## Mix

* Your engine leads. Others drop by nearness, lose their top and bottom, and
  beyond the ninth stop.
* Crashes push the engines and crowd down for a moment and come back off the
  grandstand as an echo.
* A bus each for your engine, the pack, tires, machinery, crashes and crowd;
  the volume sliders in the settings work on these.
* A limiter on the way out.

## Sources

* Doerfler and Wyse, [Physics-informed neural engine sound modeling with
  differentiable pulse-train synthesis](https://arxiv.org/html/2603.09391):
  pulses through resonators for each bank, noise that rides on the pulses.
* Ange Yaghi, [engine-sim](https://github.com/ange-yaghi/engine-sim) (MIT):
  hearing exhaust flow and its rate of change, a leveller on the output.
  Read for its method; no code is taken from it.
* Rebling et al., [CARLAcoustics](https://arxiv.org/pdf/2612.14923): the speed
  law for tire noise.
* BeamNG, [engine audio](https://documentation.beamng.com/modding/vehicle/sections/sounds/engine_audio/):
  balancing exhaust against engine, and load.
* [Forza Horizon 5's audio](https://jalopnik.com/heres-why-forza-horizon-5-sounds-so-good-straight-from-1847343451)
  and [Split/Second's mix](https://mcvuk.com/?p=123130): grains, and keeping a
  crowded race readable.
