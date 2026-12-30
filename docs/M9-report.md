# The Programming Language Modula-9 (M9)

*Copyright © 2026 Alex T. Vermeulen.  M9 — the language, the
toolchain, this report — is free software under the GNU GPL v3
or later; see LICENSE.*

## Report — revision 0.34.0, 2026-12-30

*Lineage: Modula-2 (Wirth, 1978), Modula-3 (Cardelli, Nelson et al., 1988),
Oberon (Wirth, 1988), with checkability lessons from Rust (2015).
Every design decision below cites the failure it prevents; the failures
are real, dated 2026-08-20, observed while porting a zarr reader to
Modula-2 in one afternoon.*

**This report is normative.** Where the implementation and the report
disagree, one of them is edited — and it has repeatedly been this one,
in the same commit as the code that forced it. Where a passage
replaces an earlier claim it says so in place, naming what it used to
say: a specification that quietly changes its mind is not a
specification. §6, §7.2 and §11 each carry such a note.

**What is specified is not always what is checked**, and the gap is
listed below rather than left for a reader to discover. A rule the
compiler does not enforce is still a rule — it is simply one the
reviewer has to hold, which is exactly the thing this language exists
to reduce, so the list is meant to shrink.

### Where the language is

| | |
|---|---|
| **Compiler** | `m9c`, self-hosted. Lexer, parser and code generator are written in M9; the three-stage bootstrap is byte-identical at the fixpoint (§9.5) |
| **Back end** | C11, no undefined behaviour relied upon (§11). gcc is the only toolchain required |
| **Checked today** | exact widths and explicit conversion, every integer width trapping on overflow and every literal held to its width (§2.1, both since 2026-09-27), exhaustive `RAISES`, total `CASE`, a function answering on every path (§3 rule 4, since 2026-10-01), a `CONST` and a constant table never written or aliased (§2.2.4, since 2026-10-01), read-only storage lent only to an `RO` parameter (§2.4, since 2026-10-01) and not written through a copy of it (§2.4, since 2026-10-08), comparison operators on scalars only (§2.3, since 2026-10-02), a loop variable declared and held to its type (§2.1, since 2026-10-02) and written by its loop alone (§2.1, since 2026-10-25), a module named only where it is imported (§3 rule 5, since 2026-10-02), a name declared once in its scope (§3 rule 6, since 2026-10-03), a handler's payload binders held to the declaration's field types (§5, since 2026-10-08), a `RAISE`'s payload held to its `EXCEPTION`'s fields, count and types (§5, since 0.20.0), a `FOR` step a constant other than 0 (§10, since 0.20.0), a typo in a name said by the checker -- an undeclared assignment target, a member a loaded module lacks, a type nobody declares in `NEW` (§3 rule 7, since 2026-10-08), a member an enumeration lacks, an assignment to a procedure, an exception used as a type, a selector or LEN the type cannot take and an ARRAY count below 1 (§3 rule 7, since 2026-10-22), a nested procedure refused by name (§3 rule 8, since 2026-10-08), `OPT` before use (not flow-sensitive), memory by one checker over a core of ten operations -- lifetime, read-only, liveness, failing closed -- with parameter-mode borrows, `KEPT`, moves and pools as its cases (§4, since 0.31.0), `PURE`, `STATEFUL` (the declaration half), MONITOR field access, definition/implementation conformance, enumerations (§2.2.2) |
| **Specified but not yet checked** | a `STATEFUL` module reached by two threads (§6; since 2026-10-11 `m9c --review` LISTS each `THREAD` whose target writes one, not refused); `THREAD`'s argument's SHARABILITY (§6; its type against the target's parameter and its move are checked since 2026-09-27); a handler matched by exception name rather than payload (§5); flow-sensitive `OPT`; ownership by field path -- not followed, so since 2026-10-28 every operation that consumes an owner (`DISPOSE`, an `OWN` argument, `SHARED (x)`, a `THREAD` or `TASK`) refuses a selector (§4.2) --.  (Since 0.31.0 every store and `RETURN` is judged by lifetime, so a pool value stored beyond a direct `RETURN` is checked, §4.)  (Since 2026-10-10: `C.*` conversions that narrow are checked, §2.1; a use after move in the next turn of a loop, ownership in a module body, and `DISPOSE` of a name that cannot own its pointer are refused, §4.2; an allocation in a `POOL` parameter kept in a module variable is refused, §4.3; since 2026-10-30, a callee's pool storage handed back through a `VAR` parameter into storage that outlives a local pool, §4.3) |
| **Accepted by the checker, refused by the generator** | None known.  The last one found, a field or a subscript of another module's opaque type, is refused since 2026-12-06 (§3; `opaque-field-select`, `opaque-index`).  Closed on 2026-10-30, the fuzz review's N7 (`docs/review-2026-10-26/fuzz/`): a record constructor inside a record `CONST` or a table row (`AggConstNested`) builds; a `RECORD` written inline as a variable's or a field's type (`InlineRec`, `InlineRecField`: "type kind unsupported yet") is refused by the checker -- a record is a `TYPE` and named; and type extension, whose base fields the generator never knew (`ext3`: "unknown record field"), is refused at its declaration.  Also on 2026-10-30: a count over `CONST`s with no value (a `CONST` divisor of 0, past `MAX (I64)`) or below 1, refused now that the checker keeps `CONST` values; a name declared nowhere with a selector, in `DISPOSE` or before `IS SOME`, a type or module read as a value and an exception written through (N13), each the generator's `unknown name` before; a `GRID` rank past 32, which stopped the compiler (N8).  When the checker sees only an importer, an imported declaration's count is still the generator's to meet, its error naming the file it is in.  Closed on 2026-10-29: `THREAD (P, (x))` with the argument in parentheses ("THREAD form unsupported yet", found 2026-10-28) builds; `THREAD (W, p)` to a worker taking its record by value, which the C compiler refused, is refused by the checker; a count outside its grammar -- `ORD ('a')`, `MAX (I8)`, a literal 0 divisor, a `CHAR` `CONST` -- is refused by the checker; and an array type named `C` is indexed (`Gen.Resolve` took it for the foreign boundary's `C`).  Before them none (`VIEW` over a grid a call answers, the last owed form, builds since 2026-10-25; the generator still refuses two VAR string arguments whose storage lives in two pools, by name).  The known forms are a gate since 2026-10-09: `runtime/test/genforms.owed` names each and `genforms.sh` holds the list both ways; the eighteen found that day were built or are refused by name.  Not every remaining generator refusal has been tried against the checker |
| **Specified, unbuilt** | `TRANSFER` (§6); type extension and `IS T` (§2.2, §8: parsed and refused by name since 2026-10-30 — zero uses exist); `SHARABLE` as COMPUTED (§6: since 2026-10-11 it is DECLARED, `RECORD ... END [SHARABLE]`, and checked at `THREAD`; the `SHARED` count is atomic since 2026-10-18); the pre-registered candidates with their adoption triggers (§9.6) |
| **Release** | 0.34.0: Linux packages, Docker images, a Windows zip and a macOS formula; this revision describes it |

### Contents

| | |
|---|---|
| [1](#1-principles) | Principles |
| [2](#2-lexis-and-types) | Lexis and types — [2.1](#21-numeric-types-have-exact-widths--there-are-no-others) numerics · [2.2](#22-composite-types) composites · [2.2.1](#221-grid-n-dimensions-checked-per-axis) GRID · [2.3](#23--concatenates-strings-into-heap) string `+` · [2.4](#24-read-only-borrow-is-a-parameter-mode) `RO` |
| [3](#3-modules-and-contracts) | Modules and contracts |
| [4](#4-memory) | Memory — [4.1](#41-parameter-modes-are-the-borrow-checker) borrows · [4.2](#42-ownership) ownership · [4.3](#43-pools) pools |
| [5](#5-errors) | Errors |
| [6](#6-concurrency) | Concurrency |
| [7](#7-foreign-interface) | Foreign interface |
| [8](#8-what-m9-refuses) | What M9 refuses |
| [9](#9-open-problems-stated-honestly) | Open problems, stated honestly |
| [10](#10-grammar-complete-in-wirths-own-ebnf) | Grammar |
| [11](#11-the-c11-mapping) | The C11 mapping |
| [A](#appendix-a-the-m9f-notation) | The .m9f notation |
| [B](#appendix-b-how-the-memory-rules-came-to-be) | How the memory rules came to be |

---

## 1. Principles

1. **The whole language fits in one head.** This report is the
   specification. If a feature cannot be specified in a page, it is
   not in the language.
2. **The definition module is the contract, and the contract is
   complete.** A reviewer reading only DEFINITION modules knows every
   type, every failure mode, every effect, and every concurrency
   property of the system. Nothing observable is implicit.
3. **No undefined behavior. No behavior controlled by compiler
   flags.** Checks are semantics. A release compiler may *prove* a
   check unnecessary and elide it; it may never merely disable it.
   An author may claim one loop's range in the source (`FOR [INRANGE
   b]`, §2.1); the claim is listed, and a build can hold it.
   *(Observed failure: `gm2 -O2` without `-fsoft-check-all` executed
   `a[42]` on `ARRAY [0..9]`, printed "unreachable", and continued.)*
4. **Programs are read more often than written, and in the current
   era, written by machines and audited by people.** Every construct
   optimizes for the auditor. Verbosity is acceptable; ambiguity is not.
5. **Memory cost is visible.** No mandatory garbage collector, no
   runtime larger than the program deserves; a hello-world binary is
   measured in kilobytes.  One allocation is implicit and it is named
   here rather than hidden: every procedure has a frame arena that
   `+` allocates from (par 2.3), created lazily so a procedure that
   never concatenates pays for a zeroed word, and freed on every exit.
   *This principle read "no hidden allocation" until 2026-09-01.  The
   frame arena is a real departure, taken because the alternative was
   worse: `+` allocated into a pool that is never freed, which is a
   leak in every program that does not exit promptly, and the corpus
   answered by not using the operator at all.*
6. **One language.** No dialects, no modes, no profile flags.
   *(Observed failure: PIM vs ISO split — `FORWARD`, `CAST`, and
   exceptions each exist in one dialect and not the other.)*

---

## 2. Lexis and Types

Keywords are uppercase. Identifiers are case-sensitive, letters then
letters and digits, no underscores. `(* *)` comments nest. The bank
statement stays a bank statement.

A file whose first two characters are `#!` begins with a line that
belongs to the operating system, not to M9: it names the program that
runs the file as a script (`#!/usr/bin/m9c --run`). The lexer skips
it to its end, so every line keeps its number, and `m9fmt` writes it
back first and verbatim. Nowhere else is `#!` anything but `#`
(not-equal) and an error. *(2026-10-04, with `m9c --run`.)*

A byte order mark (U+FEFF) as a file's first character is skipped the
same way, before a `#!` line if there is one; anywhere else it is a
character M9 does not have. A line ends at a line feed, and at a
carriage return that no line feed follows, so a file with CR-only line
ends counts its lines. A NUL is a character, refused like any other the
language does not have, and a character past ASCII is named by its
scalar, `unexpected character U+2713`. *(2026-10-22, the review's F6:
the mark was refused as `0xff`, its low byte; a NUL ended the source
without a word; a CR-only file was one line.)*

Comments are not tokens. The lexer records each one -- text, start
line and column, end line -- beside the token stream, and the parser
never sees one; no production in §10 mentions a comment. **This
settles the policy P1 deferred: it does not touch syntax.**

One convention gives them meaning, and it is the indentation the
corpus already used. In a DEFINITION module an **indented** comment
belongs to the declaration above it; a **flush-left** comment is a
section heading and belongs to nothing; the first comment after
`DEFINITION MODULE X ;` is the module's. A documentation block is
prose. It may end with a blank line followed by a run of
`name -- what it is` lines, one per parameter; the block is optional,
no parameter need appear, and every name in one must be a parameter
of that procedure -- a name that is not is drift between the
documentation and the signature, and is diagnosed.

*Measured at adoption over 825 comments in the corpus: none changed
meaning under this rule, and every comment a rule ignoring the indent
would have mis-attributed was flush-left -- nine of them, all really
section headings. The `name --` shape appears mid-paragraph in three
comments, which is why the blank line is required and why the name
must be an identifier: without that test, `Too wide is never
truncated -- it overflows the field` reads as a parameter.*

Literals, exhaustively: integers `10` and `0x1F`; reals `1.5` and
`1.5e-3`, where the exponent requires a decimal point (`1E5` does not
lex); char literals as hex digits with a `C` suffix — `0AC` is U+000A
— beginning with a digit (`0D800C`, never `D800C`) and naming a
Unicode scalar value, so surrogates and values past `10FFFF` are lex
errors; strings in `'` or `"` with no escapes — a string cannot
contain its own delimiter, use the other quote. A source file is
UTF-8 and a literal holds Unicode scalars: `'déjà'` is four CHARs,
and a one-character literal of any scalar fits a `CHAR` (since
2026-10-09; before that a source arrived as octets and the generator
refused a literal beyond ASCII). A letter may never
immediately follow a numeric literal. *(Observed failure: the corpus
wrote `0AC` before the lexer could name it, and the lexer silently
produced IntLit 0 then Ident AC — zero errors, wrong program. The
adjacency rule makes that class of silence impossible.)*

### 2.1 Numeric types have exact widths — there are no others.

```
I8  I16  I32  I64      (* signed integers, trap on overflow *)
U8  U16  U32  U64      (* unsigned integers, trap on overflow *)
F32 F64                (* IEEE 754 binary32 / binary64 *)
BYTE                   (* raw octet; no arithmetic *)
BOOL  CHAR             (* CHAR is a Unicode scalar value *)
```

There is no INTEGER, CARDINAL, REAL, or LONGREAL. *(Observed failure:
gm2's LONGREAL is the x87 80-bit long double; a byte-perfect
decompressed buffer of IEEE doubles read as garbage because the
type's name promised nothing about its width. In M9 a wire format and
a type agree by construction or do not compile.)*

Integer overflow raises `Overflow` (§5). It never wraps. Wrapping
arithmetic exists as explicit operators `+% -% *%` for the rare code
that wants modular semantics and is willing to say so.  *This
sentence was false for the seven widths other than I64 until
2026-09-27: every integer operation went through the 64-bit checked
helper and the result was stored into the narrow C type unchecked,
so `I32 max + 1` was -2147483648 and `U32 3 - 5` was 4294967294 with
nothing raised -- the museum's founding class, inside this section's
own promise, found by an agent reviewing the language against this
report (`docs/agent-review-2026-09-27.md`).  Each width now has its
own helper (`m9_add_i32`, `m9_sub_u8`, ...), the narrow six computed
exactly in 64 bits and held to the type's range, U64 as its own
unsigned arithmetic; `corpus/Narrow.m9` runs every case under
build.sh.*

**A literal holds what it says.** An integer literal is at most 64
bits, decimal or hex, and a real literal may not round to infinity as
an `F64` -- held exactly, at 2^1024 - 2^970 -- both refused by the
lexer.  A decimal literal past `MAX (I64)` is a `U64` literal, and is
held where it lands as every `U64` is: `u := 18446744073709551615` for
a `U64`, never `x := 9223372036854775808` for an `I64`.  `MIN (I64)`
is written `-9223372036854775807 - 1`.  A hex literal is a bit
pattern and adapts as before.  *(Since 2026-10-21, the compiler
review's F1: until then a literal of any length reached C, which
truncates a constant too large for its type with a warning --
`x := 18446744073709551617` printed 1, `9223372036854775808` its
negative -- and `1.0e400` was an infinity.  Parse probes
`literal-past-64-bits`, `hex-past-64-bits`, `real-past-f64`; probe
`literal-beyond-i64`.  Not yet: a real literal adapting to `F32`
beyond its range is still an infinity.)*

**A character literal beside a `BYTE` stands for its code.**  `b[i] =
','`, `'0' <= b[i] AND b[i] <= '9'`, `b[i] = 0AC`, and in a `CASE`
over a `BYTE` the labels `| '0' .. '9' :` and `| ',', ';' :`.  The
literal is on either side of any of the six comparisons.  It must be
ASCII: a character past `7FC` is two or more octets in UTF-8, no
single `BYTE` equals it, and the checker refuses the comparison
instead of answering FALSE forever.  A `CONST` that names such a
character stands for it too: `CONST Lf = 0AC` and `b[i] = Lf`, a
label `| Lf :`, a range `| Zero .. Nine :`, an imported `Mod.Comma`.
This is a rule for what the checker can read.  A `CHAR` variable
beside a `BYTE` is still refused, and converts by name: `BYTE (ORD
(c))`, which raises `ValueRange`.  A
`BYTE` takes no character in an assignment either: `b[i] := 44`, as
before.  *(Since 2026-11-19.  Observed need: a service that read CSV
octets wrote `Comma = 44` and `b[p] = 90`, and a reader needed the
ASCII table to follow it.  The CONST was left out at first; an
agent in a blind trial wrote `CONST LF = 0AC` and `b = LF` the next
day, as a reader would, and was refused six times, so it is taken
since 2026-11-20.  Genforms `GfByteLit`; probes
`byte-lit-not-ascii`, `byte-lit-char-variable`.)*

There are **no implicit conversions**, including widenings.
`F64(i)`, `I32(x) RAISES ValueRange` — every conversion is written,
and every narrowing to an integer, and every float-to-int conversion,
is checked -- so are the foreign boundary's (since 2026-10-10):
`C.Int (x)` of what a 32-bit int does not hold, `C.SizeT (x)` of a
negative and `C.Float (x)` of an F64 beyond a float raise
`ValueRange`, where they were casts (`C.Int (5000000000)` was
705032704); a value that already fits, a literal and a length
(`C.SizeT (LEN (b))`) convert without a check.  `F32 (x)` of an F64 is checked too (since 2026-10-08): a
finite value beyond F32's range raises `ValueRange` instead of
becoming an infinity -- IEEE 754 defines that infinity, and it is
still a surprise -- while an infinity or a NaN passes through as
itself, and a value in range is rounded to nearest as before.  *(It
was the stated exception until then; the checker's `RAISES` had
always counted it.)*  The check is made by SOURCE as well as target
(since 2026-10-21): a real into any integer narrower than `I64`, into
`BYTE` or into `U64` is checked for NaN, infinity and range, and a
`U64` into `I64` or anything narrower for range.  *(Until then only
`I64 (x)` of a real was: `I32 (NaN)` answered 0 with no `ValueRange`
-- the museum's founding failure, alive for six widths -- `U64
(1.0e30)` answered, and `I64 (u)` of a `U64` past `MAX (I64)` was C's
cast, a negative number, while the checker counted its `RAISES`.
The compiler review of 2026-10-21, G2;
`runtime/test/sanitize/SanNarrowReal.m9`.)*

**A loop variable is a variable like any other**: declared, of an
integer type when the bounds are integers and of the enumeration when
they are its members, and of that type inside the loop — `x := x +
F64 (i)`, never `x := x + i`. *(Observed failure, 2026-10-02, in the
released 0.13.0: the self-hosted checker bound a `FOR` variable
afresh with no type, and what has no type is never diagnosed, so
`x := x + i` with `x` an `F64` compiled and printed 6.50 — the one
implicit conversion in the language, through the one name every loop
has. The Pascal oracle typed it `I64` whatever its declaration, so
the two checkers had disagreed since the second was written and no
probe had asked. Both also accepted a loop variable nobody declared,
and one declared `F64`. Found by `m9c --review`: the page for a
module written that day listed a dozen sites "passed over, a type
unknown" with nothing in common but `i`.)* **And a `FOR` inside a
`FOR` over the same control variable is refused** (since 2026-10-09):
the inner loop assigns the outer count, which Pascal forbids by rule
and which here is the one assignment the language itself makes.
*(Observed in a user's program built with 0.18.0: it compiled, ran,
and the outer loop ran once — the one logic error of that session no
compiler saw.
`museum/implicit-through-loop-variable.m9`.)* **And the loop alone
writes its control variable** (since 2026-10-25): inside a `FOR` over
`j`, `j := e` is refused, and so is `j` handed to a `VAR` or `OWN`
parameter -- leave with `EXIT`, count in a `WHILE`, or pass a copy.
A `FOR x IN s` variable is a copy of the element and stays writable.
*(Observed in zarrm9's port to 0.25.0: a first-match search ended with
`j := LEN (vars)`; up to 0.24 the loop stepped and then tested and so
ended, while 0.25's exit test below holds only while `j` is within its
bounds, and the loop read `vars[4]` of three.  The meaning had moved
with the generator; a rule does not.
`museum/for-variable-past-bound.m9`, probes `for-variable-assigned`,
`for-variable-var-arg`.)*
**A `FOR`'s bounds are of its variable's type** (since 2026-10-21),
held to it as an assignment's right side is -- a bound of a wider
type is refused, a literal must fit -- and **the variable never
leaves `lo .. hi`**: the loop is entered when the first bound reaches
the second at all, and left when what is still to go is less than
the step, so a loop up to its type's last value ends, and after a
loop that ran to its end the variable holds the last value it took.
*(Until then the loop stepped and then tested: `FOR b : I8 := 120 TO
127` and `FOR u : U8 := 3 TO 0 BY -1` never ended, `MAX (I64) - 2 TO
MAX (I64)` was signed overflow in C, and a bound held in an `int64_t`
truncated a `U64`'s; an `I64` bound of 3e9 for an `I32` variable gave
2 passes at -O2 and 1001 at -O1.  The compiler review of 2026-10-21,
G5; probes `for-bound-wider`, `for-bound-literal-out`,
`runtime/test/sanitize/SanForEdge.m9`.)*
**`FOR x IN s` goes over the elements** of a slice, an array, a string
or a constant table (since 2026-10-11): `s` is a NAME — a variable, a
field, an element — evaluated once; `x` is declared, of the element
type exactly, and given a COPY of each element in turn, so assigning
`x` changes nothing in `s`, while an element the body writes ahead of
the loop is read as written.  A slice of `SHARED` handles is gone over
by its index: the loop's copy would be a share the count never saw.
EXIT leaves it as it leaves any loop.  *(Measured before building: of
cp-kernel's 210 loops `FOR i := 0 TO LEN (s) - 1`, 151 use `i` only
as `s[i]`; of this repository's 498, 161.  Each is two names and an
index check where one name says it.)*
**A `FOR` may carry a claim that its subscripts are in range** (since
0.28.0): `FOR [INRANGE b] v := lo TO hi DO`, with `b` a BOOL
expression read once, before the loop starts.  When `b` is
TRUE the body's subscripts on slices, arrays and grids, and the
arithmetic written inside them, are not checked, in the statements
nested in the body too.  When `b` is FALSE the loop is the one a `FOR`
without a claim is, and raises where that one does.  A procedure the
body calls keeps its checks, and so does everything that is not a
subscript.  Only a counted `FOR` takes a claim: its range is fixed
before it starts.  A claim that is TRUE while a subscript is out of
range is the program's error and its behavior is not defined;
`m9c --verify-claims` builds a program that keeps the checks in
claimed loops and stops, naming the claim's line, when one fails.
`m9c --review` lists every claim and `--no-unsafe` refuses them.
*(Measured before building: a ported model's LU kernel spent 24 per
cent of its time in the checks of three subscripts; probes
`inrange-not-bool`, `runtime/test/inrange/`,
`runtime/test/sanitize/SanClaim.m9`.)*
**`NaN` is predeclared**: the quiet NaN, an identifier and not a
keyword (the `STR` precedent), typed as a real literal so it is an F64
or an F32 where one is wanted, with the bits `7ff8000000000000` that C's
`NAN`, Python and numpy give it. Two rules come with it. **No operator
compares with `NaN`**: `x = NaN` is never TRUE and `x # NaN` always
is, so both are refused, and `Math.IsNaN (x)` asks the question (as
does `x # x`). **No declaration takes the name**, so a `NaN` is always
this one. *(Decided 2026-10-05. Until then the library spelled NaN
`0.0 / 0.0`, 45 times, and four modules had a private `NaN ()`. On
x86-64 the division answers `fff8000000000000`, the sign bit set, so
every NaN M9 wrote differed in its bits from the NaN of every oracle
it was held to. Those spellings are now `NaN`. `0.0 / 0.0` is still
legal and still answers what the machine says.)*

**Truncation is the conversion**: `I64 (x)` of a real truncates
toward zero (`I64 (-2.7)` is -2) and `RAISES ValueRange` on a NaN, an
infinity or a value beyond `I64`, and `Math.Trunc (x)` is the same
under a name; `Math.Floor`, `Ceil` and `Round` (a half away from zero,
C's `round`) answer an `F64` and come before it for the other
directions.
*(Observed failure: `Trunc(NaN)` in the fill-value path was a crash
in FPC and silent INT64_MIN fabrication in numpy; in M9 it is a
declared, catchable, impossible-to-ignore error --
`museum/trunc-nan.m9`.  Until 2026-10-29 this paragraph named a
builtin `TRUNC(f: F64): I64` that no compiler had; a port found the
report behind the compiler (report M2), and `Math.Trunc` and
`Math.Round` were added the same day.)*

### 2.2 Composite types

```
ARRAY N OF T           (* fixed length, value semantics *)
SLICE OF T             (* pointer + length + read/write mode; the
                          only way to pass "some elements" *)
GRID R OF T            (* R-dimensional view: pointer, and per axis
                          an extent and a stride.  Rank in the type,
                          shape in the value.  Par 2.2.1 *)
RECORD ... END         (* product type; the body of a TYPE
                          declaration, used by its name *)
RECORD (Base) ... END  (* Oberon type extension: specified, not
                          built -- refused by name *)
CASE RECORD ... END    (* tagged union; CASE over it must be total *)
PTR T                  (* non-nil pointer *)
OPT T                  (* T or NONE; must be guarded before use;
                          T a pointer or a procedure type *)
STR                    (* predeclared: names UTF, since 0.26.0 *)
UTF                    (* predeclared: UTF-8 text, since 2026-10-23 *)
```

**A `RECORD` is a `TYPE`** and is used by its name: `TYPE Inner =
RECORD b : I64 END`, then `a : Inner` as a field, `SLICE OF Inner`,
`PTR Inner`.  The same goes for `CASE RECORD` and `MONITOR RECORD`.
Written inline -- `VAR x : RECORD a : I64 END` -- it is refused by the
checker (since 2026-10-30, probe `record-inline`; the generator, which
builds a record from its declaration, had refused it).

**An `ARRAY`'s count** is a constant of at least 1: an integer
literal, a `CONST` naming one (this module's `N` or an imported
`Mod.N`), an expression of those under `+ - * DIV MOD`, unary minus
and parentheses (`ARRAY 2 * N OF T`, since 2026-10-29), or an
enumeration (`ARRAY Colour OF T`, below).  Nothing else: a call
(`ORD ('a')`, `MAX (I8)`, `LEN (Tab)`), a literal 0 divisor or a
`CHAR` or real `CONST` is refused by the checker (since 2026-10-29;
probe `array-count-form`), and a `SLICE` holds what is known only at
run time.  Two array types are the
same type when their element types are and their counts have one
VALUE: `ARRAY 3 OF F64`, `ARRAY N OF F64` with `N` = 3 and `ARRAY 2 + 1
OF F64` are one type, and a message spells it `ARRAY 3 OF F64` (since
2026-10-30; until then the counts were compared as written, and a port
found `ARRAY N` refused where `ARRAY 3` was expected).  A name in a
count means the CONST of the module that wrote it: `Shapes.Vec =
ARRAY N OF F64` read in an importer has Shapes' `N`, whatever `N` the
importer declares (until 2026-10-29 the generator gave the importer's
`Vec` the importer's `N`).  An enumeration count is its type, named
where it was declared.

**`UTF`** (since 2026-10-23, the first stage of the transition to
UTF-8 text, `docs/utf8-plan.md`) is a predeclared identifier for a
slice of octets of valid UTF-8 -- `SLICE OF <u8>`, an element type no
program can write, so a UTF is held to every rule a slice is held to
(ownership, frames, read-only storage) while it is not a `SLICE OF
BYTE`: nothing converts into it silently.  **Since 0.26.0 `STR` names
the UTF type** (the switch, `docs/utf8-stage4-plan.md` 4d): every
string in a program is UTF-8 text.  A string literal is a UTF and is
stored as its UTF-8 octets; so is a `CONST` naming a string literal
(`CONST Mode = 'v'`, this module's or an imported `Mod.C`), being that
literal under a name.  A literal also adapts to a `SLICE OF CHAR`
where one is wanted -- an argument, an assignment, a RETURN -- as a
numeric literal adapts to a width, and is then stored as its code
points (decided 2026-10-31); a `CONST` does not, being held as octets.  A UTF has **no subscript and
no `LEN`**: UTF-8 has no O(1) i-th character, so each operation names
its unit and its cost -- `Text.BLen`/`BAt` for bytes, `CpCount`/`CpAt`
and `FOR c IN u` for characters -- and the checker refuses `u[i]` and
`LEN (u)` naming them.  Nothing writes through a UTF, so read-only
storage may be lent to any UTF parameter (§2.4's rule protects a write
that cannot happen).  `=` and the orderings are refused as for strings.
Four builtins convert and view, each a conversion under its type's name
(decision 13): `UTF (s)` encodes a `SLICE OF CHAR`; `UTF (b)` validates a `SLICE OF
BYTE` and COPIES it -- a view would let the slice's owner write invalid
octets under it -- raising ValueRange when it is not UTF-8 (strictly, as
RFC 3629: no overlong form, no surrogate, nothing past U+10FFFF); `STR
(u)` is u itself since 0.26.0, and `Text.Chars (u)` decodes to a
`SLICE OF CHAR`; `OCTETS (u)` is a read-only `SLICE OF BYTE` view of the
octets, O(1), read-only so that the UTF stays valid.  `UTF (pool, x)`
places the answer in a pool, as `NEW (pool, T)` does, and is held to the
rules a NEW in that pool is held to; its first argument is what NEW's
may be -- a POOL, or a VAR pointer parameter `f`, which names the pool
of the object it leads to (§4, rule 2), so `UTF (f, s)` keeps a copy of
s in the object's own storage without a pool in scope.  `u + v`
concatenates two UTF, a UTF and a CHAR (its encoding) or a UTF and a
literal; a `SLICE OF CHAR` does not join a UTF.  The `Text` procedures over them --
`BLen`, `BAt`, `CpCount`, `CpAt`, `NextCp`, `ToUtf`, `FromUtf`,
`FromUtf8`, `EqUtf`, `CompareUtf` -- are ordinary M9.  `SLICE (u, at,
n)` takes BYTE offsets and raises IndexError when either end falls
inside a character, so a slice of a UTF is a UTF.  `FOR c IN u` decodes:
c is a CHAR, one code point a pass, O(n) for the whole -- the walk, where
`CpAt` in a loop would be quadratic.  **Twins collapse**: a procedure
X whose module also declares XUtf is neither checked nor emitted
since 0.26.0, and every call of X is a call of XUtf; `Text.Eq (u, v)`
is `Text.EqUtf (u, v)`.  So a module moved from STR to UTF by its
declarations and not by its calls, and the STR forms may now be
deleted.  Before the switch this was a twin by type: a call with a
UTF argument went to XUtf, decision 13's width rule (`Math.Sqrt` on an
F32 is `SqrtF32`) with another suffix.

`STR` is a predeclared *identifier*, not a keyword: it adds nothing to
the lexer's keyword table and nothing to the grammar's productions.
It names the UTF type, so the two are the same type for conformance,
assignment and argument passing -- there is no `STR` in the type
system, only in the source.  A `SLICE OF CHAR` stays a type of its
own: code points, one per element, with a subscript and a `LEN`, for
a program that edits characters in place.

Up to 0.25 `STR` was an alias for `SLICE OF CHAR`.  It prevented no
bug, and no museum piece called for it.  It earned its place on a
count: 198 occurrences of `SLICE OF CHAR` across 12 of the 13 corpus
modules, and the thirteenth grew a private alias rather than repeat
it 62 times.  The switch kept the name and changed what it names, so
a program's declarations moved to UTF-8 without an edit.

**A type refers to itself only through a pointer to a record.** A
`RECORD`, `CASE RECORD` or `MONITOR` may hold a `PTR`, `SHARED PTR` or
`OPT PTR` to itself, directly or through other names -- that is what a
list or a tree is. Any other way back to the type being declared is
refused where it is declared: `H = PTR H` and `A = B ; B = A` name
nothing a value can end at, and a record holding itself by value, an
`ARRAY`, `SLICE` or `GRID` of itself, a case record's fields or a
procedure type's parameters or result leading back without such a
pointer have no size. Until 2026-10-21 the checker followed such a
name until it ran out of stack or for ever, and the record forms
reached the C compiler as incomplete types.

### 2.2.x Sizes: `SizeOf` and `ByteSize`

Two predeclared identifiers answer size questions without a `System`
unit and without hand-written magic numbers.

- `SizeOf (x)` is the byte size of `x`'s type, a compile-time
  constant that folds to C's `sizeof`. The argument is a type name
  (`SizeOf (F64)` is 8) or a value (`SizeOf (sh)` for a variant
  record is its tagged-union size, padding and all -- the case you
  cannot compute reliably by hand). A slice's own `SizeOf` is its
  descriptor (16 bytes: pointer and length), not the data it points
  at.
- `ByteSize (s)` is the bytes a slice's elements occupy,
  `LEN (s) * SizeOf (element)` -- the data, computed for you so no
  `8` is written down and no code couples to the element type. It is
  a checker error to hand it anything but a slice.

Both are builtin-table entries like `LEN` and `MAX`, so the keyword
table and the grammar are untouched. Two guardrails follow from the
museum's founding bug: they are for **in-memory** questions --
allocation, footprint, a compression ratio measured on data already
in memory -- because they ask *this* machine's layout; a **wire**
format still uses the exact-width types and `ToBytesLE`/`FromBytesLE`,
which fix the width regardless of the host. Asking `SizeOf` at the
wire is the `LONGREAL`-stride bug in a new hat.  The wire boundary
takes bytes: `F64.FromBytesLE` and `F32`'s, and `ToBytesLE`, take a
`SLICE OF BYTE` or an `ARRAY OF BYTE`, and refuse anything else by
name (since 0.30.0, probe `frombytes-not-bytes`).

### 2.2.y A block copy: `COPY (to, from)`

`COPY (to, from)` copies the elements of one slice or array into
another: `COPY (SLICE (ring, w, n), SLICE (data, at, n))`,
`COPY (grown, buf)`.  A predeclared identifier like `LEN`, a
statement.  Both arguments are slices or arrays with ONE element type,
a scalar one (an integer, a real, `CHAR`, `BOOL`, `BYTE`, an
enumeration): a pointer element is a store the ownership rules of §4
follow element by element, so such a copy stays a loop.  `to` is
written, so read-only storage is refused there as it is for a writable
parameter (§2.4; a `SLICE` of it too).  The lengths must be equal --
unequal ones raise `IndexError` (index: `from`'s length, length:
`to`'s) and copy nothing -- and ranges that overlap copy as if through
a temporary, which is NOT what a forward loop does on overlapping
ranges: an LZ77 match shorter than its distance reads what it just
wrote and keeps its loop.  It is one length compare and a `memmove`;
it pays on LONG copies, and a short one is faster as the loop
(measured, `docs/blockcopy-plan.md`). *(2026-10-22, the author's decision on
the owed ledger.)*

### 2.2.2 Enumerations — a closed set of names, checked as one

*Added to this report 2026-09-27; built 2026-09-15 and released in
0.10.0.  The design and its measurements are `docs/enum-plan.md`;
this section is the specification the compiler is held to.*

```
TYPE Colour = (Red, Green, Blue) ;
```

An enumeration is a payload-less CASE RECORD with a Pascal face: its
members are ordered as declared, from 0, and nothing else is known
about them — no explicit values, because a value is a protocol
number and a wire format keeps its CONSTs.  A member is named through
its type, `Colour.Red`, inside a `CASE` arm bare.  Five operations
and nothing more:

- `ORD (c)` — the position, an `I64`;
- `Colour (i)` — the checked inverse, `RAISES ValueRange` outside
  `0 .. n-1`, the same discipline as every other narrowing;
- `NAME (c)` — the member's identifier as text, from a table the
  generator emits per type, so a code-to-name `CASE` is never
  written by hand again (that was the adoption trigger, met three
  times);
- `FOR c := Colour.Red TO Colour.Blue DO` — a walk over members in
  declaration order;
- `ARRAY Colour OF T` — an array indexed BY the type: its length is
  the member count, its subscript a member, and the bounds are proven
  at compile time with no ordinal and no runtime check.

A `CASE` over an enumeration is total and has no `ELSE`, exactly as
over a CASE RECORD: adding a member names every arm that must now
decide.  Two enumeration values compare by tag with `=` and `#`, and
by declaration order with `<`, `<=`, `>` and `>=` (since 0.33.0).  An
enumeration may cross a module boundary like any type; the ONEFlux
port found the three places where that did not yet hold (equality,
an imported enumeration-indexed field, an implementation body that
was silently dropped) and they are fixed and probed.

Not in the language: explicit ordinals, subranges, `SUCC`/`PRED`
(write `Colour (ORD (c) + 1)` and take the `ValueRange`), and an
array CONSTANT indexed by an enumeration: the constant table of
§2.2.4 is indexed 0..n-1, and one indexed by its members needs the
index type said, which is the typed CONST's business (§9.6).

### 2.2.3 Procedure types — a value that is a top-level procedure

*Built 2026-09-27, the day the pre-registered trigger (§9.6) was
found met four times over; `docs/proctype-plan.md` records the
decisions.*

```
TYPE Less   = PROCEDURE (a: I64 ; b: I64) : BOOL ;
TYPE Kernel = PROCEDURE (x: F64) : F64 RAISES ValueRange ;

PROCEDURE Pick (less: Less ; a: I64 ; b: I64) : I64 =
BEGIN
  IF less (a, b) THEN RETURN a END ;
  RETURN b
END Pick ;
```

A procedure type is declared with `TYPE` and used by name.  It is
**structural**: two procedure types are the same type when their
canonical text is the same — the parameter modes and types with no
names, the result with its `RO`, the `RAISES` names sorted.  A
procedure, or a value of another procedure type, **fits** the type
when its head renders that same text up to `RAISES`, to the letter,
and it **raises no more than the type allows**: every exception it
declares is one the type declares.  So a procedure that raises
nothing fits `Kernel` above, and one that raises `ValueRange` and
something else does not.  *(Relaxed 2026-10-02.  Until then `RAISES`
had to match to the letter too, and a callback that could not raise
had to declare `RAISES ValueRange` to be handed to a numerical
method — a clause it could not use, written to satisfy a type.
Raising less is sound: a call through a value is checked against the
TYPE's `RAISES`, which the caller therefore handles in full, and a
procedure that raises less than that surprises nobody.  Nothing
changes in the C, where every procedure takes the error slot whatever
it declares.)*  Its values are **top-level M9
procedures**, `Up` or `Mod.Up`; there is no capture and no closure, so
nothing observable is implicit and the C is a function pointer.  A
foreign procedure is not a value (another ABI, no error slot), and a
`PURE` body may not call through a value, since nothing is known about
which procedure runs.

A **parameter** may be of a procedure type and is called through
directly.  A **variable or field** of a procedure type must be `OPT`,
because a procedure value has no zero and a zeroed one would be a call
into nothing: `f : OPT Less ; f := SOME (Up) ; IF f IS SOME l THEN l (a,
b) END`.  A call through a value is checked against the type's own
parameter list — arity, modes, borrows, moves, `KEPT` — and raises
what the type's `RAISES` declares; that is what keeps §5's exhaustive
`RAISES` true across a call whose target is decided at run time.

Not in the language: a slice or array of procedure values (refused
"not yet"; a table of them is the aggregate constructor's business,
§9.6), a procedure answering a procedure value, comparing two values,
an anonymous procedure type in a parameter list (name it).

### 2.2.4 Constants and constant tables — the aggregate

A `CONST` is a literal, a negated number, `+` over string and `CHAR`
literals (one string), or an expression over integer literals with
`+ - * DIV MOD` or over real literals with `+ - * /`.  An integer
expression is FOLDED with the runtime's arithmetic — checked, `DIV`
and `MOD` truncating — so `N = 2 * 3 + 1` is the literal 7, and one
that overflows or divides by zero is refused where it is declared; a
real one is the C expression of its literals, evaluated in double.
Anything else — a call, a comparison — is refused by name: compute it
in a procedure.  *(Built 2026-10-09: until then the checker accepted
a `CONST` over an expression and the generator refused it, "const
form unsupported yet", which reads as a compiler fault.)*

**A `CONST` names the `CONST`s declared before it.**

```
CONST
  Cols = 24 ;
  Rows = 24 ;
  Cells = Cols * Rows ;          (* 576 *)
  Sep = ',' ;
  Head = 'id' + Sep + 'name' ;   (* one string *)
```

The name stands for its value, and the rules above then hold the
whole expression: an integer one is folded and checked for overflow,
nothing converts (`Count * 1.5` over an integer `Count` is refused),
and the result is an `ARRAY` count or a `CASE` label as a literal
is.

- **Order.**  Only a CONST declared BEFORE is known.  A later one is
  refused by the general message, so the order of the declarations is
  the order of the computation and no cycle can be written.
- **Which names.**  A bare name of a scalar CONST: a number, a
  string, a character, a BOOL.  A DEFINITION's CONST names the
  DEFINITION's earlier ones, and an importer reads the folded value.
  An implementation's CONST names its own and its DEFINITION's, and a
  procedure's CONST names the module's too.
- **Not taken.**  An imported `Mod.C` in a CONST, a table or a record
  CONST in an expression, and a call.

*(Since 2026-11-19.  Observed need, three times in two days: an
agent's Snake wrote `MaxLen = Cols * Rows` and was refused, and wrote
`576` with the expression in a comment; an agent's service wrote
`SupConn = NHttp + NWorkers` and wrote `13`.  A number in a comment
is the drift this language exists to refuse.  Genforms
`GfConstOverConst`; `examples/snake` holds the exported case; probes
`const-names-const`, `const-over-const-overflow`,
`const-over-const-kinds`.)*

```
CONST
  Primes = [2, 3, 5, 7, 11] ;
  Names  = ['alpha', 'beta', 'gamma'] ;
```

A `CONST` whose value is `[ e1, ..., en ]` is a **constant table**:
an `ARRAY n OF T` that nothing can write.  `n` is the count and `T`
is read off the elements — an integer literal is an `I64`, a real an
`F64`, a string a `STR` whatever its length, a character literal a
`CHAR`, `TRUE` and `FALSE` a `BOOL` — and nothing adapts: every
element has the first one's type or the table is refused, element by
element and by number.  The elements are literals (a minus sign in
front of a number is one); an expression is refused as it is in any
other `CONST`.

A table is indexed (`Primes[i]`, checked like every index), measured
(`LEN (Primes)`), and lent whole to an `RO` parameter of slice or
array type.  **Nothing else may name it bare**: `s := Primes`,
`SLICE (Primes, 0, 2)`, `RETURN Primes` and an argument to a
parameter that is not `RO` would each make an alias through which
the constant could be written, so each is refused.  A write is
refused by name (`cannot write the CONST Primes`), which no `CONST`
had: `Pi := 3.0` passed the checker until 2026-10-01 and was left to
the C compiler to refuse.

In the generated C the table is `static const` data — it lands in
read-only storage, so a write the checker did not see is a fault and
not a changed constant — and the name is a pointer to it, the shape
a `VAR` array parameter has, so indexing, `LEN` and lending are the
paths that already existed (§11).

*(Observed need: a table could only be a module variable filled
element by element at run time, which makes the module STATEFUL for
the sake of a constant — 13 such lines in this repository, 62 and 65
in two of the applications — or a chain of comparisons, as the 96
libm names in `Gen.IsLibM` are.)*

**What it did not retire, measured the day it was built.** The
adoption plan named six code-to-name `CASE` statements in the
compiler as what a constant table would replace, and set four of six
as the bar. Three are keyed by sparse NAMED codes (`Parse.OpText`,
`Parse.Spell`, `Gen.TagOfType`): a positional table of literals
cannot say `TkEq` beside `'='`, so they cannot be written at all.
The other three are dense (`Lex.KwName`, `Lex.KindName`,
`Logger.LevelName`) and would convert, at the price of the code no
longer standing beside its name — and `Lex` says in a comment why
that is the point of the `CASE`: a kind code is an identifier, not a
position. None was converted. A mapping from named codes to values
is a `CASE`, and stays one; what would change that is an element
that is a named constant and a row that is a record, which is the
half §9.6 keeps open.

**What it did retire** is the list of names. Eight chains of the form
`Eq (n, 'a') OR Eq (n, 'b') OR ...` in the compiler — 201 names in
all, the longest the 96 libm functions — are constant tables searched
by `Text.OneOf` since the same day: the names stand together as data
and the procedure that asked is one line. The compiler's output is
byte for byte what it was, and generating its two largest modules
takes 5% less time than with the chains (it took 4.5% more until
`Text.IndexOf` compared lengths before calling the comparison).

**A record value is written `Row (200, 'OK')`** (2026-10-05, the author:
positional, in a `CONST` and in statements) — the record type's name,
then every field in declaration order, each held to its field's type
and named by position when it is not (`field 1 of Row: cannot give
SLICE OF CHAR where I64 is expected`). `Mod.Row (...)` builds an
imported record, and an alias builds the record it stands for. In a
statement the fields are any expressions: `r := Row (n + 1, Name
(k))`, or an argument `Show (Row (404, 'Not Found'))`. As a `CONST`, or
as the elements of a table, the fields are literals, and the value is
read-only data as a table is:

```
CONST
  Ok = Status (200, 'OK', FALSE) ;
  Statuses = [Status (200, 'OK', FALSE), Status (404, 'Not Found', FALSE)] ;
```

`Ok.text` and `Statuses[i].code` are read like any field. A write is
refused (`cannot write the CONST Ok`), and `r := Ok` copies.
Positional means two fields of one type can be given in the wrong order
without a word, which is the price of the short form that was
pre-registered. *(Observed need: routes-as-data — a mapping a program
uses and a document enumerates, as `OpenApi` derives its document from
the router. Built with it: an array of a record had never compiled,
because its C typedef was emitted ahead of the struct it contains, and
both generators now place it after the struct.)*

Not in the language yet, each refused by name: a table local to a
procedure (declare it at module level), a table or record `CONST`
exported by a DEFINITION, and an EXTENDED record, aggregate or not
(`RECORD (Base) ...`: give its fields one by one, or hold the base as a
field). A parameter or a
local named like a `CONST` is the parameter or the local; the checker
used to read it as the constant.

### 2.2.5 A slice written in brackets — a whole argument

```
r := Pg.Query (pool, c, 'SELECT status FROM batches WHERE id = $1', [id]) ;
Io.WriteLine (Text.Join ([name, Fmt.I64Str (n), 'done'], ' ')) ;
total := Sum ([1, n, 3]) ;
```

An argument written `[ e1, ..., en ]` is a **slice built for the
call**: a `SLICE OF T` of `n` elements, in the frame.  It stands for
the three or more statements that declared a slice, allocated it and
filled it, where the slice had no other use than this one call.

- **Where.**  The brackets are read as a slice only as a WHOLE
  argument of a call.  On the right of an assignment, in a `RETURN`,
  as a field of a `RAISE` or inside a larger expression they are a
  parse error that says so.  There a slice has a name and is filled
  from `NEW`.
- **The type.**  `T` is the type of the first element that is not a
  numeric literal.  Numeric literals alone make `I64`, or `F64` when
  the first is a real.  Every element must fit `T` as a value
  assigned to a `T` does: a literal adapts, and nothing else
  converts, so an `I32` beside an `I64` is written `I64 (w)`.  The
  elements are expressions, not only literals.  That is the
  difference from the constant table of §2.2.4, which is data.
- **The elements.**  `T` is a string type, a builtin scalar type (a
  number, a `CHAR`, a `BOOL`, a `BYTE`), or a record that holds no
  pointer: no `PTR`, `SHARED`, `OPT`, procedure, monitor or pool in
  it, at any depth.  Its strings and slices are views, as a string
  element is.  So conditions read as a list (2026-12-23, for
  `Frame.Where`):
  `Frame.Where (pool, f, [Frame.Between ('TA', 0.0, 25.0), Frame.NotMissing ('NEE')])`.
  A slice of pointers, or of records holding one, is filled from
  `NEW`, where each element has a name the ownership rules can
  follow.
- **No empty form.**  `[]` has no element to take a type from.  The
  empty slice is `NEW (T, 0)`.
- **Read-only.**  The slice has no name, so nobody could read what a
  callee wrote into it.  It is lent to an `RO` parameter only (§2.4),
  and the refusal names it.
- **It dies with the frame.**  It is frame storage, as a `NEW (T, n)`
  without a pool is.  A `KEPT` parameter refuses it (§4.1).  A view
  of it that a function answers may not be stored in a module
  variable or anywhere that outlives the frame, and a record built
  over it carries the same rule.  Written in a `RETURN`'s expression
  it is built in the caller's arena, as a `NEW` there is.
- **Order and exceptions.**  The elements are evaluated left to
  right.  An element that raises ends the statement: the elements
  after it are not evaluated, and the call does not run.
- **Cost.**  One allocation in the frame's arena.  A statement that
  only lends it is released with the statement, as one that
  concatenates is (§2.3).

*(Observed need, 2026-11-19: a service written by an agent took a
line for every parameter of every SQL statement, 26 lines in 858,
because a slice could not be written where it is passed.  The Scala
service of the same specification wrote them in place.  The same
service with this form is 19 lines shorter, passes both gates of the
trial and fails under each of its 36 planted faults.)*

### 2.3 `+` concatenates strings, into the procedure's frame

```
s := 'hello, ' + who + '!'
```

`+` between two strings answers a string, and a `CHAR` on either
side is one code point appended (`s + c`) or prepended (`c + s`).
A `CHAR` converts to nothing implicitly, so there is nothing for
`s + c` to decide silently — the rule refused it until 2026-09-06
on the Pascal/C worry that `c` might mean its number, a worry M9
does not have.  Anything else must be formatted first: `'rows ' +
Fmt.I64Str (n)`, never `'rows ' + n`.

**`+` is the only operator a string has.** `=`, `#`, `<` and their
kin compare *scalars* — numbers, characters, booleans, enumeration
values, pointers — and a string is none of those: it is a slice, a
pointer and a length. Two strings are compared with `Text.Eq (a, b)`,
and no operator orders them. The same holds for every value that is
more than one scalar: two arrays, two records, two slices, two grids
are compared part by part, by the program, which is where "equal" for
an array of reals has to be decided anyway. A `CHAR` against a
one-character literal (`c = 'x'`) is a comparison of two characters
and stays one.

*(Observed failure, 2026-10-02: `IF name = 'cancel' THEN` in the
first test written with `Check` passed the checker — the two sides
agree in type — and was refused by the C compiler, which has no `==`
for a struct. Probed the same day: arrays, records, slices and grids
went the same way, six forms in all. They are refused by the checker
now, the string forms naming `Text.Eq`.)*

**The answer is the procedure's own frame.** Concatenation allocates,
and in M9 an allocation names its pool, so this operator needs an
answer to "who frees it?".  Every procedure has an arena, created
lazily and freed on every exit, and a `+` lands in it.  A result that
outlives the frame -- the expression a `RETURN` answers with -- is
built in the *caller's* frame instead, which is what makes a function
returning a string writable at all.

Nothing declares that arena and nothing can name it.  Only `+`
allocates from it and where the answer goes is the compiler's
decision, so it cannot be handed to `NEW` or `DynStr.New`; a named
scratch is still `VAR scratch : POOL`.

**`HEAP` remains**: a predeclared identifier of type `POOL` -- the
`STR` and `ALL` precedent, no keyword and no production -- never
freed, written by hand, and passed anywhere a `VAR pool: POOL`
parameter is expected.  It is also where a `+` lands when there is no
frame to land in, which is what happens when a C caller enters an M9
procedure without one.  `docs/pools.md` refused a default pool as a
leak by construction and was right; a frame is a default pool that is
bounded and freed, which is the difference.

*This replaces `+`-into-`HEAP`, which stood from 2026-08-23 to
2026-09-01.  The evidence was that nobody used it: `Gen.m9` carried
321 hand-rolled concatenation helpers against one `+`, and the zarr
proxy banned the operator on its request path outright, because a pool
that is never freed is wrong for a server loop.  Measured across the
change, one program went from 13,924 KB of peak resident memory to
1,828 KB.  `docs/frame-pools.md` has the measurements and what is
still owed.*

`+` composes and accumulates; the reason to reach for `DynStr` is no
longer performance.  **`s := s + x` in a loop is linear.**  The
arena extends its top allocation in place rather than copying the
prefix: the bytes after it are fresh arena nobody can be holding, and
every existing holder of the old string keeps its own `{p, len}` and
sees exactly what it saw.  Blocks carry bounded slack so there is room
to extend into.  Measured over 2,000 appends, disabling only the fast
path: 68,648 KB and 0.04 s become 1,444 KB and 0.00 s; 200,000 appends
run in 1.6 MB.

*That sentence said the opposite until 2026-09-01, and was true when
written -- the copy really did happen every iteration.  Rust's
`String` and C++'s `+=` are linear because the left operand carries
capacity; M9's `STR` is a non-owning slice with none, and the arena
supplies what the type does not.*

**An allocation between two appends does not undo it.**  The pool
remembers the last eight strings it grew, least recently used first
out.  When `+` has to copy a string that was itself made by an
append, it gives the copy room for twice its length, and the next
append goes into the room.  So `doc := doc + e` stays linear when a
call makes `e` between two appends: 40,000 entries take 0.012 s and
20 MB, as `DynStr.Append` does.  What still copies is a prepend
(`d := ' ' + d`), and more than eight strings grown in turn.  A
statement's release and a pool's free forget the strings whose
storage they give back.  `DynStr` remains the accumulator a record
holds across calls.  There is still no compound-assignment form.

*Until 0.29.1 this said the fast path was not a guarantee: one
unrelated allocation between iterations returned the loop to copying,
CPython's situation, and that was why `DynStr` was the accumulation
API.  A document of 40,000 entries made by calls took 4.4 s and 24 GB
then (`docs/append-plan.md`).*

**Returning a `+` result just works; the compiler places its memory.**
A concatenation lives in the frame arena and dies when the frame
returns, so a string that leaves has to be moved to where the caller
can read it.  The generator does that at the frame's exit, for the
result and for every `VAR`/`OWN` parameter of type `STR`: if the
string's address lies in the dying arena, its bytes are copied into
the caller's (`m9_rehome`); if not, it is left alone.  The test is of
the *address*, so it is exact by construction rather than by
analysis: a value built in a passed pool (the `DynStr` idiom), a
literal, a borrow of the caller's data all sit outside the frame and
keep the lifetime they had, and a frame string reaches the caller
whether it was a `+` in the `RETURN`, a local a loop built up, the
result of a call that landed here, or a `SLICE` view of one.  A
number formatter is the case: `PROCEDURE Dec (v: I64) : STR` builds
the digits in a `WHILE` and returns them; `PROCEDURE Fill (VAR out:
STR ; ...)` sets `out := a + b`; and a chain `Top -> Mid -> Fill`
through one `VAR out` climbs an arena per level, because each frame
re-homes at its own exit.  No pool parameter, and nothing to spell.

**A statement's temporaries die with the statement, when nothing can
see them afterwards (since 2026-10-18).**  A concatenation lives until
the end of the statement that made it when that statement is a call,
a plain assignment to a scalar, or the condition of an `IF`, `ELSIF`
or `WHILE`, and nothing in it hands the value on: not the right side
of an assignment to a name that carries a pointer, not an argument in
`VAR`, `OWN` or `KEPT` position, not an argument of a foreign
procedure or of a constructor, not a `RETURN`, `RAISE` or `THREAD`
-- and no `VAR` pointer argument of the statement names an object of
this frame's arena (a local `PTR T` without an `IN` clause), since
the callee receives that arena as the object's pool and may grow the
object in it, above the mark (`DynStr.Append (d, a + b)`).
Then the generator marks the arena's top before the statement and
puts it back after (`m9_pool_mark`, `m9_pool_release`; the error path
skips the release, since the frame's exit frees everything anyway),
and `Io.WriteLine ('row ' + Fmt.I64Str (i) + ': ' + name)` in a loop
of a million turns costs the arena one line's worth, not a million
-- the shape cp-kernel's sync loop was killed for at 50 GB
(`docs/statement-release-plan.md`).  Everywhere else a concatenation
lives until the frame's exit, as the paragraph above says: `s := s +
x` accumulates, `Keep (pool, a + b)` is refused (par 4.1) or copies,
a `+` that reaches the answer is re-homed.  The decision is
syntactic, over one statement and the typed tree, plus the one fact
the checker enforces -- a callee without `KEPT` keeps nothing -- and
it is deliberately more conservative than the proposal that asked
for it: `x := Text.Keep (a + b)` is not released either, because the
generator does not look through `Keep`.  Built with `-DM9_POISON`,
the runtime writes 0xA5 over every released byte, so a release the
rule got wrong shows as a visibly wrong value, not a usually-right one.

*The first version of this was structural -- the generator tracked
which locals had been assigned a concatenation and copied only a
`RETURN` of one -- and had a hole the runtime test does not: a
callee's result lands in this frame's arena, and `x := F (a, b) ;
RETURN x` returned dangling bytes, shown by a test whose expected
`[efgh]` came back `[ijkl]`.  A frame that never allocated pays one
load at exit for the check.*

**A `+` result stored somewhere longer-lived than the frame is still
refused** where the exit cannot see it: assignment to a module
variable, or a store into a *component* reached through a `VAR`/`OWN`
parameter (a record field, an element, a value pointer's target) --
the re-home looks at the parameter itself, not inside what it points
to -- draws `a concatenation dies with this frame; ...`.  A store
through an `RO` parameter is refused as a write through a read-only
borrow.  The module init body is exempt on the module-variable case,
since there the frame and the module variables share a lifetime --
the canonical `s := s + 'ab'` in a program body.  The instance that
forced the class into the checker was `Parse.ErrAt`, storing a
caller's message into a longer-lived record; it corrupted parser
diagnostics on the day frame pools landed, and had sat in par 4.1's
retention ledger for months.  Stated gaps, all false negatives never
false positives: a frame string carried out inside a returned
`RECORD`, a concatenation stored into a *field or element* of a
local, and taint a conditional sets on only some of its arms.  A `+`
result carrying its pool in its type, the way `PTR T IN pool` does,
would let the compiler place these too; until then a string that must
outlive its frame is declared in the context that needs it, or copied
into a pool that has a name.

**A call's answer is frame storage when its callee built it** (stage
2 of `docs/pool-elision-plan.md`, 2026-09-30).  The signature cannot
say: a pool-less function answering a pointer may answer a view of
its argument (`Text.Trim`), storage from a module pool (a compiler's
string helpers), or -- since the frame form of `NEW` -- storage built
in its caller's arena.  When this was measured, every one of the
corpus's 75 pool-less pointer answers was of the first two kinds, so
the checker reads the body: a procedure ANSWERS FRAME STORAGE when a
`RETURN` of its answers a frame `NEW`, a `+` (in a function answering
a string, a `UTF` being one), a UTF builtin -- `UTF (x)`, `UTF (b)`,
`STR (u)`; `OCTETS (x)` is a view of x and follows it -- a local that
was assigned one of these, or a call to a procedure that answers
frame storage; and, when it takes no pool and
answers a string, when it declares a local `POOL`, because the
generator now re-homes a string answer out of every local pool as it
does out of the frame -- `VAR scratch: POOL` + `DynStr` + `RETURN
DynStr.View (d)` is thereby a string builder that takes no pool.  A
callee that took a pool answers in it unless its `RETURN` says
otherwise.  Such an answer is tainted exactly as a `+` is, with the
callee named: `the answer of Split dies with this frame; it cannot be
stored in module variable saved`.  One relaxation keeps the builder
idiom: a frame value handed to a `KEPT` parameter is refused unless
another `VAR` or `KEPT` argument of the same call is a frame value
too -- `Json.Set (obj, name, v)` on two fresh nodes links storage of
one lifetime to storage of the same lifetime.  Still not seen: an
answer stored into a field of a local, and a call through a procedure
value (no body to read).

### 2.3.1 The interpolation literal — the chain, written as its text

```
Io.ErrLine ($'worker ${w.k} died in batch ${seq}: ${why}') ;
body := $'{"id":"${id}","rows":${n}}' ;
Io.WriteLine ($'${name}: ${mean:8.2} ${sd:.3e} n=${n:6} id ${id:08}') ;
```

`$'...'` or `$"..."` is an **interpolation literal**.  `${ e }` in it
is a **hole**, and `e` is an expression.  The literal IS the
concatenation it replaces: `$'a${x}b'` is `'a' + X + 'b'`, where `X`
is the text of `x`.  So it has no rule of its own.  Its type is
`STR`.  It is built in the frame and released with the statement
that only consumes it, the holes are evaluated left to right, a hole
that raises ends the statement, and a `KEPT` parameter refuses it as
it refuses the chain (§2.3 above, §4.1).

- **The text.**  Every character is itself, except the two
  characters `${`.  A `$` that no `{` follows is a dollar sign and a
  brace outside a hole is a brace, so JSON is written as it reads.
  There is no escape: the text `${` is joined by a `+`.
- **A hole holds one expression, and no string literal.**  The
  quotes of a line then pair the way the eye pairs them.  A value
  that needs a literal gets a name first.
- **What a hole takes as it is:**

  | the type of `e` | its text |
  |---|---|
  | `STR` | itself |
  | `CHAR` | the character |
  | an integer, `I8` to `U64` | its decimal digits |
  | `BOOL` | `TRUE` or `FALSE` |
  | `F32`, `F64` | the shortest decimal that reads back to exactly the value (`Fmt.Short`) |

- **A format**, after a `:` in the hole, for a number:

  | written | the type | text | it is |
  |---|---|---|---|
  | `${i:8}` | an integer | right-aligned in 8, blanks | `Fmt.I64Pad (i, 8, FALSE)` |
  | `${i:08}` | an integer | the same, zeros after the sign | `Fmt.I64Pad (i, 8, TRUE)` |
  | `${x:.2}`, `${x:0.2}` | a real | 2 decimals | `Fmt.Fixed (x, 2)` |
  | `${x:8.2}` | a real | 2 decimals, right-aligned in 8 | `Fmt.FixedPad (x, 8, 2)` |
  | `${x:8}` | a real | the shortest exact form, in 8 | `Fmt.Short (x)`, padded |
  | `${x:.2e}`, `${x:8.2e}` | a real | scientific | `Fmt.Sci`, `Fmt.SciPad` |
  | `${x:e}` | a real | scientific with every digit, 16 decimals | `Fmt.Sci (x, 16)` |

  The format is `[ "0" ] [ width ] [ "." decimals ] [ "e" ]`, written
  with a dot, in one spelling.  A value wider than its field is not
  cut.  The text is the `Fmt` call's of the last column to the
  character: `genforms/GfInterp` holds each form to its twin.
- **The format is checked where the program is compiled.**  An
  integer takes no decimals and no `e`.  The zero fill is an
  integer's.  The decimals are 0 to 17, so a hole with a format
  raises nothing at run time.  A string, a `CHAR` and a `BOOL` take
  no format.  Width and decimals are literals: a width from a
  variable is `${Fmt.I64Pad (i, w, FALSE)}`, by name.
- **A hole needs no import.**  The runtime writes every value, a
  real with the digits `Fmt` writes.  *(For a day a real in a hole
  asked for `IMPORT Fmt`.  The author, 2026-11-20: "add Fmt to the
  runtime".)*
- **Refused, each by name and with the fix:** a `BYTE` (a number or
  a character: `${I64 (b)}`), an enumeration, a record, a slice, a
  pointer (no text form: a function that answers one), a `SLICE OF
  CHAR` (`UTF (s)`), a call that answers nothing, an empty hole, and
  a literal with no hole, which is a plain string.
- **It is not a constant.**  A `CONST` is built with `+` over
  literals and the CONSTs before it (§2.2.4).

What it does NOT do, and must not be taken for:

- **It does not escape.**  `$'{"reason":"${why}"}'` is as wrong as
  the chain was when `why` holds a quote.  The line is
  `$'{"reason":${Json.Quote (why)}}'`.
- **It does not make SQL safe.**  `$'... WHERE id = ${id}'` is an
  injection, exactly as the chain is.  A statement's values stay
  `$1` with the values in brackets (§2.2.5).

*(Since 2026-11-19, by `docs/interpolation-rfc.md`.  Observed need:
a service of 534 lines held 15 statements that built a string from
values, with 17 calls of `Fmt.I64Str`, and the library about 120.
The text and the values alternate in a chain, each change costs a
quote, a `+` and a space, and a reader puts the sentence together
again.  The first draft refused every format in a hole.  The author:
"a rule is only good if it does not go against common sense"; a
column of numbers is the common case.  Probes `interp-*`, nine of the
checker's and five of the parser's; fixture `FxInterp`.)*

### 2.4 Read-only borrow is a parameter mode

`RO` is the fourth binding mode, beside `VAR` and `OWN` and the
default by-value:

```
PROCEDURE F (RO s: STR) ;              (* a read-only borrow *)
EXCEPTION ParseError (RO msg: STR) ;   (* payload fields too *)
PROCEDURE G () : RO STR ;              (* and return types   *)
VAR RO view : STR ;                    (* and locals         *)
```

**RO precedes what it qualifies**, everywhere. It is Ada's `in`: a
read-only binding whose representation the compiler chooses — by value
for slices and scalars, which are already borrows, by reference for
records and arrays, where copying is what the mode exists to avoid.
*(Built 2026-10-30, 0.25.3; until then an `RO` record or array was
copied at every call -- a port measured 0.84 s for ten million calls
with a 10 KB record, against 0.006 s `VAR`.  The call passes the
caller's own storage when nothing the callee can reach writes it --
the argument held by value in the caller's frame, or the caller's own
`RO` parameter, and no `VAR` or `OWN` argument of the call on the
same root; a module variable too when the checker proves the callee,
and all it calls, write no module state (later the same day); and ANY
designator -- storage behind a pointer, an element of a slice or an
array, a VAR parameter's -- when the checker proves the callee writes
nothing but its own by-value bindings and the call's other arguments
run no call that writes (0.25.4, a port's 1.3-1.6 s per ten million
calls to 0.01) -- and a copy made before the call otherwise: a callee
that may write by another path, any value that is not a designator.
A program reads what it read before, the copy's snapshot included;
only the cost moves.)*
Writing through an `RO` binding is an error whatever its type. A
variable declared `RO`, like an `RO` field, may be given a new view
— `view := s` — and nothing may be written through it; what it
views is lent only to an `RO` parameter, as below. *(Checked since
2026-10-03; until then `VAR RO` was parsed and never read. No site
in 428 files here and in two applications wrote through one.)*

**Read-only storage is lent only to an `RO` parameter.** A string
literal, a `CONST`, and whatever an `RO` parameter views are
read-only; a by-value `SLICE` or `GRID` parameter is a borrow the
callee may write through (`s[0] := 'X'`), which is how a procedure
fills a caller's array. So at a call, an argument that is a literal,
a constant, or a designator rooted at an `RO` parameter may go to a
slice or grid parameter only if that parameter is `RO` — the heading
is where the callee promises not to write, and the checker does not
read the body to find out whether it keeps a promise it never made.
Writing through a by-value slice stays legal, and so does everything
writable: a variable, an allocation, the frame string a `+` builds.

*(Observed failure, 2026-10-01, in the released 0.13.0:
`PROCEDURE Up (s: STR)` with `s[0] := 'X'` in its body, called as
`Up ('abc')`, passed the checker and died with SIGSEGV — the literal
is `static const` — and so did an `RO` slice lent onward to a
writable parameter. `museum/write-through-literal.m9`. Counted
before the rule was placed: 164 writes through a by-value slice in
this repository and two applications, every one into a real array,
which is why none had crashed; and three calls handing read-only
storage to a by-value slice, none into a callee that wrote. The rule
at the call costs those three; a rule at the write would have cost
the 164.)*

**The copy is followed too** (since 2026-10-08): a local or parameter
of slice or grid type that an assignment anywhere in the procedure
gives read-only storage -- a string literal, a `CONST`, what an `RO`
parameter or `RO` variable views, a `SLICE` of one, or a name so
marked -- holds it for the whole procedure.  A write through the name
and a lend of it to a writable parameter are refused, naming the
storage and the line of the assignment (`cannot write through t,
which holds a string literal (line 17)`).  Whole-procedure and not
flow-sensitive, as `RO` itself is a property of a declaration; the
empty literal `''` marks nothing, since no write can reach a slice of
length 0.  *(Observed: `t := 'abc' ; t[0] := 'X'` passed both
checkers and died with SIGSEGV from 2026-10-01 to 2026-10-08,
`museum/write-through-copy.m9`.  Measured before building: 0 sites
refused in the 215 files of this repository once the empty literal was
exempted -- `Xml.CharData` starts its buffer as `''`.)*

A module variable is followed across the unit (the same day, later):
before the bodies are checked, every assignment in the unit -- each
procedure's and the module body's -- that gives a bare module
variable of slice or grid type a literal, a `CONST` or a marked module
variable (a `SLICE` of one included) marks it, and the mark enters
every procedure's scope with the variable; what an `RO` parameter
views is marked for that procedure alone.  *(0 sites in the tree.)*

The answer of a function declared `: RO T` is followed the same way
(`t := View () ; t[0] := 'X'` is refused naming the RO answer of
View), and since 2026-10-10 so is the answer of a function that MAY
return read-only storage without saying so -- read off its `RETURN`s:
a string literal (`RETURN 'OK'`), a `CONST` of its module, a view of
one of its `RO` parameters (`Text.Trim`), or the answer of another
such function.  `s := Reason (200) ; s[0] := 'X'` died with SIGBUS
until then.  So is an `RO` field (`t := r.s` with `RO s: STR` in the
record, the field resolved through pointers and elements as a write
is).  A **record** copied from read-only storage copies the views its
fields hold, so the copy carries the mark too (since 2026-10-08): with
`RO r: Rec` and `t := r`, writing the copy itself -- `t.n := 5`, `t.s
:= fresh` -- stays legal, and a write that lands beyond it through a
slice or a pointer a field holds (`t.s[0] := 'X'`) is refused; a field
given storage that is not read-only is *refreshed*, and writes
through that field are legal again (`d := c ; d.defs := NEW (pool,
TermDef, n) ; d.defs[i] := ...`, for the whole procedure, as the mark
itself is).  The region walk holds the whole copy flow by flow beside
it (since 2026-10-29): after `t := r` every field of `t` is read-only
until it is itself given other storage, so a refresh made only on
one branch, before the copy, or after the write, does not count
(`runtime/test/regions/R4Copy*`; until then `fl.rows := NEW (...) ;
fl := r ; fl.rows[0][0][0] := 'X'` wrote into the caller's literal).
An `RO` field and an `RO` answer are held at the CALL
too (since 2026-10-08): lent to a writable slice or grid parameter
they are refused as an `RO` parameter is.  What this does not yet
follow: a call that answers a view without saying `RO`.

On a **field** it annotates the view, not the slot. A field declared
`RO s : STR` holds a slice of storage someone else owns, so writing
*through* it (`r.s[0] := 'x'`) is refused, while assigning the field
itself (`r.s := view`) stays legal — that is how the record gets
filled, and M9 has no separate construction step to put it in. C says
the same thing with `const char *p`: a mutable pointer to immutable
characters. On a **parameter** both are refused, as Ada's `in` does,
because there is no construction to make room for.

The distinction is not theoretical. Enforcing the field rule without
it immediately refused `HttpServer.AddRoute`, which fills a route
table whose fields are borrowed slices — the check found the
difference before a human argued it.

This started life as `[RO]`, an attribute on the type, and the
implementation argued it out of that shape twice in one sitting.
Attached to a named type, `: C.Int [REENTRANT]` parsed as a return
type carrying an attribute and swallowed the *procedure's* own —
every foreign declaration silently lost its `[SERIAL]`. Attached to
the slice, `SLICE OF I64 [RO]` bound it to the element and the
read-only rule stopped firing, which the negative probes caught and a
clean corpus never would have. Both failures came from the same
mistake: the annotation describes the binding, not the type, and
putting it in the type grammar made it collide with everything else
written there.

As a mode the collisions are unreachable rather than handled, the
grammar loses a production instead of gaining one, and the rule
covers records and arrays — which the slice-only attribute could not
express at all. `[RO]` is gone; there is one spelling, which is what
makes the printer's fixpoint mean something.

It is spelled `RO` rather than `READONLY` on the same evidence as
`STR`: 167 repetitions in the corpus. The abbreviation is the one
place this report trades a reader's first glance for a writer's line
width, and it is the owner's call, recorded here as such.

There is no nil pointer. `OPT PTR T` expresses absence, and the
compiler refuses dereference outside an `IF x IS SOME p THEN` guard.
`x IS SOME` and `x IS NONE` with no binder are `BOOL` expressions
(since 2026-10-09: a flag was an IF with a binder nobody used); the
payload is still reached only through a binder, in a condition.
Slices carry their length; indexing is checked; there is no pointer
arithmetic outside UNSAFE modules (§7). `SLICE (s, start, len)` is
the sub-slice, bounds-checked like indexing; start and length, never
an inclusive end — the corpus met the empty string on the first day
and `s[a..a-1]` is not a bank statement. A whole `ARRAY N OF T`
variable is accepted where a `SLICE OF T` is expected: the view of
all N elements, no copy.  A `VAR SLICE OF T` parameter does not take
one: VAR may give it a new slice, which an array cannot hold, and a
value `SLICE OF T` parameter already writes the elements (since
2026-11-06; until then the array's address went through as the slice,
and the callee wrote the wrong memory; probe `array-to-var-slice`).
`SLICE` views storage, so its array must be
one a variable holds: an `ARRAY` a call answers is a value in a
temporary of the statement, and `SLICE (Mk (), 0, 2)` is refused —
name it first (`a := Mk () ; SLICE (a, 0, 2)`); a function answering
a `SLICE OF T` is sliced as it is.

Type extension comes with `IS` tests and type guards — the checked
downcast. *(Observed failure: the hand-rolled Source/FileSource
dispatch used an address round-trip downcast with nothing but faith
between an HttpSourceDesc and a directory path.)*

#### 2.2.1 GRID: N dimensions, checked per axis

`GRID R OF T` is a borrowed N-dimensional view: a pointer, and for
each axis an extent and a stride. **The rank is in the type and the
shape is in the value**, so a subscript list of the wrong length is a
compile error and every subscript is checked against *its own* axis.

```
VAR f : GRID 3 OF F64 ;
f := NEW (pool, F64, nx, ny, nz) ;    (* the arity states the rank *)
x := f[i, j, k] ;                     (* checked on every axis     *)
n := LEN (f, 0) ;                     (* one length per axis       *)
lev := VIEW (f, ALL, ALL, k) ;        (* GRID 2 OF F64, a borrow   *)
col := VIEW (f, i, j, ALL) ;          (* GRID 1 OF F64, strided    *)
```

*Observed failure: `Mat.Get (m, 0, 3)` on a three-column matrix
answered element (1,0) and raised nothing.* `Mat` was written as a
flat `SLICE OF F64` with `d[r * cols + c]` on top, and index 3 is
inside a six-element slice, so the bounds check that M9 promises was
present and could not see the mistake. The shape was arithmetic in
the caller's head rather than a property of the value. With `GRID`
the same call raises `IndexError`. The corpus had three private
answers to "two dimensions" — that multiply, `ZarrStore`'s
rank-agnostic `SLICE OF I64` index, and avoidance — which is the
same signal that produced `DynStr` and `STR`.

`VIEW` takes one argument per axis: an index **drops** that axis,
`ALL` **keeps** it, so the rank of the result is computable by the
checker and a view has a type. A view that keeps no axis is refused
— that is an index, and it should be written as one. `ALL` is a
predeclared identifier rather than a keyword, on the `STR` precedent:
the lexer, the keyword table and the grammar are untouched.

A rank-1 view is a `GRID 1 OF T` and **not** a `SLICE`: a slice is
{pointer, length} with no stride, and the most useful rank-1 view
there is — the column at (i, j) of a 3-D field — is strided.
*(This corrects the design note that preceded the implementation,
which proposed a slice; the report is edited by the compiler.)*

**`GRID (s, n0, ..., nR)` lays a grid over a slice** (since 2026-10-08):
a `GRID R OF T` whose storage is the `SLICE OF T` named by `s`,
row-major, with the extents given -- so a flat buffer read from a
file, or a column of a frame, is indexed as the matrix it is without
a copy.  The extents are integers, at most four of them (the ranks
the runtime writes out), and are held to the slice's length when
the expression runs: a product that is not `LEN (s)` raises
`IndexError` and the grid answered is empty, so nothing is read
through it.  The slice is NAMED by a designator -- a variable, a
field, an element -- because the element type is read off its
declaration (`VIEW` has the same rule); a `SLICE (...)` goes into a
variable first.  A grid laid over read-only storage is a view of it
and carries its mark (§2.4).

Layout is row-major: the last axis has stride 1. That is what the C
back end gives for nothing, and it makes a rule a reviewer can check
by eye — **the innermost loop should index the rightmost axis**.
Where a program wants a different axis order it must allocate it that
way, which is a visible decision rather than an accident.

The strides are stored rather than derived because the shape is
already dynamic, so a general view costs nothing at the access and
buys the interior-axis case. Extents are checked when the view is
taken, not later when it is read.

Requirements measured on a production atmospheric transport model,
45,368 lines of Fortran:
91% of array references are plain `a(i,j,k)` in a loop nest, ranks
run to 8, 91.5% of slices are contiguous and 52 are genuinely
strided, and array expressions are not needed — 369 whole-section
assignments and 13 `FORALL` in 45,000 lines. See `docs/nd-arrays.md`.

---

## 3. Modules and Contracts

M2's separate DEFINITION / IMPLEMENTATION split is retained exactly —
it is the load-bearing wall. M9 widens what the definition must
declare:

```
DEFINITION MODULE ZarrStore ;

TYPE Store ;                       (* opaque *)
TYPE Array ;

PROCEDURE Open (RO url: STR) : SHARED PTR Store
  RAISES IOError, FormatError ;
  (* SHARED because every Array retains its Store *)

PROCEDURE OpenArray (s: SHARED PTR Store ; RO path: STR) : PTR Array
  RAISES IOError, FormatError ;

PROCEDURE GetF64 (VAR a: PTR Array ; RO idx: SLICE OF I64) : F64
  RAISES IOError ;
  (* IndexError needs no declaration: it is a checked runtime error;
     VAR because the array caches the chunk it last decoded *)

PROCEDURE ReadChunk (VAR a: PTR Array ; RO coords: SLICE OF I64)
  : RO SLICE OF BYTE
  RAISES IOError ;
  (* a view into the cache: read it now, do not keep it *)

END ZarrStore.
```

*(These are `corpus/ZarrStore.m9`'s own lines as of 2026-09-27.  The
example used to show `SLICE OF BYTE [RO]` and `VAR a: Array`, a
spelling §2.4 retired and a signature no M9 caller can write.)*

An opaque type is its module's alone: outside the module a value of
it is handed to the module's procedures, and a field or a subscript of
it is refused by name (`opaque-field-select`, `opaque-index`).  Until
2026-12-06 the checker, which loads the implementation, saw the hidden
`RECORD` and passed `n.v`, and the generator, which sees only the
definition, refused it as unsupported.

```
```

Rules:

1. **RAISES is exhaustive and checked** (from Modula-3). A procedure
   may raise only what it declares; a caller must handle or redeclare.
   Failure modes are part of the signature the way parameter types
   are. There are no unchecked exceptions except `Overflow`,
   `IndexError`, `OutOfMemory` and `Poisoned`, which any code may raise
   and any frame may catch — they are the runtime checks of §1.3 made
   catchable, and `Poisoned` (since 2026-11-02, §6) the call into a
   monitor one of them left. *(Observed success to preserve: converting an abort
   into `caught indexException` turned a corrupted stack into a
   loggable event. Observed failure to fix: `HALT` with unflushed
   stdout swallowed its own diagnosis three times in one day; in M9,
   raising and program exit both run pending FINALLY blocks, which
   flush.)*  **A handler catches for its block's guarded sequence and
   nothing else**: not for a statement after the block, not for its
   own body or another handler's, not for the block's `FINALLY`.
   *(Since 2026-10-21, the compiler review's C6: both checkers held
   one handled set for the whole procedure, so a handler anywhere
   counted as catching everywhere.  It hid four escapes in the
   library -- `HttpServer.Serve1`'s close in a `FINALLY` outside its
   handlers, `Syslog.Open`'s handler converting again, a read in
   `RdfTest` whose `ValueRange` only a later block named, a `CHR`
   in `TextTest`'s body -- and six in the applications.  Probes
   `handled-only-inside`, `handled-reraise`; museum
   `handled-flat.m9`.)*  **And an exception is its module and its
   name**: a handler or a `RAISES` clause that names one by module
   covers that module's alone -- `| Csv.ParseError` does not catch
   Json's -- a bare name covers its own module's exception, or, where
   the module declares none, any of that name as before; and a
   module's own `EXCEPTION Overflow` is checked, the exemption being
   for the predeclared three.  *(Since 2026-10-21, the same review:
   the accounting compared bare names.  Probe
   `own-overflow-checked`; museum `handled-by-other-module.m9`,
   `raises-other-module.m9`.)*  A procedure FITS a procedure type
   by the same keys (§2.2.3): the canonical text names each
   exception as the accounting does, `EA.Error` beside `EB.Error`,
   and a bare name in the type covers any of that name.  *(Since
   2026-10-21: the canonical text rendered the names bare, so a
   procedure raising one module's `Error` fitted a type raising
   another's and its exception went past the handler written for
   the type's.  Museum `proc-type-other-module.m9`.)*
2. **PURE** may be declared, and **is checked** — by both checkers,
   held to identical diagnostics. A `[PURE]` procedure has no effect
   observable outside its own frame, which is four refusals:

   - it may not write through a `VAR` or `OWN` parameter — that is
     the caller's binding, and being observable through it is what
     `VAR` is *for*;
   - it may not write a module variable;
   - it may not allocate from a pool it did not declare itself —
     `NEW (pool, ...)` on a caller's pool consumes the caller's
     storage and answers a slice into the caller's arena. A local
     `VAR scratch: POOL` is invisible outside the frame and stays
     legal;
   - **it may call only `PURE` procedures.**

   The last rule is what carries the weight. It makes "no I/O" true
   *without the checker knowing what I/O is*: a foreign procedure
   declares `[SERIAL]` or `[REENTRANT]` and so is never `[PURE]`, and
   neither is `Io.WriteLine`, so neither can be reached from a pure
   body. Purity is transitive by construction rather than by a second
   analysis, and the audit surface it rests on is the one §7 already
   enumerates.

   Writing a local, or a value parameter, is invisible to everyone
   and stays legal — purity here is about *effects*, not about
   assignment.

   **The RAISES clause needs no separate rule**, though earlier
   revisions of this report stated one. Raising is an outcome, not an
   effect, and it is deterministic in the arguments; the only way a
   procedure could raise something *about the world* is through I/O or
   a foreign call, and the fourth rule has already forbidden both.
   The rule was dropped rather than implemented, and the reason is
   recorded here because the alternative — forbidding `ValueRange` —
   would have excluded every checked conversion and made the
   annotation unusable for numeric code.

   *(Implemented 2026-08-31, after this report was caught claiming
   for months that it was verified when nothing looked at it. Three
   probes, `pure-writes-var`, `pure-calls-impure` and
   `pure-allocates`, hold both checkers to the same refusals; five
   procedures in `demo/functional` carry the annotation and are
   accepted, and the two in the same file that are genuinely impure
   are refused by name.)*
3. **Module state is declared.** If an implementation holds mutable
   module-level state, its definition must say `STATEFUL`. This half
   is enforced: an implementation with module-level variables whose
   definition does not say `STATEFUL` is refused, by both checkers.
   A definition without `STATEFUL` therefore has no module state to
   be unsafe about, and is reentrant with respect to its own.

   What is **not** enforced is the second half — that a `STATEFUL`
   non-monitor module is reached by only one thread. §6 states the
   rule, and says what `m9c --review` shows of it since 2026-10-11. *(This
   used to say it was "the last rule in this report with no check
   behind it"; the table at the head of the report is the honest
   list, and it is longer than one.)* *(Observed
   failure: `blosc_decompress` versus `blosc_decompress_ctx` — global
   hidden state, thread-safety documented only in prose.)*

   **A definition's variables are exported, read and written.** A
   `VAR` in a `STATEFUL` definition is the module's own variable and
   an importer names it `Mod.v`, for reading and for writing, as in
   Modula-2 — not Oberon's read-only export (decided 2026-10-04). The
   importer's `Mod.v` is typed as declared, an implementation sees its
   own definition's variables, and every rule about a module variable
   applies to another module's: a frame value from a procedure may not
   be stored in it (§4.3), and a `VAR RO` export is written through by
   no one (§2.4) — which, for a scalar, restricts nothing. The C is a
   constant pointer the exporter publishes (`Mod_v`), with the
   variable's pool beside it when it holds pointers. *(2026-10-04,
   decision 28: until then an importer's `Mod.v` passed the checker
   untyped and was refused by the generator, and an implementation's
   `xs := 5` for its definition's `SLICE OF F64 xs` was passed over.)*
4. **A function answers on every path.** A procedure with a result
   type must reach a `RETURN` or a `RAISE` whichever way control goes;
   one that can reach its `END` is refused, by both checkers, at the
   procedure's heading. The rule is structural, so that a reader
   applies it exactly as the checker does: a `WHILE` or a `FOR` can
   be passed; a `LOOP` only through an `EXIT` of its own; an `IF`
   when a branch can be or it has no `ELSE`; a `CASE` when an arm can
   be (a `CASE` without `ELSE` is total, §2.2); a block when its
   statements or one of its handlers can be. A call is never an
   ending, whatever its callee does — a function whose last act is to
   fail says `RAISE`. *(Built 2026-10-01. Until then nothing in this
   report stated the rule, the tutorial told readers the checker
   enforced it, and neither checker did: a function that fell off
   its `END` answered the zero its result was initialised to — the
   uninitialised-`Result` failure of 2026-08-20, closed for `CASE`
   and left open for every other statement. Measured before it was
   built: of 1,167 functions in this repository and 1,711 in the
   three applications written on it, the rule refused one,
   `Json.ParseValue`, whose last branch called a helper that always
   raises. `museum/fall-off-end.m9` is the piece.)*
5. **A module is named only where it is imported.** A qualified name
   — `Text.Keep`, `Frame.Fr`, `Faults.SizeError` — may be written
   only in a module that says `IMPORT` of its first part, so that the
   `IMPORT` lines of a module are the whole list of what it depends
   on. The definition and the implementation of a module are one
   module here: an import in either serves both. A module names
   itself freely: inside `Clock`, `Clock.time`, `Clock.K`,
   `Clock.Set (x)` and `Clock.Stamp` are `time`, `K`, `Set (x)` and
   `Stamp` (built in 0.27.1; until then the checker passed such a name
   over untyped and only an exception built). It reaches past a name
   the procedure declares itself: beside a parameter `time`,
   `Clock.time` is the module's and `time` the parameter, so a setter
   is `Clock.time := time` (since 0.28.0; the checker gives the
   procedure's name another spelling first, so each variable still has
   one name in every judgement). One form stays refused: a name that
   is also a member in that procedure, a parameter of a procedure
   type say, where the rename cannot follow it (probe
   `module-name-hidden`); rename the parameter. A variable,
   parameter, type or constant
   declared in the procedure, or at the module's own level, is that
   name and not a module's; a binder is, inside the statements it
   binds -- the THEN or DO of its `IS SOME`, the CASE arm, the
   handler -- and nowhere else (since 2026-10-08; until then a binder
   anywhere in the procedure shadowed the module throughout it).
   Refused by both checkers, once a module, at the first place it is
   named. *(Built 2026-10-02. The compiler
   is handed the transitive closure of the imports — it must be, to
   check a signature that mentions a type from a third module — and
   every lookup found any module in it. Observed: the test of
   `Frame` called `Text.Keep` without importing `Text` and compiled,
   because the test library it did import imports `Text`. Measured
   before it was built: 5 sites in 386 files of this repository and
   two applications, one of them a tutorial example; read per unit
   instead of per module the rule would have refused 2,302 sites in
   55 files, every one an implementation leaning on its definition's
   imports, which is why it is not read that way.
   `museum/named-not-imported.m9` is the piece.)*
   **A program module is not imported.**  A bare `MODULE` has no
   definition, so it exports nothing, and an `IMPORT` that names one
   is refused there.  The fix is two units: `DEFINITION MODULE M` with
   the headings and `IMPLEMENTATION MODULE M` with the bodies.  *(Since
   0.28.1.  Until then the checker read a program's procedures like
   any module's, `--check` passed the call, and the generator refused
   it as `callee unsupported yet`.  An agent's first library met it.
   Probe `import-program-module`.)*
   Two definitions may import each other.  Types do not change at run
   time, so each one's generated header carries the names of the
   other's record, monitor, case record, enumeration and opaque types,
   and a build writes every header of the cycle before it compiles any
   module of it.  What a cycle cannot give is a record FIELD that holds
   the other's record by value in both directions -- no order of
   declarations has both complete -- nor, in one direction, unless the
   module holding the field is compiled second; parameters, answers and
   pointers are free.  *(2026-10-22, the author's decision on the compiler
   review's F6 item: not refused.  Until then a clean `--make` failed on
   the partner's missing header, a second run passed on the leftovers,
   and a partner's type in a prototype was `unknown type name'.)*

6. **A name is declared once in its scope.** At a module's own level
   every `CONST`, `TYPE`, `VAR`, `EXCEPTION` and `PROCEDURE` name is
   declared once, across its sections; in a procedure, its
   parameters and its locals together are one scope. A second
   declaration is refused where it is written, naming the line of
   the first, by both checkers. A forward declaration — a heading
   without a body — is closed by the one declaration with a body
   that follows it, and nothing else may close it. A local named
   like a module-level name is a shadow and stays legal (§2.2.4);
   the definition and the implementation of a module are two
   scopes, since the implementation declares again what the
   definition heads. Not covered: an enumeration's members, a
   binder. *(Built 2026-10-03. Observed: `Csv.ColF64` had been
   declared twice, heading and body identical, since 2026-09-10 and
   had shipped in five releases; a CONST in `NetCDF` likewise. The
   checkers had no word for it, and the C compiler never saw the
   procedure: the generator keeps procedures by name, emitted the
   second body and dropped the first, and the program ran. Measured
   before the rule stood: 425 files here and in two applications,
   46 forward declarations in the toolchain and those two.
   `museum/declared-twice.m9` is the piece.)*

7. **A typo in a name is said by the checker, not by the C
   compiler.** Three shapes that the checker's softness had let
   through to the generator are refused where they stand, with the
   generator's own wording: a bare name on the left of `:=` that is
   declared nowhere (`unknown name: x`); a qualified name whose module
   the checker has LOADED and which that module does not declare — no
   procedure, type, constant, exception or exported variable of that
   name (`unknown name: Math.Nosuch -- Math declares no such name`);
   and the type position of a `NEW` naming a type nobody declares
   (`unknown type: Nosuch`, or `unknown type: Mod.T -- Mod declares
   no such type` for a loaded module). The softness contract stands
   where it belongs: a module the checker has not loaded says
   nothing, since that may be a missing import.  A bare type name no
   loaded module declares stayed soft for the same reason until
   2026-10-22; it is refused now (`unknown type: Nosuch -- no module
   declares it; declare it, or write the module it is in (Mod.Nosuch)
   and IMPORT that module`), and a TYPE declared in a procedure, which
   the grammar allows and nothing implements, is refused where it is
   declared. *(Built
   2026-10-08, the owed ledger's three. Observed: `NEW (pool,
   AttrsKids, 64)` with no such type passed `--check` while `Xml` was
   written and surfaced as the generator's `unknown name` without the
   M9 line (2026-10-07); `x := Math.Nosuch + 1.0` was accepted by the
   checker and refused by the generator naming the wrong thing,
   `unknown name: Math` (found by `m9c --show`, 2026-10-05).
   Measured over every `.m9` in the tree with both checkers: nothing
   refused. `museum/undeclared-type-in-new.m9` is the piece.)*
   A fourth shape since 2026-10-22: a member an enumeration or case
   record does not declare, `Hue.Nope` for this module's type and
   `Csv.Kind.Nope` for a loaded module's (`unknown member: Hue.Nope --
   Hue declares no such member`); a name in scope called like the
   type is still that name. *(The review of 2026-10-21, F4: it passed
   `--check` and reached the C compiler as an undeclared identifier.
   Measured over 927 files of the tree and 325 of the applications:
   only the review's own repro refused. Probe `enum-member-unknown`.)*
   A fifth and sixth the same day: an assignment whose target names a
   procedure (`cannot assign to P -- P is a PROCEDURE, not a
   variable`; a bare one read `unknown name`, a qualified one reached
   the C compiler), and a bare exception name in a type position (`Bad
   is an EXCEPTION, not a type`; §5: an exception has no values).
   *(Probes `assign-to-procedure`, `exception-as-type`; the review's
   f2, f2b, k3, k13, k14 and g6 moved, nothing else in the tree or the
   applications.)*
   And five that the generator refused as if they were its own limits
   (`unsupported yet`), each a type error with every type known: a
   subscript of a value with no elements (`r[0]: cannot index -- the
   type R is no array, slice, grid or string`), a field of a value with
   no fields (`n.f: no field f -- the type I64 has no fields`), `LEN`
   of a type name or a scalar (§2.2.1), an `ARRAY` count that folds
   below 1, and a handler's exception qualified by a variable (`| v.E`;
   rule 5: a name in scope is never a module). *(Probes
   `index-not-indexable`, `field-of-scalar`, `len-of-type`,
   `array-count-not-positive`, `handler-qualified-by-variable`; only
   the review's fuzz repros moved, from a generator refusal or a
   misleading one to the checker's.)*
8. **A procedure is declared at module level.** The grammar lets a
   declaration section hold a `PROCEDURE` (§10), and no part of the
   toolchain supports a nested one; it is refused by name at its
   declaration (`a nested procedure is not supported: Inner is
   declared inside Outer; declare it at module level`). *(Since
   2026-10-08; until then the body was skipped and the first call of
   the inner procedure was `unknown procedure: Inner` -- refused,
   with the wrong words.)*
9. **A name is retired by its definition.** A procedure heading or
   a CONST in a DEFINITION may carry `[DEPRECATED 'text']`, the text
   saying what to write instead; a CONST writes it before its `=`:

   ```
   PROCEDURE SetReal (VAR t: PTR Table ; c: I64) RAISES IndexError
     [DEPRECATED 'Csv.SetKind (t, c, Csv.Kind.Real)'] ;
   CONST
     KindF64 [DEPRECATED 'Frame.Data.F64s, by CASE over a column'] = 0 ;
   ```

   The name works as before. Each use from another module gets a
   note, which refuses nothing: `Main.m9:8:8: note: Csv.SetReal is
   deprecated; write Csv.SetKind (t, c, Csv.Kind.Real)`. Uses inside
   the module itself get none. The implementation's heading need not
   repeat the attribute, and the signature comparison leaves it out.
   It is refused anywhere but a definition, and without its text; no
   other attribute carries a text. A deprecated name is removed in
   the release after the one that marked it. *(Since 2026-11-05, for
   the cross-module variant workarounds of `Csv`, `Frame` and `Plot`,
   whose gap closed on 2026-09-15; the example's names were marked in
   0.27.0 and removed in 0.28.0. Probes
   `deprecated-not-in-definition`, `deprecated-without-text`,
   `attribute-text-not-deprecated`, `const-attribute-not-deprecated`.)*

---

## 4. Memory

M9 has no garbage collector.  Storage lives in one of four places:

- **static**: literals, CONSTs and constant tables.  It is read-only.
- **the module**: module variables, the module's pools, `HEAP`.  It
  lives as long as the program.
- **a frame**: a procedure's own arena.  `NEW (T)`, a concatenation,
  a record or array value and a local's storage live there.  A local
  pool (`VAR scratch: POOL`) is frame storage too.  It dies when the
  procedure returns.
- **an owned object**: `NEW (OWN, T)`.  It lives until its one owner
  disposes it, or until the last `SHARED` handle to it goes (§4.2).

The central bet of the language: **Wirth's parameter modes were always
borrows.**  A parameter's mode says what the callee may do with what
it is lent (§4.1).  There are no lifetime annotations, no named
regions in signatures and no borrow syntax.  §9 states the price of
that smallness.

This paragraph states the rules.  Appendix B tells how each came to be
and which program showed it was needed.

### How the checker judges

The checker lowers every procedure, and every module body, to a small
core of ten operations:

| operation | from the source |
|---|---|
| `x := lit` | a literal, a CONST, a constant table |
| `x := alloc R` | `NEW`, a concatenation, `UTF (..)`, a record or array value |
| `x := y` | a copy; of an owner, a move |
| `x := load p` | a field, an element, a pointer step, every binder (`IS SOME`, a `CASE` pattern, a handler's, `FOR IN`) |
| `store p := y` | an assignment through a field, an element or a pointer |
| `x := view p` | `SLICE`, `GRID`, `VIEW`, `OCTETS`, an array lent as a slice |
| `x := call f (a..)` | a call, a call through a procedure value, a foreign call, a bound call |
| `return y` | `RETURN`, and a function's `END` |
| `kill x` | `DISPOSE`, a move into `OWN`, `SHARED (x)`, a `THREAD`'s or `TASK`'s argument |
| branch, join, loop | `IF`, `CASE`, loops, `AND` and `OR`, handlers, `FINALLY`, `EXIT` |

A form the lowering does not know is refused.  So no form of the
source is accepted unseen.

For every place the checker holds the set of **regions** its value
may refer to: static, the module, an owned object, the caller's arena,
what parameter j leads to, a pool, this frame, the stack (a local by
value).  It also holds whether the storage may be **read-only**, and,
for an owned object, whether it is **live**.  A copy, a binder, a
field, an element, a view and a call's answer carry the regions of
what they come from.  `IF` and `CASE` join their arms' sets.  A loop
runs until its sets stop growing.

Four rules judge every program:

1. **Lifetime.**  At a store, a `RETURN`, a `KEPT` argument and a
   `THREAD`'s argument, every region of the value must outlive the
   destination.  Retention, a frame value stored too far and a pool's
   storage outliving its pool are all this rule.  The refusal names
   what was stored and where: `storage of this activation (a frame
   allocation) stored into module variable saved` (probe
   `frame-ptr-to-modvar`), `storage of this activation (an allocation
   in pool scratch) answered to the caller` (`pool-escape-by-shape`).
2. **Read-only.**  A write through a place that may hold read-only
   storage is refused: `a write into storage that may be a literal,
   through rows` (`module-body-ro-write`).  §2.4 gives the `RO` mode.
3. **Liveness.**  A use of a place whose object was killed is refused:
   `use of s after it was DISPOSEd at line 6` (`use-after-dispose`).
   A kill also ends what was derived from the object (§4.2).
4. **Fail closed.**  A value the checker cannot place is unknown, and
   unknown storage outlives nothing: `storage nothing is known of
   stored into what o leads to` (`pool-root-own`).  A full table or a
   loop that does not settle refuses the procedure, with a message
   that says the checker gave up.

A call applies the callee's **summary**: what its answer may refer to,
what it may leave in each `VAR` parameter, which parameters it keeps,
writes through or kills, and which module variables it reads or
kills.  A summary is the callee's own judgement read at its exit.
Summaries are computed bottom-up over the call graph, and to a
fixpoint inside a cycle.  The verdict does not depend on the order of
declarations; the `permute` gate holds that.

A callee the checker cannot read gets the summary its **type**
allows.  That covers a call through a procedure value and a foreign
procedure.  Its answer may refer to any reference argument and may be
read-only.  It may fill each `VAR` parameter from any argument.  It
keeps every `KEPT` parameter.  A procedure that builds its answer in
the caller's arena where the checker cannot see it -- a foreign one,
or an UNSAFE implementation whose C fills the answer -- says so with
`[FRESH]` (§7).  The answer is then taken as built there, also for a
procedure whose body the checker reads (since 0.33.1).

### 4.1 Parameter modes are the borrow checker

| mode | the callee may | the callee may not |
|---|---|---|
| value | read | write through it, lend it as `VAR`, keep it |
| `RO` | read | write through it or anything copied from it, keep it (§2.4) |
| `VAR` | read and write, grow its object (§4.3) | keep it |
| `OWN` | everything; it owns the object (§4.2) | -- |

A **value parameter** of pointer or slice type is a shared borrow.  A
write through it is refused (`write-through-value-ptr`), and so is
lending it, or what it points to, as `VAR` (`lend-value-ptr-as-var`,
`lend-value-ptr-field-as-var`).  "May not write" is one level deep:
an object reached from the parameter through a binder may be written
(`IF h.next IS SOME u THEN u.v := 1 END`), because tree rewriters walk
children that way (decided 2026-10-10).

A **`VAR` parameter** is an exclusive, mutable borrow.  The caller's
alias is suspended for the call.

**`KEPT` declares a retention.**  It is written after the mode (`RO
KEPT msg: STR`).  It says the callee stores the parameter somewhere
that outlives the call: module state, or an object a reference
parameter leads to.  A retention without `KEPT` is refused, and the
message names what the borrow reached: `undeclared retention: borrowed
msg stored into module variable last -- declare KEPT msg`
(`kept-undeclared`).  The declaration sits in the definition module,
where the caller reads it.

- **`KEPT` composes upward.**  A borrow passed to a `KEPT` parameter
  is a retention of the caller's own, which the caller declares in
  turn (`kept-borrow-arg`).  Frame storage passed to a `KEPT`
  parameter is refused, since it dies with the frame: a concatenation
  (`kept-concat-arg`), a frame allocation (`frame-ptr-kept-arg`), a
  view of either (`frame-view-kept-arg`).  `Text.Keep (pool, s)`
  copies into a pool that lives long enough.
- **A carrier is the borrow.**  A copy, a binder, a view, a record
  field, a record or variant value and a call's answer carry what they
  hold.  Storing the carrier is storing the borrow (`kept-via-local`,
  `kept-via-record`, `kept-via-constructor`, `kept-via-answer-record`).
- **Handing back is not keeping.**  A borrow that reaches the answer,
  or a `VAR` parameter's own storage, is handed back to the caller,
  and needs no `KEPT`.  `Text.Split (s)` answers views of `s`;
  `Png.NextTag (s, i, tg)` fills the caller's `tg` with views of `s`.
  The caller that stores the answer durably is the one retaining:
  `the caller's arena stored into module variable last`
  (`kept-via-answer`).  The line between the two is the reference: a
  store *through* a pointer or into a slice's storage reached from
  the parameter keeps; a store *into* the parameter hands back.
- **A `KEPT` pool.**  A `POOL` handed to a `KEPT` parameter must
  outlive the state the callee keeps its allocations in.  Inside the
  callee a `KEPT` pool is the module's.  At the caller, a local pool,
  or a pool in a local's or binder's object, is refused: `the pool
  scratch dies with this frame, and m.Grow may keep it (KEPT)`
  (`kept-pool-local`).  A pool in an owned object dies with its
  owner (`kept-pool-owned-field`).  A pool a parameter brings is a
  retention the caller declares `KEPT` (`kept-pool-forward`).
- **An allocation in a `POOL` parameter** lives in the caller's pool.
  It may be kept in module state only when the pool parameter is
  `KEPT` (`pool-param-into-module`).

A `KEPT` that the callee never needs is not refused.  It costs every
caller the same declaration.

### 4.2 Ownership

`NEW (OWN, T)` gives an object owned by exactly one name.  Lending it
to a value, `RO` or `VAR` parameter borrows it (§4.1).  Assigning it
to a variable or a field **moves** it, and the source cannot be used
after (`use-after-move-assign`).  A procedure that keeps an owned
object takes it as `OWN p: PTR T`, so the definition module shows the
transfer.

Four operations end an owner: `DISPOSE`, an argument to an `OWN`
parameter, `SHARED (x)`, and the argument of a `THREAD` or `TASK`
whose parameter is `OWN`.  Each asks the same questions:

- **A name, not a path.**  Ownership is not followed into a field or
  an element: `DISPOSE through a field or an element of b: ownership
  is not followed into one` (`dispose-through-field`,
  `own-move-through-field`, `shared-through-field`,
  `thread-own-through-field`).
- **A name that owns.**  A borrow, a local nothing gave an owned
  object, a callee's answer that may be what it was lent, a procedure
  value's answer, frame storage and pool storage are refused: `storage
  that p does not own moved into an OWN parameter`
  (`frame-ptr-own-arg`, `own-move-borrowed-answer`), `DISPOSE of r,
  whose object another name owns` (`dispose-borrowed-answer`), `DISPOSE
  of p, which holds storage of this activation` (`frame-ptr-dispose`).
  A pool's storage is freed with its pool (`dispose-pool-interior`).
- **Not twice in one call.**  A name moved into an `OWN` parameter may
  not be lent to the same call (`own-and-lent`).

After the kill, every use of the name is refused, and so is every use
of storage **derived** from the object: a view of a field, an
allocation in a `POOL` field it holds (`NEW (o.pool, T)`), a call's
answer that may view it.  `c := ReadChunk (a, co) ; CloseArray (a) ;
c[0]` is refused.  Storage derived from the object and kept beyond the
procedure makes the kill itself refused: `o is disposed here, and
storage derived from it was kept at line 12`
(`own-pool-answer-disposed`).  A move carries into the next turn of a
loop (`use-after-move-loop`).

In a procedure, a module variable is no owner: its `DISPOSE` or its
move is refused (`dispose-module-variable`, `own-module-variable`).
The module body moves and disposes its own variables.  A variable the
body killed is dead to the module's procedures too: calling one that
reads it is refused (`module-body-dead-read`).

**`SHARED PTR T`** is reference-counted.  `SHARED (NEW (OWN, T))`
consumes the owned pointer and gives the first handle.  The count is
atomic, so a handle to a `[SHARABLE]` record (§6) may be copied and
dropped from any thread.  A handle counts wherever it is copied from a
binding (a name, a field, an element, or `SOME` of one): into a
variable, a field, an element, a record value, a `RETURN`.  `SHARED
(o)` and a call's answer hand over a count of their own.  Each
holder's `DISPOSE` gives up its own count, and the last one frees the
object.  Cycles are the programmer's.

A pointer moved into a field is not freed by `DISPOSE`.  That is a
leak, which the checker accepts.  A double free is what it refuses.

### 4.3 Pools

`POOL` is an arena.  `NEW (pool, T)` allocates one `T` in it, and
`NEW (pool, T, n)` allocates n and gives the `SLICE OF T` over them;
that is the only allocation sized at run time.  The pool frees as a
unit.  **The first argument of `NEW` says who frees the storage**: a
pool's name, `OWN` (§4.2), or a type, for the frame.  No other
allocation exists; `malloc` is visible or absent.

**Storage starts at zero.**  Pool and frame storage is defined-zero,
so there is no uninitialised read.  Two rules follow for pointers:

- A local of type `PTR T` or `SHARED PTR T` (not `OPT`) is given a
  value before it is read, on every path (`read-before-assigned`).
- A pointer field, module variable or `VAR` parameter that is still
  zero holds nothing.  Following it, or copying it out, raises
  `IndexError` with the payload (-1, 0).  A handler tells it from a
  subscript by the -1.

**The frame is the pool that needs no name.**  `NEW (T)` and a
concatenation (§2.3) allocate in the procedure's arena.  Frame storage
that leaves by the front door lives on:

- A function whose answer holds a pointer builds in its caller's
  arena from the start.  So `RETURN NEW (T)`, a returned record with
  pointer fields and a grid reach the caller alive, through any number
  of frames.
- A procedure that sets a reference parameter's target to frame
  storage has its arena adopted by the caller's at exit.  The blocks
  are spliced across, and nothing is copied.

Frame storage stored anywhere else is rule 1's refusal: a module
variable (`frame-ptr-to-modvar`), what a reference parameter leads to
(`frame-ptr-via-var-component`), a `KEPT` parameter, a `THREAD`
(`frame-ptr-to-thread`).  `VAR scratch: POOL` is the way to say "dies
here".  Storage in a local pool is neither adopted nor re-homed at
exit; only a returned string is copied out.  So a local pool's storage
may not leave the frame at all (`pool-escape-on-return`,
`pool-ptr-via-var`, `pool-escape-bare-var`).

**`IN` names the pool of a pointer.**  `PTR T IN pool` as a result
type, or a variable declared `IN pool`, says where the object lives:

- the value must be allocated in that pool: `d is declared IN scratch
  but allocated in p` (`pool-clause-disagrees`);
- it may not hold frame storage: `storage of this activation (a frame
  allocation) held by n, which is declared IN pool p`
  (`frame-ptr-in-pooled-local`);
- it may not be answered past its pool's frame.

**A `VAR` parameter brings its object's pool.**  A `VAR` parameter of
a pointer type, or of a record, array or variant type that can hold a
pointer, is passed with a hidden pool beside it.  `NEW (d, T)` in the
callee allocates there: `Dict.Put (VAR d: PTR Dict ; ...)` grows the
table where the caller's table lives.  The checker names that pool
from the root of the argument at the call.  The generator passes the
pool the checker named; it does not decide one of its own.

| the argument's root | the pool passed |
|---|---|
| a variable declared `IN p` (also `IN r.pool`) | `p` |
| a module variable without `IN` | the module's frame |
| a `VAR` parameter | its own hidden pool |
| a bare pointer: a local without `IN`, a `VAR` parameter, a binder of a call's answer or of a value or `RO` parameter | the pool the object was carved from, asked of the runtime (`m9_pool_of`) |
| any other path from a local without `IN`, a binder of one included | the frame |
| an `OWN` parameter's object | none: refused as unknown (`pool-root-own`) |

A component reached through a value parameter cannot be lent as `VAR`
at all (§4.1).  A bare `STR`, slice or grid `VAR` parameter carries no
pool: its new value is re-homed at exit into the pool of the variable
it came from.  A `THREAD`'s target gets its argument's pool through
the thunk (§6); two threads that allocate in one pool without a lock
are refused (`thread-allocs-shared-pool`).

The price is one pointer argument per such parameter, whether or not
the callee allocates.  It is paid so that the calling convention is
read off the heading alone.  A container therefore offers `New ()`
for a table that dies with the frame and `NewIn (pool)` for one
declared `IN pool`, since the head and the entries share a pool.

## 5. Errors

*(`EXIT`, the loop's own exit, first: it leaves the innermost `LOOP`,
`WHILE` or `FOR` — the meaning the library has always written, a
`WHILE` left early.  From inside a `CASE` arm too, since 2026-10-09:
it was refused there, because C's `break` would have left the switch.
Outside every loop it is refused, and across a `FINALLY` — between
the `EXIT` and its loop — too, since the cleanup would be skipped.
A `LOOP` ends only by an `EXIT` of its own (§3 rule 4), and an `EXIT`
inside a nested `WHILE` or `FOR` is that loop's, not the `LOOP`'s.)*

`RAISE FormatError('dtype is not <f8')` unwinds to the nearest
matching `EXCEPT` clause; `FINALLY` blocks on the way run
unconditionally, and run WHOLE: a cleanup runs with nothing pending,
the exception goes on after it, and one the cleanup raises and does
not handle replaces it. *(Stated 2026-10-21: until then the cleanup
ran with the raise pending, stopped at its first checked statement,
and a callee handling an exception of its own cleared the pending
one, which vanished; `runtime/test/genforms/GfFinallyRaise.m9`.)*
**A call that raised answered nothing**: in
`store := Open (url)` the target is written only when `Open` has
answered, so a handler — and every line after it — finds `store` as
it was, never the zero a failed call left in its result. *(Stated
2026-10-03 when a fixture showed the generator storing first: a
non-`OPT` `SHARED` pointer held NULL after a refused call, and the
program died two lines after the handler. Both generators now
evaluate the right side into a temporary, read the error slot, and
store; measured on the benchmarks, fannkuch is 9% faster for it,
mandelbrot and binary-trees unchanged.)* Handlers name what they
catch:

```
BEGIN
  store := Open (url)
EXCEPT
| IOError (e)     : Log (e) ; RETRY? no — RETURN Fallback ()
| FormatError (e) : RAISE   (* redeclared upward *)
END
```

Exceptions are declared, with their payloads, in the definition
module that owns the failure:
`EXCEPTION ParseError (RO msg: STR ; line, col: I64) ;`
— a RAISES clause may only cite an exception the reader can find.
`Overflow`, `IndexError`, `OutOfMemory`, `Poisoned` and `ValueRange`
are predeclared; the first four are unchecked (the runtime checks of
§3, and the poisoned monitor of §6), ValueRange is checked and raised
by conversions.

A handler selects on the exception, and may bind its payload.
*Specified, and not yet fully checked: matching is by exception name,
so two handlers for one exception distinguished only by their payload
values are not told apart by the checker.* The generator does compare
literal payloads where a handler states them, which is how a handler
for one HTTP status is kept from catching another; the gap is in the
checker's account of which handlers can fire.

There is no catch-all except at a thread's root, and that one is
generated, not written: the grammar's `Handler` names an exception.
Errors are values: an exception's identity and its declared payload
— up to four integers, two reals and three strings, a limit both
generators refuse to exceed — and nothing else; there is no class
hierarchy and no cause chain. *(This paragraph promised "an optional
cause chain" until 2026-09-27; nothing implemented one.)*

**A call that raised answered nothing, as an argument too** (since
2026-10-08): in `F (G (x))` the call `G` is made first, its error slot
read, and only then `F` -- the generated C hoists a raising argument
into a temporary with its own guard, `{ __typeof__(G (x)) m9a1 =
G (x); if (err->exc) goto L; F (m9a1, err); }`, in an assignment, a
call statement, a RETURN, and -- since 2026-10-21 -- an `IF`'s, an
`ELSIF`'s and a `WHILE`'s condition, hoisted where the condition is
evaluated (an `ELSIF`'s in its own branch, a `WHILE`'s inside the loop
before its test, so as often as the condition itself).  In the right
operand of `AND` or `OR`, which is evaluated only when the left decides
nothing (§2.3), the temporaries are made inside the branch that
evaluates it, so they too run only then (since 2026-10-22; until then
the right operand's arguments were not guarded at all, and `p AND F
(b.c)` with `b.c` unset called `F` on a NULL --
`runtime/test/sanitize/SanAndOrRight.m9`).  A `CASE` selector and a `FOR`'s bounds are
evaluated once, and their raising arguments are hoisted before the
switch or the loop (since 2026-10-21).
A `SLICE` whose check fails answers an EMPTY view, so nothing reads
past its storage before the error is seen.  *(The condition case and
the empty view since 2026-10-21, the compiler review's G6:
`IF Count (SLICE (s, 1, k)) > 0` called `Count` with the requested
length over a 3-character string, a read past it under ASan;
`runtime/test/sanitize/SanCondSlice.m9`.)*  **And a selector after a
subscript does not go through what a failed subscript answered**
(since 2026-10-21, the review's G3): a failed index answers the
runtime's poison cell, and the error is tested before a pointer is
followed or a slice taken out of the element is subscripted -- until
then a failed `s[9].q := live` left live's pointer in the cell and a
failed `s[8].q.n := 77` wrote through it into live, both IndexErrors
caught (`runtime/test/sanitize/SanPoisonCell.m9`).  *(Until then one C expression
under one guard: `F` ran on whatever `G` had answered when it raised
-- a zero, a NULL -- before the handler saw `G`'s error; ONEFlux's
report 18, the generator's owed item.  Measured: 3,805 hoists in the
library's generated C, 6.7 to 8.2 MB; fannkuch 1.636 to 1.654 s,
mandelbrot 0.302 s both ways, outputs identical.)*

A payload's strings are COPIED, twice, so they outlive the frame that
built them.  At the RAISE the octets go into a per-thread in-flight
buffer, because the raising procedure's frame and local pools are
freed as the raise leaves it.  Where a handler binds the payload, they
go into the handler's own frame, because the in-flight buffer is
overwritten by the next raise.  Until 2026-10-06 a payload was a view:
`RAISE E ('no such column ' + name)` and a library message built in a
local pool were read back by the handler as whatever had been
allocated over them since, 1000 times in 1000
(`runtime/test/runfix/RaisePayload.m9`).  A string kept past the
handler that bound it must be copied by the program, as any frame
value must.
A `RAISE` evaluates every argument before it writes any field of the
payload (since 0.30.0).  An argument may call a procedure that raises
and catches an exception of its own, which uses the same per-thread
payload.  Until then `RAISE E (502, F (x))` wrote 502, called `F`, and
the handler of `E` read `F`'s field in place of 502
(`runtime/test/runfix/RaiseOrder.m9`).
A handler's binders are typed: `| E (m, n) :` binds `m` and `n` to
the first and second field of E's declaration, at the field's type,
qualified in the module that declared E -- so `s := n` with `n` an
I64 field and `s` a STR is refused as any assignment is, and `'x' +
m` composes.  *(Since 2026-10-08.  Until then a handler's binder had
no type in the checker: `s := code` with an I64 payload was accepted
by checker and generator alike, and library code copied every binder
into a declared local before using it.)*  Of the predeclared
exceptions, `IndexError` carries `(index, length : I64)` — the index
and the length as the check saw them, which for `VIEW`'s dropped axis
is the extent and the axis, and for `GRID (s, ...)` the extents'
product and the slice's length — so `| IndexError (i, n) :` binds
two typed I64s (since 2026-10-09); `Overflow`, `ValueRange`,
`OutOfMemory` and `Poisoned` carry nothing and bind nothing.
Status-code style remains available and encouraged
for *expected* conditions (`OPT`, BOOL returns) — RAISES is for
contract violations and environmental failure, preserving Wirth's
distinction while refusing his conclusion.

---

A call's RAISES is counted wherever the call stands -- a condition, a
CASE selector, a FOR bound included (since 2026-10-11: until then the
checker typed those expressions and did not count them).

One handler arm may name several exceptions, `| Bad, Worse (n) : ...`
(since 2026-10-11): any of them enters the arm.  A binder list binds
alike from each, so it is allowed only when every named exception has
the same fields; without binders the names may differ in their fields.

## 6. Concurrency

Threads are in the language; data races are not.

Monitors (since 2026-10-25, widened 2026-10-26).  A procedure bound to
a monitor holds its lock for its whole body, and the lock is not
recursive.  So a bound procedure may not call another procedure bound
to the same monitor, nor anything that may enter a monitor of the same
TYPE at any depth: both checkers refuse it.  A monitor entered again
through a procedure value, which the checker cannot follow, stops the
program by name at run time; it does not hang.  A per-thread list of
held monitors is checked at each entry.

**A monitor a bug left is poisoned** (since 2026-11-02; stage 5 of
docs/task-plan.md, the author's rules).  A bound procedure can fail half way
through its update, with the shared state half moved.  When
`IndexError`, `Overflow`, `OutOfMemory` or `Poisoned` leaves a bound
procedure, its monitor is marked, and every later call into it raises
`Poisoned` before its body runs: no one reads the half-moved state.
`Poisoned` is unchecked, as the bugs that cause it are, so no RAISES
grows.  A checked exception raised on purpose (`Chan.Closed`) leaves
the monitor as it is: the procedure chose to stop where its state is
whole.  A poisoned monitor is normally never used again: a
supervisor's restart gives its child fresh storage, and a new monitor
starts clean.  One bound procedure marked `[RESET]` is the way back
for a monitor that must outlive its users: it enters a poisoned
monitor too, finds every field zero, as NEW gives a record, and its
normal return cures the monitor.  A `[RESET]` body that fails leaves
it poisoned.  (runtime/test/taskfix/Poison.m9.)

- `THREAD (proc, arg)` starts a thread. `arg` must be of a
  **SHARABLE** type: immutable, or a MONITOR, or an owned value
  being moved into the thread. A MONITOR is shared *by reference* —
  one lock guarding one record is its whole point — so the compiler
  passes its address, and `THREAD (P, gate)` calls a `P` declared
  `VAR g: Gate`. Anything else must already be pointer-shaped.  The
  target is a procedure of the module that starts the thread (the
  thunk is made beside it; an imported target is refused by name
  since 2026-10-08, where it was a link error).  A target that allocates
  through its parameter (`NEW (j, T)` with `j` the parameter, or a
  callee that does) in the pool of a record both threads hold is
  refused, since a pool takes no lock; a `POOL` of the worker's own,
  in a field or as an argument, is the edit (since 2026-10-26).  Since
  rule 2 of the pool elision plan (§4.3) the thread also receives the
  pool `gate` lives in, as `P`'s hidden argument: the pool is exactly
  as shared as the object, and the sharability rule below covers
  both.
  An unhandled `RAISE` inside a thread stops the program with the
  exception's name: par 11 gives every procedure an error slot and
  the caller checks it, and a thread has no caller, so swallowing it
  would make this the one place in the language where an error is a
  silence. **SHARABLE is DECLARED** (since 2026-10-11): `RECORD ...
  END [SHARABLE]` is its author's claim that threads holding it write
  disjoint parts of it — a band each, a monitor field dealing the bands
  out — which no type can prove, so it is written down where a
  reviewer reads it (`m9c --review` lists every one). What a `THREAD`
  is handed and does not MOVE — a pool pointer, a `VAR` parameter's
  pointer, a module variable's — both threads hold, and both checkers
  refuse it unless it is a `MONITOR` or a record so marked. Measured
  before building: 15 of the 16 `THREAD` sites in this repository
  handed over such a record (Mat's three parallel factorisations,
  HttpServer's workers, the tutorial's chapters 11 and 16), each with a
  comment stating the claim the attribute now states; the sixteenth is
  a monitor. It is Send/Sync with Wirth's spelling, declared rather
  than inferred. The `SHARED` count is atomic since 2026-10-18.  *Stated, not
  built, as of 2026-09-27: no checker computed
  SHARABLE or read it from a definition, the SHARED count is not
  atomic, and `THREAD`'s argument was walked by neither checker — the
  generator refused a non-pointer shape and nothing matched the
  argument to the target's parameter or moved it.  The type-and-move
  half was added the same day, in both checkers, held together by
  the probes `thread-argument-type` and `thread-moves-its-argument`:
  `P (VAR r: T)` takes a `PTR T`, a `SHARED PTR T` or a monitor `T`
  by name, `P (p: PTR T)` a `PTR T`, and a bare owned pointer handed
  over is moved and dead in the caller.  The sharability half remains
  a rule the reviewer holds, and the corpus's own thread code keeps
  it by handing a thread an owned value or a monitor and nothing
  else.*
- `MONITOR RECORD ... END` revives Modula-75's monitors, closing a
  fifty-year loop: all access to the record's fields is implicitly
  serialized; `WAIT`/`SIGNAL` condition variables live inside it.
  Field access from outside the monitor's own bound procedures is
  refused, **and checked** — by both checkers, held to identical
  diagnostics. The rule is exact because the binding is: a monitor's
  field may be reached only when the monitor is named by the bare
  first parameter of the enclosing procedure. `w.next` inside
  `Claim (VAR w: Work)` is the binding; `j.w.next` from anywhere
  reaches past it, and so does a second monitor parameter of the same
  type inside a bound procedure — holding one lock says nothing about
  another.

  *(Implemented 2026-08-31. It found four programs reaching into a
  monitor from a module body, and improved all four. Three were
  writing zero over zero: pool storage is defined-zero (§4.3) and a
  module variable is emitted as a zeroed static, so the
  initialisations were redundant as well as unlocked, and deleting
  them is the whole fix. The fourth was a genuine read after a join,
  which became a four-line bound accessor — safe before, provably
  safe now, and the monitor's read side is now part of its
  interface.)*

  **A BOUND PROCEDURE IS ONE WHOSE FIRST PARAMETER IS THE MONITOR
  TYPE**, and it must be `VAR` or `OWN` — by value would copy the
  lock. M9 has no method syntax, so the parameter *is* the binding.
  The generator wraps such a body in the monitor's lock, so the
  serialization above is a property of the emitted code rather than a
  rule to remember, and the release happens at the single exit every
  frame already passes through — a `RAISE` drops the lock for the same
  reason a `RETURN` does. *(Written down when the backend was built;
  the report is edited by the compiler.)*

  `WAIT (m)` and `SIGNAL (m)` name the MONITOR, not a field of it:
  there is one condition variable per monitor, so the monitor is the
  condition. `SIGNAL` wakes every waiter, because with one condition
  variable two threads may be waiting on different predicates and
  waking one risks waking the wrong one. Every `WAIT` therefore sits
  in a loop around its own predicate, where a spurious wake costs a
  re-test and nothing else.
- `TASK (proc, arg)` starts a task: a thread of control far cheaper
  than a `THREAD`, for programs that want thousands of them (a server's
  connections, a simulation's agents). The checker holds `TASK` to
  every rule above by `THREAD`'s own code: the argument's type against
  the target's parameter, the move of an owned value, sharability, the
  target's module, the allocation through a shared pool. A message
  names the statement written (probes `task-argument-type`,
  `task-moves-its-argument`, `task-sharable`). A monitor may be shared
  by tasks and threads together. `WAIT` in a task parks the task, not
  its thread, and `SIGNAL` wakes waiting tasks and threads alike.
  *(Stages 1 and 2 of `docs/task-plan.md`, 2026-11-01. Tasks run on
  CARRIERS, one per core (`M9_CARRIERS` sets the count; 1 runs every
  task on the main thread). The main thread joins as a carrier when
  the module body starts a TASK, and the body is itself a task; a
  `THREAD` that starts one is no carrier, and its tasks go to the
  workers. A carrier with nothing to run takes work from another's
  queue. Scheduling is cooperative: a task runs until it waits, at a
  `WAIT`, at a monitor another holds, or at its end. A blocking call
  (I/O, `Time.Sleep`, a foreign procedure) holds its carrier, and the
  others run on. A task that holds a monitor is not moved, so the
  thread that locked a monitor is the one that unlocks it. The module
  body's end ends every task, as it ends every thread. A task's stack
  is fixed at 256 KB, with a guard page below it. A task that runs
  into the guard stops the program by name ("task stack overflow in
  M.P"). A program whose every task waits, with no `THREAD` alive to
  wake one, stops by name ("every task waits") and lists them. A
  task's `System.KeepAtMost` cap is its own; the large blocks it keeps
  belong to its carrier. On Windows a `TASK` is started as a `THREAD`
  for now: the rules are the same, the scale is not. Measured on an
  M4 Mac (18 carriers): a task starts and finishes in 0.3 us (a
  thread in 12.6 us), a monitor round trip between two tasks takes
  0.13 us (6.5 us between two threads), and a flock of 10,000 birds
  as 1,000 tasks steps twice as fast as with 1,000 threads. A fresh
  stack costs about 2 us, its guard page and first page fault
  included, so starting 10,000 tasks at once costs 3.8 us each. TSan
  is told of every switch and reports nothing over `tasks.sh`'s
  programs. A poller for I/O and preemption are the plan's later
  stages.)*
- Coroutines remain (`TRANSFER`), unchanged since 1978, for when
  concurrency without parallelism is the honest tool. *(Observed:
  on a one-core container, the pthread benchmark's only truthful
  result was correctness; the coroutine demo's determinism was the
  feature.)* **`TRANSFER` is specified and parsed; it is not yet
  generated** — no corpus program has needed it, and by this
  report's own rule a feature is built when a program forces it.
  `THREAD`, `TASK`, `MONITOR`, `WAIT` and `SIGNAL` are generated and in use.

A `STATEFUL` non-monitor module is not to be touched by more than one
thread. **The compiler does not refuse a breach**, and the sentence is
written here as an admission: earlier drafts said "enforced, not
documented", and that was false. What is
enforced is that module state must be declared at all (§3.3). What is
SHOWN, since 2026-10-11, is every `THREAD` whose target — or a
procedure it calls that the checker can follow, across modules —
WRITES a variable of a `STATEFUL` module: an assignment rooted there, a
`VAR` or `OWN` argument, an allocation in a module `POOL`, a `DISPOSE`.
`m9c --review` lists each under TRUSTED with the write it reaches.
Reading is not listed (a threshold set before the threads start is
the idiom), nor a write that passes through a `MONITOR` on its way
(the variable's own type, or a field's). It is a list and not a
refusal because the one site measured over 637 files, a fault
counter the zarr proxy's reaper thread bumps, is correct: the thread
is joined before the counter is read, and no checker sees a join.

The related rule that a THREAD may not reach a `[SERIAL]` foreign
procedure was removed rather than repaired, and §7.2 records why: it
walked a per-unit call graph and so could not see across a module
boundary, which is every case it existed for. Its replacement is
emitted code, not analysis.

---

## 7. Foreign Interface

```
UNSAFE DEFINITION MODULE FOR "C" cblosc ;

PROCEDURE DecompressCtx = "blosc_decompress_ctx"
  (src: C.ConstPtr ; dest: C.MutPtr ; destsize: C.SizeT ;
   nthreads: C.Int) : C.Int
  [REENTRANT] ;

PROCEDURE Decompress = "blosc_decompress"
  (src: C.ConstPtr ; dest: C.MutPtr ; destsize: C.SizeT) : C.Int
  [SERIAL] ;

END cblosc.
```

0. Foreign symbol names are bound as string literals — 
   `PROCEDURE DecompressCtx = "blosc_decompress_ctx" (...)` — because C
   names contain underscores and M9 identifiers do not. The two
   namespaces never mix. *(Found by the lexer, 2026-08-20: the first
   report revision forced by implementation, in the Wirth tradition of
   compilers editing their own specifications.)*
1. Foreign signatures use only `C.*` ABI types — `C.Int`, `C.SizeT`,
   `C.Double`, `C.LongDouble` — never native M9 types. The
   LONGREAL/long-double confusion is unrepresentable: if you mean the
   x87 format you must write `C.LongDouble`, and it does not convert
   to `F64` without an explicit, checked call. *Specified, and not yet
   checked: the checker currently treats `C.*` conversions as
   raise-free, so a narrowing one does not appear in a `RAISES` set
   that ought to carry `ValueRange`.*
2. A foreign unit NAMES WHAT IT LINKS: `UNSAFE DEFINITION MODULE
   FOR "C" cnc LINK "netcdf" ;` — after the unit's name, `LINK` and
   one or more strings: a library name (`-lNAME` on the line), a word
   beginning with `-` as it is (`"-l:libblosc.so.1"`, GNU ld's
   spelling for a library without its development package; `-lblosc`
   where ld64 or mingw's ld links), or a shim source beside the
   runtime (`"pgshim.c"`).  `m9c` puts the closure's words on every
   link it supplies — the flagless `-o`, `--so`, `--run`, `--cell` —
   so a program that imports NetCDF, Grib, ZarrStore or Pg links
   with no flag, and a line taken over after `--` names them itself.
   (2026-10-09; until then each was a hand link line, and `--run`
   could not run a program that called blosc or netCDF.)  `LINK` on
   a unit that is not `FOR "C"` is a parse error.
3. Every foreign procedure declares `[SERIAL]` or `[REENTRANT]`.
   **`[SERIAL]` is serialised by the compiler, not forbidden by it:**
   the generator emits one monitor per FOR-C unit — the state such
   procedures share is the *library's*, not the procedure's — and
   brackets every call to a SERIAL procedure with it, so a thread that
   arrives while another is inside waits. The blosc trap becomes
   impossible rather than diagnosable.

   *This replaces an earlier rule that a THREAD reaching a SERIAL
   procedure was a compile error. That rule was unenforceable: the
   check walks a per-unit call graph, so it could not see a SERIAL two
   modules away — which is every realistic case, and exactly the case
   it existed for. Measured with the gate removed, eight threads on a
   read-modify-write library lose 85% of their updates; with it, none.
   Uncontended the lock costs about twenty nanoseconds against a
   foreign call costing microseconds, and it is not measurable in a
   real program's GRIB decoding: one field, 2.05 s before and after.*

   The arguments of a foreign call are evaluated before the call, and
   before the gate is entered (since 2026-10-26).  A raising argument
   is tested before C sees the zero it answered.  No argument runs
   inside the gate, so `F (G (x))`, both `[SERIAL]` in one unit,
   enters G's gate and leaves it before F's.
4. UNSAFE modules are the only place pointer arithmetic, unchecked
   casts, and NIL exist. They are grep-able, listable, and small —
   the audit surface is enumerated. (Modula-3's best idea, kept
   whole.)
5. `ADR` gives C the address of M9 storage (since 2026-10-26).
   - Of read-only storage, or of a `UTF`, it is a `C.ConstPtr`, which a
     `C.MutPtr` parameter does not take.
   - Of a variable whose type holds a reference (a record or array of
     strings or pointers), it is refused unless the procedure states
     `[FRESH]`.
   - `[FRESH]` is allowed only in an UNSAFE implementation. It says
     that the procedure's C fills such a descriptor with storage it
     builds in the caller's arena. The checker cannot read that C, so
     the attribute is the stated effect, and the region judgement takes
     the answer as built there. `Io.ReadFileUtf` is the library's one.
   - The attributes are closed: a procedure takes `[PURE]`, `[RESET]`
     (bound to a monitor, §6), `[DEPRECATED 'text']` (in a definition,
     §3 rule 9) or, in an UNSAFE implementation, `[FRESH]`; a CONST
     in a definition `[DEPRECATED 'text']`; a record `[SHARABLE]`; a
     foreign procedure `[SERIAL]` or `[REENTRANT]`. Any other name is
     refused, where it was ignored.
   - `m9c --review` counts every `ADR` site under TRUSTED, the
     descriptors apart.

---

## 8. What M9 Refuses

In Wirth's honor, the refusals are specified as firmly as the
features:

- **No macros. No conditional compilation.** One program text, one
  meaning.
- **No operator overloading.** `+` is machine addition; `Mat.Add` is
  matrix addition; the auditor is never wrong about cost or meaning.
- **No implicit conversions**, including int-width widening.
- **No inheritance beyond single type extension.** No multiple
  inheritance, no interfaces-as-hierarchy; a CASE RECORD with a total
  CASE covers closed variants better.
- **No exceptions as control flow.** RAISES is for failure; a
  procedure that raises and handles its own exception is writing a
  GOTO with a longer name.  *(This item said "the compiler warns" on
  it until 2026-09-27; the checker has no warning channel and never
  did.  It is a rule the reviewer holds.)*
- **No async/await.** Threads, monitors, and coroutines compose; a
  second color of function does not.
- **No reflection, no runtime code generation.**
- **No Pascal-style WITH.** `WITH r DO` injects a record's fields
  into scope, so adding a field to the record silently rebinds
  identifiers in every WITH block over it — meaning-shift at a
  distance, by the language itself. Wirth deleted it in Oberon; M9
  never admits it. An unqualified name whose referent depends on a
  scope stack is not a bank statement. (The Modula-3 binding form is
  a separate question — §9.4.)
- **No compiler-flag semantics** — repeated because it was violated
  twice today by respectable compilers.

---

## 9. Open Problems, Stated Honestly

1. **The §4.1 bet is a restriction, not a solution.** Parameter-mode
   borrows plus move-only ownership plus pools cover, by the
   evidence of one afternoon, everything the zarr stack needed — but
   they *forbid* rather than *check* the hard patterns: doubly
   linked structures, caches handing out references into themselves
   (`ReadChunk` answers an `RO SLICE` the caller may not retain
   it — the FPC cache-aliasing hazard becomes illegal instead of
   documented), iterator invalidation. Rust checks these; M9 makes
   you restructure into pools, indices, or copies. That is a real
   expressiveness price paid for a specification that fits on one
   page. Whether the price is right is the experiment.
2. **RAISES ergonomics.** Java demonstrated that checked exceptions
   plus deep call graphs breed `throws Exception`. M9's mitigations —
   few checked types, error values not hierarchies, OPT for the
   expected case — are hopes, not proofs.
3. **SHARABLE at module boundaries** interacts with opaque types; the
   definition must state it, which leaks one bit of implementation.
   Accepted, grudgingly — and since 2026-10-11 it is stated, never
   inferred: `RECORD ... END [SHARABLE]` in the declaration.
4. **WITH as explicit binding — a pre-registered candidate.**
   Modula-3's `WITH v = expr DO ... END` names one evaluation of a
   deep path; no scope injection, no capture. Under §4.1 it reads as
   a scoped borrow with a visible region — likely the shape nested,
   machine-written tooling wants for the human reader (`WITH row =
   SLICE (m.data, i * m.cols, m.cols) DO`), and it is coherent with
   VAR-parameter borrow machinery. It is not in the language because
   no observed failure demands it yet: completing Json.m9 produced
   zero moments that wanted it, and CASE binding plus `IS SOME`
   already destructure the old WITH use cases. **Adoption trigger,
   decided by rule:** if the P3 contortion ledger shows repeated
   copies or restructurings that a scoped alias would dissolve, WITH
   comes in as part of that revision. Costs on record: one or two of
   the ≤100 grammar productions, and a second borrow-introduction
   site the checker must track.
5. **Bootstrap — settled.** The plan was a single-pass compiler in
   the Wirth tradition emitting C11 without UB, then self-hosting.
   It self-hosts. The lexer, parser and code generator are M9
   (`corpus/Lex.m9`, `Parse.m9`, `Gen.m9`), and the fixpoint is
   checked rather than asserted: stage 1 is C from the host
   generator, stage 2 is C from the M9 generator compiled by stage 1,
   stage 3 the same again — **stage 3 = stage 2 = stage 1, the C of every bootstrap module (41 today, 26 when this was first written)
   byte-identical**, with the host compiler out of the loop
   (`runtime/test/bootstrap.sh`). The checker exists on both sides
   and the two are held to identical diagnostics, text and
   line:column, over every probe.

   The ownership checks stayed local — procedure at a time, no global
   inference — and that locality is what keeps both the compiler and
   the mental model small. It is the same locality Wirth used to keep
   compilation fast on a Lilith, and it survived contact: `m9c`
   checks and generates the whole standard library in well under a
   second, and the C compiler is the rest of the build.

6. **Pre-registered, not built.** Each of these has a shape and an
   adoption trigger fixed in advance, so the decision to build it is
   made by evidence rather than by whoever is typing. This is the
   same rule §9.4 applies to WITH, and it exists because a language
   that grows by mood does not fit in one head.

   | candidate | shape | trigger |
   |---|---|---|
   | ~~Enumerations~~ | **built 2026-09-15, released in 0.10.0** (§2.2.2): `TYPE Colour = (Red, Green, Blue)`, `ORD`, the checked conversion `Colour (i)`, `NAME`, `FOR` over the members, `ARRAY Colour OF T`, a total `CASE` with no `ELSE`.  The trigger had been met three times over when it was measured (`Lex.KwName`, `Lex.KindName`, `HttpServer.Reason`; `docs/enum-plan.md`).  The array CONSTANT indexed by an enumeration — `ARRAY Colour OF I64 = [...]` — is NOT built: it is the aggregate constructor below wearing an index type | *was:* a second hand-rolled code-to-name table |
   | `SET` and `IN` | a word-set over a small enumeration | a membership test over an **enumeration** with more alternatives than an `OR` chain carries comfortably. *Counted 2026-10-01, and the count is zero:* of 72 membership tests of three or more alternatives in 208 files (this repository and two applications), 29 are over strings, 19 over characters, 18 over named integer codes (median 4 alternatives, at most 7), 6 over integer literals, and **none over an enumeration** -- there are four enumeration types in those trees and no program asks which of several members a value is. The string lists, the largest class and the only long ones (one of 96), are a constant table and `Text.OneOf` (§2.2.4), and the compiler's own eight went that way the same day. *Was:* "a second hand-rolled membership table", which counted tables of any kind and so read as met eleven times over; the 89-member one would not have fitted a machine word in any case |
   | ~~`Bits.And/Or/Xor/Shl/Shr`~~ | **built 2026-09-27** as `corpus/Bits.m9`, a library module and not a language change: And, Or, Xor, Not, Shl, Shr (logical), Test, Count, bound to `static inline` C operators in the runtime header so the generator needed nothing. Two things moved from the pre-registration. It is on **I64** read as its two's-complement pattern, not unsigned: every caller in the corpus held its bits in an I64 (a generator state, a flag column, the bytes of a little-endian integer), and U64 is the type the generator serves worst, so an unsigned-only module would have cost two checked conversions per call for no safety. And the trigger was not a hash map but bit work in the applications built on the corpus, which is the demand the table exists to record. Shift counts are checked: outside 0..63 is `ValueRange` by name, where C says undefined | *was:* the first program that needs bit manipulation |
   | ~~Procedure types~~ | **built 2026-09-27** (§2.2.3): named, structural, top-level procedures as values, `OPT` for a variable or field, calls through a value checked against the type and raising its `RAISES`.  The trigger -- "a second program whose operations cannot be enumerated; defunctionalisation has produced something better twice" -- had been met four times over when the review of that day counted: a route table, a push interface, a record the loop drives, a reverse-communication MINPACK, each recorded by its author as the absence of this feature | *was:* CLAUDE.md's pre-registration; this table never carried the row |
   | An **aggregate constructor** | `[a, b, c]`, and a record value `Row (200, 'OK')`, usable as a CONST | **BUILT** (§2.2.4): the array half 2026-10-01 -- a `CONST` whose value is `[ e1, ..., en ]` of literals is a constant table -- and the record half 2026-10-05, decided by the author without waiting for the trigger: `Row (200, 'OK')`, positional, as a `CONST`, a table element and a value in statements. *Trigger, as it was:* something needs to **enumerate** a mapping the program also uses -- the routes-as-data precedent, where `OpenApi` derives the document from the router rather than being maintained beside it |
   | A typed `CONST` | `CONST Pi : F32 = 3.14159...` | a program must reproduce a foreign constant bit for bit and cannot |
   | **Pool elision** | `NEW (T)` with no pool lands in the frame and its arena is ADOPTED by the caller's at exit when the result points into it; a `VAR` pointer parameter carries its object's pool implicitly; `HEAP`, a program's pool and an object-held cache stay named (`docs/pool-elision-plan.md`) | *met 2026-09-30; rules 1 and 2 BUILT the same day (stages 1 to 3 of the plan), the corpus moving module by module -- Text, Json, Dict, ApiSpec so far:* the parameter carried no signal -- 98% of allocating corpus procedures take one, and across the four trees (corpus, zarr proxy, FLEXPART, flexinv) between 1% and 10% of the 18,600 pool mentions name a lifetime that is not a frame |

   *Measured 2026-08-31, and it corrected two things this table used to
   say.* First, these are **separable**, and a constant lookup table
   needs the aggregate constructor and **not** the typed CONST: the
   element type is inferable from `[Row (200, 'OK'), ...]`, so nothing
   has to be annotated. Of the four forms, `CONST X : I64 = 5` and
   `[1, 2, 3]` are parse errors -- there is no array constructor in the
   grammar at all -- while `CONST R = Row (200, 'OK')` already parses
   and passes the checker, and only the generator refuses it (*const
   form unsupported yet*). So the record half is nearly there and the
   array half is a production.

   Second, the typed-CONST trigger used to be a repetition count, and
   that count is now **zero** in this repository -- the two modules
   that motivated it moved to another one. The count was the wrong
   trigger anyway: the argument for a typed CONST is bit-exactness,
   not ergonomics. The one-ulp example this report used to cite does
   not reproduce -- `180/pi` narrowed from F64, and the F32 nearest
   the exact value, are the same bits (`42652ee1`) -- so the trigger
   is restated as the property that would actually be violated.

   **What a constant table would buy over a `CASE` that answers a
   string** -- which works today and compiles to a jump table -- is
   exactly enumerability: the arms of a CASE cannot be walked, while a
   table can be printed, checked for duplicates, and used to derive a
   document. That is the argument routes-as-data won on, and it is why
   the trigger is written that way rather than as "the ELSIF chain was
   ugly": that chain should have been a CASE, and a CASE needs no new
   language at all.

   The cost of each is written down with it, so adoption is a
   measurement and not an argument.

---

## 10. Grammar (complete, in Wirth's own EBNF)

Seventy-nine productions; the ceiling is one hundred, and past it a
feature dies.  (The seventy-third is `Aggregate`, 2026-10-01: a
bracketed list is the value of a `CONST`.  `ArgList` and `Arg`,
2026-11-19, make it a whole argument too (§2.2.5).  No expression
opens with a bracket, so `[` inside an expression is still only a
subscript.)  Sixty-three keywords: the fifty-eight the language was
designed with, plus RO, GRID, KEPT, LINK and TASK (2026-11-01), each appended to the table
rather than inserted into it, because a token code that moves is a
code no one can rely on. A source may nest at most 1000 levels -- each
nested expression, statement and type is one, and so is each further
operand of a chain like `1 + 1 + ...` -- and a type at most 100: the
parser refuses deeper with the line and column, since every later pass
walks the tree by recursion and a deeper one ran the compiler's stack
out with no message (2026-10-21). Terminals are quoted; ident, number (IntLit, RealLit,
CharLit), and string are lexis (§2). Comments are lexis too, and
appear in no production: the lexer records them beside the token
stream and the parser never sees one.

```
SourceFile  = Unit { Unit } .
Unit        = Definition | Implementation | Program .
Program     = "MODULE" ident ";" { Import } { Declaration }
              [ "BEGIN" StmtSeq ] "END" ident "." .
Definition  = ["UNSAFE"] ["STATEFUL"] "DEFINITION" "MODULE"
              ["FOR" string] ident ["LINK" string { "," string }] ";"
              { Import } { Declaration } "END" ident "." .
Implementation = ["UNSAFE"] "IMPLEMENTATION" "MODULE" ident ";"
              { Import } { Declaration }
              [ "BEGIN" StmtSeq ] "END" ident "." .
Import      = "FROM" ident "IMPORT" IdentList ";"
            | "IMPORT" IdentList ";" .

Declaration = "CONST" { ConstDecl } | "TYPE" { TypeDecl }
            | "VAR" { VarDecl } | "EXCEPTION" { ExcDecl } | ProcDecl .
ConstDecl   = ident [ Attrib ] "=" ( ConstExpr | Aggregate ) ";" .
Aggregate   = "[" Expr { "," Expr } "]" .
TypeDecl    = ident [ "=" Type ] ";" .
ExcDecl     = ident [ "(" FieldSeq ")" ] ";" .
VarDecl     = IdentList ":" Type ";" .
ProcDecl    = ProcHead ";" | ProcHead "=" ProcBody ";" .
ProcHead    = "PROCEDURE" ident [ "=" string ] "(" [ Params ] ")"
              [ ":" Type ] [ "RAISES" QualidentList ] [ Attrib ] .
Params      = Param { ";" Param } .
Param       = [ "VAR" | "OWN" | "RO" ] [ "KEPT" ] IdentList ":" Type .
Attrib      = "[" ident [ string ] "]" .
ProcBody    = { Declaration } Block ident .

Block       = "BEGIN" StmtSeq [ "EXCEPT" Handler { Handler } ]
              [ "FINALLY" StmtSeq ] "END" .
Handler     = "|" Qualident { "," Qualident }
              [ "(" HandlerArg { "," HandlerArg } ")" ] ":" StmtSeq .
HandlerArg  = ident | number | string .

Type        = Qualident | ArrayType | GridType | SliceType | RecordType
            | CaseRecordType | MonitorType | PtrType | OptType
            | SharedType | EnumType | ProcType .
EnumType    = "(" IdentList ")" .
ProcType    = "PROCEDURE" "(" [ ParamList ] ")" [ ":" [ "RO" ] Type ]
              [ "RAISES" Qualident { "," Qualident } ] .
ArrayType   = "ARRAY" ConstExpr "OF" Type .
GridType    = "GRID" ConstExpr "OF" Type .
SliceType   = "SLICE" "OF" Type .
RecordType  = "RECORD" [ "(" Qualident ")" ] FieldSeq "END" [ Attrib ] .
CaseRecordType = "CASE" "RECORD" Variant { Variant } "END" .
Variant     = "|" ident [ ":" FieldSeq ] .
MonitorType = "MONITOR" "RECORD" FieldSeq "END" .
FieldSeq    = [ FieldGroup { ";" FieldGroup } ] .
FieldGroup  = IdentList ":" Type .
PtrType     = "PTR" Type [ "IN" Designator ] .
OptType     = "OPT" Type .
SharedType  = "SHARED" "PTR" Type .

StmtSeq     = [ Statement { ";" Statement } ] .
Statement   = Assign | ProcCall | If | While | For | Loop | "EXIT"
            | Case | Return | Raise | Dispose | Block
            | ThreadStmt | WaitStmt | SignalStmt | TransferStmt .
Assign      = Designator ":=" Expr .
ProcCall    = Designator [ "(" [ ArgList ] ")" ] .
If          = "IF" Expr "THEN" StmtSeq
              { "ELSIF" Expr "THEN" StmtSeq }
              [ "ELSE" StmtSeq ] "END" .
While       = "WHILE" Expr "DO" StmtSeq "END" .
For         = "FOR" [ "[" "INRANGE" Expr "]" ] ident
                ( ":=" Expr "TO" Expr [ "BY" ConstExpr ]
                | "IN" Designator )
              "DO" StmtSeq "END" .
Loop        = "LOOP" StmtSeq "END" .
Case        = "CASE" Expr "OF" CaseArm { CaseArm }
              [ "ELSE" StmtSeq ] "END" .
CaseArm     = "|" CaseLabel { "," CaseLabel } ":" StmtSeq .
CaseLabel   = ConstExpr [ ".." ConstExpr ]
            | ident "(" IdentList ")" .
Return      = "RETURN" [ Expr ] .
Raise       = "RAISE" Qualident [ "(" ExprList ")" ] .
Dispose     = "DISPOSE" "(" Designator ")" .
ThreadStmt  = ( "THREAD" | "TASK" ) "(" Expr "," Expr ")" .
WaitStmt    = "WAIT" "(" Expr ")" .
SignalStmt  = "SIGNAL" "(" Expr ")" .
TransferStmt = "TRANSFER" "(" Expr "," Expr ")" .

Expr        = Disj [ "IS" IsTarget ] .
IsTarget    = "SOME" [ident] | "NONE" | Qualident .
Disj        = Conj { "OR" Conj } .
Conj        = Rel { "AND" Rel } .
Rel         = SimpleExpr [ Relation SimpleExpr ] .
Relation    = "=" | "#" | "<" | "<=" | ">" | ">=" .
SimpleExpr  = [ "+" | "-" ] Term { AddOp Term } .
AddOp       = "+" | "-" | "+%" | "-%" .
Term        = Factor { MulOp Factor } .
MulOp       = "*" | "/" | "*%" | "DIV" | "MOD" .
Factor      = number | string | Interp | "TRUE" | "FALSE" | "NONE"
            | "SOME" "(" Expr ")" | "SHARED" "(" Expr ")"
            | NewExpr | SliceExpr | GridExpr
            | Designator [ "(" [ ArgList ] ")" { "." ident | "[" Expr "]" } ]
            | "(" Expr ")" | "NOT" Factor .
Interp      = "$" quote { character | Hole } quote .
Hole        = "${" Expr [ ":" Format ] "}" .
Format      = [ "0" ] [ digits ] [ "." digits ] [ "e" ] .
NewExpr     = "NEW" "(" ( "OWN" "," Qualident | Designator { "," Expr } ) ")" .
SliceExpr   = "SLICE" "(" Expr "," Expr "," Expr ")" .
GridExpr    = "GRID" "(" Expr { "," Expr } ")" .
Designator  = ident { "." ident | "[" Expr "]" } .

Qualident   = ident [ "." ident ] .
QualidentList = Qualident { "," Qualident } .
IdentList   = ident { "," ident } .
ExprList    = Expr { "," Expr } .
ArgList     = Arg { "," Arg } .
Arg         = Expr | Aggregate .
ConstExpr   = Expr .
```

Notes, each a decision:

1. **Relations bind tighter than AND, AND tighter than OR** —
   a departure from Wirth, decided by evidence: the corpus, written
   naturally, says `WHILE i < total AND hEnd = 0` in six places and
   not once the parenthesized Modula-2 form. AND and OR evaluate
   left-to-right and short-circuit. NOT stays at Factor.
2. **Attributes are bracketed identifiers, not keywords** — PURE,
   SERIAL, REENTRANT, RO are plain idents; the legal set and
   placement are semantic rules. This resolves the draft-0.1
   inconsistency where §10 quoted PURE as a terminal while the
   lexer's keyword table had no such entry. One attribute carries a
   string, `[DEPRECATED 'text']` (§3 rule 9). A CONST's attribute
   stands before its `=`: after the value, `0 [` would read as an
   index.
3. **EXCEPTION is a declaration** — RAISES names must come from
   somewhere a reader can find (§5). One new keyword; 58 total.
4. **`IS` parses as the loosest operator** but the binding forms —
   `x IS SOME p`, `x IS SubType` — are legal only as the whole
   condition of IF, ELSIF, or WHILE; the bound name lives in the
   guarded suite. Elsewhere IS is a plain BOOL test with no binding.
5. **THREAD, TASK, WAIT, SIGNAL, TRANSFER are statements**, not
   expressions: nothing to bind, nothing to forget to bind.
6. **NEW's first-argument ambiguity** (a pool's name vs a type's)
   is resolved by name resolution, not grammar — both parse as the
   same shape, and `NEW (a, b)` is the pool form when `a` is a
   variable and the frame form with extent `b` when `a` is a type
   (§4.3); `OWN` in that position is the owned heap (§4.2).
7. The lexer's `^` token is bound to nothing: `.` selects through
   PTR (Oberon's implicit dereference). It stays lexed and reserved
   until P3 decides whether explicit dereference earns a place.
8. **A source file holds one or more units** — the corpus keeps a
   definition, its foreign modules, and its implementation together
   in one file, and the grammar follows the corpus.
9. **A call's answer may be selected from** — `F (x).f`, `F (x)[i]`,
   `Mk (n).p.b` — in an expression, never as a target: it has no
   storage to assign to.  The answer's type is the callee's DECLARED
   result, so a call through a procedure value is not selected from
   (assign the answer first).  The answer is held in a temporary, and
   a call that raised is not selected from.  Added 2026-10-09: an
   agent porting to M9 wrote it three times in two stages, and naming
   the intermediate each time was a round of its own.

---

## 11. The C11 Mapping

Normative. The back end emits C11 with no undefined behaviour relied
upon; where a check needs `__builtin_add_overflow` and friends, that
is a stated toolchain requirement (GCC ≥ 5 / Clang ≥ 3.8), not UB.

Generated C is meant to be read, and it stayed that way for a reason
that outlived its first one: the C was the audit surface before the
compiler self-hosted, and it is now the **bootstrap** — the generated
C for the toolchain is checked into the repository, so a machine with
nothing but gcc builds the compiler from source, and a gate proves
that tree is what the M9 sources in the same commit produce.

**Types.**

| M9 | C11 |
|---|---|
| `I8..I64  U8..U64` | `int8_t..int64_t  uint8_t..uint64_t` |
| `F32  F64` | `float  double` (IEEE 754 asserted at compile time) |
| `BYTE` | `uint8_t` |
| `BOOL` | `_Bool` |
| `CHAR` | `uint32_t` (a Unicode scalar is not a byte) |
| `RECORD` | `struct`, declaration order, natural alignment |
| `ARRAY N OF T` | `struct { T v[N]; }` (value semantics survive `=`) |
| `CONST X = [ ... ]` | `static const struct { T v[N]; } X_k = { { ... } };` and `static T_arr * const X = (T_arr *) &X_k;` -- read-only data, the name a pointer to it as a `VAR` array parameter is; a string element is `{ (uint32_t *) X_sK, len }` over its own `static const uint32_t X_sK[]` (§2.2.4) |
| `SLICE OF T` | `struct { T *p; int64_t len; }` |
| `GRID R OF T` | `struct { T *p; int64_t n[R]; int64_t s[R]; }` |
| `PTR T` | `T *` |
| `OPT PTR T` | nullable `T *`; `NONE` = `NULL`, `IS SOME` = null test |
| `OPT T` (other) | `struct { _Bool some; T v; }` |
| `SHARED PTR T` | `T *` into an allocation with a hidden `{int64_t rc;}` header |
| `POOL` | arena: malloc'd blocks, bump allocation, zeroed on carve |
| `CASE RECORD` | `struct { int32_t tag; union {...} u; }`, tags from 0 in declaration order |

No packing pragmas, no struct overlay of wire bytes: wire formats go
through `SLICE OF BYTE` and explicit conversion, always — the
LONGREAL lesson generalized. `RO`, `KEPT` and `IN pool` are checker
facts, erased in C. Every `NEW (OWN, T)` carries the rc header (8 bytes)
so `SHARED (x)` is `rc := 1` in place, handle copies are `rc++`, and
`DISPOSE` of a handle is `rc--`, freeing at zero.  A copy is an
assignment FROM A BINDING -- a name, a field, an element -- that keeps
its own count; `s := SHARED (o)` and `s := Make ()` for a function
answering a handle are moves, the count going with the handle, since
no exit releases one (only `DISPOSE` does).  *(Since 2026-10-21, the
compiler review's G7: both were counted again, so every such handle
was left a count too many and never freed -- 2000 rounds of a
100,000-element store peaked at 1.62 GB, 4.6 GB for the 3000 of
`runtime/test/sanitize/SanShared.m9`.)*; pool allocations
carry no header — the pool owns them and frees as a unit.  A frame
allocation is a pool allocation from `err->res` (below), and a
procedure whose result or reference parameter can carry a pointer
ends with one `m9_adopt_if (&m9frame, m9res, p)` per pointer
component: the address test that, when `p` lies in the dying frame,
splices the frame's blocks into the caller's arena (§4.3).

**Errors: slot, not longjmp.** Every M9 procedure gets a final
parameter `m9_state *err`; uniformity beats micro-optimization until
measured.  It was `m9_err` until 2026-09-01: the struct now also
carries `res`, the caller's arena that a result outliving its own
frame is allocated from (`docs/frame-pools.md`), so two things travel
out of band and the name says state rather than error. RAISE fills the slot — a pointer to the exception's static
descriptor (identity is address, cross-module via extern) and its
payload — and control leaves through the FINALLY chain. After every
call that can raise: `if (err->exc) goto ...` — the branch is the
price of errors-as-values, the same price the FPC oracle paid for
status returns, made uniform and unforgettable. `EXCEPT` handlers
compare descriptor addresses; `FINALLY` is a labeled cleanup chain
entered on normal exit, on RAISE, and on RETURN (result parked in a
temporary); at its label the pending exception and its payload are
saved and cleared (`m9_fin_save`, the strings copied into the
activation's arena) and put back after the cleanup (`m9_fin_restore`). No setjmp: unwinding that skips cleanup is how the M2
stack lost three diagnostics in one day.

**Checks are emitted, unconditionally.** Integer `+ - *` via
overflow builtins; `DIV`/`MOD` guard zero and MIN/-1; indexing and
`SLICE(s,i,n)` guard bounds; checked conversions test range;
float-to-int tests finiteness first (`Trunc(NaN)` is `ValueRange`,
never INT64_MIN). Each failed check raises through the same slot ABI.
There is no flag to turn any of this off; that flag is the museum's
origin story. One loop at a time, an author may say that its
subscripts are in range: `FOR [INRANGE b]`. The claim is a BOOL read
before the loop. TRUE runs the body with its subscripts unchecked,
FALSE runs the loop as any FOR, so a program means the same whatever
b is. A claim is not a flag: it stands in the source, on one loop,
`--review` lists it, `--no-unsafe` refuses it, and `--verify-claims`
builds a program in which a false one stops by its line. CASE over a CASE RECORD switches on the tag and traps
on an impossible one — the checker proved totality, and the emitted
trap is the proof's receipt, not its replacement.

**Names.** Exports become `Module_Ident` (M9 identifiers contain no
underscores, so the seam is collision-free and grep-able). Locals
keep their names, suffixed `_` only on collision with a C keyword.
Foreign names pass through verbatim — they already live in C's
namespace, which is why they bind as string literals (§7).

**Foreign calls** are direct extern calls: `C.*` types map one to
one, no wrapper, no err slot. `[REENTRANT]` costs nothing.
`[SERIAL]` costs one uncontended mutex per call: the generator emits
a monitor per FOR-C unit and brackets the call with it (§7.2). An
earlier revision of this section claimed both were free, which stopped
being true the day `[SERIAL]` became serialisation instead of a
refusal.

**Concurrency**, deferred here in an earlier revision and since
built: `THREAD` emits a pthread and a trampoline, `MONITOR` a
`pthread_mutex_t` and a `pthread_cond_t` in the record, `WAIT` and
`SIGNAL` the obvious pair — `SIGNAL` broadcasts, for the reason §6
gives. A thread whose body raises with nothing to catch it stops the
program naming the exception, because a thread has no caller to read
its error slot. `TRANSFER` is still unbuilt: no program has asked.

---

## Appendix A. The .m9f notation

*Since 2026-11-04; decided 2026-11-01, to ship in 0.27.0.*

`.m9f` is M9 written with a C-like face: braces, lower-case keywords,
`==` and `!=`, and no semicolons at line ends. It is the same language,
token for token. A module may be written in either notation. The
notation is a feature of the language, not a separate tool, and this
appendix states it.

**The `.m9` file is canonical.** m9c is the preprocessor for `.m9f`.
When `NAME.m9f` exists, m9c writes `NAME.m9` beside it and compiles the
`.m9`. That `.m9` is the text that is committed, diffed and reviewed.
m9c rewrites it only when the `.m9f` is as new as it or newer, and
never when it was edited by hand since m9c wrote it: then m9c refuses
and names both files. `m9c --to-m9f NAME.m9` writes the `.m9f` from the
`.m9`. A diagnostic in a `.m9` written from a `.m9f` names the `.m9f`,
at its column, and a parse error spells what it expected in `.m9f`
words. `man m9c` gives the details.

**No line moves.** Conversion keeps every token on its line, in both
directions. So line N of the `.m9f` is line N of the `.m9`; only
columns differ. M9 → `.m9f` → M9 gives the file back byte for byte, for
every M9 file that parses. A gate holds this for every `.m9` in the
repository (`runtime/test/m9f.sh`).

### A.1 The tokens

| M9 | `.m9f` |
|---|---|
| `BEGIN … END` | `{ … }` |
| `IF c THEN a ELSIF d THEN b ELSE e END` | `if c { a } elsif d { b } else { e }` |
| `WHILE c DO … END`, `FOR i := 0 TO n DO … END` | `while c { … }`, `for i = 0 to n { … }` |
| `CASE x OF \| 1 : a ELSE b END` | `case x { \| 1 : a default b }` |
| `RECORD … END`, `LOOP … END` | `record { … }`, `loop { … }` |
| `x := e`, in a statement | `x = e` |
| `a = b`, `a # b`, in a statement | `a == b`, `a != b` |
| `AND`, `OR`, `NOT`, `MOD` | `&&`, `\|\|`, `!`, `%` |
| every other keyword | the keyword in lower case: `procedure`, `var`, `ro`, `new` |
| `(* note *)` ending its line | `// note` |
| any other comment | `/* note */` |
| `;` at the end of a line | left out (A.2) |

Outside a statement nothing changes: a `CONST` or `TYPE` declaration
still writes `=`, and `OF` still follows `ARRAY`. A name that is not a
keyword keeps its spelling, so `LEN`, `MAX`, `I64` and `BOOL` stay in
capitals. The keywords are those of §10. A comment that
holds `*/`, or another comment, stays `(* … *)`, which `.m9f` also
reads. `#` is not a comment in `.m9f`, and not `!=` either: m9c refuses
it and says which to write.

Precedence needs no table of its own. M9 binds a comparison tighter
than `AND`, and `AND` tighter than `OR` (§10), as C does. So `&&` and
`||` mean what a C reader expects.

### A.2 The line-break rule

A line break stands for `;` when three things hold:

1. The line's last token can end a statement. These can: a name, a
   number, a string, `)`, `]`, `^`, a `}` that closes a block, and the
   keywords `return`, `exit`, `true`, `false`, `none`, `some` and
   `pool`.
2. The next line's first token can start a statement or a
   declaration. These can: a name, and the keywords `if`, `while`,
   `for`, `case`, `loop`, `return`, `raise`, `exit`, `var`, `const`,
   `type`, `procedure`, `begin`, `import`, `from`, `exception`,
   `dispose`, `signal`, `wait`, `thread`, `task`, `transfer`, `unsafe`,
   `stateful`, `definition`, `implementation` and `module`.
3. The break is outside every `( )` and `[ ]`.

Comments do not count: the rule reads the last token before the break
and the first after it. So a line that ends in an operator, a comma or
an open bracket continues, and so does a line followed by one that
starts with an operator, `(`, `{`, `}`, `else` or `elsif`.

A line that ends in `\` continues whatever follows. Two places need
it, and both are rare: a name or `return` ending a line before a line
that starts with a name.

```
if b is some \
   q {
  return q.v
}
```

**Where a `;` is still written.** Some `;` in M9 stand before `END`.
The rule adds none there, because `}` does not start a statement. So a
`.m9f` writes these by hand:

- after each procedure heading in a definition module;
- after the `} Name` of the last procedure, before the module's `}`.

A statement before `}` needs no `;`, since M9 needs none there.

When a misread line break causes a parse error, m9c says so once per
file and names the backslash.

### A.3 Names spelled like keywords

The lower-case form of every keyword is reserved in `.m9f`, and so is
`default`. An M9 name spelled like one gets a trailing underscore:
`to` is `to_`, `in` is `in_`. An M9 name cannot hold `_`, so the
mapping stays one to one, and an M9 file never changes for it. A
keyword added to the language reserves its lower-case form, and a
`.m9f` that used it as a name then writes `name_`. That is the same
cost an M9 program pays when one of its names becomes a keyword.

A keyword written in capitals in a `.m9f` is still read as the
keyword. The conversion from M9 writes lower case.

The programs in `examples/m9f/` are written by hand in `.m9f`, and the
gate runs them. They hold the places where the rule has to decide.

## Appendix B. How the memory rules came to be

This appendix is par 4 as it stood until 2026-12-17, kept whole.  It
tells the rules in the order they were found, with the program that
showed each one was needed and the date.  Each sentence was true on
its date; where it and par 4 disagree, par 4 is the rule.  The
checker it describes was replaced by the core checker of par 4
between 2026-12-14 and 2026-12-17.


M9 has no garbage collector. It has three storage classes, and the
central bet of the language: **Wirth's parameter modes were always
borrows.**

**One region judgement** (since 2026-10-21, `docs/region-plan.md`; the
FRAME family enforced, the others listed): every value that can hold a
reference is given the set of regions its storage may live in -- static,
the module's, owned, the caller's arena, what a parameter leads to, a
local pool, this frame -- followed through copies, binders, CASE
patterns, fields, elements, constructors, slices and views, call answers
and the VAR parameters a callee fills, joined at IF and CASE and taken to
a fixpoint in loops.  A store is judged by lifetime: what is stored must
outlive where it is stored.  Storage of this frame stored where it
outlives the frame is refused (`... it dies with this frame, and what is
stored there outlives it (par 4, regions)`), wherever the walk sees it --
until then each form of it was its own rule, and a copy of a pointer, a
binder, a CASE pattern or a slice a callee filled let it through
(the compiler review's C1, C2; its repros in `runtime/test/regions/`).
Read-only storage -- a literal, a CONST, what an `RO` parameter lends
-- is followed the same way, through a callee's `VAR` parameter, a field,
an element, a module variable's field, a CASE pattern and a record value,
and a write into it is refused (`(par 2.4, regions)`; the review's C4).
A borrow kept where it outlives the call without `KEPT` (par 4.1) and a
frame's storage answered to the caller (par 4.3) are refused the same
way, and a call through a procedure value is judged by the sound
default -- it may answer fresh storage, any argument, read-only storage
(the review's C3).  An allocation in a caller's pool kept in the module's
state -- bare or through a field -- is refused unless the pool parameter
is declared `KEPT`, the caller's promise that it outlives that state.
The judgement is the M9 checker's alone.

### B.1 Parameter modes are the borrow checker

- A value parameter of pointer/slice type is a **shared, read-only
  borrow**: the callee may read, may not write, may not retain —
  unless declared `KEPT`.  "May not write" is ONE LEVEL deep, by
  decision (2026-10-10): the parameter's own object (`h.v := 1`) and
  lending it as `VAR` are refused; an object reached FROM it through
  a binder (`IF h.next IS SOME u THEN u.v := 1`) is not — tree
  rewriters walk children that way.  What a binder may not do is
  bring a pool: handed to a `VAR` pointer parameter it is refused,
  because its pool is its origin's, a value parameter's, which nobody
  named (§4.3).
- A `VAR` parameter is an **exclusive, mutable borrow**: the callee
  may write; the caller's alias is suspended for the call; the callee
  may not retain — unless declared `KEPT`.
- A parameter marked `KEPT` (after its mode: `RO KEPT msg: STR`) is
  **declared retained**: the callee stores it somewhere that outlives
  the call — module state, or an object the caller's reference
  parameter leads to (`f.cols[n] := c` through `VAR f: PTR Fr`, an
  element of `VAR out: SLICE OF STR`). The checker computes, per
  procedure, where every store's destination escapes to, and refuses
  an undeclared retention by naming what it reaches: `undeclared
  retention: borrowed msg stored into module variable last -- declare
  KEPT msg`.
  The declaration sits in the definition module, where a caller reads
  it: `AddRoute` keeping its caller's route slices used to be a prose
  comment beside the signature, and is now five `KEPT` marks inside
  it; `Frame.Take (pool, KEPT f, rows)` says that the frame it answers
  views `f`'s strings.
- A borrow that reaches the **answer**, or a **`VAR` parameter's own
  storage** — the variable itself or an inline component of it — is
  not retained, it is handed back: `Text.Split (s)` answers views of
  `s`, `Png.NextTag (s, i, tg)` fills the caller's `Tag` with views of
  the document, and neither keeps anything, so neither says `KEPT`.
  The answer, or the argument, *carries* the borrow instead (the
  provenance below), and whoever stores it durably is the one
  retaining: `p := Text.Split (msg) ; last := p` is refused as
  `the caller's arena stored into module variable last`, `Pick (pool,
  items, saved)` into a module variable as `the caller's arena stored
  into module variable saved, which the callee fills: m.Pick`, and a view-answering call handed to a `KEPT`
  parameter asks the caller for its own `KEPT`, exactly as the borrow
  itself would. The line between the two is the reference: a store
  *through* a pointer or into a slice's storage reached from the
  parameter retains (`KEPT`); a store *into* the parameter hands back.
  *(Until 2026-10-18 both demanded `KEPT`, and `KEPT` on a splitter
  then refused every caller that split a frame string — "a KEPT
  parameter cannot take the answer of ... it dies with this frame" —
  though the parts were consumed in that frame: ten corpus modules,
  every one a false alarm; `KEPT` on `Png.NextTag` would have rippled
  up to `Png.Raster` and refused every caller rasterising a built
  string. One word had covered two things. The sweep that followed:
  62 parameters lost a `KEPT` the analysis no longer sees as a
  retention — `NetCDF.Open`'s `path`, `Zip.Open`'s, `Lex.Init`'s and
  `Parse.Init`'s `src`, `Frame.NewTs`'s `f` and `time` — and 36 gained
  one where the sharper analysis now sees a retention it had missed:
  a frame built from another frame views its strings (`Frame.Take`,
  `Filter`, `SortBy`, `GroupBy`, `Aggregate`, `Join`, `FromCsv`, and
  the test helpers forwarding a frame to them), `Parse.PImports` puts
  views of the source into the caller's node. The ledger's retention
  rows went 284 → 434, its `kept-unseen` rows 19 → 18.)*
- A **`POOL` handed to a `KEPT` parameter** must outlive the state the
  callee keeps its allocations in -- a `KEPT` pool is the module's to
  the region judgement (§4) -- so the caller's side of `KEPT` reads the
  pool by the root of its designator (since 2026-10-28).  `HEAP`, a
  module's pool and a pool field of a module variable are accepted; a
  pool reached from a value, `VAR` or `RO` parameter is a retention the
  caller declares `KEPT` in turn, composing upward as any borrow does;
  a local pool, a pool field of a local, a pool reached through a
  binder or through an owned or `SHARED` object is refused: `the pool
  scratch dies with this frame, and m.Grow may keep it (KEPT)`.
  The root is the whole judgement, so a record in a module's pool
  reached through a local is refused too -- conservatively; name the
  module variable.  *(0.25.1 read nothing at the caller: `Grow
  (scratch)` left a module variable in a freed block, which the next
  local pool reused.)*
- Retention by **ownership transfer** stays §4.2's: an owned value
  moves.

`KEPT` composes upward the way `RAISES` does, and the checker
insists at each step of the chain: a concatenation passed to a
`KEPT` parameter is refused outright (`+` builds in the frame's
arena, §2.3, and dies at RETURN — the exact dangling-diagnostic bug
par 2.3 records); a borrow passed to one is itself a retention the
caller must declare, so `Frame.Average` says `KEPT ts` because
`Frame.Reduce` does, and `Parquet.WriteTs` says it because
`Frame.AddI64` does. The
declaration is also what makes the escape analysis precise across
calls: whether a callee keeps its argument is read from the callee's
signature, not assumed.

The analysis behind the check also tracks provenance: a borrow
copied into a local, bound by `IS SOME` or a `CASE` pattern, or
viewed through `SLICE`, *carries* into the copy, and storing the
carrier is storing the borrow — refused as the borrow itself
would be: `undeclared retention: borrowed msg stored into module
variable last -- declare KEPT msg`. A RECORD carries what its fields hold (since 2026-10-08): a
value whose type holds a reference by resolution -- a record, case
record, array or `OPT` of one -- is stored as the reference would be,
a field of a local record given a borrow makes the local a carrier
(`c.data := v ; f.cols[n] := c`), and each reference-typed argument
of a variant or record constructor on the right of a store
(`f.cell := Data.F64s (v, 0.0)`) is stored as the argument itself
would be. *(Until then only a bare pointer or slice was followed:
`Frame.AddF64` and six siblings kept their callers' buffers without
`KEPT`, and a caller reusing one buffer for several columns read the
last column everywhere, 2026-10-04; `Sem.AddProc (m, p)` kept a
record by value unseen.  Measured over the tree before building: 14
sites in 7 procedures, every one a retention -- the seven `Add*`,
`Dict.Put`'s value, `Rdf`'s context copies, `Sem.AddProc`, a test
helper -- and one `ELSE` arm in `Json.CopyInto` rewritten arm by
arm so that the checker sees scalars copied; the marks propagated to
nine forwarding callers in `Parquet` and `NbCells`.)*  The call side
reads the same way: a record argument, or a constructor argument
wrapping a borrow, handed to a `KEPT` parameter asks the caller for
its own `KEPT` -- and since a `Parser` record holds the source its
tree views, the parser's `VAR KEPT p` at `PFactor` composed upward
through 31 procedures that had forwarded `p` unmarked.  *(Since
2026-10-18 that chain is rooted where the tree is written THROUGH a
pointer the caller handed in -- `PSels` and `PImports` adding
selectors and imports to `VAR n: PTR Ast.Node` -- and no longer at
the answer, which merely carries the source's views to whoever
stores the tree.)*  The provenance through a call is read from the
callee's body, per parameter: does it answer a view of parameter j
(`AnswersViewAt`), does it fill `VAR` parameter i with a view of j
(`HandsBackFrom`), and does that fill land beyond the frame, through
a reference (`HandsBackDeep`) -- so that `NextTag (svg, i, tg)` makes
`tg` carry `svg`, and `Ast.Add (pool, n, SOME (sel))` through `VAR n:
PTR Ast.Node` is judged as `n.kids[k] := sel` would be where it
stands.  A `KEPT` parameter the analysis never sees retained was
reported the other way, as the `kept-unseen` ledger class, until
2026-12-16.  The core interpreter took the KEPT rule over that day
and the ledger went with the old analysis.  A false `KEPT` still
errors every caller through the composition.  A reach that only hands back -- the answer,
a `VAR` parameter's own storage -- does not justify a `KEPT`; a
callee's declared keeping does.

These sentences are the discipline. There are no lifetime
annotations, no named regions in signatures, no borrow syntax. The
price of that smallness is stated honestly in §9. A borrow laundered
through a call *result* (`t := F (msg)` where `F` answers a view of its
argument) is seen since 2026-10-18 by the provenance above, read from
the callee's body (probe `kept-via-answer`) -- no declaration was
needed.  *(This paragraph called it owed until 2026-10-28.)*

### B.2 Ownership

`PTR T` obtained from `NEW (OWN, T)` is owned by exactly one binding. Passing
it by value lends it (§4.1); assigning it to a variable or record
field **moves** it, and the source binding becomes unusable —
enforced at compile time. `DISPOSE` consumes it. A procedure that
retains must take the parameter as `OWN p: PTR T`, which is visible
in the definition module: retention is part of the contract.  *(The
spelling was `NEW (T)` until 2026-09-30, when `NEW (T)` became the
frame allocation of §4.3: the first argument now always says who
frees the storage — a pool, `OWN`, or nothing for the frame — and
the owned heap object, whose reasons to exist are `SHARED`, `THREAD`
and `DISPOSE`, says so.)*

For shared ownership, `SHARED PTR T` is reference-counted; creating
one is explicit — `SHARED (NEW (OWN, Store))` consumes the owned pointer
and yields the first handle — cycles are the programmer's declared
problem; the count is atomic (since 2026-10-18: copy and release are
`__atomic` operations, and the release that finds itself last is the
one that runs the interior cleanup, decrement and test in one step),
so a handle to a `[SHARABLE]` record (§6) may be copied and dropped
from any thread. *(The form was forced by ZarrStore: an Array must retain its
Store, and retention is exactly what plain borrows refuse.)*

**A handle counts wherever it is copied from a binding** (since
2026-10-26).  A binding is a name, a field or an element, or `SOME`
of one.  A copy of a binding into any variable, field or element of a
`SHARED` or `OPT SHARED` type is a second holder: the generator adds
to the count, and each holder's `DISPOSE` gives up its own.  This
covers four copies: a record aggregate holding a handle; a `RETURN`
of a binding, so that `x := Id (h) ; DISPOSE (x)` leaves `h` alive; an
`OPT SHARED` parameter stored; and `SOME (p)` returned or handed on.
`SHARED (o)` and a call's answer are moves: each hands over a count
of its own, so `s := Make ()` takes the one `Make` made.  A `RETURN`
of a local or an `OWN` parameter hands its count over.  *(Until then
only `x := y` and `x := SOME (y)` counted; the other copies were
holders that did not count, and `DISPOSE` of one freed the object
the first still named.)*

In a procedure, a module variable is no owner (since 2026-10-26).
Its `DISPOSE`, or its move into an `OWN` parameter, is refused: the
procedure cannot see who else holds what it points to, and the module
body reads it after the call.  The module body moves and disposes its
own variables.

A move inside a loop carries into the next turn (since 2026-10-10): a
name moved in the body -- handed to an `OWN` parameter, `DISPOSE`d --
and not given a fresh value before the body ends is refused where the
body next uses it (`FOR i := 1 TO 3 DO Eat (p) END`); a move the loop
leaves after (`Eat (p) ; EXIT`) has no next turn.  A module body
moves its module's variables as a procedure moves its locals (since
2026-10-10; it tracked nothing there).

`DISPOSE` takes a bare name that may own what it holds (since
2026-10-10): an `OWN` parameter, a `SHARED` handle, or a local that
some assignment gives `NEW (OWN, T)`, `SHARED (x)`, a call's answer or
another such name.  Ownership moved into a record field is not
followed there, so `DISPOSE (b.p)` is refused, and so is `DISPOSE (r)`
after `r := b.p` -- a copy of a field owns nothing.  *(Both passed:
`r := b.p ; DISPOSE (r) ; DISPOSE (b.p)` freed one object twice.)*  A
call's answer owns only when the callee does not answer what it was
lent: a function answering a pointer parameter that is not `OWN`, a
component of one or a local carrying one gives a borrow, and `r := Id
(p) ; DISPOSE (r)` is refused.  *(Since 2026-10-21, the compiler
review's O4b: it freed p twice, or pool storage when p was in a pool.
A callee answering a further callee's borrowed answer, `RETURN Id
(a)`, is followed since 2026-10-25: probe `dispose-borrowed-via-call`.)*  A
pointer moved into a field is not freed by `DISPOSE`: it stays
allocated -- a leak the checker accepts, where a double free is what
it refuses.

**Every operation that consumes an owner asks `DISPOSE`'s two
questions** (since 2026-10-28).  Four operations end an owner:
`DISPOSE`, an argument to an `OWN` parameter, `SHARED (x)`, and
`THREAD (P, x)` when `P`'s parameter is `OWN`.  Each takes a bare name,
looked at under any parentheses -- a designator with a selector (a
field, an element, a field reached through a pointer; of a local, a
parameter or an owned object) is refused, `cannot move through a
selector of b ... ownership is not followed into a field or an element`
-- and each takes a name that may own what it points to: a borrow (a
value, `VAR` or `RO` parameter, a binder) is refused, `cannot move
borrowed p`, and so is a local that nothing gives an owned pointer,
`nothing here gives it an owned pointer`.  *(Until then only `DISPOSE`
asked: `Eat (b.p) ; Eat (b.p)` freed one object twice, `r := Id (q) ;
Eat (r)` freed q's, `SHARED (b.p)`'s last `DISPOSE` freed what b.p still
named, and `THREAD (Work, b.p)` or `THREAD (Work, p)` with p borrowed was
read as a lend while Work freed it -- each accepted by 0.25.1.  The M9
checker read `SHARED`'s argument without its parentheses and the Pascal
twin under them; both read them now, and `THREAD`'s.)*

**A call through a procedure value is judged by the sound default**
(since 2026-10-28), for ownership as for regions: which body runs is
not known, so its answer may be any argument a parameter of its type
can carry.  It owns only when no parameter of the procedure type can
carry a reference -- a pointer, a slice, a grid, or a record, array or
`OPT` holding one -- and it lives no longer than the owners its
arguments reach.  *(It was taken at its word as a fresh object: `p :=
fn (h) ; DISPOSE (p)`, fn answering h's field, freed what the field
held, and `r := fn (h) ; DISPOSE (h) ; r.c` read h's freed pool -- the
direct call `GetC (h)` was refused in both.)*

**What is derived from an owned object lives as long as its owner**
(since 2026-10-26).  A view of a field, an allocation in a `POOL`
field the object holds (`NEW (o.pool, T)`, `UTF (o.pool, x)`), and a
call's answer that may view the object all die when the owner is
`DISPOSE`d, handed to an `OWN` parameter, or handed to a `THREAD`.  A
read of such a value after that point is refused: `c := ReadChunk (a,
co) ; CloseArray (a) ; c[0]` read the freed chunk cache.  Killing an
owner whose storage was stored where it outlives the procedure is also
refused: into a module variable, through a parameter's storage, a
`KEPT` argument, a `THREAD`.  Without the kill, the object only leaks,
as above.  Moving an owner (`p := o`, `h := SHARED (o)`) moves what
was derived from it.  An operation that consumes through a selector
(refused above, and judged here on its own) kills every owner that was
stored into the root's components -- which component holds which is
not followed -- so a copy taken from any of them, `r := b.p ; Eat (b.p)
; r.v`, is refused at its use (since 2026-10-28).  Each `SHARED` handle counts on its own: a
handle stored is a copy of the count, and a view taken through a
handle that outlives the disposed one lives.  The judgement is flow-
sensitive and per procedure; a call is read by what its callee's
heading and body say it answers.  When the checker cannot tell, it
takes any reference argument as viewed.

### B.3 Pools

`POOL` is an arena: `NEW (pool, T)` allocates one T from it;
`NEW (pool, T, n)` allocates n of them and yields the `SLICE OF T`
over the fresh storage — the only runtime-sized allocation. Pool
storage is defined-zero; an uninitialized read does not exist in M9.
(Principle, not yet a museum piece: the M2 Mat handed out
uninitialized REALs, masked only by every caller filling before
reading.)  **A local pointer is given a value before it is read**: a local of
type `PTR T` or `SHARED PTR T` -- not `OPT` -- read on a path where
nothing gave it a value is refused (definite assignment: an assignment
or a VAR/OWN argument gives it; IF and CASE give what every arm that
goes on gives, an arm ending in RAISE, RETURN or EXIT gives everything;
a loop's body and a handler give nothing to what follows).  *(Since
2026-10-21, the compiler review's C8; it was NULL, and the read a
SIGSEGV.  It refuses correct code whose read a flag guards, which is
then written with the value given before the branch.  Probe
`read-before-assigned`, museum `read-before-assigned.m9`.)*
**Zero is no pointer**: a field of type `PTR T` or `SHARED
PTR T` -- not `OPT` -- in a record that arrived zeroed holds nothing
until it is set, and following it, or copying it out of the field or
the element, raises `IndexError` with the payload (-1, 0), which a
handler tells from a subscript by the -1.  *(Since 2026-10-21, the
compiler review's C8, the author: "runtime check everywhere" -- an initial
value at the NEW was weighed and measured at 21 single and 6 many
allocations to rewrite.  Until then it was a SIGSEGV with no handler
run; `runtime/test/genforms/GfUnsetField.m9`.)*  The same holds for a
MODULE variable, a zeroed static any procedure may read, and for a
`VAR` parameter, which is the caller's own storage and may be such a
variable or an output nobody filled: following the pointer in one, or
copying it out, raises the same `IndexError` (-1, 0).  *(Since the same
day, the first findings of `runtime/test/soundfuzz.sh`; genforms
`GfUnsetModVar.m9`.  About 3% on a parse that follows a `VAR` cursor at
every step, the null branch marked unlikely.)* The pool frees as a unit. References into a pool are typed `PTR T IN pool`
and cannot be stored anywhere that outlives the pool — checked by
scope, not by inference. This is the intended idiom for
parse-trees, request handlers, and chunk caches: the Json module of
2026-08-20, which leaked every node by design, becomes correct by
freeing its pool.

**The frame is the pool that needs no name.**  `NEW (T)`, `NEW (T,
n)` and `NEW (T, n0, n1)` name no pool and allocate from the
procedure's own arena, the one `+` uses (§2.3), and the four
spellings are told apart by the first argument alone: a pool's name,
`OWN` (§4.2), or a type.  A frame allocation that LEAVES — the
result, or what a `VAR`/`OWN` parameter's target is set to — keeps
its storage: a function whose answer carries a pointer builds in its
caller's arena from the start, exactly as a `RETURN` expression does,
and a procedure that sets a reference parameter's target to a frame
allocation has its whole arena ADOPTED by the caller's at exit, the
blocks spliced across with nothing copied and nothing to fix up.  So
`RETURN NEW (T)`, `t := Build (n) ; RETURN t`, a returned record with
pointer fields, an array of slices, a variant's payload and a grid
all reach the caller alive, and through any number of frames.  What
a frame allocation may NOT do is what a concatenation may not (§2.3):
be stored in a module variable, in a component reached through a
reference parameter, or through a `KEPT` parameter; be handed to a
`THREAD`; be `DISPOSE`d, `SHARED` or moved into an `OWN` parameter,
each refused by name — `a frame allocation dies with this frame`,
`the frame owns p` (`DISPOSE`), `s lives in the frame` (`SHARED`),
`it lives in the frame` (an `OWN` parameter, probe
`frame-ptr-own-arg`), `allocate it with OWN` (a `THREAD`).  The price is stated with
the mechanism (`docs/pool-elision-plan.md`): the callee's
intermediate allocations travel with its answer until the caller
exits, which is what a callee allocating everything into the caller's
pool cost before, and `VAR scratch: POOL` remains the way to say
"dies here" inside such a callee.  *(Built 2026-09-30, stage 1 of the
plan; the named pool parameter stays legal everywhere, and the
corpus moves module by module.)*

**A `VAR` parameter carries its object's pool** (rule 2 of the plan,
stage 3, 2026-09-30).  A `VAR` parameter written as `PTR T` or `OPT
PTR T`, or as a name for one (`TYPE SinkP = PTR Sink`), or of a
record, monitor, array or variant type that can hold a pointer, is
passed with the pool its object lives in as a hidden argument beside
it, and `NEW (d, T)` or `NEW (d, T, n)` inside the
callee allocates there: `Dict.Put (VAR d: PTR Dict ; RO KEPT key: STR
; val: Value)` grows the table in the pool the caller's variable was
declared in, and the parameter that used to say so is gone.  The
pool is named from the ROOT of the argument's designator at the
call, never from a body: a local's `IN` clause, else the frame; a
module variable's `IN` clause, else the module frame, which is a
file-level static shared with the init body; a `VAR` parameter's own
hidden pool; a binder's origin's.  Two roots are refused at the
call: an `OWN` parameter's object, heap storage in no pool, and a `VAR`
slice, an output slot.  A component reached through a value
parameter cannot be lent as `VAR` at all (par 4.1).  Where the root
names no pool, the call asks the runtime's block map where the object
was carved (`m9_pool_of`, since 2026-12-11): a bare pointer local
declared without `IN`, or a binder whose origin names none.  So a
local that holds a POOL allocation (`n := NEW (pool, Node)`) and says
no `IN` is grown in its own pool.  *(From 2026-10-23 to 2026-12-16
the checker refused that local, and a binder of a value parameter's
field, wherever the callee might allocate through the parameter.
The frame was then the pool the call handed over, and the callee's
growth died with it while the object lived on.  The block map made
both refusals guard nothing, and they went.)*  A `VAR` target set to a frame allocation is
adopted into that pool at exit rather than into the caller's arena,
and a `THREAD` target receives its argument's pool through the thunk
(§6).  Two things follow for the checker: a local declared `IN` a
pool may not be given a frame value, since its growth would outlive
its head (`it cannot be held by n, which is declared IN a pool`), and
a bare slice, grid or string `VAR` parameter carries nothing and
stays what it was — re-homed or adopted at exit into the arena it was
called from.  Where its argument outlives that arena -- a module
variable, an object reached from a local or binder with a named pool
-- the call is made from the argument's pool, so the value lands
where the variable lives; a `VAR` parameter's own root needs nothing,
its procedure adopting at its own exit.  *(Since 2026-10-21, the
compiler review's C5: `SetIt (last, 5)` with `last` a module `STR`
left the string in the caller's frame, freed when it returned;
genforms `GfVarModuleStr`.)*  The price is one
pointer argument per such parameter whether or not the callee
allocates, paid so that the ABI is read off the heading and both
generators agree without reading a body; a container therefore
offers `New ()` for a table that dies with the frame and `NewIn
(pool)` for one declared `IN pool`, since the head and the entries
must share a pool.  Still lent, not proven: a pool-less local that
holds a VIEW of a durable object hands its frame to the callee as
that object's pool, exactly as it would have handed any pool before.
*(Built 2026-09-30, stage 3; Dict and ApiSpec ported; 64 exported
procedures in 28 corpus modules carry a hidden pool, zero refusals in
any tree.)*

**The corpus is migrated** (stage 5, 2026-09-30).  `m9elide` was run
over every M9 source in the repository with a stated keep list, and
120 procedures lost their pool parameter (24 answer in the frame, 65
grow the object a `VAR` parameter hands in, 31 keep a scratch pool of
the name their parameter had), 1,947 calls lost the argument, and 22
locals gained the `IN` clause they had omitted; 314 keep it, each
with its reason in the ledger.  Three of those reasons are the rule
restated for the reader: a constructor whose result type promises
`PTR T IN pool` keeps the pool, because a frame answer cannot keep
that promise (`Csv.Open`, `Frame.New`, `Mat.New`); a reader that
answers INTO the caller's pool by design keeps it (`Io.ReadFile`,
`Text.Keep`, `DynStr.Bytes` and kin, 33 named); and a procedure that
grows an object rooted at a pool-less local, or whose answer a kept
procedure returns, keeps it because the checker could not otherwise
name the storage.  Two use-after-frees drove the last of those, both
found by the gates and neither by the checker: the parser held every
node in a pool-less local and `Ast.Add (n, kid)` grew it in the
parser's frame, and `RegisterUnit` held `RaisesOf`'s answer in a
record field that a value parameter carried into a module table.
The checker now taints a local whose COMPONENT takes a frame value,
so copying that local into a module variable is refused by name
(`frame-ptr-record-copy`, `frame-ptr-pooled-component`), and a
variable declared `IN p` may not be given an allocation made in
another named pool (`acc is declared IN scratch but allocated in
pool`, `pool-clause-disagrees`), since rule 2 reads the clause as
the truth; a pointer-bearing record handed by VALUE to a callee that
retains it is a retention since a record carries what its fields hold
(§4.1, probe `kept-record-value`; this sentence called it owed until
2026-10-28), and its caller handing it storage of a local pool is
refused at a `KEPT` parameter.

**Storage in a local pool is frame storage that nobody rescues**
(2026-10-01).  `VAR scratch: POOL` dies with the frame as the
frame's own arena does, but what lives in it is neither re-homed
nor adopted at exit -- only a `RETURN`ed string is copied out.  The
checker therefore treats an allocation made in a local pool
(`NEW (scratch, T)`, `DynStr.New (scratch)`, a name declared `IN
scratch`), and a VIEW of one -- the answer of a procedure that
answers `RO` is a view of its arguments (`DynStr.View`) -- exactly
as it treats a frame value: it may not be stored in a module
variable, through a reference parameter, in a name declared `IN` a
pool that outlives the frame, or through a `KEPT` parameter unless
the same pool is among the call's arguments (`PutS (sp, o, k, v)`
with `o IN sp`), and it may not be `RETURN`ed by shape any more than
by declaration (`an allocation in pool scratch escapes its pool`);
a bare local that takes such a value carries the taint.  Handing it
to a `THREAD` stays as lent as any pool pointer.  The rule exists
because a view's pool is not part of a `STR`'s type: the zarr proxy's
`Variables.FillId` kept `DynStr.View (d)` of a scratch-pool string in
its `VAR` record once `m9elide` had turned its pool parameter into a
local pool, `--check` accepted it, and the catalogue answered ids
like `realish.panel.co2\x00\x00lish` -- the one unsound rewrite in
70 scratch-pool conversions, now refused by both checkers
(`pool-view-via-var`, `pool-ptr-via-var`, `pool-escape-by-shape`)
and not made by the tool (a view stored through a parameter or into
an element keeps the parameter).  Since 2026-10-08 the same holds for
what a callee ANSWERS into a local pool handed to it: a procedure
that takes a `POOL` and answers a pointer-bearing value answers into
that pool -- that is what the parameter says (par 4.3) -- so `RETURN
DynStr.Utf8 (scratch, text)` is refused as `RETURN NEW (scratch,
...)` is, while a string answer, re-homed at exit, is not
(`pool-escape-via-callee`; the museum's `escape-through-callee`, a
test helper that answered freed octets the day before).

No other allocation exists. `malloc` is visible or absent.

---

An allocation in a `POOL` parameter lives in the CALLER's pool, which
may be a local of the caller that dies when it returns; it may not be
kept in a module variable (since 2026-10-10).  The module's own pool
or `HEAP` may be.  The same holds one call away: a callee that keeps
what it allocates in its `POOL` parameter in a `VAR` parameter --
`dst := Text.Keep (pool, s)`, or by handing both on to a callee that
does -- makes that variable point into the pool, so a caller may not
hand it a pool LOCAL to itself together with a variable that outlives
its frame: a module variable, its own `VAR` or `OWN` parameter's.  A
local pool filling a local, or a pool parameter or the module's pool
filling anything, is fine (since 2026-10-30; probe
`pool-into-var-outlives`; until then oneflux's PeriodPool, a use after
free, was accepted).

Since 2026-11-30 (0.29.3) four more shapes of the same escape are
refused; each was a use after free that every compiler accepted.  A
callee keeps what it allocates when it stores `NEW (pool, ...)` in a
field of its `VAR` parameter, not only when it stores a call's answer
(`pool-into-var-by-new`).  A plain local that such a callee fills from
a local pool carries the pool's storage, so a `RETURN` of it or a copy
of it out is refused where it happens (`pool-into-local-returned`).
A record holding a local pool's storage may not be assigned whole to a
bare `VAR` or `OWN` parameter: frame storage there is re-homed at
exit, a local pool's is freed (`pool-escape-bare-var`; a string is
still re-homed).  And a `KEPT` argument in a local pool is no longer
excused by another frame value among the arguments when the callee
may keep it in a `VAR` or `OWN` argument that outlives the frame
(`kept-pool-outer-keeper`).  The checker asks the callee's body which
`KEPT` parameter it keeps in which `VAR` one; a callee it cannot read
keeps.  The airgradient project's `Escape.m9` found the first two.

Since 0.30.0 a record that a function answers carries what its fields
hold, as a slice answer does.  A borrowed string stored in a field of
the answer (`e.name := name ; RETURN e`, or `RETURN Entry (name, 0)`)
is a retention of `name`.  A caller that stores the answer past the
string's frame is refused unless the parameter is `KEPT`
(`kept-via-answer-record`, `kept-via-answer-ctor`).  A record answered
by a function that takes no pool, its fields filled with frame `NEW`s,
holds frame storage.  Stored past the frame, through a `VAR` slice or
a field, it is refused (`frame-answer-record-via-var`).  An empty
`NEW (T, 0)` holds nothing and stays accepted.  Both were uses after
free that every compiler accepted.  The common form was
`HttpServer.Reply` or `ReplyBytes` of a body built in a local pool and
returned, which three applications had.  Since 0.30.1 `Reply`,
`ReplyBytes` and `ReplyFile` keep copies of what they are given, so
that form is accepted and sound.

Since 2026-12-08 the region judgement walks the MODULE BODY as it walks
a procedure.  It walked procedures only, so in a body a literal could
be stored in a module slice and written through, a bus error (probe
`module-body-ro-write`).  And a `NEW` in a `POOL` field of an object
(`RETURN NEW (o.p, T, n)`) is derived from the object when a callee
answers it, as it is when written where it is used: `gs := Alloc (o) ;
DISPOSE (o)` is refused (probe `own-pool-answer-disposed`).  It was
accepted, in five declaration orders of six.  Both were found by the
checker review of that day (`docs/soundness-map-2026-12-08.md`).

The same review, the second batch.  A local that a callee fills
through a `VAR` parameter from another argument holds what that
argument reaches: `Pass (SOME (c), u) ; last := u`, `c` a frame cell,
is refused as `last := SOME (c)` is (probe `hand-back-local-kept`).  A
store beyond the variable (`list[n] := s` in the callee) reaches what
the local holds, not the local.  And in a module body, a variable that
was `DISPOSE`d, moved or handed to a `THREAD` is dead to the
procedures of the module too: a call of one that names the variable,
or that calls one that does, is refused (probe
`module-body-dead-read`).  A procedure with a parameter or a local of
that name does not name the module's.

A VIEW of frame storage is frame storage (since 2026-10-11): a `SLICE`
or `GRID` over a concatenation, or the answer of a function that
answers a view of its argument (`Text.Trim`), may not be kept in a
module variable or through a reference parameter.

---

*The name: after Modula-2 and Modula-3 comes the observation that
2 + 3 = 5 lessons per decade for four decades was too slow, and
2 × 3 = 6 was taken by a language about spreadsheets. M9 is
Modula-3 squared: the contracts, checked.*
