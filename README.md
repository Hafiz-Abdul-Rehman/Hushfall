<p align="center">
  <img src="docs/icon.png" width="132" alt="Hushfall's icon: a sleeping snowman in a red knitted hat">
</p>

<h1 align="center">Hushfall</h1>

<p align="center">
  Weather for your Mac desktop, and five small friends who live in it.
</p>

<p align="center">
  <a href="https://github.com/Hafiz-Abdul-Rehman/Hushfall/releases/latest"><img src="docs/download.png" height="52" alt="Download for Mac"></a>
</p>

<p align="center">
  <sub>Free. macOS 14 or later, Apple silicon and Intel.</sub><br>
  <a href="https://hushfall.web.app">Walk through the year at hushfall.web.app</a>
</p>

<p align="center">
  <img src="docs/hero.webp" alt="A Mac window glowing like a house in the snow at dusk, with the five friends around it">
</p>

Hushfall sits in the menu bar and lets a season happen behind your work. Snow settles on the top of a window. Leaves drift down and pile up beside the Dock. Move the window and they slide off. It has no goals, streaks or notifications.

## Five seasons

![Winter, spring, summer, autumn and rain, each around a small lit window](docs/seasons.webp)

- **Winter.** Snow settles on windows, the Dock and the ground. Your icons can frost over too.
- **Spring.** Petals, lighter and slower than leaves.
- **Summer.** Fireflies at dusk. Nothing piles up.
- **Autumn.** Maple, oak and other leaves that rock, flip and glide on their way down, then gather in drifts.
- **Rain.** Drops break on your windows and on the friends' heads. Water beads along the edges, runs together and drips. It comes as a drizzle, steady rain or a storm.

## One small popover

![The Hushfall popover in winter, in autumn and during a storm](docs/popover.webp)

Click the menu bar icon and the whole app is in front of you.

- Shake a snow globe to change the season.
- Fly the kite to set the wind: sideways for direction, higher for more weather.
- Click a friend to send it to sleep or bring it back out.

## The storm

![The friends under a red umbrella while lightning strikes behind the trees](docs/storm.webp)

Choose Storm at the top of the popover while it rains. The sky darkens over a few seconds and the rain starts to slant in the gusts. No two bolts look the same, and the farther away one is, the longer its thunder takes to reach you. When one strikes close by, the friends jump.

Press and hold on the bare desktop, then let go, to call lightning down to the pointer.

A strike never flashes more than twice. If you would rather have none at all, turn off **Lightning flashes** in Settings and keep the thunder.

## The snow

![Maple rolling a snowball beside a finished snowman](docs/snow.webp)

Snow on the ground has depth, and it keeps the shape of whatever touched it.

- Draw in it with the pointer.
- Sweep sideways through it and a snowball starts to roll and grow. Two that meet pack into one. Pick one up and throw it.
- The friends leave footprints.

New snow slowly fills it all in again.

## The friends

![Pebble, Button, Puff, Maple and Mochi in the autumn leaves](docs/friends.webp)

Button the snowman, Pebble the penguin, Puff the bunny, Maple the fox and Mochi the bear walk along your windows and nap when things are quiet.

- Rub one with the pointer to pet it.
- Pick one up and it dangles from your hand. Let go gently and it stays where you put it, or give it a throw.
- Sometimes a leaf lands on a head and stays there for a while.
- In winter they throw snowballs at each other. Click one to start a fight with it.

## The air

Everything that falls rides on a small fluid simulation, so you can play with it:

- Sweep the pointer through the snow to roll a snowball. Put one on top of another, or roll them into each other, and you have a snowman. Drag its head to take it apart. Tap it and it slumps into a heap.
- Move the pointer across the desktop and the air follows. Snow and leaves curl into the wake and drift out of it.
- Click the bare desktop for a puff. Click where snow or leaves are lying and they fly up.
- Press and hold to wind up a whirl, then let go.
- Drag a window and it pulls the air along with it.

## Install

1. Download the DMG from [the latest release](https://github.com/Hafiz-Abdul-Rehman/Hushfall/releases/latest).
2. Open it and drag Hushfall to Applications.
3. Open Hushfall. It lives in the menu bar, not in the Dock.

The app is not notarized by Apple, so macOS blocks it the first time. Go to System Settings, then Privacy & Security, scroll down and click **Open Anyway**. You only do this once.

## Build it

You need macOS 14 or later and Apple's command line tools (`xcode-select --install`). There is no Xcode project and nothing else to install.

```bash
./build.sh --no-install
```

That leaves the app in `build/Hushfall.app`. Two other ways to run it:

```bash
./build.sh               # build, replace the copy in ~/Applications, and launch it
./build.sh --universal   # the same, for Apple silicon and Intel
```

`./package.sh` makes the installer DMG in `dist/`. It needs nothing beyond Xcode.

## Permissions and privacy

Hushfall asks for nothing when it starts. Frosting your desktop icons needs Accessibility access, because that is how macOS lets an app read where the icons are. If you leave that off, everything else still works.

The app makes no network requests.

## Good to know

- It draws on the main display only.
- The weather lives behind your windows, so a maximized window hides most of it. Drawing pauses while it is fully covered.
- The friends are 3D models drawn live, and they are the most expensive part. Turn them off in Settings to save power. In Low Power Mode everything runs at 30 frames per second.

## How it is made

Swift, with SpriteKit for the weather, SceneKit for the friends and SwiftUI for the popover. All the art is drawn in code, so there are no image files in the app apart from the icon. The icon and the installer's snow were rendered with a small path tracer, `tools/studio.swift`.

The popover above is the real one. The other pictures are staged: they put the app's own 3D friends on little sets built in `tools/postcards.swift`.

`Sources/Air.swift` is the wind, `Sources/Leaves.swift` has the leaf physics, `Sources/SnowField.swift` shapes and lights the snow, `Sources/Snowpack.swift` decides where things pile up, `Sources/Rain.swift` is the rain and its water, `Sources/Storm.swift` is the lightning, `Sources/RainSound.swift` makes the sound of rain and thunder, `Sources/Snowman.swift` is what happens when you stack two snowballs, `Sources/Canvas.swift` draws everything on the desktop, and `Sources/Critter.swift` is how the friends behave.

## Credits

- Wind: ["Icy Heights"](https://opengameart.org/content/icy-heights) by Écrivain, CC0
- Fireplace: ["Fireplace Sound loop"](https://opengameart.org/content/fireplace-sound-loop) by PagDev, CC0
- Lettering: [Sour Gummy](https://github.com/google/fonts/tree/main/ofl/sourgummy), SIL Open Font License ([license](Resources/Fonts/OFL.txt))

Both sounds were trimmed and crossfaded into loops. The rain and thunder are made in code.
