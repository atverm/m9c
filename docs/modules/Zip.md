# Zip

Zip reads a member of a ZIP archive as a STREAM.

It exists for one file: SOCAT ships its synthesis product as a
9 GB tab-separated table inside a zip, and the ICOS store builder
walks it once.  Nothing may hold the archive and nothing may hold
the member.  That is the same constraint `Delim` is built for, one
layer down.

WHAT IS SUPPORTED, and everything else is refused BY NAME:
  * stored (method 0) and deflated (method 8) members;
  * ZIP64, which is not optional here: a member whose
    UNCOMPRESSED size passes 4 GB carries 0xFFFFFFFF in the
    classic fields and its real size in an extra field, and
    SOCAT's is 9 GB;
  * a single-disk archive.
Encryption, multi-disk archives and every other method are refused.

FORWARD ONLY.  A deflate stream has no index, so there is no seek:
`Read` continues from where the last one stopped, and that is the
whole contract.  It is also all a row cursor needs.

THE INFLATE IS WRITTEN HERE, IN M9 (2026-10-02; the author's decision).
Until then the stream went to zlib through a shim, and so a
program that read a member needed zlib on its own link line: the
compiler supplies the runtime and no other library.  Now a
program that imports Zip links as any program does, on every
platform.  The decoder is RFC 1951's, table-driven.  It is SLOWER
than zlib, measured on a 92 MB table that deflate takes to a
fifth: a member read as a stream at 235 MB/s where zlib gave 500
(0.46), a gzip file with its CRC at 215 MB/s where zlib gave 305
(0.7).  What is left is the price of an index checked at every
byte copied; zlib copies a run with one memcpy.  The CRC-32 is the
RUNTIME's since 2026-10-25 (m9_crc_raw: the architecture's
instructions or slicing-by-eight; the first fast path of the
ledger's list): a gzip file's sum was 15% of its read.

`Close` frees nothing any more: the decoder's window is in the
pool the member lives in and goes with it.  It is kept because
callers call it: it marks the member finished.

### TYPE Archive

opaque; lives in a POOL

### TYPE Member

_(undocumented)_

### EXCEPTION Error

_(undocumented)_

### CONST Stored

_(documented with the group below)_

### CONST Deflated

_(documented with the group below)_

### CONST DefaultBlock

the compressed-side read size

### Open (VAR pool: POOL ; RO path: STR) : PTR Archive IN pool RAISES Error, Io.IOError, ValueRange

Open reads the central directory, nothing else.

### OpenUrl (VAR pool: POOL ; RO url: STR) : PTR Archive IN pool RAISES Error, Io.IOError, ValueRange

OpenUrl is Open of an archive on an HTTP server, read by ranges:
the size from a `bytes=0-0' answer's Content-Range, the end of the
central directory from the last 64 KB, the directory in one range,
and a member, through OpenMember and Read as usual, a block a
request.  So one member of a large archive costs its own bytes and
a few requests, not the archive.  A 3xx is followed, ten at most,
as a download link to a store's object needs.  A server that
answers a range with the whole file, or with another range, is
refused by name: Error, as is a failed request.  (2026-12-05, the
maps port's Koppen-Geiger map, one member of a figshare zip.)

### Count (a: PTR Archive) : I64

_(documented with the group below)_

### NameAt (a: PTR Archive ; i: I64) : STR RAISES IndexError

NameAt answers the member's name as stored.  ZIP names are bytes;
this decodes UTF-8 when the entry's flag bit 11 says so and Latin-1
when it does not, which is what the format actually means and what
python's zipfile does.

### SizeAt (a: PTR Archive ; i: I64) : I64 RAISES IndexError

SizeAt answers the UNCOMPRESSED size.

### MethodAt (a: PTR Archive ; i: I64) : I64 RAISES IndexError

_(documented with the group below)_

### CrcAt (a: PTR Archive ; i: I64) : I64 RAISES IndexError

CrcAt answers the CRC-32 the central directory states for the
member, 0 .. 4294967295 (zipfile's ZipInfo.CRC).  It is read, not
computed: no member is opened (cp-kernel's issue 14, 2026-10-09).
Read checks a member against it as it inflates.

### Find (a: PTR Archive ; RO name: STR) : I64 RAISES ValueRange, IndexError

Find answers the index of that member, or -1.

### OpenMember (VAR pool: POOL ; a: PTR Archive ; i: I64 ; block: I64) : PTR Member IN pool RAISES Error, Io.IOError, ValueRange, IndexError

`block` is the COMPRESSED-side read size; 0 for DefaultBlock.

### Read (VAR m: PTR Member ; VAR dst: SLICE OF BYTE) : I64 RAISES Error, Io.IOError, ValueRange

Read fills `dst` as far as it can, answering how many bytes; 0
means the member is finished.  A short answer is NOT the end
(inflate stops at its own boundaries), so a caller wanting a full
buffer loops until 0.

### Close (VAR m: PTR Member)

_(undocumented)_

### Gunzip (VAR pool: POOL ; RO path: STR) : SLICE OF BYTE RAISES Error, Io.IOError, ValueRange

Gunzip answers the uncompressed bytes of the file at path.

### GunzipBytes (VAR pool: POOL ; RO data: SLICE OF BYTE) : SLICE OF BYTE RAISES Error, ValueRange

GunzipBytes does the same of bytes already held, an HTTP body
sent with Content-Encoding: gzip for one.

### Deflate (VAR pool: POOL ; RO data: SLICE OF BYTE) : SLICE OF BYTE RAISES ValueRange

Deflate answers the bare deflate stream (RFC 1951), no header and
no checksum.

### Compress (VAR pool: POOL ; RO data: SLICE OF BYTE) : SLICE OF BYTE RAISES ValueRange

Compress answers the zlib wrapping (RFC 1950): two bytes of
header, the stream, its Adler-32.  Python's zlib.decompress reads
it; a PNG's image data is this.

### Decompress (VAR pool: POOL ; RO data: SLICE OF BYTE) : SLICE OF BYTE RAISES Error, ValueRange

Decompress unwraps what Compress, or any zlib, wrapped: Python's
zlib.decompress.  It raises Error by name for what does not begin
as zlib, asks for a preset dictionary, is damaged or stops early,
has an Adler-32 its bytes do not bear out, or goes on after it.

### Gzip (VAR pool: POOL ; RO data: SLICE OF BYTE) : SLICE OF BYTE RAISES ValueRange

Gzip answers a gzip file's bytes (RFC 1952): one member, no name,
no time, with its CRC-32 and length.  So the same bytes in give
the same bytes out.  GunzipBytes undoes it.

### Crc32 (RO b: SLICE OF BYTE) : I64

Crc32 answers the CRC-32 of gzip, zip and PNG (zlib.crc32),
0 .. 4294967295.  It is the runtime's fast path (m9_crc_raw) since
2026-10-25, and no longer RAISES: nothing in it can.

### Crc32Update (crc: I64 ; RO b: SLICE OF BYTE) : I64 RAISES ValueRange

Crc32Update answers the CRC-32 carried on over more bytes,
zlib.crc32 (b, crc): Crc32Update (Crc32Update (0, a), b) =
Crc32 (a ++ b), and Crc32Update (0, b) = Crc32 (b).  So a member
read in pieces or a file read with Io.ReadFileAt is summed
without gathering it (cp-kernel's issue 15, 2026-10-09).
`crc' is a finished value, 0 .. 4294967295; anything else is
ValueRange.

### Adler32 (RO b: SLICE OF BYTE) : I64

Adler32 answers the checksum of the zlib wrapping
(zlib.adler32).

### TYPE Writer

opaque; lives in a POOL

### NewWriter (VAR pool: POOL) : PTR Writer IN pool

_(documented with the group below)_

### SetTime (VAR w: PTR Writer ; year, month, day, hour, minute, second: I64) RAISES Error

SetTime sets the time written for every member added AFTER this:
1980..2107, a second rounded down to an even one.  A time outside
that is refused.

### AddBytes (VAR w: PTR Writer ; RO name: STR ; RO data: SLICE OF BYTE ; deflate: BOOL) RAISES Error, ValueRange

AddBytes adds a member: deflated when asked, else stored.  These
are refused by name: an empty name, one already in the archive,
one over 65535 octets of UTF-8, a member or an archive past 4 GB,
a 65536th member.

### AddFile (VAR w: PTR Writer ; RO name: STR ; RO path: STR ; deflate: BOOL) RAISES Error, Io.IOError, ValueRange

AddFile is AddBytes of the file at path.

### Finish (VAR w: PTR Writer) : SLICE OF BYTE RAISES Error, ValueRange

Finish answers the archive's bytes.  The writer may go on adding,
and a second Finish lays out what there is then.

### WriteTo (VAR w: PTR Writer ; RO path: STR) RAISES Error, Io.IOError, ValueRange

WriteTo is Finish, written to path.

runtime/m9rt.c: the CRC-32 raw state carried over n octets, the
architecture's instructions or slicing-by-eight (m9rt.h).  No LINK:
it is in the runtime every program links.  REENTRANT: a pure
function of its arguments once the tables are built, and they are
built under the platform's once.

### CCrc (c: C.SSizeT ; p: C.ConstPtr ; n: C.SSizeT) : C.SSizeT [REENTRANT]

_(undocumented)_
