# Json

Json parses JSON for M9.  The 2026-08-20 Modula-2 version leaked
every node by design and capped strings at 255 characters; here the
pool owns the tree and slices are unbounded.  Failure is in the
signature, not in a JErrorK node the caller can forget to check.

### TYPE Node

opaque; lives in a POOL

### TYPE Value

_(undocumented)_

### EXCEPTION ParseError

_(documented with the group below)_

### EXCEPTION TypeMismatch

a RAISES clause may only cite an exception the reader can find
(par 5); IndexError and ValueRange are predeclared, so not here.

### Parse (RO src: STR) : PTR Node RAISES ParseError

Parse builds the whole tree in the caller's frame (par 4.3): it
lives as long as the caller does, and a caller that must keep it
longer Clones it into a pool.
ParseError carries line and column: errors are values.

### Field (obj: PTR Node ; RO name: STR) : OPT PTR Node

Field answers absence as OPT, not NIL: the caller must guard
before use.

### Item (arr: PTR Node ; i: I64) : PTR Node RAISES TypeMismatch, IndexError

the M2 version answered NIL for "not an array"; M9 has no NIL
to hide behind, so the confusion is named in the signature.

### First (arr: PTR Node) : OPT PTR Node RAISES TypeMismatch

_(documented with the group below)_

### After (item: PTR Node) : OPT PTR Node

First and After walk an array once, in order:

  c := Json.First (arr) ;
  WHILE c IS SOME item DO
    ... item ... ;
    c := Json.After (item)
  END

First answers the first element, NONE for an empty array.  After
answers the element that follows item in its array, NONE after
the last.  The walk is one step an element.

WALK A LONG ARRAY THIS WAY, NOT BY Item (arr, i).  An array is a
list, so Item counts from the first element every time, and a
FOR over Item costs n * n / 2 steps.  Sparql.Parse read its rows
that way until 2026-11-19: 97,000 rows took 109 s in an
application, and 2 s once it asked in slices.  Item is right for
one element, and for a short array.

  item -- an element of an array, as First, After or Item
          answered it.  After of a member of an object answers
          the next member's value; after of a root answers
          NONE.

### Count (arr: PTR Node) : I64 RAISES TypeMismatch

Count answers how many elements an array has, so a walk is a FOR
over it.

  arr -- must BE an array.  A caller that asks an object or a
         string how many elements it has got the document's
         shape wrong.  So Count raises rather than answering 0.
         An empty array and a value that is not an array are
         different, and 0 would merge them.

### MemberCount (obj: PTR Node) : I64 RAISES TypeMismatch

MemberCount answers how many members an Object has: the object
twin of Count, with the same refusal for a non-object.

### NameAt (obj: PTR Node ; i: I64) : STR RAISES TypeMismatch, IndexError

NameAt answers the i-th member's NAME, in document order.  With
MemberAt it makes the walk Field cannot do: reading an object
whose keys are data (the proxy's host map).

### MemberAt (obj: PTR Node ; i: I64) : PTR Node RAISES TypeMismatch, IndexError

MemberAt answers the i-th member's value node, in document
order.

### AsI64 (n: PTR Node) : I64 RAISES TypeMismatch, ValueRange

AsI64 raises TypeMismatch if n is not Num, and ValueRange if a
float value is non-finite or beyond I64.  The contract names both
the Trunc(NaN) crash and numpy's silent INT64_MIN.

### AsF64 (n: PTR Node) : F64 RAISES TypeMismatch

AsF64 answers the numeric value as it was parsed.  Unlike AsI64
this cannot raise ValueRange: every JSON number has an F64 value,
and it is only the narrowing to an integer that can fail.  Reach
for this one when the document says 3.5 and for AsI64 when it says
a count.

### AsBool (n: PTR Node) : BOOL RAISES TypeMismatch

a JSON false is a value, not an absence, so this raises on a
non-Bool rather than answering FALSE: the first caller to read
configuration out of a document needed to tell "the option says
no" from "the option is not there".

### AsStr (n: PTR Node) : STR RAISES TypeMismatch

AsStr answers the TEXT of a JSON string.  It is a VIEW into the
document the tree was parsed from: nothing is copied and nothing
is unescaped, which is exactly what Parse promises about the
source it retains.  So a caller that outlives the source must
copy it, the same contract Parse already states.

Until this existed a document's strings could only be COMPARED,
through StrIs, so a configuration could ask "is the mode 'fast'"
and could not read a path out of the file.  The need showed when
the ported model's pathnames moved into the options document.

### ParseIn (VAR pool: POOL ; RO src: STR) : PTR Node IN pool RAISES ParseError

ParseIn is Parse with the tree in pool: for a document a module
keeps past the frame that read it.  String payloads are VIEWS
into src, as Parse's are, so src must outlive the tree: a file
read into the same pool, or a literal.

### Text (n: PTR Node) : STR RAISES TypeMismatch, ValueRange

Text answers the DECODED text of a JSON string, with escapes
resolved the way json.loads resolves them: quote, backslash,
slash, the five control shorthands, unicode escapes with
surrogate pairs combined.  A string holding no backslash answers
the same VIEW AsStr does, nothing copied, so the escape-free
common case stays free.  A malformed escape raises TypeMismatch
naming it.  A LONE surrogate is refused the same way, where
Python would carry the unpaired code unit; this is stated, since
no real document wants one.  The zarr proxy's ledger demanded
it: AsStr's raw view is right for comparing and wrong for
READING a value somebody escaped.

### StrIs (n: PTR Node ; RO s: STR) : BOOL

StrIs asks whether n is a string equal to s.  It is total, and
deliberately so: it
answers FALSE for a number, an object or a missing member, so a
caller testing `"type" is "array"` writes one call and no
handler.  Comparison against a value the caller supplies cannot
be a type confusion the way AsI64 can.

### IsNull (n: PTR Node) : BOOL

_(documented with the group below)_

### Path (n: PTR Node ; RO path: STR) : OPT PTR Node RAISES ParseError

Path answers the first node a JSONPath (RFC 9535) selects in n,
in document order, or NONE when it selects nothing.
  hit := Json.Path (doc, '$.previews[?@.name == $.main]')
It reads one value out of a document in one call.  The walk by
Field, Item and a loop took eleven lines for that path.

Path takes a subset of the RFC, in the RFC's own syntax:
  $                       the node given
  .name   ['a name']      that member of an object
  [0]     [-1]            that element of an array; a negative
                          index counts from the end
  [?@.a == $.b]           the elements of an array, or the
                          member values of an object, for which
                          the comparison holds
A comparison is == or != between two of: a path from the element
(@), a path from the root ($), a string, a number, true, false,
null.  The paths in a comparison hold names and indexes only.
Values compare as the RFC says.  Strings compare decoded.  1 and
1.0 are equal.  Arrays and objects compare by their contents.  A
path that selects nothing equals only another that selects
nothing.

Path is total on the document.  A member that is not there, an
index past the end, a string where an object was expected: each
answers NONE.

Path refuses the path itself with ParseError, whatever the
document holds.  The column is the place in the path.  A path
the RFC allows and this subset does not is refused with a
message that starts 'JSONPath: outside the subset'.  Those are
the wildcard, slices, .., several selectors in one bracket,
< and >, && and ||, !, parentheses, functions and a filter
without a comparison.  Refusing is deliberate.  A subset that
ignored what it does not know would answer the wrong node.

The compliance test suite of the RFC judges it
(runtime/test/jsonpath.sh).
  n    -- the root.  $ names it.
  path -- the JSONPath.  It starts with $.

### PathStr (n: PTR Node ; RO path: STR ; RO default: STR) : STR RAISES ParseError

PathStr answers the DECODED text of the string that Path finds,
as Text decodes it.  It answers default when the path selects
nothing, or selects a value that is not a string.
  mode := Json.PathStr (config, '$.run.mode', 'fast')
A string with a malformed escape is answered as it is written.
  default -- the answer when no string is there.

### CompactSorted (n: PTR Node) : STR RAISES TypeMismatch, ValueRange, IndexError

CompactSorted is Compact with every object's members sorted by
name: the json.dumps(sort_keys=True, separators=(",", ":"))
rendering the proxy's passportSha256 canonicalises over.  It has
the same float refusal as Compact.

### Pretty (n: PTR Node) : STR RAISES TypeMismatch, ValueRange

Pretty renders json.dumps(indent=2): document order, two-space
indentation, ": " after keys, one element per line, empty
containers inline.  It is the rendering the proxy's saved
passport files use.

### ReprText (r: F64) : STR RAISES ValueRange

ReprText renders a bare F64 exactly as json.dumps renders it:
Python repr for finite values, the NaN / Infinity tokens
otherwise.  It is for composers that hold the value, not a Node.

ReprText ALLOCATES: it carves a DString to hold one number and
answers a view of it.  In a loop that is a pool block per value:
the zarr proxy measured five million of them emitting a million
ndjson rows.  So a composer that already HAS a buffer should call
AppendF64 below and copy nothing.

### AppendF64 (VAR d: PTR DynStr.DString ; r: F64) RAISES ValueRange

AppendF64 is ReprText's own body, appending straight into d.  It
gives identical bytes and no intermediate string: this is what a
row emitter wants.

### NumText (n: PTR Node) : STR RAISES TypeMismatch, ValueRange

NumText answers the number as Python str() renders it: the
digits for an integer, repr for a float.  It raises TypeMismatch
when n is not Num.

### Quote (RO t: STR) : STR

Quote answers t as a JSON string literal, quotes included, with
the escaping Compact uses.  It is for a document built with `+'
from text that comes from outside:
'{"error":' + Json.Quote (why) + '}'.

### AppendJString (VAR d: PTR DynStr.DString ; RO t: STR) RAISES ValueRange

AppendJString appends t as a JSON string literal, quotes
included.  It uses the same escaping Compact uses, exported for
callers composing JSON documents directly (the proxy's catalog
builder).  The declared raise is conversion accounting; it cannot
fire.

### NewObj () : PTR Node

_(documented with the group below)_

### NewArr () : PTR Node

_(documented with the group below)_

### NewStr (RO s: STR) : PTR Node RAISES ValueRange

s is the string's VALUE, not document text.  It is escaped
here, because a Node's Str payload is always DOCUMENT text: Text
decodes it, Compact decodes it and re-escapes.  A value carrying
a literal backslash stored raw would be read back as an escape
and could fail to parse at all.  NewStr escapes at construction,
and that keeps built and parsed nodes indistinguishable, which
is what lets one tree mix them.

### NewI64 (v: I64) : PTR Node

_(undocumented)_

### NewF64 (r: F64) : PTR Node

_(undocumented)_

### NewBool (b: BOOL) : PTR Node

_(undocumented)_

### NewNull () : PTR Node

_(undocumented)_

### NewObjIn (VAR pool: POOL) : PTR Node IN pool

_(documented with the group below)_

### NewArrIn (VAR pool: POOL) : PTR Node IN pool

_(documented with the group below)_

### NewStrIn (VAR pool: POOL ; RO s: STR) : PTR Node IN pool RAISES ValueRange

NewStrIn is NewStr with the node and its escaped payload in
pool.

### NewI64In (VAR pool: POOL ; v: I64) : PTR Node IN pool

_(documented with the group below)_

### NewF64In (VAR pool: POOL ; r: F64) : PTR Node IN pool

_(documented with the group below)_

### NewRaw (RO text: STR) : PTR Node RAISES ParseError, TypeMismatch

_(documented with the group below)_

### NewRawIn (VAR pool: POOL ; RO text: STR) : PTR Node IN pool RAISES ParseError, TypeMismatch

NewRaw and NewRawIn make a NUMBER written exactly as `text' says
it (`1.0E-5', `2.50', `1e400'), where NewF64 would write the
double's shortest repr.  They serve an output whose numbers
follow another program's printing (Java's Double.toString, a
fixed number of decimals).  text must be one JSON number:
anything else raises ParseError, and a JSON value of another kind
raises TypeMismatch, so a document stays JSON.  The node is a Num
like any other: AsF64 and AsI64 read its value.  Compact, Pretty,
NumText and Clone keep the text (2026-10-10, cp-kernel's
proposal: its view printed numbers through a JSON builder of its
own).

### NewBoolIn (VAR pool: POOL ; b: BOOL) : PTR Node IN pool

_(documented with the group below)_

### NewNullIn (VAR pool: POOL) : PTR Node IN pool

_(documented with the group below)_

### Name (RO s: STR) : STR RAISES ValueRange

Name answers the DOCUMENT spelling of a member name whose VALUE
is s: what Set and Field expect, since a name inside a Node is
document text exactly as a Str payload is.  A literal name needs
none of this; a name that comes from DATA does.  The FLUXNET
shuttle's BADM export put a Windows path into a group name, and
`badm_c:\users\...` set raw was read back as a broken escape.
Name escapes exactly as NewStr escapes a value, so a name built
here and one parsed from a document compare equal.

### Set (VAR KEPT obj: PTR Node ; RO KEPT name: STR ; VAR KEPT v: PTR Node) RAISES TypeMismatch

Set appends v under name, or puts it where a member of that name
already stands.  It raises TypeMismatch when obj is not an
object.

BOTH POINTERS ARE VAR, and that is par 4.1 rather than a
preference: linking WRITES through them, and a value PTR
parameter is a shared borrow the checker will not let a
procedure write through.  So a member is a named local, not an
argument spelled inline: `n := NewStr (p, s) ; Set (o, k, n)`.
A composer that wants the one-liner back wraps these in its own
helper, where the skip-blanks policy belongs anyway.

### Add (VAR arr: PTR Node ; VAR KEPT v: PTR Node) RAISES TypeMismatch

Add appends to an array, count kept.

### CloneIn (VAR pool: POOL ; n: PTR Node) : PTR Node IN pool RAISES TypeMismatch

CloneIn is Clone with every node, payload and member name in
pool.

### Clone (n: PTR Node) : PTR Node RAISES TypeMismatch

Clone makes a DEEP copy, in the caller's frame.  A node belongs
to at most one parent: Set and Add relink the node they are
given.  So a subtree that is to appear in a second document is
cloned, never linked twice.  A shared vocabulary merged into a
per-store document is exactly that case, and a link would
quietly corrupt the vocabulary for every later store.

The copy is deep rather than shallow on purpose: a shallow copy
would share the child chain, so a later Set on the copy would
reach into the original.  These documents are tens of members;
the copy is not worth being clever about.

STRING PAYLOADS AND MEMBER NAMES ARE COPIED TOO, which is what
makes a clone that outlives its source document safe.  A Str's
text is a VIEW: of the document when the node came from Parse,
of a builder's buffer when it came from NewStr.  A clone that
kept the view would dangle the moment the source pool went
away.  Nothing in the type system can see that: a POOL is not
part of a STR's type.

### Spaced (n: PTR Node) : STR RAISES TypeMismatch, ValueRange

Compact's separators are json.dumps' COMPACT ones; these are its
DEFAULT ones -- ", " between members and ": " after a name, all
on one line.  Same escaping, same float spelling, same order.

It exists because that is the spelling zarr-python 3 writes a
consolidated `.zmetadata` in, and the one icos_ingest.finalize
writes a slim root in.  A store's metadata is otherwise NOT
byte-comparable across implementations at all.  A measurement on
2026-09-09 showed it: zarr 2.18.7 indents by four and sorts its
keys, zarr 3.3.0 indents by two and keeps insertion order, and the
live ICOS stores carry BOTH because one store is rebuilt nightly
and the others are not.  The one-line spaced form is the only
spelling two of those three agree on.

### Compact (n: PTR Node) : STR RAISES TypeMismatch, ValueRange

Compact re-serialises the tree COMPACT, python-json.dumps style:
member order preserved (the parser keeps document order),
separators bare, floats as Python repr (shortest round-trip,
m9_repr_double, held to repr digit for digit over 300k
values), non-finite values as dumps' NaN/Infinity tokens,
strings escaped exactly as ensure_ascii=False
escapes them (quote, backslash, the five control shorthands,
\u00xx for other controls, everything else raw for a UTF-8
wire).  Tree strings are DECODED first (Text's rules) and
re-escaped, which is exactly loads-then-dumps: a document
spelling a quote as \" emits \" again, not the doubled
re-escape a raw pass would make of it.  The zarr proxy demanded
it: its reference answers json.loads-then-JSONResponse and must
be matched byte for byte.

ReprF64 is m9rt's shortest-round-trip float printer:
CPython's repr(float), probed with %.*e and judged by strtod.  It
is REENTRANT: all state is on the caller's stack.  buf needs 32
bytes; ReprF64 answers the length.

### ReprF64 (v: C.Double ; buf: C.MutPtr) : C.SSizeT [REENTRANT]

_(undocumented)_

### StrToD (s: C.ConstPtr) : C.Double [REENTRANT]

_(undocumented)_
