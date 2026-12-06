# Geom

Geom is a vector shape as one record: what shapely's Point,
LineString, MultiLineString, Polygon and MultiPolygon are, and what a
GeoJSON geometry holds.  It came from the maps port (2026-12), which
carries boundaries, tracks and stations in it.

A path is a SLICE OF F64 of x, y pairs.  A line shape holds its lines
in `paths`.  A polygon shape holds every ring of every polygon in
`paths`, and `rings[k]` says how many of them belong to polygon k:
its exterior first, then its holes.  The kind keeps the geometry
type, because the outputs spell it.  A MultiLineString of one line
is not a LineString in GeoJSON's "type" or in a GeoPackage blob.

Geom holds coordinates and draws no conclusion from them: a ring is
not checked closed, an orientation is not checked.  GeoJson reads
and writes it (docs/modules/GeoJson.md).

### CONST None

_(undocumented)_

### CONST Point

_(undocumented)_

### CONST LineString

_(undocumented)_

### CONST MultiLineString

_(undocumented)_

### CONST Polygon

_(undocumented)_

### CONST MultiPolygon

_(undocumented)_

### TYPE Path

_(undocumented)_

### TYPE Paths

_(undocumented)_

### TYPE Shape

_(undocumented)_

- `kind : I64`
- `x, y : F64` -- a Point
- `paths : Paths` -- lines, or every ring
- `rings : SLICE OF I64` -- rings a polygon, for the polygon kinds

### Empty () : Shape

Empty answers the shape of no geometry: GeoJSON's null, Python's
None.

### PointAt (x, y: F64) : Shape

PointAt answers the Point at x, y.

### IsLine (RO s: Shape) : BOOL

IsLine answers whether s is a LineString or a MultiLineString.

### IsPoly (RO s: Shape) : BOOL

IsPoly answers whether s is a Polygon or a MultiPolygon.

### IsEmpty (RO s: Shape) : BOOL

IsEmpty answers shapely's is_empty, and TRUE for no geometry.

### TypeName (kind: I64) : STR

TypeName answers the type's name as GeoJSON and shapely spell it:
'Point', 'LineString' and so on; '' for None or an unknown kind.

### KindOf (RO name: STR) : I64

KindOf answers the kind TypeName names, and None for any other
text.
