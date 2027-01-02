# Demo Hill

King of the hill demolition derby: catch the truck, drive onto its trailer,
and stay on for one full lap while everyone tries to knock you off.

**Start:** Windows: `demo-hill.exe`. Linux and Steam Deck: `demo-hill.x86_64`.
Windows may warn about an unknown publisher the first time: choose
**More info → Run anyway**.

**On a Mac** (Apple silicon, macOS 13 or newer), the first time:

1. Unzip the download and drag **Demo Hill** to your Applications folder.
2. Open it. macOS says it can't check the app, because we don't pay for an
   Apple developer account. Press **Done**, not **Move to Trash**.
3. Open **System Settings → Privacy & Security**, scroll down to the line about
   Demo Hill, press **Open Anyway** and confirm. On macOS 14 and older you can
   instead right-click the app and choose **Open**, then **Open** again.

If it still refuses, type `xattr -dr com.apple.quarantine "/Applications/Demo Hill.app"`
in the Terminal app. Allow the game to find devices on your network, or games
nearby won't show up. Steer with W/A/S/D rather than the arrow keys: macOS uses
Ctrl with an arrow itself.

**Play together:** one player picks **Host a game** and sends friends the code
in the lobby (like `BCDFG-23456`); everyone else types it under **Join a
game**. It works from anywhere, with no VPN and no account. Every lobby gets a
new code. On the same network or VPN, the address in the lobby works too. If
Windows asks about the firewall, allow access.

The code finds your friends through free public servers run by n0
(https://iroh.computer), which see your IP address, as do the friends you play
with. The game's traffic is encrypted. If no direct way is found it goes
through a relay, which is a little slower and only suits two or three such
players. To stay off those servers, untick the code when you host.

**Update:** the menu shows **Update and restart** when a new version is out.
**Settings → Version** picks stable or beta versions; you can switch back.
Everyone in a game needs the same version. On a Mac the button opens the
download page instead: replace the app with the new one. If updating fails,
download the newest version from
https://github.com/benzmac16v/demo-hill/releases/latest

**Mods:** add cars, tracks and accessories of your own under Mods in the menu,
which also has examples to try. Each is a small text file, with a 3D model if you
like, and friends don't need the mod to race you. How to make one: `docs/MODDING.md` in the source code.

**Career mode:** buy a car, win prize money and work up from the Backyard to the
National final. Cars in better condition cost more. Damage stays until you pay
for repairs, and a car whose engine is gone can't enter. You can own four cars.
Leaving an event early wins nothing.

**Tires:** pick a set in Quick play or in the lobby; the list shows how each
grips on the chosen track. In career mode you buy them, and a set fits every car
you own. Dirt tires suit dry clay, mud tires wet clay, slicks dry pavement, rain
tires wet pavement and snow tires snow and ice. All-terrains are fair anywhere.

**AI cars:** in Quick play, Arcade mode or your lobby, choose what the bots
drive: random, all the same, one for each, or random from a set you tick. The
list shows who comes in what. It's remembered for next time. In career mode your
rivals bring their own.

**AI drivers** have personalities, which you pick in the same place:

- Bully: goes looking for contact, and picks on the weakest.
- Clean racer: quick and tidy, leaves room.
- Survivor: stays out of trouble and strikes late in a derby.
- Hothead: brakes late, slides, sometimes spins, and goes after whoever hit it.
- Rookie: slow and hesitant.
- Showman: sideways in the turns.
- Old hand: steady, hard to pass, and hits with the back end in a derby.

**AI skill** makes all of them better or worse. They drive the same cars as you
do, and nobody gets a helping hand for being behind.

In monster truck freestyle every bot brings a truck and they all drive alike, so
there's nothing to pick. Your choices are kept for the other events.

**Accessories:** under **Your car > Accessories**, bolt something on the roof,
hood, trunk, front, rear and sides. Some add power, strength or weight. They can be
knocked off, and then their effect goes too. In career
mode you buy them; they fit every car you own, and you pick up what fell off.

**Mods:** the Mods page lists what you have, and **Find more** has more. In a
lobby you can get the host's mods, but you never need them to play.

**Track editor:** draw your own circuit from the main menu. A picks up, puts down
and adds; the bumpers choose what to add; left and right on the d-pad make a
corner tighter or rounder; X takes it for a test drive, and leaving the race brings
you back. With a mouse, drag the corners about.

**Paint jobs:** pick one under **Your car**, over any colour. In career mode the
**Paint** tab does the car you drive, for a price.

**Events:** the host picks one.

- King of the hill: ride the truck's trailer for a full lap.
- Race: five laps, first home wins.
- Arcade race (its own page in the menu): a long track with crates to smash.
  Use what's inside on the others: nitro, oil slicks, wrenches, cherry bombs,
  spare tires, tow hooks, mud, armor and duct tape. A wreck is towed back in.
- Demo derby: last car running wins. Hit somebody at least once a minute or
  you're out.
- Monster truck freestyle: two minutes of ramps and junk cars. Points for air
  time, crushing, wheelies and saves. Z / X (D-pad left / right) steer the rear
  axle, V (D-pad down) lets it steer itself.

After four minutes winning gets easier (shorter rides, a faster hit clock), and
at eight minutes whoever leads wins.

**Tracks:** the host picks an oval, a figure 8 or a road course, in dirt,
paved or snow. Snow is the Christmas level: brake early and keep off the dark
patches, which are ice.

**Time and weather:** night, sunset, day or morning; clear, rain or fog. Rain
makes the track slick, worst on pavement and in the puddles.

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Throttle / brake (reverse when stopped) | W / S | RT / LT |
| Steer | A / D | Left stick |
| Handbrake | Space | A |
| Horn (hold) | H | Click the right stick |
| Use item (arcade) | F (hold Ctrl to throw it back) | B (hold the left stick down to throw it back) |
| Shift up / down (manual gearbox) | E / Q | RB / LB |
| Switch between automatic and manual | G | D-pad up |
| Put the car back on the track | R | Y |
| Camera | C | Back |
| Look around (let go to look ahead) | I / J / K / L | Right stick |
| Next round (host; twice to restart early) | Enter | X |
| Leave (press twice; the host takes everyone to the lobby) | Esc | Start |

**Driving help** (Settings, Controls page) eases spinning wheels and locked
brakes for you. It adds no grip; turn it off to do your own footwork.

**Sliding:** turn in, lift off, hold the handbrake for about half a second
(longer on snow and mud) and let it go as the tail comes round. Then steer the
way the tail is going and get back on the throttle: more of it swings a
rear-driven car wider, less brings it back. Tap the keys; holding them is too
much. Cars pulled by their front wheels turn on the handbrake and straighten
by themselves. Nothing does any of it for you, so expect to spin a few.

Change any of these, the camera speed, shake, vibration and stick feel under
**Settings → Controls, camera and transmission**.

Free software under the GPL-3.0 (see LICENSE). Source code:
https://github.com/benzmac16v/demolition-hill. Art credits are in ASSETS.md.
