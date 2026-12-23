# Benchmarks: M9 against Rust, C, Object Pascal, Scala and Python

Method fixed before any number was quoted, per the project's house rules.
Every claim here is a measurement on one machine with the versions
recorded below; where a number is not explained, it says so.

Three programs — binary-trees (allocation), fannkuch-redux (integer
checks), mandelbrot (floating point) — and three axes: run time,
build time, and what you have to ship. The languages are here for
reasons rather than for a leaderboard: **Rust** because it is the
safety claim M9 is measured against, **C** because it is M9's own
back end and therefore the floor, **Object Pascal** because it is the
language M9 is a reaction to (the museum's founding bugs are FPC and
gm2 bugs), **Scala** because it is what the colleagues write, and
**Python** because it is what the data actually gets analysed in.

Everything is run by `bench/run.sh` and `bench/mandel.sh`, which diff
every implementation's output against the M9 one before reading a
clock.

## Setup

    machine   WSL2 Ubuntu 24.04, 16 cores (nproc 16)
    gcc       13.3.0            -O2 -std=c11
    clang     18.1.3            -O2 -std=c11
    rustc     1.86.0            -O -C debuginfo=0  (cargo --release)
    fpc       3.2.2             -O2, {$R+}{$Q+} and -dUNCHECKED
    scala     3.8.4 (scala-cli 1.16.0), run on OpenJDK 25
    python    3.12.3, numpy 2.5.2
    protocol  one warm-up run, then best of three, wall clock

Best-of-three rather than mean: the mean measures the scheduler as
much as the program, and the fastest run is the one least polluted by
everything else on the machine. Page cache is warmed first — a
7402ms → 114ms "speedup" earlier in this project was cache warming,
and that lesson is why the warm-up is in the protocol.

All implementations print the same answers and the runner **diffs the
output** before timing anything. A benchmark whose result is not
compared is a benchmark that measures dead-code elimination.

## binary-trees (depth 18)

The flagship comparison, because it is really an allocation benchmark
and because the fast Rust entries do not use `Box` — they import
`typed-arena` or `bumpalo`. The claim under test was that M9's POOL,
a language primitive, would compete with a bolted-on arena crate.

| implementation                       |  time | notes |
|--------------------------------------|------:|-------|
| Rust, `typed-arena` 2.0.2            | 0.29s | the Benchmarks Game shape |
| C, plain bump arena, no zeroing      | 0.53s | `-O3 -march=native`: 0.53s |
| C, m9rt POOL (zeroes every alloc)    | 0.79s | same code, M9's allocator |
| **M9** (POOL + checks + err-slot ABI) | **0.91s** | `-O3 -march=native`: 0.82s |
| Rust, idiomatic `Box`                | 0.86s | one allocation per node |
| Object Pascal, `New`/`Dispose`       | 1.04s | `{$R+}{$Q+}`; `-dUNCHECKED` 1.06s |
| **Scala 3 on OpenJDK 25**            | **0.42s** | second fastest — see below |
| Python 3, tuples                     | 5.9s  | one run; ~7× M9 |

(The last three rows were added later, on the same machine; the M9 and
Rust columns re-measured at 0.86–0.90 and 0.88–0.90 in the same
session, so the table is consistent to about ±0.04s across sittings.)

**The JVM wins this one, and the reason is worth being precise
about.** 0.42s against M9's 0.86s and C's 0.53s bump allocator,
beaten only by `typed-arena`. A generational collector allocates by
bumping a pointer in a nursery — the same trick as M9's POOL and
Rust's arena — and this benchmark is built to make that look good:
the trees die young, so the young generation is swept and almost
nothing is promoted. The work M9 does at frame exit, and Rust does at
`drop`, the JVM mostly never does at all *within the life of the
process*.

That is a real property and not a cheat: for a short-lived batch job
it is free, exactly as measured. What it is not is a general result —
the deferred cost lands on a long-running process as pause time,
which is the thing this benchmark cannot see and which is why the
column is labelled rather than celebrated. It is also 9.2 MB of jar
and a 300 MB runtime, which is the next section.

**The prediction was wrong.** M9 does not beat the arena crate; it
ties idiomatic `Box` Rust and loses 3× to `typed-arena`. Recorded as
measured, because the point of measuring is to be told.

What the decomposition does support, since C runs the same algorithm
with the same allocator:

- **Zeroing costs ~32%** (0.53 → 0.79). M9 pools `memset` every
  allocation because §4.3 promises defined-zero storage; `typed-arena`
  does not zero because Rust's type system forces initialisation
  instead. This is a real trade the language made, visible in a
  number, not an implementation slip.
- **Checks and the err-slot ABI cost ~15%** (0.79 → 0.91). That is
  every checked add in `Check`, plus an `err` argument and an
  `if (err->exc) goto` after every call. For always-on safety this is
  cheap, and it is the number to quote when someone says checks are
  expensive.

**What is NOT explained: C with an equivalent arena is still 1.8×
slower than Rust's (0.53 vs 0.29).** That gap is present in plain C,
so it is not attributable to any M9 safety feature. Two hypotheses
were tested and both failed: it is not the optimisation level (`-O3
-march=native` moved it 0.01s), and it is not a branch on a global in
the allocation path (an earlier version of the C harness had one; the
timing was identical without it — the instrument was suspected, and
cleared, before the language was blamed).

Codegen was the obvious third candidate and it is also out: clang
gives the C bump 0.56s against gcc's 0.54s, and the generated M9
0.89s under both. Same LLVM that compiles rustc's output, same
algorithm, still 1.8x behind. What is left is `typed-arena`'s chunk
growth and rustc's own code shape. Until someone profiles it, the
honest statement is that **1.8× of the M9-to-Rust gap on this
benchmark has nothing to do with M9.**

## fannkuch-redux (n = 11)

Almost nothing but array indexing and integer arithmetic, so it
prices M9's two always-on checks: bounds on every subscript, overflow
on every add. Best of five; run-to-run spread was ±0.02s, so these
digits are real.

| implementation                        |  time | checked? |
|---------------------------------------|------:|----------|
| Rust `-O -C overflow-checks=on`       | 1.24s | bounds + overflow |
| Rust `-O` (**release default**)       | 1.31s | bounds only — integers wrap |
| **M9**, clang -O2                     | **1.58s** | bounds + overflow, always |
| **M9**, gcc -O2                       | **1.87s** | bounds + overflow, always |
| C, clang -O2                          | 1.92s | nothing |
| C, gcc -O2                            | 1.94s | nothing |
| Object Pascal, fpc -O2, `-dUNCHECKED` | 1.67s | nothing — FPC's default |
| Object Pascal, fpc -O2, `{$R+}{$Q+}`  | 3.40s | bounds + overflow |
| Scala 3 on OpenJDK 25                 | 1.68–1.94s | bounds, always; integers wrap |
| Python 3                              | ~44–47s | bounds, always; integers cannot overflow |

Scala lands on C's number with bounds checking it cannot switch off —
the JIT hoists what it can prove and the array accesses here are
provable. Its integers wrap silently, like Rust's release default and
unlike M9's, so it holds half of each contract. The 15% spread across
sittings is JIT variance; the compiled columns move by 2%.

Python is 23× M9 and is the only implementation here that cannot
overflow at all, because its integers grow instead. That is the
safety ceiling of the comparison, and it costs a factor of twenty.

**The Object Pascal pair is the most interesting number in this
document.** Same algorithm, same file, one `-d` apart: checking costs
FPC **104%** — it more than doubles the run time — where it costs M9
3% (measured three ways below) and Rust nothing measurable.

That is not a slight against FPC's code generator; it is what a check
costs when it is a check, emitted as a branch the optimiser meets
late, rather than something the whole pipeline was built around. And
it explains a fact this project started from: FPC ships with `{$R-}`
and `{$Q-}` as the default, because with that price nobody would keep
them on. The museum's founding bugs are the consequence — a language
whose safety costs 2× is a language whose safety is switched off in
production, and then `Trunc(NaN)` takes down a reader.

M9 gives away the switch and pays 3%. Both numbers are on this page,
measured on one machine, an hour apart.

**Turning Rust's overflow checks ON made it faster.** 1.24s checked
against 1.31s unchecked, consistently, five runs each, spread ±0.01s.
The effect is small and is probably code layout rather than anything
principled — but the direction is what matters: on this benchmark
Rust's release default of *silently wrapping integers in production*
buys nothing measurable. That default is the museum's founding bug
shipped as a policy, and the measurement says it is not even bought
with speed.

**The checks are not what costs.** M9 with every check on beats C
with no checks at all, on the same algorithm, under either compiler.
Whatever separates M9 from Rust here, it is not the checking.

Three hypotheses about the C baseline were tested and all three were
wrong, which is recorded because the wrong guesses are the evidence
that the number is not an artefact: it was not a branch on a global
in the allocation path (binary-trees), not `int` indices mixing with
`int64` arrays, and not the checksum out-pointer aliasing the arrays.
The C floor here is simply where gcc and clang both land.

**Compiler choice is worth 16% here and is free.** M9 emits C11, so
the user picks: clang builds the generated Fannkuch 16% faster than
gcc (1.58 vs 1.87) while giving the hand-written C nothing. `-flto`
changed nothing either way. It does not generalise -- on binary-trees
clang is worth nothing at all (0.89s under both) -- so the honest
form of the advice is "try both, they differ per program", not
"clang is faster".

### What the checks actually cost: 3%

The hypothesis above — that the per-iteration `if (err->exc)` guard
aliases the arrays and blocks vectorisation — was **tested and is
wrong**, which is why it is worth writing down. Two variants were
produced by editing the generated C directly, so exactly one thing
changed at a time:

| variant                                    |  time |
|--------------------------------------------|------:|
| M9 as generated                            | 1.86s |
| A: every `if (err->exc) goto` removed      | 1.89s |
| B: every bounds check removed (`m9_at` → `[]`) | 1.81s |

Removing the guards made it **slower**. Removing every bounds check
in the program — all of them, verified by `grep -c m9_at` reaching
zero — bought 3%, which is inside the spread between compilers.

So on the benchmark chosen specifically to punish always-on checking,
**the checking costs about 3%**. That is the number this project
exists to be able to quote, and it is now measured three ways: M9
against itself with the checks stripped out, M9 against C with no
checks, and Rust against itself with `overflow-checks` toggled.

The remaining distance to Rust (1.24 vs 1.58 under clang) is
therefore **not** a safety cost. It is a difference between generated
C and rustc's output, both going through LLVM, and it is unexplained.
Four hypotheses have now been tested and rejected — allocation-path
branch, index type mixing, out-pointer aliasing, and the err guard.
The next honest step is a profiler, not another guess.

## mandelbrot (N = 4000)

The third benchmark, and the one that prices what the programs this
language is actually for spend their time on: **floating point**.
binary-trees prices allocation and fannkuch prices integer checks;
neither touches an F64. The inner loop here is six multiplies and
three adds on doubles, with no subscript to check and nothing to
allocate.

**The prediction, written before the first run: parity.** Same
arithmetic, same back end, nothing for M9's safety story to charge
for. Predicting a benchmark is not a reason to skip it — if the
prediction fails the reason is interesting, and if it holds, it holds
against five other languages at once.

`bench/mandel.sh` builds eight programs from six languages, **diffs
every output against the M9 one**, and only then reads a clock.

| implementation                  |  time | notes |
|---------------------------------|------:|-------|
| **M9**, gcc -O2 (all checks)    | **0.73s** | clang: 0.76s |
| C, gcc -O2                      | 0.73s | clang: 0.75s |
| Rust, `-O`                      | 0.75s | |
| Scala 3 on OpenJDK 25           | 0.93s | 0.81s of it compute; the rest is starting a JVM |
| Object Pascal, fpc -O2 `{$R+}{$Q+}` | 2.26s | `-dUNCHECKED` 2.18s |
| Python + numpy                  | 3.5–4.0s | does ~2× the arithmetic; see below |
| Python 3, pure                  | ~36–42s | measured 0.36–0.42s at N=400, scaled by N² |

The compiled rows repeated to ±0.03s across two sittings; the two
Python rows moved 13%, which is why they are given as ranges. The
same machine, the same minute, an interpreter.

**The prediction held, and tightly**: M9 and C are the same number to
the hundredth, and Rust is one hundredth behind. On this workload the
checked language costs nothing at all, because there is nothing here
to check — which is the honest form of the claim. M9 is not fast; the
arithmetic is fast, and M9 gets out of its way.

Around that centre, four results worth stating:

- **Scala is genuinely close.** 0.81s of compute against C's 0.73s,
  from a JIT, on the first and only run of the program. The 0.12s
  that separates its wall clock from its compute time is JVM startup,
  and it is a fixed cost: irrelevant to a service, decisive to a
  command-line tool run in a loop.
- **numpy is 4.8× slower than C here, and that is not numpy's
  fault.** The array formulation cannot break out of the escape loop
  per pixel, so it runs all 50 iterations for every pixel and masks;
  it does roughly twice the arithmetic and still beats pure CPython
  by a factor of ten. It is the right tool for this shape of problem
  and this is what the shape costs.
- **Pure CPython is ~50× M9**, extrapolated by N² from a size it can
  finish in under a second. Extrapolated, and labelled as such.
- **Object Pascal is 3× off the pack** and it is not the checks
  (8 hundredths) and not the optimisation level (`-O2` 2.19s, `-O3`
  2.15s, `-O4` 2.16s, all with checks off). Not investigated further:
  this document is about what the languages cost, and "fpc's code
  generator is 3× behind gcc on an FP loop" is a fact about fpc.

### What the diff caught: the museum's founding bug, live

The Object Pascal column **disagreed on two pixels out of 40,000** the
first time it ran. Not a crash, not a wrong answer anyone would
notice — two boundary pixels in a 5 KB bitmap.

The cause, measured rather than guessed:

    2.0 * zr * zi + 0.1     FPC, untyped constants   -0.32000000000000003997
    2.0 * zr * zi + 0.1     C, doubles               -0.32000000000000006217

An untyped real constant in FPC has type `Extended`, and
`SizeOf(Extended)` is **10** on x86-64. Mixing one into a `Double`
expression evaluates the whole expression in x87 80-bit and rounds
once at the end. Declaring the constants `: Double` makes FPC agree
with the other five, byte for byte, and that is how `mandel.pas` is
written — with the measurement in a comment, because the next person
to "simplify" those typed constants will reintroduce it.

**That is museum piece #1 (`longreal-stride`: gm2's `LONGREAL` was
x87 long double over 8-byte wire doubles), appearing unprompted, in a
different compiler, in a benchmark written for another purpose
entirely.** M9 has `F64` and no wider type to promote into. This is
what exact-width types are for, and it took a cross-language byte
comparison rather than a code review to show it — which is the house
rule about differential testing, demonstrated on itself.

### Julia (added 2026-10-07, measured on the MacBook)

The author: "do the mandelbrot benchmark in Julia".  `bench/mandel.jl` is
the same scalar loop (no `@simd`, no threads, no StaticArrays), its
output diffed against the M9 bitmap at N=200 and N=4000 before the
clock.  Another machine than the table above, so M9 and C are
repeated beside it rather than compared across:

    machine   MacBook, Apple M4, macOS 26; gcc 16.2.0 -O2; Julia 1.13.1
    protocol  as above: one warm-up, best of three, wall clock

| implementation                  |  time | notes |
|---------------------------------|------:|-------|
| **M9**, gcc -O2 (all checks)    | **0.53s** | |
| C, gcc -O2                      | 0.53s | |
| Julia 1.13.1                    | 0.62s | 0.525s of it the loop, by the program's own clock (0.53s on a second run); `julia -e ''` alone 0.05s, the rest compiling the file's methods; `-O3` 0.63s, `--check-bounds=no` 0.53s compute |
| Scala 3.9.0 on OpenJDK 27        | 0.53s | 0.472s of it the loop; `java -version` alone 0.02s; scala-cli 1.17.1 `--assembly`, a 9.8 MB jar |
| C, gcc -O3                      | 0.38s | **and a different bitmap**: see below |
| Python 3.14.7 + numpy 2.5.3     | 2.50s | Python 3.13.15: 2.51s; both through `uv run --with numpy` |
| Python 3.14.7, pure             | ~17.6s | 4.41s measured at N=2000 and scaled by N²; 1.11s at N=1000 and 0.19s at N=400 agree with the square within 7%; 3.13.15 the same to the hundredth |

Parity of the loop itself, as for the others: Julia's compute time is
M9's whole run to within the clock, which is what a JIT handing the
same six multiplies and three adds to the same CPU should give.  What
Julia pays is the 0.1s before the loop -- startup and compilation,
paid once per process, as the JVM's is.  Same reading as for Scala:
nothing for a service, everything for a command run in a loop.

The author: "and mandelbrot in python on this machine?  uv has a newer
python".  The same ratios as on WSL with 3.12: numpy at 4.7x M9 (4.8x
there), pure CPython at 33x (about 50x there -- the M4 and 3.14 both
help the interpreter more than they help the compiled loop, which was
already at the arithmetic's speed).  3.13 and 3.14 are the same
number; the system 3.9 has no numpy and was not run.

The author: "and scala?"  Scala's loop at 0.47s is FASTER than gcc -O2's
0.53s here, and the bitmap is the same byte for byte (the JVM does
not fuse a multiply and an add on its own).  Found while placing it:
**gcc 16 at `-O3` on arm64 gives a different bitmap** -- one pixel of
five thousand at N=200, one byte of two million at N=4000 -- and runs
the loop in 0.38s; `-O2 -march=native` and `-O2 -ffp-contract=fast`
give the same other bitmap at the same speed, and `-O3
-ffp-contract=off` gives M9's bitmap at 0.53s.  So the difference IS
the fused multiply-add, which the M4 has and baseline x86-64 does
not, and which gcc contracts at -O3 even under `-std=c11`.  The
price of `-ffp-contract=off`, which m9c supplies so that a program
answers the same on every machine (CLAUDE.md, decision of
2026-10-05; "the speed cost on arm64 is NOT measured" until now): 28%
on this loop on arm64, 0.53s against 0.38s; nothing on x86-64, where
the objects were measured identical.  The reproducible answer is the
one M9 chose; this is what it costs where it costs anything.

## Reading a CSV: 207 MB of ICOS FLUXNET

The file is real work rather than a benchmark: ICOS half-hourly
ecosystem data for Hyltemossa, 244 columns by 140,256 rows, 34.2
million fields, `-9999` for missing. The comparison is against
polars, which is the fastest CSV reader in common use and is written
in Rust.

**Both sides are given the schema.** Not as a courtesy to polars --
with its default inference this file does not read at all:

    ComputeError: could not parse `-2.03` as dtype `i64`
    at column 'G_F_MDS' (column number 76)

Hundreds of FLUXNET columns are `-9999` for their first thousands of
rows, so polars types them `i64` from its 100-row sample and then
fails 125 KB in. `Csv.m9` cannot make that mistake because it has no
inference: the caller states each column's kind, which is the same
answer arrived at from the other direction.

Float32 throughout, both sides. Best of three, warm.

| reader | time | threads |
|---|---:|---:|
| polars `read_csv` | 0.14s | 16 |
| **M9 `Csv.m9`** | **0.70s** | **1** |
| polars `read_csv` | 0.67s | 1 |
| pandas `read_csv` | 3.47s | 1 |

**Single-threaded, M9 and polars are the same speed** -- 0.70s against
0.67s, a 4% difference on a file that takes two thirds of a second.
With sixteen cores polars is 5x faster, and M9 cannot answer that
today: the language has no threads (`THREAD` parses and is checked,
and the generator emits nothing for it). That is the honest shape of
the result and it will not change until the runtime grows threads.

The 0.70s splits as 0.11s to read the file and count its rows, and
0.59s to parse. Three passes over the bytes, where polars makes about
one and a half: count the newlines, find the delimiters, parse the
fields. Every one of those byte reads is bounds-checked, and the
count pass exists because 244 columns have to be allocated at the
right size before the parse.

### The fast path is exact, and proved so

Parsing started at 1.48s with `strtof` per field. A fast path for
`[-]ddd[.ddd]` with at most 7 significant digits and at most 10 after
the point took it to 0.59s, 2.3x, and covers 98.8% of this file.

It is not an approximation. Under those bounds the mantissa is below
2^24 and 10^k is exact (10^10 = 2^10 * 5^10, and 5^10 = 9,765,625
fits in the 24-bit significand), so both operands of the division are
exactly representable in F32 and IEEE 754 rounds the quotient once,
correctly. That is the value `strtof` answers, not a value near it.

The argument is not what makes it true, though -- the driver is. It
compares **all 34.2 million parsed fields against `strtof` on the
same bytes**, bit for bit, on every run. The fast path is a claim
that gets tested 34 million times rather than reasoned about once.

## Build time

One file, from clean, on the same machine. This is the axis nobody
puts in a benchmark table and everybody feels every day.

| toolchain                     | mandelbrot | notes |
|-------------------------------|-----------:|-------|
| Object Pascal (`fpc -O2`)     | 0.09s | compiler and linker |
| C (`gcc -O2`)                 | 0.15s | |
| Rust (`rustc -O`)             | 0.38s | single file, no cargo, no crates |
| **M9** (`m9c` + `gcc -O2`)    | **0.45s** | **m9c 0.03s** + cc 0.42s |
| Scala (`scala-cli package`)   | 3.86s | warm cache; the first ever run downloads a compiler and a JVM |

**m9c checks and generates in 0.03s** — lexing, parsing, the whole
semantic pass including RAISES accounting and ownership, then C11 out.
The other 93% of M9's build is the C compiler, which is a cost M9
chose deliberately when it picked C11 as its back end and which buys
gcc's and clang's optimisers for nothing.

**`m9c` passes `-flto` as well as `-O2` since 2026-08-23**, and it is
worth more than either number here suggests. An M9 program is many
translation units *by construction* — one per module, plus the
runtime — and every call that costs anything crosses one of those
boundaries: a checked conversion's raise path, `Math.Pow`'s domain
test, every module procedure. Without LTO the checks are paid at a
call. On a production atmospheric transport model's kernel it is
worth 36% (0.0135s → 0.0086s, which is *faster* than the gfortran
original), costs 2% of build time (`m9c` itself, 5.51s → 5.63s) and
gives back 7% of the binary. The short version is that LTO on a
*callee* alone buys nothing, because inlining happens in the caller's
IR.

Scala's 3.86s is warm: with a cold cache it was 29.5s, almost all of
it downloading a compiler and a second JVM. Stated separately because
one is a property of the toolchain and the other is a property of the
afternoon.

## Binary size, stripped

Two programs, six languages, `strip`ped, dynamic unless stated.
Re-measured today, so the M9 rows include everything Io and DynStr
have grown since the first sitting.

| implementation             | mandelbrot | binary-trees | needs |
|----------------------------|-----------:|-------------:|-------|
| C                          |     14,472 |   18,648 (*) | libc |
| **M9**                     | **26,840** |   **26,840** | libc |
| Rust (`Box` / `typed-arena`)|   381,696 |      373,504 | libc |
| Object Pascal (fpc)        |    513,056 |      513,872 | libc |
| Scala 3, assembly jar      |  9,184,888 |            — | a JVM (~300 MB) |
| Python source              |      1,315 |            — | CPython (~30 MB) |

(*) the C binary-trees links `m9rt.c` for its pool mode, so it carries
the runtime too; the mandelbrot C is plain C and is the honest floor.

M9 carries about 12 KB over plain C — that is the whole runtime:
pools, checked arithmetic, slices, the exception slot, the err-slot
ABI. Against Rust it is **14× smaller**, against Object Pascal 19×,
and against the JVM deliverable it is not a comparison so much as a
change of subject: the jar alone is 342× the M9 executable and it
does not run without a virtual machine that is ten thousand times
larger again.

M9's static build (measured earlier, `-static`) was 718,864 bytes
against Rust's 1,340,616 — 1.9×, a much smaller margin than the
dynamic one, because a static link drags in the same libc for both.
This is the one axis where the result is not close, and it is the
axis Rust hedges on in its own documentation.

## The same programs on Apple silicon (2026-09-30)

The three programs again, unchanged, on a MacBook with an **Apple M5
Pro** (6 performance + 12 efficiency cores, macOS 26.5.1), the day
after the macOS port landed.  Same protocol: every output diffed
against the M9 one, one warm-up, best of three.  `gcc` here is
Homebrew's gcc 16.2 — the compiler the macOS install drives — and
`clang` is Apple's 21; rustc 1.98.1, fpc 3.2.2, Scala 3.9 on OpenJDK
27, Python 3.13 with numpy 2.5.3.  The laptop column is the x86 table
above.

    machine   Apple M5 Pro, macOS 26.5.1 (arm64)
    gcc       16.2.0 (Homebrew)   -O2 -std=c11
    clang     Apple 21            -O2 -std=c11 -ffp-contract=off (see below)
    rustc     1.98.1              -O -C debuginfo=0
    fpc       3.2.2               -O2, {$R+}{$Q+} and -dUNCHECKED
    scala     3.9.0 (scala-cli 1.17.1), OpenJDK 27
    python    3.13.15, numpy 2.5.3

**binary-trees, depth 18**

| implementation                       | M5 Pro | x86 laptop |
|--------------------------------------|-------:|-----------:|
| Rust, `typed-arena`                  | 0.13s  | 0.29s |
| C, plain bump arena, no zeroing      | 0.14s  | 0.53s |
| C, m9rt POOL (zeroes every alloc)    | 0.24s  | 0.79s |
| Scala 3, JVM                         | 0.30s  | 0.42s |
| **M9** (POOL + checks + err-slot ABI) | **0.41s** | 0.91s |
| Object Pascal, `New`/`Dispose`       | 0.71s  | 1.04s |
| Rust, idiomatic `Box`                | 0.99s  | 0.86s |
| Python 3, tuples                     | 3.06s  | 5.9s |

M9 is 2.2× faster than on the laptop and every row but one moved
with it; `Box` Rust is the row that got *slower*, and lands 2.4×
behind M9 here.  What did not carry over is the decomposition: on x86
the checks and the err-slot ABI cost 15% over the C pool (0.79 →
0.91), on the M5 Pro they cost 70% (0.24 → 0.41).  The zeroing is
the same 70% either way (0.14 → 0.24 against 0.53 → 0.79).  Not
explained; a profile is owed, the same one the fannkuch gap has been
owed.

**fannkuch-redux, n = 11**

| implementation                        | M5 Pro | x86 laptop | checked? |
|---------------------------------------|-------:|-----------:|----------|
| Rust `-O -C overflow-checks=on`       | 1.19s  | 1.24s | bounds + overflow |
| Rust `-O` (release default)           | 1.21s  | 1.31s | bounds only |
| **M9**, clang -O2                     | **1.30s** | 1.58s | bounds + overflow, always |
| Object Pascal, fpc -O2 `-dUNCHECKED`  | 1.34s  | 1.67s | nothing |
| Scala 3, JVM                          | 1.37s  | — | bounds; ints wrap |
| C, gcc -O2                            | 1.52s  | 1.94s | nothing |
| **M9**, gcc -O2                       | **1.63s** | 1.87s | bounds + overflow, always |
| Object Pascal, fpc -O2 `{$R+}{$Q+}`   | 3.04s  | 3.40s | bounds + overflow |
| Python 3                              | 29.6s  | — | |

The checks cost M9 7% over unchecked C under gcc (1.52 → 1.63), and
Apple's clang is the better C compiler for this loop by enough that
checked M9 under clang beats unchecked C under gcc.  fpc's checks
still cost it 2.3×, the number this language exists to refute.

**mandelbrot, N = 4000**

| implementation                  | M5 Pro | x86 laptop |
|---------------------------------|-------:|-----------:|
| **M9**, gcc -O2 (all checks)    | **0.49s** | 0.73s |
| **M9**, clang -O2               | 0.50s  | 0.76s |
| C, gcc -O2                      | 0.49s  | 0.73s |
| C, clang -O2                    | 0.50s  | 0.75s |
| Rust, `-O`                      | 0.49s  | 0.75s |
| Scala 3 on OpenJDK 27           | 0.49s (0.44s compute) | 0.93s |
| Object Pascal, fpc -O2, either  | 1.77s  | 2.26s |
| Python + numpy                  | 2.34s  | 3.5–4.0s |
| Python 3, pure                  | 18s, scaled from 0.18s at N=400 | ~36–42s |

Parity again, to the hundredth, five natives and the JVM's compute
time in one row; fpc 3.6× off the pack, as before.

**Three things the run found, none of them about the M5.**

- **The diff caught clang fusing multiply-adds.**  At the comparison
  size the two clang-built mandelbrots diverged from every other
  implementation and the script refused to time anything, as it
  should.  On arm64 clang contracts `a*b+c` into an FMA by default
  (`-ffp-contract=on`) and the rounding of the boundary pixels
  changes; gcc does not, because `-std=c11` puts it in ISO mode where
  its default is `off`.  With `-ffp-contract=off` on the clang lines
  all nine bitmaps are the same bytes, and that is what the table
  measures.  x86 never showed it: no FMA without `-march`.  The
  museum's founding bug in another coat — an arithmetic that depends
  on which compiler flag you did not set.
- **`bench/bintrees_c.c` no longer compiled**: it declared its error
  slot as `m9_err`, the type the runtime renamed `m9_state`.  Fixed
  with this section; the C baseline had been un-runnable since the
  rename, unnoticed because no gate builds it.
- **The runners were GNU-only** (`/usr/bin/time -f`, `stat -c`,
  `~/.cargo/bin`); on the Mac they ran as patched copies.  Since
  2026-11-14 they find Homebrew's GNU `time` and the installed rustc
  themselves; GNU `stat` is expected first on PATH.

## The MacBook again, with 0.28.0 (2026-11-15)

The same programs seven weeks and six releases later, on the same
Apple M5 Pro, at night, load average 2.3 to 4.6 (other sessions' idle
editors; the load before each step is in the run's log).  m9c 0.28.0
in development, Homebrew gcc 16.2, Apple clang 21, rustc 1.98.1, fpc
3.2.2, Scala 3.9.0 on OpenJDK 27, Python 3.13.15 with numpy 2.5.4,
Julia 1.13.1.  Same protocol; the runners now run on macOS as they
are.

**The machine is about 9 per cent slower than on 2026-09-30**: every
row that has nothing to do with M9 says so (C, Rust, Scala, Pascal).
So the ratios are what to read.

**binary-trees, depth 18**

| implementation | now | 2026-09-30 |
|---|---:|---:|
| Rust, `typed-arena` | 0.15s | 0.13s |
| C, plain bump arena | 0.16s | 0.14s |
| C, m9rt POOL | 0.27s | 0.24s |
| Scala 3, JVM | 0.33s | 0.30s |
| **M9** | **0.36s** | 0.41s |
| Object Pascal | 0.78s | 0.71s |
| Rust, `Box` | 1.08s | 0.99s |

M9 is the one row that got faster in seconds.  Over the C pool it
paid 70 per cent then and pays 33 per cent now.  The frame arena that
frees an empty frame without a call (0.14.0) and the statement release
(0.23.0) are the likely causes; neither was measured apart.

**fannkuch-redux, n = 11**

| implementation | now | 2026-09-30 |
|---|---:|---:|
| Rust, overflow checks on | 1.33s | 1.19s |
| Rust, release default | 1.35s | 1.21s |
| **M9**, clang | **1.47s** | 1.30s |
| Object Pascal, unchecked | 1.49s | 1.34s |
| Scala 3, JVM | 1.50s | 1.37s |
| **M9**, gcc | **1.66s** | 1.63s |
| C, gcc, no checks | 1.69s | 1.52s |
| Object Pascal, checked | 3.40s | 3.04s |

M9 with every check, under gcc, now runs as fast as C without any
under gcc.  It was 7 per cent behind.

**mandelbrot, N = 4000**: M9 0.53s under gcc and 0.54s under clang, C
the same, Rust 0.53s, Scala 0.55s (0.48s of it compute), Julia 0.64s
(0.54s compute), Object Pascal 1.98s, numpy 2.57s.  Parity, as it
was.

**Reading the 207 MB CSV**

| reader | time | threads |
|---|---:|---:|
| polars 2.1.0 | 0.05s | 18 |
| polars 2.1.0 | 0.46s | 1 |
| **M9 `Csv`** | **0.57s** (and 0.08s for the header and the row count) | 1 |
| pandas 3.1.1 | 1.75s | 1 |

Five runs of the M9 reader: 0.57 to 0.62s, all 47 checks passing.
On this machine the reader is 1.2 times polars on one thread, and
1.4 times with the header pass.  The table further up, from the x86
laptop, has the two at parity; a Linux container in October had M9
at twice polars.  Three machines, three ratios, not explained.  The
reader has no threads; that is the larger gap.

**The zarr sum, both from a filesystem store**

| reader | time |
|---|---:|
| Rust `zarrs` 0.17.1 | 0.05s |
| **M9 `ZarrStore`** | **0.11s** |

Both give n = 15800721 and the same sum.  The section above compared
M9 over HTTP with Rust on the filesystem.  ZarrStore reads a local
store since 0.14.0, so this is the like-for-like figure: 2.2 times.

**Whole-project rebuild**, the compiler from a copy of `corpus/`,
load about 4, two runs, milliseconds:

| step | run 1 | run 2 | 2026-10-25 |
|---|---:|---:|---:|
| cold | 40,689 | 40,302 | 26,277 |
| nothing changed | 7,634 | 7,657 | 5,211 |
| a line added to Text.m9 | 39,494 | 39,605 | 26,578 |
| a line added to M9c.m9 | 7,637 | 7,652 | 5,276 |

The corpus is larger than it was (118 modules) and the machine was
busier, and the two were not separated.  The floor is still the link:
7.6 s for a rebuild that does no work.

**Two numbers in the runner's own tables that mean less than they
say.**  The one-file build of mandelbrot shows M9 at 2.60s and
325 KB.  `Mandel.m9` imports Fmt and Text since 0.26.0, and the
runner compiles their generated C by hand, without the link-time
optimisation `m9c` gives.  They are the runner's cost, not m9c's.

## The MacBook again, with 0.31.0 (2026-12-17)

The same programs on the same Apple M5 Pro, the evening 0.31.0 was
published, load average 1.2 to 2.2.  m9c 0.31.0 (the release commit
6aef4f92), Homebrew gcc 16.2, Apple clang 21, rustc 1.98.1, fpc
3.2.2, Scala 3.9.0 on OpenJDK 27, Python 3.15.2 with numpy 2.5.5,
Julia 1.13.1.  Same protocol, the same two runners; every output was
diffed before any clock was read.

**Every row is 8 to 12 per cent faster than on 2026-11-15**, C, Rust,
Scala and Pascal included, whose code did not change: the machine was
quieter.  So again the ratios are what to read.

| program | M9 | C | M9 / C | M9 / C, 0.28.0 |
|---|---:|---:|---:|---:|
| binary-trees, depth 18 (C on m9rt's pool) | 0.32s | 0.23s | 1.39 | 1.33 |
| fannkuch-redux, n = 11, gcc | 1.50s | 1.51s | 0.99 | 0.98 |
| mandelbrot, N = 4000, gcc | 0.48s | 0.49s | 0.98 | 1.00 |

0.31.0 performs as 0.28.0 did.  Its large change is the memory
checker, which decides what is accepted and not the C made for an
accepted program.  The binary-trees ratio moved by 4 per cent, within
what one evening's runs scatter by; it was not measured apart.

The other rows, for the record: binary-trees Rust `Box` 0.99s, Scala
0.30s, Object Pascal 0.71s; fannkuch M9 under clang 1.31s, Rust 1.20s
(1.19s with overflow checks), Scala 1.38s, Object Pascal 1.33s
unchecked and 3.08s checked; mandelbrot M9 under clang 0.50s, Rust
0.49s, Scala 0.51s (0.445s compute), Julia 0.58s (0.498s compute),
numpy 2.36s, Object Pascal 1.78s.  The `typed-arena` Rust column is
missing: its cargo build aborted, and the runner skips it.

Two things the runners needed that they did not say.  `M9LIBRARY`
must name the tree's `corpus`; without it the build stops at once.
And Homebrew's OpenJDK 27 is not where `/usr/bin/java` looks: the
Scala rows need `JAVA_HOME` set to it, and without them mandel.sh
refuses to time anything, since one implementation failed to run.

## What a bounds check costs in a tight loop, and a claimed FOR (2026-11-15)

"About 3 per cent" is fannkuch's figure, and a fair one for a program
without tight index loops.  A loop that does nothing but index pays
more.  The kernel here is a ported model's LU factorisation: 20,000
dense systems of order 87, a transcription of reference LAPACK, the
same answer to the last digit in every row.  Its inner loop does
three accesses on a grid of two axes for two loads and a store.  Best
of five.

| build | gcc 16.2 | Apple clang 21 |
|---|---:|---:|
| M9 0.27.1 as released | 2.69 to 2.81s | |
| the accessors inlined whatever the caller (0.28.0) | 2.36s | 2.95s |
| and a claim on each of the two innermost loops | 1.89s | |
| the claims on the outer loops instead | 1.85s | 1.65s |
| every check removed (a measurement on a copy of the runtime) | 1.73s | |
| the Fortran, gfortran -O2 (the port's figure, another run) | 1.75s | |

- **The accessors were not inlined.**  As `static inline` they were
  gcc's to place, and in a large procedure it kept them as functions.
  Forcing them inline is 15 to 18 per cent of this kernel and nothing
  on fannkuch or binary-trees, whose callers are small.
- **Holding the grid's descriptor in locals gained nothing** (2.24 to
  2.35s by hand): with the accessor inlined the compiler keeps it in
  registers.  The runtime's comment that says the reloads were the
  cost was written before the inlining.
- **The checks themselves are the rest: 24 per cent.**
- **A claimed FOR takes most of it back.**  `FOR [INRANGE ok] j := lo
  TO hi DO` runs the body unchecked when `ok`, a BOOL computed before
  the loop, is TRUE, and as any FOR when it is FALSE.  Two claims and
  two booleans bring the kernel from 35 per cent behind the Fortran
  to 6 per cent.  A claim on an outer loop covers the accesses
  between the loops, which is why it does better.
- **Under Apple clang the spread is wider**: 2.95s without claims,
  1.65s with them, faster than gcc with them and than the Fortran.

The reference Fortran was not rebuilt here (its link wants a LAPACK
auxiliary this machine's copy lacks), so its row is the port's own
measurement on the same machine.

## gcc against clang as M9's C compiler (2026-11-15)

m9c drives gcc by default.  The same programs built through `m9c
--make` with `CC=clang`:

| program | gcc 16.2 | Apple clang 21 |
|---|---:|---:|
| fannkuch-redux, n = 11 | 1.62s | 1.44s |
| binary-trees, depth 18 | 0.33s | 0.41s |
| mandelbrot, N = 4000 | 0.53s | 0.54s |
| LU kernel, no claims | 2.36s | 2.95s |
| LU kernel, claimed | 1.85s | 1.65s |

Neither wins.  clang is 11 per cent faster on fannkuch and on the
claimed kernel, gcc 20 per cent faster on binary-trees and on the
unclaimed kernel.  m9c gives gcc `--param max-inline-insns-auto=200`,
which clang does not take; the unclaimed kernel, where the checked
accessors and their callers must be inlined, is where that shows.
gcc stays the default.  A program that is mostly claimed loops or
integer loops may be worth building both ways.

## The CSV read on threads (2026-11-15)

`Csv` reads on several threads when the caller sets `opt.threads`
(0.28.0).  The 207 MB file again, same MacBook (6 fast cores, 12 slow
ones), all 242 measurement columns as F32 and two stamps:

| reader | threads | time |
|---|---:|---:|
| polars 2.1.0 | 18 | 0.05s |
| **M9 `Csv`**, parse | 18 | **0.05s** (and 0.03s for the read, the header and the row count) |
| M9 `Csv`, parse | 6 | 0.11s |
| polars 2.1.0 | 1 | 0.46s |
| M9 `Csv`, parse | 1 | 0.60s (and 0.10s) |

Every one of the 34.2 million fields equals strtof on the same bytes,
bit for bit, at every count.  The first threaded run stopped at 0.14s
however many threads it had: macOS's strtof takes a lock at every
call, and the one field in a hundred that goes to it was enough.
`docs/csv-threads-plan.md` has the table by thread count and what
was done about it.

## A script's first run, with the library shipped compiled (2026-11-15)

From 0.28.0 the Debian package carries the library's modules compiled
(`docs/run-cache-plan.md`).  In the Docker image built from it, on a
32-core Linux machine under load, each from an empty user cache:

| script | the package's cache | none |
|---|---:|---:|
| two modules, `--run` | **0.11s** | 1.71s |
| twelve modules, `--run` | **0.25s** | 12.4s |
| twelve modules, `--cell` (a notebook's first cell) | **2.08s** | 13.5s |

A second run is 0.03 to 0.13s either way.

## tcc for `m9c --run`: tried, and not taken (2026-11-15)

The idea was that a script's first run is almost all C compile time,
and tcc compiles C many times faster than gcc.  Tried on Ubuntu 26.04
on arm64 (a virtual machine on the MacBook, six cores), m9c 0.27.1,
gcc 15, tcc 0.9.27.  Homebrew has no tcc for Apple silicon.

| a script that prints one line | time |
|---|---:|
| the first script on the machine, nothing cached | 1.3 to 1.5s |
| any new script after that | 0.06s |
| a script that has run before | 0.009s |

- **The 1.5 s is the library, not the script.**  With nothing cached,
  `m9c --run` compiles the modules the script imports: DynStr 0.27s,
  Io 0.34s, Fmt 0.61s under gcc -O2.  It does so once for a compiler
  and an m9c.  After that a new script is one compiler call that
  compiles its C and links: 0.05s.
- **tcc compiles the script's own C in 5 ms, gcc in 20 to 35 ms.**
  That is all it would save on every run but the first.
- **tcc does not build the library or the runtime as they are.**  It
  has no `-iquote`, no `__builtin_add_overflow` and its two siblings,
  no `__auto_type` and no atomic builtins.  The script's own C linked
  only with three functions written for the trial.
- **gcc -O0 builds the three modules in 0.04, 0.05 and 0.10s.**  A
  cold start three to four times faster, and a library that runs
  slowly from then on.

So a second C compiler is not the answer.  What would remove the
1.5 s is a package that ships the library's modules compiled, or
fills the module cache when it is installed.  Not built.

## Not yet measured

Stated so the gaps are not mistaken for results:

- **a profile of the fannkuch M9-vs-Rust gap** — four hypotheses
  tested and rejected; a profiler is the next step, not a fifth
  guess. Explicitly deferred, not forgotten.
- **why fpc is 3× behind on mandelbrot** — not the checks, not the
  optimisation level; beyond that, a fact about fpc rather than about
  M9, and out of scope here.
- ~~**n-body** — floating point, expected parity~~ — mandelbrot
  answered this: parity to the hundredth against C and Rust.
- **whole-project rebuild time** — m9c + gcc over the 23-module
  corpus against `cargo build --release` on something comparable.
  The single-file figure above is not that.
- **LOC and `unsafe`/UNSAFE counts** alongside the zarr comparison.

Where Rust legitimately wins and this document will say so: LLVM
auto-vectorisation, iterator fusion, and a standard library with a
hash map in it.

## The real workload: zarr nansum

The 4000×4000 f8 bench store, blosc/lz4, 500×500 chunks — the program
M9 was designed for, since the FPC and gm2 zarr readers whose bugs
became the museum are its direct ancestors.

**Both implementations reproduce the goldens exactly.**

    M9   ZarrStore   n = 15800721   nansum = 6324247734.6617517
    Rust zarrs 0.17  n = 15800721   nansum = 6324247734.6617517471

That is the strongest cross-validation this project has: an
independent Rust library, written by people who have never seen this
repository, agrees digit for digit with the M9 reader — and both sit
a few ulps from numpy's pairwise golden of 6324247734.661942,
which is the expected consequence of summing in chunk order rather
than pairwise. Three implementations, two orders, one answer.

Timing, now that both sides use the BULK path -- M9 through
`ReadChunk`, Rust through `retrieve_chunk_elements`:

    M9 bulk, over HTTP        0.34s
    Rust zarrs, filesystem    0.14s

Still not apples to apples, and the asymmetry is stated rather than
brushed off: M9's ZarrStore is HTTP-only by design, so its column
carries a localhost round trip per chunk that the Rust column does
not, and both were run warm. Within 2.4x while paying for a network
protocol the other side skips is a result worth having; a like-for
like number needs a filesystem store in ZarrStore, which is one of
the narrowings the module documents.

For scale, M9's per-element path -- checked `GetF64` on all 16M
elements -- is 3.2s warm. The bulk path is 9x faster for the same
answer, which is the API granularity difference and not a language
one.

### What writing the benchmark found, and the fix

The fair M9 side uses `ReadChunk`, the bulk zero-copy path. It could
not be written at all when this section was first drafted, because of
a genuine API defect:

    PROCEDURE ReadChunk (VAR a: Array ; ...) : RO SLICE OF BYTE

`Array` is opaque, so an M9 caller holds `PTR Array` and can never
form the `Array` lvalue that `VAR a: Array` demands. **ZarrStore's
public API is callable from C and not from M9.** In C the distinction
vanishes — `VAR a: Array` and `a: PTR Array` are both `ZarrStore_Array *`
— which is exactly why every existing caller, all of them C drivers,
never noticed.

**Fixed.** ZarrStore now takes `VAR a: PTR Array` -- the idiom the
rest of the corpus already used, since `DynStr` mutates an opaque
heap type through `VAR d: PTR DString`. The generated C became
`Array **` and every driver call site gained an `&`; the three SVGs
are still byte-identical and the zarr goldens still exact, which is
what makes an API change of this shape safe to do at all.
bench/ZarrSum.m9 is the program that could not previously be
written, compiled by m9c.

This is the kind of defect that only writing a program in the
language can surface. A library exercised solely by drivers in
another language will keep an API that its own language cannot call.

## Whole-project rebuild (measured 2026-10-25)

The compiler from `corpus/` -- `m9c --make -o prog M9c.m9`, the corpus
copied to a fresh directory, gcc 16 with m9c's supplied flags
(`-O2 -flto`), the MacBook (sysctl: Apple M5 Pro), load about 1.5;
two runs, milliseconds:

| step | run 1 | run 2 |
|---|---|---|
| cold | 26,277 | 27,430 |
| nothing changed | 5,211 | 5,581 |
| a line added to Text.m9 | 26,578 | 26,939 |
| a line added to M9c.m9 | 5,276 | 5,329 |

Staleness is transitive, so an edit to Text -- which every module
imports -- rebuilds the closure; an edit to the top module rebuilds
one object. The FLOOR is the link: with nothing changed `--make` still
runs the LTO link of the whole closure, 5.2 s of a rebuild that does
no work. Skipping a link no object moved is the cheap win, not taken.
The FLEXPART port at f55ed30 does not build under 0.25 (definite
assignment, owed by the port), so the application half waits for it.
