# Core

Core is the lowered form the memory checker is to read
(docs/checker-core-plan.md, step 1).  A procedure is a list of
operations.  Each operation does one thing to one place, and the
order of the list is the order of evaluation.  The checker lowers a
procedure into it (Sem.ClProc), because the lowering needs what the
checker knows: which `+' builds a string, which call is a
constructor.  This module holds the operations and prints them.

An operand is a ROOT and a PATH.  The root is a name as the source
writes it (`x', `Mod.v'), a temporary (`t3'), `<exc>' for the
exception being raised, `#' for a value that holds no reference, or
`NONE'.  The path is the selectors after it, `.f' for a field and
`[]' for an index, or nothing.  An alloc in a pool names the pool's
place the same way (p, ppath).  ty is the type of the value an
operation gives, as the checker's canonical text, or nothing where
the lowering did not record one.

A source form the lowering does not know becomes ONot.  Step 1
counts them.  From step 4 a procedure that holds one is refused.

### CONST OLit

dst := lit            a literal: static, read-only

### CONST OAlloc

dst := alloc a (b)    a = frame, own, value, or pool P

### CONST OCopy

dst := a              a copy; of an owner, a move

### CONST OLoad

dst := load a         a field, an element, a binder

### CONST OStore

store dst := a        through a path

### CONST OView

dst := view a         SLICE, GRID, VIEW, OCTETS

### CONST OCall

dst := call a (b)     note says what kind of callee

### CONST OReturn

return a

### CONST OKill

kill a                DISPOSE; SHARED gives dst

### CONST OCalc

dst := calc (a, b)    a value that holds no reference

### CONST ORaise

raise note            after the stores into <exc>

### CONST OProc

_(documented with the group below)_

### CONST OParam

_(documented with the group below)_

### CONST OLocal

_(documented with the group below)_

### CONST OEndProc

control: every one of these opens or closes a level

### CONST OIf

_(documented with the group below)_

### CONST OElse

_(documented with the group below)_

### CONST OEnd

_(documented with the group below)_

### CONST OLoop

_(documented with the group below)_

### CONST OEndLoop

_(documented with the group below)_

### CONST OExit

_(documented with the group below)_

### CONST OCase

_(documented with the group below)_

### CONST OArm

_(documented with the group below)_

### CONST OEndCase

_(documented with the group below)_

### CONST OTry

_(documented with the group below)_

### CONST OHandler

_(documented with the group below)_

### CONST OFinally

_(documented with the group below)_

### CONST OEndTry

a source form the lowering does not know: note names it

### CONST ONot

a name of the module that the procedure uses: global a dst : b.
It stands where the name is met first, and holds for the whole
procedure.

### CONST OGlobal

_(undocumented)_

### CONST NOps

_(undocumented)_

### TYPE Op

_(undocumented)_

- `code, line : I64`
- `dst, dpath : UTF` -- the place written
- `a, apath : UTF` -- the first operand; for OAlloc, the region's word
- `b : UTF` -- further operands, roots, `, ' between them
- `p, ppath : UTF` -- OAlloc in a pool: the pool's place
- `note : UTF`
- `ty : UTF`
- `aty : UTF` -- OView: the type of the place viewed

### TYPE Unit

_(undocumented)_

- `ops : SLICE OF Op`
- `n : I64` -- operations held
- `ntemp : I64` -- temporaries named in the procedure so far
- `nnot : I64` -- ONot among them

### Emit (VAR pool: POOL ; VAR u: Unit ; code, line: I64 ; RO dst, a, b, note: UTF)

Emit adds one operation whose operands have no path.  Its texts
are copied into pool, where the unit's operations live.

### Paths (VAR pool: POOL ; VAR u: Unit ; RO dpath, apath: UTF)

_(documented with the group below)_

### InPool (VAR pool: POOL ; VAR u: Unit ; RO p, ppath: UTF)

_(documented with the group below)_

### Viewed (VAR pool: POOL ; VAR u: Unit ; RO aty: UTF)

_(documented with the group below)_

### Typed (VAR pool: POOL ; VAR u: Unit ; RO ty: UTF)

These four complete the operation Emit added last: its operands'
paths, the pool of an alloc, the type of its value.

### Temp (VAR u: Unit) : UTF

Temp answers the name of a new temporary: t1, t2, ...  OProc
starts the count again.

### OpName (code: I64) : UTF

_(documented with the group below)_

### Text (RO u: Unit) : UTF

Text prints the unit, one operation a line, a level indented for
each open control operation, the source line first.

### Unknown (RO u: Unit) : UTF

Unknown lists the forms not lowered, one `line: note' a line.
