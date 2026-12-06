# Proj

Proj holds map projections as PROJ 9.8.1 computes them, the PROJ in
pyproj 3.8.0.  It came from the maps port (2026-12), whose Python
asks pyproj for them:

  Laea (lat0, lon0)  '+proj=laea +lat_0=.. +lon_0=.. +datum=WGS84'
  Epsg3035 ()        EPSG:3035, LAEA on GRS80 about 52 N 10 E
  Robinson ()        '+proj=robin +lon_0=0 +datum=WGS84'

Each is reached from EPSG:4326 (degrees, longitude first) as PROJ's
pipeline reaches it.  The degrees are multiplied by DEG_TO_RAD.  The
longitude less lon_0 is brought into -pi .. pi (adjlon).  The
projection runs on the unit ellipsoid, and the answer is multiplied
by a and moved by the false origin.  EPSG:4326 to EPSG:3035 has no
datum step: PROJ takes ETRS89 as WGS84 there.

The ellipsoidal LAEA converts to the authalic latitude with Karney's
series in the third flattening, as PROJ 9.8 does (latitudes.cpp,
the coefficients copied).  Robinson interpolates Robinson's table,
whose entries PROJ stores as C floats, so each is rounded through
F32 here.  The C sources read were PROJ 9.8.1's laea.cpp, robin.cpp,
latitudes.cpp, ell_set.cpp, fwd.cpp, inv.cpp and adjlon.cpp.

A point PROJ refuses (past a pole, the far side of an azimuthal
projection) answers FALSE and infinities, as pyproj answers inf.

ProjTest holds it to pyproj on 17 coordinate systems, forward and
back, off the map too (runtime/test/gold/Proj.gold,
tools/projgold.py).  The two agree on which points fail, but for an
inverse one rounding from the pole: PROJ takes a plain asin there,
and whether its argument rounds past 1 is the machine's
(ProjTest's PoleEdge).  Every other answer agrees within 1e-6 m
forward and 1e-11 degree back, or within ten times what pyproj's own
answer moves for an input moved by 1e-13 of itself, where the answer
is ill-conditioned (a longitude at a pole).  Most answers agree to
the bit; a C compiler may contract multiply-adds where M9 does not.

### CONST Wgs84

longitude, latitude in degrees: EPSG:4326

### CONST LaeaKind

_(undocumented)_

### CONST RobinKind

_(undocumented)_

### TYPE Crs

_(undocumented)_

- `kind : I64`
- `srs : STR` -- the PROJ string
- `a, ra, es, e, oneEs, n : F64`
- `lam0, phi0, x0, y0 : F64`
- `mode : I64` -- LAEA: 0 N pole, 1 S pole, 2 equator, 3 oblique
- `qp, rq, dd, xmf, ymf, sinb1, cosb1 : F64`
- `apa : ARRAY 12 OF F64` -- xi -> phi, then phi -> xi

### LonLat () : Crs

LonLat answers EPSG:4326 itself.

### Laea (lat0, lon0: F64) : Crs RAISES ValueRange

Laea answers '+proj=laea +lat_0=LAT +lon_0=LON +datum=WGS84
+units=m' about lat0, lon0 in degrees.  A latitude beyond 90 or a
value that is not finite raises ValueRange.

### Epsg3035 () : Crs RAISES ValueRange

Epsg3035 answers EPSG:3035, the LAEA of Europe: GRS80, 52 N 10 E,
false origin 4321000, 3210000.

### Robinson () : Crs RAISES ValueRange

Robinson answers '+proj=robin +lon_0=0 +datum=WGS84'.

### Same (RO a, b: Crs) : BOOL

Same answers whether a and b are one coordinate system.

### Fwd (RO c: Crs ; lon, lat: F64 ; VAR x, y: F64) : BOOL

Fwd projects (lon, lat) in degrees into c.  It answers FALSE, with
x and y infinite, where PROJ answers an error.

### Inv (RO c: Crs ; x, y: F64 ; VAR lon, lat: F64) : BOOL

Inv takes c's (x, y) back to degrees, FALSE and infinities where
PROJ refuses.

### Transform (RO from, to: Crs ; x, y: F64 ; VAR tx, ty: F64) : BOOL

Transform takes a point from one system to another through
EPSG:4326, as geopandas' to_crs does.  A NaN stays NaN and answers
FALSE.

### RobinsonUnit (lon: F64 ; lat: F64 ; VAR x: F64 ; VAR y: F64)

_(documented with the group below)_

### RobinsonUnitInverse (x: F64 ; y: F64 ; VAR lon: F64 ; VAR lat: F64)

RobinsonUnit and RobinsonUnitInverse are Robinson on the unit
sphere, '+proj=robin +R=1', as a Map.Projection and a
Map.Unprojection: Map.Draw and Map.Warp take them as they take
NaturalEarth.  Map gives the longitude relative to the centre
meridian, which is Robinson's lon_0.  A point off the map answers
infinities, a latitude beyond 90 as Map wants.

### Inf () : F64

Inf answers positive infinity, the coordinate of a refused point.
