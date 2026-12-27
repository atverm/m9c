# Plot

Plot draws matplotlib-styled SVG plots, restated from the M2
stack's Plot.mod.
STATEFUL is the definition telling the truth: the line figure is a
module-level builder (ClearFigure / AddLine / Render), exactly the
hidden state the M2 version kept without saying so.  Number
formatting goes through the SAME fmt_g C shim the oracle used, so
the emitted digits are identical by construction, not by hope.
Render answers the SVG as a slice; writing files is the caller's
business (M9 has no file module yet, and the OpenApi precedent
says a document is a value).

### TYPE Cmap

_(undocumented)_

### ClearFigure ()

ClearFigure discards every series added so far and starts an
empty figure.

This module is STATEFUL: the figure being built IS module
state, and the definition says so.  So a second plot in the
same program must start with this call or it inherits the
first one's lines.  One figure at a time is the price of the
state, and the alternative is a figure handle nobody asked
for.

### AddLine (RO xs: SLICE OF F64 ; RO ys: SLICE OF F64 ; colorIdx: I64 ; RO label: STR)

AddLine adds a line series: up to 4 series, up to 8192 points.
colorIdx 0..3 = matplotlib C0..C3, and NaN values lift the pen,
as mpl does.  AddLine copies the points and the label, so the
caller's storage may die before Render.

### SetDots (RO xs: SLICE OF F64 ; RO ys: SLICE OF F64)

SetDots sets one scatter layer, drawn UNDER the lines: every
point a small black circle, NaN points skipped.  The layer is
for raw observations behind their summary lines.  SetDots
copies the points, so the caller's slices may die before
Render.  ClearFigure drops the layer with everything
else.

### CONST BarVertical

bars rise from the x axis

### CONST BarHorizontal

bars run right from the y axis

### CONST BarGrouped

series side by side in each slot

### CONST BarStacked

series piled on one another

### CONST BarAtValue

a bar is CENTRED on its position

### CONST BarDiscrete

positions ignored: slots 0, 1, 2

### AddBars (RO at: SLICE OF F64 ; RO v: SLICE OF F64 ; colorIdx: I64 ; RO label: STR)

AddBars adds one bar series: up to 4 of them, up to 8192 bars
each, drawn UNDER any lines and dots.  It copies the bars and the
label, as AddLine does.

  at -- where each bar sits on the CATEGORY axis (x for vertical
        bars, y for horizontal ones).  With BarDiscrete the
        values are ignored and the bars take slots 0, 1, 2 ...
  v  -- the bar's length on the VALUE axis.  Negative is legal
        and draws the other way from the baseline; NaN skips
        the bar, as it lifts the pen in AddLine.

Bars and lines can share a figure: the ranges cover both, and a
bar series always includes its baseline so a bar is never drawn
hanging in the air.  colorIdx is the C0..C3 palette, unless
SetBarColor names something else.

### SetBarStyle (dir: I64 ; mode: I64 ; place: I64 ; filled: BOOL ; width: F64)

SetBarStyle sets how every bar series is drawn.  The defaults are
what a caller who never calls this gets: vertical, grouped, at its
value, filled, width 0.8.

  dir   -- BarVertical or BarHorizontal
  mode  -- BarGrouped or BarStacked.  Stacking sums the series
           in the order they were added; a stack of one is a
           plain bar, so grouped and stacked agree for one
           series and that is the check the gate makes.
  place -- BarAtValue centres each bar on its own position and
           sizes the slot from the CLOSEST pair of positions,
           so an irregular axis does not overlap; BarDiscrete
           puts them at 0, 1, 2 ... which is what a category
           chart wants and what the reader means by "bar 3".
  width -- the fraction of a slot the bars occupy, 0 < width
           <= 1.  Grouped series divide that between them.

### SetBarErrors (series: I64 ; RO err: SLICE OF F64)

SetBarErrors sets symmetric error bars for one series: a whisker of
+/- err[i] on the VALUE axis with a cap at each end, drawn over the
bars.  A NaN or negative entry draws nothing for that bar, which is
how "no uncertainty for this one" is said.  SetBarErrors copies the
entries, up to 8192, like AddBars.

### SetBarColor (series: I64 ; RO hex: STR)

SetBarColor overrides the palette for one series with an SVG
colour: '#cc3311', 'darkgreen'.  It is written into the document
verbatim, so it is the caller's business that it is a colour;
an empty string restores the palette entry.  SetBarColor copies
the colour, as SetLineColor does.

### CmapHex (cmap: Cmap ; t: F64) : STR RAISES ValueRange

CmapHex answers the colour at t in 0 .. 1 of a colour map, as
'#rrggbb'.  That is what RenderHeat fills a cell with, for a
figure drawn elsewhere (Map's colour grid, 2026-10-08); t is
clamped to 0 .. 1.

### SetLineColor (series: I64 ; RO hex: STR)

SetLineColor is the line twin of SetBarColor: it overrides one
line series' palette entry with an SVG colour ('black',
'#cc3311').  The colour is written into the document verbatim, so
it is the caller's business that it is a colour; an empty string
restores the C0..C3 entry.  It was added because the palette has
no black and a measured series wants one (decided 2026-09-01).

### SetLogX (on: BOOL)

_(documented with the group below)_

### SetLogY (on: BOOL)

SetLogX and SetLogY give a base-10 logarithmic axis, for lines,
dots and bars alike.
Over more than three decades the ticks land on the decades.
Over one to three they land on 1, 2 and 5 of each decade, and
under one on 1 to 9 of each.  When that gives fewer than two,
NiceStep's round values are placed on the log axis.  A tick is
labelled as the value itself (100, not 10^2), which is what a
reader of a small chart wants.  No tick is drawn outside the
axis (until 2026-11-30 the decade below the lower end was).

A value that cannot be shown on a log axis (zero or negative)
is SKIPPED, the same treatment NaN gets, rather than clamped
to something that would draw a line to a place the data does
not go.  A bar on a log value axis starts at the axis floor
instead of at zero, because zero is not on the axis.

ClearFigure turns both off again: a second figure in the same
program starts linear, like it starts empty.

### Render (RO title: STR ; RO xlabel: STR ; RO ylabel: STR) : STR RAISES ValueRange

_(undocumented)_

### RenderHeat (RO title: STR ; m: PTR Mat.Matrix ; cmap: Cmap ; symmetric: BOOL) : STR RAISES ValueRange

symmetric centres the scale on zero, for anomaly fields;
NaN cells render white

### SetHeatRange (lo: F64 ; hi: F64)

SetHeatRange pins the next RenderHeat's colour range to [lo, hi],
overriding both the data min/max and symmetric; ClearFigure
clears it.  It serves a rounded, stable scale that a caller
controls.

### CONST TaylorMax

the outer arc: a larger ratio is not on
the diagram

### TaylorXY (ratio, corr: F64 ; VAR x, y: F64) : BOOL RAISES ValueRange

TaylorXY answers where RenderTaylor puts a point, in the units of
its 720 by 720 drawing (y downwards, as SVG counts).  It answers
FALSE, and leaves x and y alone, for a point that is not on the
diagram: a NaN, a correlation outside 0 .. 1, a ratio below 0 or
above TaylorMax.  It is exported so that the geometry can be held
to a number: the distance to TaylorXY (1, 1), divided by the
distance from TaylorXY (0, 1) to it, is the RMS difference.

### RenderTaylor (RO title: STR ; RO ratio: GRID 2 OF F64 ; RO corr: GRID 2 OF F64 ; RO cases: SLICE OF STR ; RO names: SLICE OF STR) : STR RAISES ValueRange, Faults.SizeError

RenderTaylor answers the diagram as SVG.

  ratio, corr -- one ROW a case, one COLUMN a variable
  cases       -- a name per row, for the legend; each case has
                 a colour (red, blue, then four more, then round
                 again)
  names       -- a name per column, listed at the left as
                 `3 - Prc_GPCP`; the point carries the number

A point TaylorXY refuses is not drawn, and the figure says how
many were not.  It raises SizeError (got, want) when the two
grids differ in shape or the names do not count their rows and
columns.

### CONST ChartSlots

station slots s1 .. s6

### TYPE Trace

_(undocumented)_

- `label : STR` -- the legend's text
- `short : STR` -- the label at the line's end; empty
  for none
- `key : STR` -- the colour slot
- `x, y : SLICE OF F64` -- days since the epoch, and values;
  NaN lifts the pen
- `width : F64` -- pixels; 0 draws the markers alone
- `dash : STR` -- an SVG dash pattern, empty = solid
- `marks : BOOL` -- a marker on every point

### TYPE ChartSpec

_(undocumented)_

- `width, height : I64` -- pixels
- `title : STR`
- `ylabel : STR`
- `x0, x1 : F64` -- the window, days since the epoch
- `y0, y1 : F64` -- the value axis when y1 > y0 (a
  zoom): taken as asked, without
  padding, the clip cutting what lies
  outside; otherwise the values in the
  window decide it
- `style : BOOL` -- also m9curve's stylesheet in the
  document: its light and dark surfaces
  by CSS variables, which a browser
  takes before the attributes.
  Png.FromSvg refuses a <style>: leave
  it FALSE for a picture
- `band : BOOL`
- `bandKey : STR`
- `bandX : SLICE OF F64`
- `outerLo, outerHi : SLICE OF F64`
- `innerLo, innerHi : SLICE OF F64`
- `outerLabel, innerLabel : STR`
- `lines : SLICE OF Trace` -- drawn in order: the last is on top
- `dots : BOOL`
- `dotsKey : STR`
- `dotsLabel : STR`
- `dotsX, dotsY : SLICE OF F64` -- This is the hover table: for each position a heading and one
  cell for each name, already formatted.  An empty cell is left
  out of the readout.  Leave hoverX empty for no layer.
- `hoverX : SLICE OF F64`
- `hoverHead : SLICE OF STR`
- `hoverNames : SLICE OF STR`
- `hoverKeys : SLICE OF STR`
- `hoverVals : SLICE OF STR`
- `unit : STR`

### Chart (RO s: ChartSpec) : STR RAISES ValueRange

Chart answers the document.  A spec with nothing in its window
still answers a figure: the axes, and a line saying there is no
data.

### SetZone (RO at, off: SLICE OF I64)

SetZone sets the clock Chart labels its time axis in.  The clock
holds until the next SetZone.  off[0] is the offset east of UTC in
seconds from the start.  off[i] holds from the epoch second at[i]
on, and at[0] is not read.  At most 64 entries are kept.  None, or
empty slices, give UTC, the clock before any SetZone.

The x values stay epoch days, and only the ticks move.  Each tick
falls on a whole step of the local clock.  So a clock set back
labels the repeated hour twice, and one set forward skips it.  The
day ticks, on windows of 3 to 62 days, fall on local midnights.
It was added for the airgradient project's charts, which show
local time (2026-11-30).

### MonthName (m: I64) : STR

MonthName answers 'Jan' .. 'Dec' for 1 .. 12.

### Panels (cols, rows: I64 ; RO figures: SLICE OF STR ; RO title: STR ; width, height: I64) : STR RAISES Faults.SizeError, Faults.BadArg, ValueRange

Panels answers the document, width by height points, `title` across
the top when it is not empty.  The figures fill the cells row by
row, from the top left; fewer than cols * rows leaves the last
cells empty, more is Faults.SizeError (got, want).  A figure must
begin with <svg and say its size in a viewBox (every figure of this
module does).  Otherwise it raises Faults.BadArg, as it does for a
grid or a size that is not positive.

### FmtG (dst: C.MutPtr ; v: C.Double) : C.Int [REENTRANT]

FmtG is sprintf "%.4g": the oracle's exact formatter, shared.
