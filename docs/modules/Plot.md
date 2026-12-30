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

Each is matplotlib's colour map of that name, 256 colours:
viridis, coolwarm, cividis, turbo, RdBu_r (blue for low, red for
high), and cmocean's thermal.  The tables are matplotlib's,
written by tools/cmapgold.py.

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

### AddPoints (RO xs: SLICE OF F64 ; RO ys: SLICE OF F64 ; colorIdx: I64 ; RO label: STR)

AddPoints adds a series of points, a scatter: up to 4 series, up
to 8192 points each, colorIdx 0..3 = matplotlib C0..C3.  A NaN
point is left out.  The points lie over the bars and SetDots'
layer and under the lines, so a fitted line stays on top; the
legend names them after the lines with their marker.  AddPoints
copies the points and the label (0.34.0).

### SetPointsColor (series: I64 ; RO hex: STR)

SetPointsColor overrides one point series' palette colour, as
SetLineColor does a line's; '' restores it.

### SetPointsStyle (series: I64 ; RO shape: STR ; r: F64)

SetPointsStyle sets one point series' marker: the shapes of
Chart's Trace.shape ('rectangle', 'triangle', 'diamond', 'cross',
'diagcross', anything else the circle), and r its half width in
pixels, 0 for 3.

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
figure drawn elsewhere (Map's colour grid, 2026-10-08).  It is
matplotlib's answer: entry floor (t * 256) of the 256, the last
for t = 1, the first below 0 and the last above 1.  A NaN raises
ValueRange.  Until 0.34.0 it drew a line between five of the
colours, up to 14/255 off matplotlib between them.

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

### TYPE Font

_(undocumented)_

- `size : F64` -- pixels; 0 is the role's own size
- `color : STR` -- '#rrggbb'; '' is the role's own
  colour
- `bold, italic : BOOL` -- since 0.34.0: font-weight bold and
  font-style italic.  A chart's title
  is semibold (600) whatever bold says

### TYPE Fonts

Fonts is the text of a figure Render or RenderTaylorWith draws,
since 0.34.0.  A zero field is the figure's own look.

- `title : Font` -- the title
- `xlabel, ylabel : Font` -- the two axis titles; on a Taylor
  diagram "Correlation" and the
  deviations' title
- `xtick, ytick : Font` -- the numbers on the two axes; on a
  Taylor diagram xtick also writes the
  correlations around the arc
- `legend : Font` -- the legend; on a Taylor diagram the
  cases and the variables' list

### TYPE Errors

Errors is a series' error bars, since 0.34.0: for each value a bar
from lo to hi with a cap at each end.

- `lo, hi : SLICE OF F64` -- as many as the values, else none is
  drawn; NaN at a value without a bar
- `color : STR` -- '#rrggbb'; '' is the ink
- `width : F64` -- pixels; 0 is 1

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
- `marks : BOOL` -- a marker on every point, while
  no more than 40 are in the window
- `color : STR` -- '#rrggbb': the line and its markers
  in this colour, the key staying on
  the class; '' is the key's colour
- `every : BOOL` -- with marks: a marker on every point
  however many are in the window
- `shape : STR` -- the marker: 'rectangle', 'triangle',
  'diamond', 'cross' or 'diagcross';
  anything else is the circle
- `markR : F64` -- the marker's half width, pixels;
  0 is 2.8
- `markFill : STR` -- '#rrggbb'; '' is the line's colour
- `markPen : STR` -- the marker's outline, '#rrggbb';
  '' is the surface (a cross: its
  fill)
- `markPenWidth : F64` -- pixels; 0 is 1.5
- `markLegend : BOOL` -- a drawn line's legend key carries
  its marker too, at most 6 pixels
  across the half width
- `right : BOOL` -- drawn against the right value axis
- `top : BOOL` -- drawn against the top time axis
- `vaxis : I64` -- the value axis: 0 the left (or the
  right, when right), 1 the right, 2
  the outer left, 3 the outer right
- `err : Errors` -- its error bars, over it; their ends
  widen its value axis
- `stairs : BOOL` -- drawn in stairs: level from each
  point to the next one's time, then
  up or down to its value
- `bar : BOOL` -- drawn as bars from 0 to each value,
  under the lines.  The bar series
  share a slot, the narrowest step
  between two times of any of them,
  side by side in 0.8 of it; a value
  axis with bars on it reaches 0 and
  is padded at its other ends only.
  Its key is a square

### TYPE AxisLook

AxisLook is one axis' look, since 0.34.0, for M9 Studio's chart
editor.  The zero of each field draws as before.

- `hidden : BOOL` -- no gridlines, ticks or labels
- `step : F64` -- the value axis: the step between
  labels, at most 64 of them; 0
  chooses it
- `increment : STR` -- the time axis: one unit with a
  count, 'P1Y', 'P3M', 'P7D', 'PT6H',
  'PT30M', 'PT10S'.  '' chooses it, as
  does a text IncrementOk refuses
- `count : I64` -- with no step or increment: about
  this many labels; 0 is 6 on the
  value axis and as many as fit on
  the time axis
- `ticks : STR` -- the tick marks: 'none', 'outside',
  'inside' or 'cross'; '' or other
  text is outside on the time axis and
  none on the value axis
- `tickLen : F64` -- pixels; 0 is 5
- `noLabels : BOOL` -- gridlines and ticks, no labels
- `format : STR` -- the time axis: TimeLabel's tokens.
  The value axis: '0', '0.0', '0.00'
  ..., as many decimals as zeros after
  the point.  '' is as before, and so is
  a value format of other text
- `angle : F64` -- the labels turned by this many
  degrees, counterclockwise
- `font : Font` -- the labels; a zero field is
  tickFont's
- `noGrid : BOOL` -- no gridlines
- `gridColor : STR` -- '#rrggbb'; '' is the grid colour
- `gridWidth : F64` -- pixels; 0 is 1
- `gridDash : STR` -- an SVG dash pattern, '' solid
- `minor : I64` -- minor ticks between two labels; on
  the time axis only between two
- `minorGrid : BOOL` -- a gridline at each minor tick
- `color : STR` -- '#rrggbb': the axis' labels, ticks,
  title and line in it; '' is Plot's
- `log : BOOL` -- the value axis in powers of ten.
  A value at or below 0 is not drawn,
  as NaN is not; step and count are
  not read; minor marks the 2 to 9 of
  each decade that have no label

### TYPE Edge

Edge is a band depth's two edges drawn as lines, since 0.34.0.

- `shown : BOOL` -- the edges are drawn
- `color : STR` -- '#rrggbb'; '' is the band's
- `width : F64` -- pixels; 0 is 1
- `dash : STR` -- an SVG dash pattern, '' solid

### TYPE AxisChoice

AxisChoice is what Chart chose for one axis, since 0.34.0, for M9
Studio's chart editor.  Given back to Chart as the axis' range,
step and format, it draws the same axis.

- `drawn : BOOL` -- the axis is drawn
- `lo, hi : F64` -- a value axis: the values at its ends;
  a time axis: its window, days since
  the epoch
- `log : BOOL` -- a value axis in powers of ten
- `step : F64` -- a linear value axis: the step between
  labels; 0 on a log or time axis
- `decimals : I64` -- a linear value axis: its labels'
  decimals; -1 on a log or time axis,
  whose labels Plot writes each by its
  own rule
- `n : I64` -- a time axis: n units between ticks
- `unit : CHAR` -- 'Y', 'M', 'D', 'H', 'N' (minutes) or
  'S'; ' ' on a value axis
- `format : STR` -- a time axis: its labels' tokens, as
  AxisLook.format; '' for the day and
  clock labels, which no format writes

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
- `opacities : BOOL` -- the two below, since 0.34.0; FALSE
  is Plot's 0.26 and 0.2
- `innerOpacity, outerOpacity : F64` -- 0 clear to 1 opaque, on
  the plot and the legend's key
- `innerEdge, outerEdge : Edge` -- each depth's low and high edge,
  over the bands and under the lines
- `innerKey : STR` -- the inner depth's key, since 0.34.0,
  on the plot and the legend; '' is
  bandKey and bandColor
- `innerColor : STR` -- with innerKey: '#rrggbb'; '' is the
  key's
- `lines : SLICE OF Trace` -- drawn in order: the last is on top
- `dots : BOOL`
- `dotsKey : STR`
- `dotsLabel : STR`
- `dotsX, dotsY : SLICE OF F64`
- `dotsErr : Errors` -- the dots' error bars, over them
- `hoverX : SLICE OF F64`
- `hoverHead : SLICE OF STR`
- `hoverNames : SLICE OF STR`
- `hoverKeys : SLICE OF STR`
- `hoverVals : SLICE OF STR`
- `unit : STR` -- The look, since 0.34.0, for M9 Studio's chart editor.  The zero
  of each field draws as before.  A colour asked for here is
  written as an attribute and, with style, also as an inline
  style, which wins over the stylesheet's class.
- `subtitle : STR` -- a line under the title
- `xlabel : STR` -- the time axis' title, under its
  labels
- `surface : STR` -- the background, '#rrggbb'; '' is the
  light surface
- `titleFont, subtitleFont : Font`
- `labelFont : Font` -- the two axis titles
- `tickFont : Font` -- the numbers and dates on the axes
- `legendFont : Font`
- `noFrame : BOOL` -- no frame around the plot
- `frameColor : STR` -- '#rrggbb'; '' is the axis colour
- `frameWidth : F64` -- pixels; 0 is 1
- `noLegend : BOOL` -- no legend
- `legendAt : STR` -- 'bottom': under the time axis;
  'right': a column beside the plot;
  anything else: above the plot
- `bandColor, dotsColor : STR` -- '#rrggbb'; '' is the key's
- `xAxis, yAxis : AxisLook` -- the time axis and the value axis
- `rightAxis, topAxis : AxisLook`
- `rightLabel : STR` -- the right axis' title
- `topLabel : STR` -- the top axis' title, above its
  labels
- `ry0, ry1 : F64` -- the right axis when ry1 > ry0, as
  y0 and y1 are the left one
- `tx0, tx1 : F64` -- the top axis' window, days since the
  epoch; when not tx1 > tx0, x0 to x1
- `outerLeftAxis, outerRightAxis : AxisLook`
- `outerLeftLabel, outerRightLabel : STR`
- `oly0, oly1 : F64` -- the outer left axis when oly1 > oly0
- `ory0, ory1 : F64` -- the outer right axis when ory1 > ory0

### Chart (RO s: ChartSpec) : STR RAISES ValueRange

Chart answers the document.  A spec with nothing in its window
still answers a figure: the axes, and a line saying there is no
data.

### Chosen (RO s: ChartSpec) : SLICE OF AxisChoice RAISES ValueRange

Chosen answers what Chart chooses for its six axes, in this order:
bottom, left, right, top, outer left, outer right.  The left axis
is drawn unless hidden, the others only when a line is on them.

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

### IncrementOk (RO inc: STR) : BOOL

IncrementOk answers whether Chart reads inc as a time axis'
increment: 'P', a count of 1 or more and Y, M or D, or 'PT', a
count and H, M or S.

### TimeLabel (RO format: STR ; sec: I64) : STR RAISES ValueRange

TimeLabel answers the epoch second sec written by format.  The
tokens are yyyy, yy, mm, mmm (Jan .. Dec), dd, hh, nn (minutes)
and ss; any other text is written as it is, a letter too.  Each
token answers as many characters as it has.

### Panels (cols, rows: I64 ; RO figures: SLICE OF STR ; RO title: STR ; width, height: I64) : STR RAISES Faults.SizeError, Faults.BadArg, ValueRange

Panels answers the document, width by height points, `title` across
the top when it is not empty.  The figures fill the cells row by
row, from the top left; fewer than cols * rows leaves the last
cells empty, more is Faults.SizeError (got, want).  A figure must
begin with <svg and say its size in a viewBox (every figure of this
module does).  Otherwise it raises Faults.BadArg, as it does for a
grid or a size that is not positive.

### SetFonts (RO f: Fonts)

SetFonts sets the text of the figure Render draws, since 0.34.0:
sizes, colours, bold and italic.  ClearFigure sets them back to
the figure's own, so a figure without SetFonts draws the bytes it
always drew.

### RenderTaylorWith (RO title: STR ; RO ratio: GRID 2 OF F64 ; RO corr: GRID 2 OF F64 ; RO cases: SLICE OF STR ; RO names: SLICE OF STR ; RO f: Fonts) : STR RAISES ValueRange, Faults.SizeError

RenderTaylorWith is RenderTaylor with its text in fonts f, since
0.34.0.  RenderTaylor is RenderTaylorWith with every font zero.
A point's number keeps its case's colour and size, and so does
the note of the points not shown.

### FmtG (dst: C.MutPtr ; v: C.Double) : C.Int [REENTRANT]

FmtG is sprintf "%.4g": the oracle's exact formatter, shared.
