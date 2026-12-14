# Hushfall

Live, relaxing snowfall on your Mac desktop, with a small cast of hand-crafted friends who live on your windows.

- Snow with depth: far dots, drifting crystals and big blurry flakes in front, each crystal generated uniquely.
- Snow piles up on top of every window and along the bottom of the screen. Move a window and its snow slides off in clumps.
- Your cursor pushes the flakes like a breeze.
- Button the snowman, Pebble the penguin and Puff the bunny walk, hop and waddle across your windows,
  fall asleep when you're away, wave when you come back, and start snowball fights with each other.
  Click one to hit it with a snowball, and it throws one back at you.
- Everything (art included) is drawn in code: no image files.

## Build

```bash
./build.sh               # build, install to ~/Applications and launch
./build.sh --no-install  # only build into build/Hushfall.app
./build.sh --universal   # Apple silicon + Intel
```

Development aids: `HUSHFALL_NOSLEEP=1` keeps the friends awake; `HUSHFALL_SNAPSHOT=/path/shot.png` saves frames of the snow layer.

## Sound credits

Both ambience loops are CC0 (public domain) from OpenGameArt, trimmed and crossfaded into seamless loops:

- Wind: "Icy Heights" (`wind.ogg`) by Écrivain — https://opengameart.org/content/icy-heights
- Fireplace: "Fireplace Sound loop" (`fire.wav`) by PagDev — https://opengameart.org/content/fireplace-sound-loop
