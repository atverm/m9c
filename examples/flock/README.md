# Sparrow flock: a task a bird

Three thousand sparrows fly over a dusk sky in the browser. The males
start as one flock in the west and the females as one in the east. They
meet, mix, and from then on turn as flocks do: in sheets, streams and
knots, parted now and then by a hawk that circles the sky.

No part of the program steers the flock. Every bird is a `TASK` of its
own, and all a bird ever learns is what the birds near it said.

## Run it

    m9c --make -o flockserver FlockServer.m9
    ./flockserver                     # http://127.0.0.1:8002, 3,000 birds
    ./flockserver 8002 web 10000      # ten thousand
    ./flockserver --ticks 400 600     # no server: fly 400 ticks, print the count

The last form prints one line and ends:

    flock: birds 600 ticks 400 heard 600 lost 0 outside 0

## How a bird flies

- **A bird owns its place and its speed.** Nothing else reads them.
- **It says where it is.** After each move it writes its place and speed
  into the cell of air it is in. The sky is 32 by 18 cells, and each cell
  is a `MONITOR`.
- **It hears its neighbours.** Before each move it reads the nine cells
  around it, and steers by the seven nearest birds it heard, as starlings
  in a murmuration do: toward their centre, onto their heading, and away
  from any that is too close.
- **It flees the hawk and turns back from the edge of the sky.**

These rules are `Flock.Steer`, about 70 lines with no task in them.
`FlockTest` holds them with a bird and what it heard written out by hand.

## How the program is put together

| part | what it is | why |
|---|---|---|
| a bird | a `TASK` running `Fly` | 3,000 tasks cost 105 MB and no OS thread each |
| a cell of air | a `MONITOR RECORD` | two birds in one cell speak one at a time |
| the clock | a `THREAD` | its sleep between ticks holds no carrier of the tasks |
| the tick | 64 bucket monitors | a tick wakes the birds bucket by bucket, not as one herd |
| the frame | a `MONITOR RECORD` | the clock writes it between ticks, the server's workers read it |

A tick goes: the clock waits until every bird has moved and sleeps
again, copies the places into the frame, moves the hawk, and opens the
next tick. The page asks `GET /frame` thirty times a second and draws
what comes back. The browser decides nothing.

Within a tick the birds move in whatever order the carriers run them.
So a bird hears some neighbours before their move and some after it,
and the flock is not the same from run to run. What holds every run is
counted: no bird is lost to a fault, none leaves the sky, and no cell
lists a bird twice. A cell carries 80 birds. A bird that finds its cell
full flies on unheard and asks again at its next move, so in a dense
flock a few birds in a hundred are unheard at any tick.

## Measured

On an M4 Mac, 18 carriers, without the pause between ticks:

| birds | a tick | memory |
|---:|---:|---:|
| 1,000 | 1.9 ms | 38 MB |
| 3,000 | 3.3 ms | 105 MB |
| 10,000 | 9.4 ms | 339 MB |

With `M9_CARRIERS=1` 3,000 birds take 5.7 ms a tick, on one core.
The memory is mostly what a bird hears: its ears hold up to 720
neighbours, on its own stack.

## What it uses that is new

`Flock.m9` computes its CONSTs from each other (`Cols = Wide DIV Reach`,
`Cells = Cols * Rows`, `EarCap = 9 * CellCap`), and `FlockServer` sizes
its sky by `ARRAY Flock.Cells OF Air`. That needs an m9c after 0.28.1.

## The gate

`runtime/test/flock.sh` runs `FlockTest`, flies 600 birds for 400 ticks
on every carrier and on one, and asks a running server for the page and
for two frames half a second apart.
