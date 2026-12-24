# Hushfall: the film, second cut

A little warmth in the middle of an ordinary day. 42.9 seconds, 16:9 and 9:16, 84 beats a minute. Every cut lands on a beat.

Everything on the Mac's screen is the app's own code, recorded frame by frame. The desk, the Mac and the room are a set built in SceneKit. The last scene is a title card made with the app's own friends and snow.

Sound: people humming, a frame drum, finger snaps, palms, snow and leaves underfoot. No instruments. All of it is made by `src/score.py` and `src/sound.py`; nobody was recorded.

| # | Beats | What we see | What we hear, and why |
|---|---|---|---|
| 1 | 0–4 | An empty letter. Puff drops onto it on beat 2 | Someone hums two notes; a soft drum as she lands |
| 2 | 4–8 | Close: she hops along the letter | Fingers answer her hops |
| 3 | 8–14 | The snowball rolls, gets its head on beat 11 and is a snowman; Button and Mochi cheer | Hands hurry with the ball, stop, then the whole chord as it stands |
| 4 | 14–18 | Coffee, dusk. The lamp comes on at beat 15 | Everything waits: one breath, one low note, the click |
| 5 | 18–28 | Spring, summer and autumn are picked on beats 19, 21 and 23; Maple in the leaves | The harmony turns at each pick. Snow underfoot, then snaps, then claps, then dry leaves |
| 6 | 28–32 | Storm. Lightning on beat 29 | The big drum is struck with the lightning. No melody |
| 7 | 32–40 | "It snowed today." The friends fall asleep on it | The two notes from the start come back and this time go on |
| 8 | 40–44 | It is snowing outside too | Everybody, mouths open |
| 9 | 44–48 | The lamp goes off at beat 45 and we go into the Mac | One voice left, then a breath in |
| 10 | 48–60 | The name comes up out of the snow. Puff, Button, Mochi, Pebble and Maple land on beats 50 to 54 | One hand and one voice for each friend, until the chord is whole |

## Making it again

1. `src/title.py <takes>` draws the name, its snow and the bank.
2. `src/build.sh cap <folder>` and `src/build.sh desk <folder>` build the recorder and the set.
3. Record the takes `blank`, `snowman`, `seasons`, `storm`, `night`, `title`, `titletall`, then render scenes 1 to 9 in both shapes.
4. `src/sound.py sound.wav`, then `src/edit.py <folder> <wide|tall> sound.wav <film.mp4>`.
