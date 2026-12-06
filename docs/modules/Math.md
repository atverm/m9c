# Math

Math holds the elementary functions, on F64.

M9 had none of these.  A language whose stated audience is data
science and research infrastructure could not compute a logarithm.
Nobody noticed until a Fortran kernel was transcribed and the
second line of it needed one.

Everything here is libm, declared rather than assumed: each
procedure below names the C symbol it binds, and each is
[REENTRANT] because POSIX says so of these functions.  They read
no global state, and the rounding mode is per-thread.  errno is a
different matter, and Math deals with it by not depending on it.
Where a C function's answer for a bad argument is a NaN and an
errno nobody reads, M9 raises instead.

WHAT IS AND IS NOT CHECKED.  These are the only procedures in the
corpus whose failure is a property of the ARGUMENT rather than of
the machine, so the rule has to be stated once:

  - A domain error RAISES ValueRange.  Log (0.0), Log (-1.0),
    Sqrt (-1.0), Asin (2.0) are refused, because a NaN returned
    into a checked language is a lie that travels: it compares
    false against everything, survives every arithmetic operation,
    and surfaces three procedures later as a ValueRange from a
    conversion that had nothing to do with it.  That is the
    Trunc(NaN) museum piece with the crash moved somewhere else.
  - An overflow to infinity RAISES Overflow.  Exp (1000.0) is not
    an answer.
  - A NaN ARGUMENT raises ValueRange, everywhere, for the same
    reason: it arrived from somewhere that should have raised.
  - Underflow to zero does NOT raise.  It is the correct answer to
    within the type's precision, and a program that cares about
    the difference between 1e-320 and 0.0 has a numerical problem
    this module cannot help with.

The cost of checking is one comparison on a value already in a
register, against a call that takes tens of cycles.  The cost is
to be measured before it is defended, in docs/bench.md if it ever
matters.

NOT HERE, deliberately: F32 versions (convert, or ask for them
when a caller exists); the hyperbolics, erf and the Bessels (no
caller yet -- the port's Fortran erf module is a candidate, and it
carries its own implementation, which is evidence about what
people trust); complex arithmetic (no complex type).

### CONST Pi

_(documented with the group below)_

### CONST E

_(documented with the group below)_

### Abs (x: F64) : F64 RAISES ValueRange

Abs answers |x|.  It raises on NaN, like everything here; it is
the cheapest place in a program to notice one.

### Fabs (x: F64) : F64

Fabs answers |x|, total: NaN passes through, like C fabs and
numpy.abs.  Abs raises on NaN; this is for code where NaN is a
missing value, not an error (the flux processing the ONEFlux
port does).

### AbsI64 (v: I64) : I64

AbsI64 answers |v|.  The one value with no absolute, MIN (I64),
raises Overflow as the negation it is.

### MinI64 (a: I64 ; b: I64) : I64

_(documented with the group below)_

### MaxI64 (a: I64 ; b: I64) : I64

_(documented with the group below)_

### ClampI64 (v: I64 ; lo: I64 ; hi: I64) : I64

ClampI64 holds v to lo .. hi; lo > hi answers lo, as the
composition Max (lo, Min (v, hi)) does.

### Min (a: F64 ; b: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Max (a: F64 ; b: F64) : F64 RAISES ValueRange

a NaN operand raises, as every checked Math procedure does: the
comparison that decides would be silently false

### Clamp (v: F64 ; lo: F64 ; hi: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Sqrt (x: F64) : F64 RAISES ValueRange

domain: x >= 0

### Log (x: F64) : F64 RAISES ValueRange

Log is the natural logarithm; domain: x > 0.  Log (0.0) is
-infinity in C and a raise here: a caller dividing by it gets a
wrong number rather than a diagnosis.

### Log10 (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Log2 (x: F64) : F64 RAISES ValueRange

Log10 and Log2 are the logarithms in the two other bases that
come up, with Log's domain rule: x must be positive.  Zero and
negative RAISE rather than answering -inf and NaN, for the
reason stated on Log above.  A caller dividing by the answer
gets a wrong number instead of a diagnosis.

### Exp (x: F64) : F64 RAISES ValueRange, Overflow

Exp answers e**x.  It overflows above about 709.79; underflow to
zero below about -745 is an answer, not an error.

### Pow (x, y: F64) : F64 RAISES ValueRange, Overflow

Pow answers x**y.  Domain: x >= 0, or y integral.  The C rules
here are a table of fifteen special cases; this refuses the
ones that produce a NaN and passes the rest through.

### Sin (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Cos (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Tan (x: F64) : F64 RAISES ValueRange

Sin, Cos and Tan take a domain of finite x.  They do no range
reduction beyond libm's, so a very large argument answers with
the precision libm has, which is less than the caller probably
imagines.

### Asin (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Acos (x: F64) : F64 RAISES ValueRange

domain: -1 <= x <= 1

### Atan (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Atan2 (y, x: F64) : F64 RAISES ValueRange

Atan2 answers the quadrant-correct angle; Atan2 (0.0, 0.0) is
0.0, as in C.

### Floor (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Ceil (x: F64) : F64 RAISES ValueRange

Floor and Ceil still answer F64: the conversion to an integer is
I64 (x), which is checked and raises ValueRange of its own.  That
makes two steps, both visible, rather than one step that can
surprise.

### Round (x: F64) : F64 RAISES ValueRange

Round answers the nearest integer, a half AWAY from zero:
Round (2.5) = 3.0, Round (-2.5) = -3.0 (C round, Fortran ANINT).
It is not Python's round, which takes a half to the even
neighbour.  It answers F64 like Floor and Ceil; write
I64 (Round (x)) for an integer.

### Trunc (x: F64) : I64 RAISES ValueRange

Trunc rounds toward zero, as an integer: I64 (x) under a name,
Trunc (-2.7) = -2.  It raises ValueRange for a NaN, an infinity
or a value beyond I64 (museum/trunc-nan.m9).  It is the one
rounding answering I64: what the report long named TRUNC, which
no compiler had (2026-10-29).

### Fmod (x, y: F64) : F64 RAISES ValueRange

Fmod answers the remainder of x/y with the sign of x, which is
what Fortran MOD and C fmod both compute.  It is not the
floor-based modulus.  A zero divisor is a domain error and raises
rather than answering NaN.  Fmod was added for a map projection
in the port that reduces a longitude to (-180, 180].

### Hypot (x, y: F64) : F64 RAISES ValueRange, Overflow

Hypot answers sqrt (x*x + y*y) without the intermediate
overflow.

### Atanh (x: F64) : F64 RAISES ValueRange

Atanh answers the inverse hyperbolic tangent.  Its domain is
-1 < x < 1.  At -1 and 1 C answers an infinity, and this raises,
as Log (0.0) does.  The maps port asked for it: the authalic
latitude of an ellipsoid is built on it.

### Log1p (x: F64) : F64 RAISES ValueRange

Log1p answers log (1 + x) without the rounding of 1 + x.  For a
small x, Log (1.0 + x) loses x's digits and Log1p keeps them.
Its domain is x > -1; at -1 it raises, as Log (0.0) does.

### Erf (x: F64) : F64 RAISES ValueRange

_(documented with the group below)_

### Erfc (x: F64) : F64 RAISES ValueRange

Erf and Erfc are the error function and its complement.  They
were deferred for years as "no caller".  The caller arrived with
Stats: the normal CDF is (1 + Erf (x / sqrt 2)) / 2, and every
p-value rests on it.  They are total on the finite line; only a
NaN argument raises.

### IsNaN (x: F64) : BOOL

_(documented with the group below)_

### IsFinite (x: F64) : BOOL

IsNaN and IsFinite are the two predicates that do NOT raise.  A
NaN may legitimately be asked one question: whether a value is a
NaN.  Everything else here refuses it.

### AbsF32 (x: F32) : F32 RAISES ValueRange

_(documented with the group below)_

### FabsF32 (x: F32) : F32

|x|, total: NaN through (fabsf)

### SqrtF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### LogF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### Log10F32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### Log2F32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### ExpF32 (x: F32) : F32 RAISES ValueRange, Overflow

_(undocumented)_

### PowF32 (x, y: F32) : F32 RAISES ValueRange, Overflow

_(undocumented)_

### SinF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### CosF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### TanF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### AsinF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### AcosF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### AtanF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### Atan2F32 (y, x: F32) : F32 RAISES ValueRange

_(undocumented)_

### FloorF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### CeilF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### RoundF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### TruncF32 (x: F32) : I64 RAISES ValueRange

_(undocumented)_

### FmodF32 (x, y: F32) : F32 RAISES ValueRange

_(undocumented)_

### HypotF32 (x, y: F32) : F32 RAISES ValueRange, Overflow

_(undocumented)_

### ErfF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### ErfcF32 (x: F32) : F32 RAISES ValueRange

_(undocumented)_

### IsNaNF32 (x: F32) : BOOL

_(undocumented)_

### IsFiniteF32 (x: F32) : BOOL

_(undocumented)_

cmath binds libm, verbatim.  REENTRANT: these functions keep no
state between calls and the rounding mode is per-thread, which is
a property of the C standard and of POSIX rather than an
assumption made here.  errno is not read: see the domain rules in
Math above.

### CFmod (x: C.Double ; y: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CSqrt (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CLog (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CLog10 (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CLog2 (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CExp (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CPow (x: C.Double ; y: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CSin (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CCos (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CTan (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CAsin (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CAcos (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CAtan (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CAtan2 (y: C.Double ; x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CFloor (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CCeil (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CRound (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CFabs (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CErf (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CErfc (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CAtanh (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CLog1p (x: C.Double) : C.Double [REENTRANT]

_(undocumented)_

### CHypot (x: C.Double ; y: C.Double) : C.Double [REENTRANT]

_(undocumented)_

cmathf binds libm's single-precision half, verbatim, with the same
REENTRANT reasoning as cmath above.  It is separate because sqrtf
is not sqrt narrowed: for a port held bit-identical to a
single-precision Fortran original, the difference is the whole
point.

### CFmodF32 (x: C.Float ; y: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CSqrtF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CLogF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CLog10F32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CLog2F32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CExpF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CPowF32 (x: C.Float ; y: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CSinF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CCosF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CTanF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CAsinF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CAcosF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CAtanF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CAtan2F32 (y: C.Float ; x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CFloorF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CCeilF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CRoundF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CErfF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CErfcF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CFabsF32 (x: C.Float) : C.Float [REENTRANT]

_(undocumented)_

### CHypotF32 (x: C.Float ; y: C.Float) : C.Float [REENTRANT]

_(undocumented)_
