# PlotSpec

PlotSpec reads and writes a chart described as one JSON document, the
spec, for M9 Studio's chart editor (docs/figure-spec-plan.md).  The
names are TeeChart's, as M9 Studio's Figure reads them:
{"LeftAxis": {"Grid": {"Style": "Dot"}}} is LeftAxis.Grid.Style.

Read refuses a name it does not know and a value of the wrong type
or outside its list, with the path: BadSpec ('LeftAxis.Grid.Styel',
'unknown name').  What is absent is Plot's default.

Text writes the canonical form: the names in the order of the table
below, only what differs from the default, two spaces a level, an
integral number without a point and any other by Fmt.Short, a time
by Time.IsoNanos.  Read then Text of a canonical spec gives back the
same bytes.

The names, with their kinds:

  Title, SubTitle: Text, Visible, Font
  Font: Name (only ''), Size, Style (Bold, Italic), Color
  Color (the background), Frame: Visible, Color, Width
  Legend: Visible, Alignment (Top, Bottom, Right, Left), Font
  BottomAxis, LeftAxis, RightAxis, TopAxis, LeftOuterAxis,
  RightOuterAxis:
    Visible, Color, Title (Text, Visible, Font), Automatic, Minimum,
    Maximum, DateTime, Logarithmic, Increment, Count,
    Ticks (Visible, Length, Inner), Labels (Visible, Format, Angle,
    Font), Grid (Visible, Style, Color, Width), MinorTickCount,
    MinorGrid (Visible, Style, Color, Width)
  Series[]: Name, Title, Kind (Line, Points, Band, Bar), Color,
    VertAxis (Left, Right, LeftOuter, RightOuter, ByUnit), Unit,
    HorizAxis (Bottom, Top), Visible,
    LinePen (Visible, Width, Style), Stairs, TreatNulls (Skip,
    Join), Pointer (Visible, Style, Size, Color, Pen (Color, Width),
    Legend), EndLabel, HoverTitle, Depth (Inner, Outer, Both),
    Transparency, Pen (Visible, Style, Color, Width), ErrorBar
    (Visible, Color, Width), Regression (Visible), Data (X, Y, Low,
    High, Error)
  Hover: Visible, Format, Decimals, Unit
  Scatter: X, Y, Pair (Instant, Day, Month), Regression (Visible)
  Taylor: Reference, Pair

A style is Solid, Dash, Dot or DashDot.  A pointer style is Circle,
Rectangle, Triangle, Diamond, Cross or DiagCross.  A colour is
'#rrggbb' or a palette name: net, s1 to s6, ink, grey.

A font's Style is an array of Bold and Italic, in any order; Text
writes Bold first.  A chart's title is semibold whatever its Style.
The number, scatter and Taylor charts draw the title's and the
legend's Font, and each axis' Title and Labels Font for that axis:
on a Taylor diagram the bottom axis' for the correlations, the
ratios below and "Correlation", the left axis' for the ratios at
the left and the deviations' title.

In a text that is drawn -- Title.Text and SubTitle.Text, an axis'
Title.Text, Hover.Unit, a series' Title, Unit, EndLabel and
HoverTitle -- {_...} sets what is between the braces below the line
and {^...} above it: CO{_2}, N{_2}O, {^222}Rn, m{^-2} s{^-1}.  The
braces hold digits and + - = ( ), drawn as DejaVu Sans' subscripts
and superscripts; anything else between them is refused, and so is
a mark left open.  A brace followed by neither _ nor ^ is text.
Text and Get give the marks back as written.

The rules across names:
- An absent TopAxis.DateTime is BottomAxis.DateTime; an explicit
  value wins.  The other axes are not DateTime unless they say so.
- On a DateTime axis Minimum and Maximum are RFC 3339 strings and
  Increment is one unit with a count (P1Y, P3M, P7D, PT6H, PT30M,
  PT10S).  On a value axis all three are numbers, and Labels.Format
  is '.N' or '0', '0.0', '0.00' ...
- With Automatic false both Minimum and Maximum are given; with
  Automatic true neither is.
- A series has a Name, and no other series has it.
- No two bands have the same depth; Both is Inner and Outer.
- Data.X holds times when the series' horizontal axis is a DateTime
  one, else numbers, and never null.  A scatter or a Taylor diagram
  (Scatter.X, Scatter.Y or Taylor.Reference set) pairs series by
  their times, and takes times on any axis.  Y, Low, High and Error hold
  numbers or null (a missing value), as many as X.
- Scatter.X, Scatter.Y and Taylor.Reference name a series.
- A ByUnit series is put on a value axis by its Unit, as M9 Studio's
  multi-domain viewer does: the series that name an axis take it
  first, the first of them setting its unit; a ByUnit series then
  goes to the first axis used with its Unit, else the first free
  one of Left, Right, LeftOuter and RightOuter, else the last.  When
  a spec has a ByUnit series, an axis without a Title.Text of its
  own is titled by its series' titles, each once, and ' [unit]'.

### TYPE Data

_(undocumented)_

- `times : BOOL` -- X holds times
- `x : SLICE OF F64` -- X as numbers
- `t : SLICE OF Time.Nanos` -- X as times
- `y, low, high, err : SLICE OF F64` -- NaN is null
- `hasX, hasY, hasLow, hasHigh, hasErr : BOOL` -- What SetData, SetBand and SetError gave, which Text does not
  write: x in nanoseconds since the epoch on a DateTime axis.
- `given : BOOL`
- `gx, gy, glow, ghigh : SLICE OF F64`
- `erred : BOOL` -- SetError gave gerr
- `gerr : SLICE OF F64`

### TYPE Series

_(undocumented)_

- `vals : SLICE OF STR` -- by the series table; read with Get
- `data : Data`

### TYPE Spec

_(undocumented)_

- `vals : SLICE OF STR` -- by the chart table; read with Get
- `series : SLICE OF Series`

### TYPE AxisChosen

AxisChosen is what Render chose for one axis, written as the spec
writes it.  Set as the axis' Minimum, Maximum (with Automatic
false), Increment and Labels.Format, it draws the same axis.

- `drawn : BOOL` -- the axis is drawn
- `minimum, maximum : STR` -- RFC 3339 on a DateTime axis, else a
  number by Fmt.Short
- `increment : STR` -- 'P3M', 'PT6H' on a DateTime axis, the
  step on a value axis; '' on a
  Logarithmic one, labelled by decade
- `format : STR` -- 'yyyy', 'mmm yyyy' on a DateTime axis,
  '' for the day and clock labels no
  format writes; '.N' on a value axis, ''
  on a Logarithmic one

### EXCEPTION BadSpec

_(documented with the group below)_

### Read (VAR pool: POOL ; RO text: STR) : Spec RAISES BadSpec, ValueRange

Read answers the spec text holds, its storage in pool.  A text that
is not JSON is BadSpec ('', 'not JSON: ...'), and a document that is
not an object BadSpec ('', 'not an object').

### Text (RO s: Spec) : STR RAISES ValueRange

Text answers the canonical form of s.

### Get (RO s: Spec ; RO path: STR) : STR RAISES BadSpec

Get answers the value at a path as text: a string as it is, a bool
'true' or 'false', a number in its canonical form, a time by
Time.IsoNanos.  A series' value has the path 'Series[i].Name'.  A
value not given answers its default; one with no default, such as
Ticks.Visible, answers ''.  A path the table does not have is
BadSpec (path, 'unknown name').

### SeriesCount (RO s: Spec) : I64

SeriesCount answers how many series s has.

### SetData (VAR s: Spec ; RO name: STR ; RO KEPT x, y: SLICE OF F64) RAISES BadSpec

SetData gives the series of that name its values, which it is
drawn from in place of its Data.  On a DateTime axis x is in
nanoseconds since the epoch.  NaN in y is a missing value.  A name
no series has, or y not as long as x, is BadSpec.  A series given
values, even none, is drawn and keeps its legend entry; one with
neither these nor Data is not drawn.

### SetBand (VAR s: Spec ; RO name: STR ; RO KEPT x, low, high: SLICE OF F64) RAISES BadSpec

SetBand is SetData for a Band: its edges.

### SetError (VAR s: Spec ; RO name: STR ; RO KEPT err: SLICE OF F64) RAISES BadSpec

SetError gives the series of that name its Error, one value for
each of the values it is drawn from: SetData's when it gave any
(call it after SetData), else its own Data's.  Its error bars then
run from y - err to y + err, none where err is NaN or below 0, as
Data.Error's do.  A name no series has, or not as many values, is
BadSpec.

### Render (RO s: Spec ; width, height: I64) : STR RAISES BadSpec, ValueRange

Render answers the chart.  On a DateTime bottom axis it is width
by height, drawn by Plot.Chart, with Line, Bar, Points and Band
series.  It refuses by BadSpec, with the path, what it does not
draw yet: Stairs but on a Line, a Transparency or a Pen on a series
other than a Band, a second Points series, and a Points series or a
Band off the first axes.  An inner Band of another colour than the
outer one is drawn in its own.  A Band's Transparency sets the
opacity of the depths it gives, on the plot and the legend, and its
Pen draws its edges.  A Line's, Bar's or Points series' Data.Error,
or Low and High, are its error bars, which widen its value axis.  A
Bar series is drawn as bars (Plot.Trace.bar), and a window chosen
for it is half a slot wider at each end.

Three other charts are drawn as M9 Studio's Figure draws them, by
Plot's figure (Plot.Render, its own size) and Plot.RenderTaylor:
on a number bottom axis, up to four lines (a Regression one more),
four Bar series with their Error and four Points series, a Band,
Stairs, other error bars and the second axes refused; a scatter of
Scatter.Y against Scatter.X, their values paired by Scatter.Pair
(each period's mean), with their regression unless it is not
Visible; and a Taylor diagram of every other series against
Taylor.Reference, paired so, each with three pairs or more.

### Chosen (RO s: Spec ; width, height: I64) : SLICE OF AxisChosen RAISES BadSpec, ValueRange

Chosen answers what Render, width by height, chooses for each axis,
in this order: BottomAxis, LeftAxis, RightAxis, TopAxis,
LeftOuterAxis, RightOuterAxis.  A spec Render refuses is refused
the same way, and so is one of the other three charts, by the path
that makes it one (Taylor.Reference, Scatter.X or Scatter.Y,
BottomAxis.DateTime).  An axis not drawn has what it would have: a top axis
with nothing on it the bottom one's window.  One case does not give
back the same figure: on a DateTime axis with turned labels and no
Labels.Format, the format written makes the labels' room its own
length, not Plot's guess of eight characters.
