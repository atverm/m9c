# Jpg

Jpg reads a JPEG file into pixels, in M9, with no C library: so a
page (WebAssembly) and a Windows program decode as Linux does.  It
reads the baseline files cameras and NASA's pictures are: sequential
DCT, Huffman coded, 8 bits a sample, one component (grey) or three
(YCbCr), sampling factors from 1 to 4, restart markers.  A
progressive, lossless, arithmetic-coded or 12-bit file is refused
by name.

The pixels are libjpeg-turbo's, byte for byte, as it decodes with
its defaults (Python's PIL among others): its integer IDCT
(jidctint.c, `islow'), its fancy upsampling of the chroma
(jdsample.c: h2v1, h2v2 and h1v2 by the triangle filter, the
edges replicated, the bias alternating), its fixed-point YCbCr to
RGB (jdcolor.c).  Other factors are upsampled by replication, as
libjpeg does them.  runtime/test/jpg.sh holds it to PIL on files PIL
wrote, 4:4:4, 4:2:2, 4:2:0 and grey, many sizes, restart markers,
and on NASA's Blue Marble.  h1v2 (4:4:0) is written to libjpeg-
turbo's code and not held: Pillow writes no such file.

Named Jpg: m9curve's kit has a module Jpeg of its own (libturbojpeg
bound), and a module of this library is found before one beside a
program.

### EXCEPTION Error

_(documented with the group below)_

### Size (RO file: SLICE OF BYTE ; VAR width, height: I64) RAISES Error

the picture's size, from its frame header

### Decode (VAR pool: POOL ; RO file: SLICE OF BYTE ; VAR width, height: I64) : SLICE OF BYTE RAISES Error

the pixels, three bytes each, red, green, blue, rows from the top;
a grey picture's three are the same
