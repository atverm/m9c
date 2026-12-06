# Tiff

Tiff reads pixels out of a GeoTIFF, as rasterio reads them.  It came
from the maps port (2026-12), which samples the Köppen-Geiger map of
Beck et al. (2023), one 8-bit band in LZW tiles, and grew to the
GeoTIFFs GDAL writes:

  classic TIFF in either byte order, one image (the first IFD);
  tiles or strips; one band or several, interleaved by pixel or held
    in separate planes;
  unsigned and signed integers of 8, 16 and 32 bits, and IEEE floats
    of 32 and 64 bits (SampleFormat 1, 2 and 3);
  no compression, LZW (5), Deflate (8 and 32946) and PackBits (32773);
  predictor 1 (none), 2 (horizontal differences) and 3 (floating
    point), as libtiff undoes them;
  a north-up grid given by ModelPixelScale and ModelTiepoint at pixel
    (0, 0), and GDAL's nodata tag (42113).

Anything else is refused by name with Unsupported: BigTIFF, JPEG,
a rotated grid, bits a sample other than 8, 16, 32 and 64.

Sample answers what rasterio's dataset.sample answers: the pixel is
floor ((x - x0) * (1 / dx)) across and floor ((y - y0) * (1 / dy))
down.  rasterio inverts the affine matrix with numpy's linalg.solve,
and LAPACK multiplies by the reciprocal of each pivot rather than
dividing by it.  The two differ on a pixel edge: the maps port's gate
found 12 points in 70,005 where a division gave the next pixel.  A
point outside the grid, or a position that is not a number, answers
the nodata value, or 0 when the file has none, as rasterio does.

Every value answers as an F64, which holds every integer of 32 bits
and every float of both widths exactly, NaN and the infinities
included.  The block (tile or strip) last decoded is kept in the
Raster, so neighbouring samples decode it once.

TiffTest holds it to rasterio 1.5.2 (GDAL 3.12.2) on 46 files that
walk those axes: every pixel by SHA-256, and 150 positions a file by
dataset.sample (runtime/test/gold/tiff, tools/tiffgold.py).

### CONST UInt

SampleFormat

### CONST Int

_(undocumented)_

### CONST Float

_(undocumented)_

### TYPE Raster

_(undocumented)_

- `data : SLICE OF BYTE` -- the whole file
- `big : BOOL` -- byte order MM
- `width, height, bands : I64`
- `bits, format : I64` -- bits a sample; UInt, Int or Float
- `planar : BOOL` -- a plane a band (PlanarConfiguration 2)
- `bw, bh : I64` -- a block's width and height: a tile, or a strip of rows
- `across, down : I64` -- blocks a row of blocks, rows of blocks
- `comp, pred : I64`
- `offsets, counts : SLICE OF I64`
- `x0, dx, y0, dy : F64` -- the affine grid; dy is negative
- `hasNodata : BOOL`
- `nodata : F64`
- `cached : I64` -- the block in `block`, or -1
- `block : SLICE OF BYTE` -- decoded, every sample little-endian

### EXCEPTION Unsupported

_(documented with the group below)_

### Open (VAR pool: POOL ; RO path: STR) : Raster RAISES Unsupported, Io.IOError, ValueRange

Open reads the file into pool, and its first image's directory.

### OpenBytes (VAR pool: POOL ; RO KEPT data: SLICE OF BYTE) : Raster RAISES Unsupported, ValueRange

OpenBytes is Open of a file already in memory; the Raster keeps
data.

### Pixel (VAR r: Raster ; VAR pool: POOL ; band, col, row: I64) : F64 RAISES Unsupported, ValueRange, IndexError

Pixel answers band band's value (0 the first) at column col and row
row, counted from the top left.  A position off the grid raises
IndexError.  A block is decoded into pool the first time one of
its pixels is asked for.

### Sample (VAR r: Raster ; VAR pool: POOL ; band: I64 ; x, y: F64) : F64 RAISES Unsupported, ValueRange, IndexError

Sample answers band band's value at (x, y) in the grid's
coordinates, by rasterio's rule above.
