# Community mods

What the game lists under **Mods**, **Find more**. `src/` holds the mods as
folders; the `.zip` files and `index.json` are made from them.

## Adding yours

1. Make it as in [MODDING.md](../docs/MODDING.md), and check that the Mods page
   finds nothing wrong with it.
2. Put its folder in `src/`, named in small letters, digits and dashes. Its
   `mod.json` needs a `name`, `version`, `author` and `license`.
3. Run `godot --headless --path game --script ../scripts/build-community-list.gd`.
4. Open a pull request with the folder, the `.zip` and `index.json`.

## What gets in

- Your own work, or work whose license lets you share it. Say which.
- No real car brands, logos or people.
- Nothing you wouldn't show at a county fair.
- At most 32 MB packed.
