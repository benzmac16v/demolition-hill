# Hand-made car models

Every body style is generated in code by `CarShape` (see
`game/scripts/vehicle/car_body_builder.gd`). A hand-made model can replace
any style without code changes: export it as glTF, name it after the style,
and drop it in a model folder. The game uses it the next time it builds a
car of that style.

## Where models go

| Folder | Use |
| --- | --- |
| `game/assets/cars/` | Ships with the game. Commit the `.glb` (stored in Git LFS) and add it to `ASSETS.md`. |
| `user://cars/` | Local testing and mods, with no rebuild. On Linux that's `~/.local/share/godot/app_userdata/Demo Hill/cars/`; on Windows, `%APPDATA%\Godot\app_userdata\Demo Hill\cars\`. |

File names: `sedan.glb`, `coupe.glb`, `wagon.glb`, `hatch.glb`, `van.glb`,
`muscle.glb` (`.gltf` also works). The shipped folder is checked first.

## What the file must contain

- **A mesh node named `Body`** (required). This is the part that dents.
- **A mesh node named `Cabin`** (optional). It dents too. If there isn't
  one, the scene's cabin is hidden, so the model's `Body` can include the
  greenhouse.
- **Any other mesh nodes** become fixed details (bumpers, lamps, mirrors).
  They keep their own materials and don't dent.

Node transforms are baked in, and multiple surfaces on `Body` or `Cabin` are
merged into one.

## Scale, axes and placement

- **Units:** metres.
- **Nose direction:** the nose points along Godot's −Z. That's Blender's +Y
  with the default glTF exporter settings (+Y up).
- **Origin:** the centre of the car's lower collider box, which is 2.0 m
  wide, 0.7 m tall and 5.4 m long. The cabin collider sits on top of it,
  1.8 × 0.6 × 2.6 m, centred 0.65 m up and 0.3 m back.
- **Wheels:** the game supplies them. Centres sit at x = ±0.8,
  y = −0.37 (settled on the springs) and z = ±1.5, with a 0.36 m radius.
  Model the wheel openings into the body; the shader only cuts arches into
  the generated bodies.
- **Collisions:** keep the body within about 0.1 m of the colliders, or
  cars will appear to hit each other before they touch. Every style shares
  one set of colliders, so looks never change how a car handles.

## Materials and panel codes

`Body` and `Cabin` are drawn with the shared weathered paint shader, not
the file's materials. That's how every car gets its player-chosen colour,
rust, mud and scrapes. Vertex colours say what each surface is:

| Vertex alpha | Surface |
| --- | --- |
| 1.0 | Paint (RGB tints the player's colour; leave it white for plain paint) |
| 0.66 | Primer (flat grey) |
| 0.33 | Bare rust |
| 0.0 | Window opening (near-black; derby cars run without glass) |

A model without vertex colours is painted all over.

## Budgets

- **`Body`:** 1,500–10,000 vertices, spread fairly evenly. Dents move
  vertices, so a sparse mesh dents in blocks and a very dense one costs CPU
  time on every hit.
- **`Body` + `Cabin`:** at most about 12,000 triangles.
- **Details:** at most about 5,000 triangles, ideally in one or two
  materials (each material is a draw call, and there can be 16 cars).

## Licensing and look

- **Licence:** CC0, CC-BY 4.0 or CC-BY-SA 4.0. Record the author, source and
  licence in `ASSETS.md`.
- **No real makes:** no manufacturer names, badges or logos, and no
  copying of a real model's distinctive styling. Generic 1970s–80s family
  cars are the goal.
