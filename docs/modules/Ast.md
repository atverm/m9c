# Ast

Ast states the M9 abstract syntax in M9, restated from
host/fpc/M9AST.pas for the P5 self-hosted parser.  It has one
homogeneous node.  Its kind codes mirror the FPC TNodeKind order
(0 File .. 80 ArgList).  Fixed child slots may be NONE and print
as absence.  Fields a and b carry ident and literal text verbatim.
Nodes and their kid vectors live in the caller's pool: free the
pool, free the tree -- the Json story.

### CONST NFile

_(documented with the group below)_

### CONST NDefinition

_(documented with the group below)_

### CONST NImplementation

_(documented with the group below)_

### CONST NProgram

_(documented with the group below)_

### CONST NModBody

_(documented with the group below)_

### CONST NFromImport

_(documented with the group below)_

### CONST NImportList

_(documented with the group below)_

### CONST NConstSection

_(documented with the group below)_

### CONST NTypeSection

_(documented with the group below)_

### CONST NVarSection

_(documented with the group below)_

### CONST NExcSection

_(documented with the group below)_

### CONST NConstDecl

_(documented with the group below)_

### CONST NTypeDecl

_(documented with the group below)_

### CONST NVarDecl

_(documented with the group below)_

### CONST NExcDecl

_(documented with the group below)_

### CONST NProcDecl

_(documented with the group below)_

### CONST NParamList

_(documented with the group below)_

### CONST NParam

_(documented with the group below)_

### CONST NRaises

_(documented with the group below)_

### CONST NAttrib

_(documented with the group below)_

### CONST NProcBody

_(documented with the group below)_

### CONST NBlock

_(documented with the group below)_

### CONST NHandler

_(documented with the group below)_

### CONST NFinally

_(documented with the group below)_

### CONST NIdentList

_(documented with the group below)_

### CONST NIdent

_(documented with the group below)_

### CONST NQualident

_(documented with the group below)_

### CONST NArrayType

_(documented with the group below)_

### CONST NSliceType

_(documented with the group below)_

### CONST NRecordType

_(documented with the group below)_

### CONST NCaseRecordType

_(documented with the group below)_

### CONST NVariant

_(documented with the group below)_

### CONST NMonitorType

_(documented with the group below)_

### CONST NFieldSeq

_(documented with the group below)_

### CONST NFieldGroup

_(documented with the group below)_

### CONST NPtrType

_(documented with the group below)_

### CONST NOptType

_(documented with the group below)_

### CONST NSharedType

_(documented with the group below)_

### CONST NStmtSeq

_(documented with the group below)_

### CONST NAssign

_(documented with the group below)_

### CONST NCallStmt

_(documented with the group below)_

### CONST NIf

_(documented with the group below)_

### CONST NElsif

_(documented with the group below)_

### CONST NWhile

_(documented with the group below)_

### CONST NElse

_(documented with the group below)_

### CONST NFor

_(documented with the group below)_

### CONST NLoop

_(documented with the group below)_

### CONST NExit

_(documented with the group below)_

### CONST NCase

_(documented with the group below)_

### CONST NCaseArm

_(documented with the group below)_

### CONST NLabelList

_(documented with the group below)_

### CONST NLabelRange

_(documented with the group below)_

### CONST NLabelPattern

_(documented with the group below)_

### CONST NReturn

_(documented with the group below)_

### CONST NRaiseStmt

_(documented with the group below)_

### CONST NDispose

_(documented with the group below)_

### CONST NThread

_(documented with the group below)_

### CONST NTransfer

_(documented with the group below)_

### CONST NWait

_(documented with the group below)_

### CONST NSignal

_(documented with the group below)_

### CONST NBin

_(documented with the group below)_

### CONST NUn

_(documented with the group below)_

### CONST NIs

_(documented with the group below)_

### CONST NIsSome

_(documented with the group below)_

### CONST NParen

_(documented with the group below)_

### CONST NInt

_(documented with the group below)_

### CONST NReal

_(documented with the group below)_

### CONST NChar

_(documented with the group below)_

### CONST NString

_(documented with the group below)_

### CONST NTrue

_(documented with the group below)_

### CONST NFalse

_(documented with the group below)_

### CONST NNoneLit

_(documented with the group below)_

### CONST NSomeExpr

_(documented with the group below)_

### CONST NSharedExpr

_(documented with the group below)_

### CONST NNewExpr

_(documented with the group below)_

### CONST NSliceOf3

_(documented with the group below)_

### CONST NCallExpr

_(documented with the group below)_

### CONST NDesignator

_(documented with the group below)_

### CONST NSelField

_(documented with the group below)_

### CONST NSelIndex

_(documented with the group below)_

### CONST NArgList

These codes are appended, not inserted.  The FPC enum grew
nkGridType next to nkArrayType.  But no one can rely on a code
that MOVES; Lex already states that rule for keywords.  And
nothing compares these numbers across the two implementations:
parsediff compares printed text and gendiff compares emitted C.

### CONST NGridType

_(documented with the group below)_

### CONST NEnumType

_(documented with the group below)_

### CONST NProcType

NProcType is PROCEDURE (params) [: T]
[RAISES ...] as a TYPE.  Its kids are a
ProcDecl's head: [0] NParamList, [1] result
type or NONE, [2] NRaises or NONE.
docs/proctype-plan.md, 2026-09-27.

### CONST NAggregate

NAggregate is [ e1, ..., en ]: the value of
a CONST (docs/plan-0.14.md stage 2a), and
since 2026-11-19 a whole argument of a call
(report par 2.2.5).  Its kids are the
elements, in order.  The parser reads `[' as
one nowhere else, so inside an expression
`[' stays a subscript.

### CONST NGridOf

NGridOf is GRID (s, n0, ..., nR): a grid of
rank R laid over a slice's storage (par
2.2.1).  kids[0] is the slice and the rest are
the extents, so the rank is nkids - 1.
2026-10-08.

### CONST NLinkList

NLinkList is LINK "w1", "w2": the words a
FOR "C" unit links.  A word is a library name,
a linker word, or a shim source beside the
runtime (par 7).  The list is the LAST kid of
the Definition node, after the declarations,
so that nothing that walks a unit by position
moves.  Its kids are NString nodes, with the
word in a.  2026-10-09.

### CONST NCallSel

NCallSel is F (x).f, F (x)[i]: a call's answer
selected from (par 10, Factor).  kids[0] is
the NCallExpr; the rest are NSelField /
NSelIndex as a designator has them.  It is an
expression, never a target.  2026-10-09,
cp-kernel's stages 4b and 6a.

### CONST NForIn

NForIn is FOR x IN s DO ... END.  a holds the
variable, kids[0] the designator iterated,
kids[1] the body.  2026-10-11, cp-kernel's
proposal.

### CONST NHole

NHole is a hole of an interpolation literal,
${e} or ${e:8.2} (docs/interpolation-rfc.md).
kids[0] is the expression.  f1 says a format
was written, and a holds it.  A hole is an
operand of the `+' chain the literal stands
for, and a string: the checker and the
generator turn its value into text.
2026-11-19.

### TYPE Kid

Kid is named so NEW can
say it.  Node resolves
lazily below.

### TYPE Node

_(undocumented)_

- `kind, line, col : I64`
- `au, bu : UTF` -- au and bu hold the node's names,
  UTF-8 since
  docs/utf8-stage3-plan.md step 7
  (2026-10-23).  SetA/SetB below
  write them, and they copy.
- `f1, f2, f3, f4 : BOOL` -- f3 marks the RO mode on a binding.
  f4 marks KEPT, which composes with
  any of the modes rather than
  replacing one.  A kept parameter
  is usually also RO.
- `kids : SLICE OF Kid`
- `nkids : I64`
- `id : I64` -- id is the node's number, given by
  NewNode.  It keys the typed tree.

### NewNode (VAR pool: POOL ; kind, line, col: I64) : PTR Node IN pool

NewNode answers a node with no children and empty au/bu, ready
for Add.

  kind      -- one of the N* constants above.  They are
               EXPORTED CONSTS with fixed values, not an
               enumeration.  Both generators and both checkers
               agree on them by number.  Nobody can rely on a
               code that moves.  That is why NGridType was
               appended at 81 rather than inserted where it
               belonged alphabetically.
  line, col -- the place where the construct STARTS.  A node
               has no end position.  This is worth knowing
               before writing anything that wants to know how
               far a declaration reached.

### Add (VAR pool: POOL ; VAR n: PTR Node ; KEPT kid: Kid)

_(documented with the group below)_

### SetA (VAR pool: POOL ; VAR n: PTR Node ; RO u: UTF)

Since 0.26 a call of SetA is SetAUtf, whose heading this is.

_(documented with the group below)_

### SetB (VAR pool: POOL ; VAR n: PTR Node ; RO u: UTF)

Since 0.26 a call of SetB is SetBUtf, whose heading this is.

_(documented with the group below)_

### SetAUtf (VAR pool: POOL ; VAR n: PTR Node ; RO u: UTF)

_(documented with the group below)_

### SetBUtf (VAR pool: POOL ; VAR n: PTR Node ; RO u: UTF)

These four set a node's name, given as either text and COPIED
into pool: a node owns its names.  Ast.SetA (pool, n, t) reaches
the UTF form by t's type.  They are the one way to write au or bu
since 2026-10-23.
  pool -- the node's, as Add takes it.  It is NOT the object-pool
          form NEW (n, ...).  For a local declared without IN,
          that form lends the caller's FRAME as the node's pool
          (decision 18's known gap).  The first cut used it, the
          checker accepted it, and every name in the tree read
          as freed storage.

### ScalarConst (k: Kid ; VAR v: I64 ; VAR ch: BOOL) : BOOL

_(documented with the group below)_

### CharCode (RO lit: STR) : I64

CharCode answers a CHAR literal's code: its hex digits, the C
suffix dropped.

### SetType (id: I64 ; KEPT t: Kid)

_(undocumented)_

### TypeAt (id: I64) : Kid

_(undocumented)_

### SetTyStr (id: I64 ; RO t: UTF)

_(undocumented)_

### TyStrAt (id: I64) : UTF

_(undocumented)_

### SetPoolWord (id: I64 ; RO w: UTF)

_(undocumented)_

### PoolWordAt (id: I64) : UTF

_(undocumented)_

### SetNoWrites (id: I64)

_(undocumented)_

### NoWritesAt (id: I64) : BOOL

_(undocumented)_

### SetReadsOnly (id: I64)

_(documented with the group below)_

### ReadsOnlyAt (id: I64) : BOOL

NONE is a legal child: absence with a position

### HoleFormat (RO f: UTF ; VAR zero: BOOL ; VAR width, decimals: I64 ; VAR sci: BOOL) : BOOL

HoleFormat reads the format of a hole, the text after its `:'
(docs/interpolation-rfc.md, par 3.4):

  [ "0" ] [ width ] [ "." decimals ] [ "e" ]

width and decimals are digits, at most four.  A leading 0 that a
digit follows asks for zeros as the fill; `0.2' is the width 0.
HoleFormat answers FALSE for any other text.  It answers width 0
when none is written and decimals -1 when none are.  The parser
refuses a format by it, and the checker and the generator read
the same fields from it, so the three cannot disagree.  The
empty text is a format too: no width, no decimals.

### FoldInt (k: Kid ; VAR v: I64) : BOOL

FoldInt answers the value of an integer CONSTANT EXPRESSION:
literals (decimal or 0x hex), parentheses, unary minus and
+ - * DIV MOD.  It uses the runtime's arithmetic: checked, DIV
and MOD truncating.  It answers FALSE for any other form, an
overflow, a division by zero.  Both checkers' refusal and both
generators' folding share it.  Until 2026-10-09 the checker
accepted a CONST over an expression and the generator refused
it.

### IntText (v: I64 ; VAR buf: ARRAY 24 OF CHAR) : I64

IntText writes v's decimal digits WITHOUT the sign into buf and
answers how many.  The smallest I64 has no positive twin and
answers 0.

### CONST HiddenSuffix

_(documented with the group below)_

### Unhide (VAR pool: POOL ; VAR n: PTR Node ; RO me: UTF)

Unhide renames, in every procedure and module body under n, each
name the procedure declares that the same procedure also names as
`me.NAME': the declaration and every use become NAME__l.

  pool -- the tree's, as SetAUtf takes it.
  n    -- a unit of the module `me'.
  me   -- the module's name.

A consistent rename of a local changes nothing a program means.
Unhide renames only where it knows every place the name stands: a
parameter, a local VAR, CONST or TYPE, a binder (IS SOME, a
handler's, a CASE pattern's).  A name that is also a record
field, an enumeration member, an exception or a variant in that
procedure is left alone, and the checker refuses `me.NAME' there
as it did before.
