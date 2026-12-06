# GeoJson

GeoJson reads and writes a GeoJSON FeatureCollection of Geom.Shapes.
It came from the maps port (2026-12), which reads the GISCO
boundaries and writes a site's layers.

READING takes each feature's geometry as a Geom.Shape and the
properties the caller names as text.  A string reads as its text,
escapes decoded.  A number reads as Python's str () of the value
json.loads reads: 1.0000000000000001e+300 reads as '1e+300'.  true
and false read as themselves.  A missing or null property reads as
'' with its entry in `nulls' TRUE, so that a writer can tell it from
an empty string and write null again (the maps port's GISCO file has
a null NAME_ENGL).
A null geometry reads as Geom.None.

WRITING gives GDAL 3.12's GeoJSON driver's bytes, as geopandas'
to_file writes them (pyogrio 0.13.0).  The layout is GDAL's line by
line.  A string is escaped as json-c escapes it: no '/' escaped, text
beyond ASCII and DEL as themselves.  GDAL has two number rules
(ogrlibjsonutils.cpp, ogrutils.cpp):

  a coordinate is printf's "%.15f", or "%.Nf" under
    COORDINATE_PRECISION=N, then OGRFormatDouble's intelliround and
    its trailing zeros removed, one kept after the point; a
    coordinate beyond 1e50 in size is "%.17g";
  a real property is "%.17g", retried with 16, 15 and 14 significant
    digits while the digits after the point show ".999999" or
    ".000000", then ".0" when no point or exponent was written.

Both rest on Fmt.Fixed and Fmt.General, which are exact.

UNDER COORDINATE_PRECISION GDAL DOES MORE, AND THIS DOES NOT.  GDAL
also reduces the geometry to the grid of that precision before it
writes it.  A line whose points round onto one point is written
with no coordinates, and so is a polygon that collapses.  A
geometry with a coordinate near the largest double is written as
null.  GeoJson only formats the coordinates at that precision.  At
GDAL's default (precision -1) nothing is reduced, and the bytes are
GDAL's for every geometry the gate has seen.

A document is Head, then the features' lines joined by ',' and a
newline, then Tail.  Document does all three.  runtime/test/gold/
geojson holds GDAL's own files for random and hand-made features at
no precision and at 0, 3, 6 and 8, written by tools/geojsongold.py,
and GeoJsonTest writes the same bytes and reads them back.

### TYPE Feature

_(undocumented)_

- `props : SLICE OF STR` -- in the order of the names asked for
- `nulls : SLICE OF BOOL` -- TRUE where that property is null or missing
- `shape : Geom.Shape`

### EXCEPTION Bad

_(documented with the group below)_

### Read (VAR pool: POOL ; RO path: STR ; RO names: SLICE OF STR) : SLICE OF Feature RAISES Bad, Io.IOError, ValueRange

Read answers the features of the file at path, in file order, held
in pool.  A file that is not a FeatureCollection, a geometry of
another type and a property that is an object or an array raise
Bad, naming the path.

### ReadText (VAR pool: POOL ; RO text: STR ; RO names: SLICE OF STR) : SLICE OF Feature RAISES Bad, ValueRange

ReadText is Read of a document already in memory; Bad names no
path.

### Head (RO name: STR ; precision: I64) : STR RAISES ValueRange

Head answers the lines before the first feature.  precision -1
means none given; 0 to 17 is COORDINATE_PRECISION, which adds the
"xy_coordinate_resolution" line.  Another precision raises
ValueRange.

### CONST Tail

Tail ends the last feature's line and the document.  With no
feature, GDAL leaves an empty line between Head and Tail, and so
does this.

### Document (RO name: STR ; precision: I64 ; RO features: SLICE OF STR) : STR RAISES ValueRange

Document answers Head, the feature lines joined by ',' and a
newline, and Tail.

### FeatureLine (RO props: SLICE OF STR ; RO s: Geom.Shape ; precision: I64) : STR RAISES ValueRange

FeatureLine answers one feature as GDAL writes it on its line, with
props the members of its "properties": each from a Prop procedure
below, in column order.  An empty member is left out, as GDAL
leaves out an infinite real.

### PropStr (RO name, value: STR) : STR

_(documented with the group below)_

### PropNull (RO name: STR) : STR

_(documented with the group below)_

### PropInt (RO name: STR ; v: I64) : STR

_(documented with the group below)_

### PropBool (RO name: STR ; b: BOOL) : STR

PropStr, PropNull, PropInt and PropBool answer one property's
member: a string, null, an integer, true or false.

### PropReal (RO name: STR ; x: F64) : STR RAISES ValueRange

PropReal answers a real property's member: by Real, null for a
NaN, and '' (left out) for an infinity, which GDAL skips with a
warning.

### Geometry (RO s: Geom.Shape ; precision: I64) : STR RAISES ValueRange

Geometry answers '{ "type": ..., "coordinates": ... }', or 'null'
for Geom.None.  A NaN or an infinite coordinate raises ValueRange;
no GDAL output was seen to hold one.

### Coord (x: F64 ; precision: I64) : STR RAISES ValueRange

Coord answers a coordinate by GDAL's rule; precision -1 means
GDAL's 15.  It raises ValueRange for a NaN or an infinity.

### Real (x: F64) : STR RAISES ValueRange

Real answers a real by GDAL's property rule, and 'null' for a NaN,
as geopandas writes pandas' NA.  An infinity raises ValueRange.

### Str (RO s: STR) : STR

Str answers s quoted and escaped as json-c writes it.
