# Sqlite

Sqlite reads and writes SQLite databases through SQLite's own
library: it opens a file, runs statements with parameters, and reads
the answer as text cells or as numbers.  Its shape is Pg's, so a
program, and M9 Studio's data controls, can take one or the other.

TEXT FIRST, as Pg.  Every parameter goes out as text, and SQLite's
column affinity makes a number of it where the column is INTEGER or
REAL; NullParam is SQL NULL.  Every cell comes back as text: an
integer as Fmt.I64Str writes it, a real in the shortest form that
reads back to the same F64 (Fmt.Short, not SQLite's own fifteen
digits, which lose the last ones), text as it is.  Kind says what
SQLite holds in a cell.

THREADS.  One Db must not be used by two threads at once; two Dbs
on one file may, and wait up to 5 seconds for each other's locks.
Open refuses an SQLite built without threads (SQLITE_THREADSAFE=0),
where even two Dbs in two threads are unsafe.

LINKING.  The foreign unit links runtime/sqliteshim.c, for the two
calls that answer through a pointer to a pointer, and `sqlite3':
the system's library on Linux (libsqlite3-dev) and macOS.  M9
Studio puts its own build of SQLite's single source first, so that
its programs carry the same SQLite everywhere.

The oracle of runtime/test/sqlite.sh is Python's sqlite3 module:
what Python writes, Sqlite reads, and the other way.

### TYPE Db

one open database; lives in a POOL

### TYPE Result

one statement's rows, as text

### TYPE How

Open makes the file when it is not there, wants it there, or
only reads it.  ':memory:' is a database in memory.

### TYPE Kind

what SQLite holds in a cell: its storage class

### EXCEPTION SqliteError

SqliteError carries SQLite's own code (19 a constraint, 1 an
error in the SQL, 14 a file that cannot be opened) and its own
words.

### CONST MaxParams

_(documented with the group below)_

### CONST NullParam

A parameter that is this one character is bound as SQL NULL.

### Open (VAR pool: POOL ; RO path: STR ; how: How) : PTR Db IN pool RAISES SqliteError, ValueRange

_(documented with the group below)_

### Close (VAR d: PTR Db)

Close ends the use of the file.  A Db that is closed raises
SqliteError on any statement.

### Query (VAR pool: POOL ; d: PTR Db ; RO sql: STR ; RO params: SLICE OF STR) : PTR Result IN pool RAISES SqliteError, ValueRange, IndexError

Query runs one statement, `?' or `?1'..`?n' or `:name' bound to
params in their order, and copies every row into pool.
  params -- as many as the statement has, or it is refused (code
            25); at most MaxParams.

### Exec (d: PTR Db ; RO sql: STR ; RO params: SLICE OF STR) : I64 RAISES SqliteError, ValueRange, IndexError

Exec runs one statement and answers how many rows it changed:
INSERT, UPDATE, DELETE; 0 for one that changes none.

### LastId (d: PTR Db) : I64

LastId is the rowid of the last row an INSERT on this Db made.

### Script (d: PTR Db ; RO sql: STR) RAISES SqliteError, ValueRange

Script runs several statements separated by semicolons, without
parameters: a schema, a fixture.  It stops at the first that
fails.

### Begin (d: PTR Db) RAISES SqliteError, ValueRange

_(documented with the group below)_

### Commit (d: PTR Db) RAISES SqliteError, ValueRange

_(documented with the group below)_

### Rollback (d: PTR Db) RAISES SqliteError, ValueRange

_(documented with the group below)_

### Rows (r: PTR Result) : I64

_(documented with the group below)_

### Cols (r: PTR Result) : I64

_(documented with the group below)_

### Cell (r: PTR Result ; row, col: I64) : STR RAISES IndexError

Cell is the text of a cell, '' for NULL; a blob's octets read as
UTF-8, or one character each when they are not.

### CellKind (r: PTR Result ; row, col: I64) : Kind RAISES IndexError

_(documented with the group below)_

### IsNull (r: PTR Result ; row, col: I64) : BOOL RAISES IndexError

_(documented with the group below)_

### Name (r: PTR Result ; col: I64) : STR RAISES IndexError

Name is the column's name as the SELECT gave it.

### Column (r: PTR Result ; RO name: STR) : I64

Column is the first column called name, or -1.

### I64Cell (r: PTR Result ; row, col: I64) : I64 RAISES IndexError, ValueRange

_(documented with the group below)_

### F64Cell (r: PTR Result ; row, col: I64) : F64 RAISES IndexError, ValueRange

These read a number, an integer for I64Cell; NULL and text that is
no number raise ValueRange.

SQLite's calls, as its header declares them; the shim's three.  An
sqlite3_int64 is a C.SSizeT: 64 bits on the 64-bit systems M9 Studio
builds for.  One handle is used by one thread at a time (Sqlite's
THREADS), so every call is [REENTRANT].  That holds only for an
SQLite built with threads, which Open asks Threadsafe first.

### OpenDb (path: C.ConstPtr ; how: C.Int ; rc: C.MutPtr) : C.MutPtr [REENTRANT]

_(undocumented)_

### Prepare (db: C.MutPtr ; sql: C.ConstPtr ; block: C.ConstPtr ; n: C.Int ; rc: C.MutPtr) : C.MutPtr [REENTRANT]

_(undocumented)_

### RunScript (db: C.MutPtr ; sql: C.ConstPtr) : C.Int [REENTRANT]

_(undocumented)_

### CloseDb (db: C.MutPtr) : C.Int [REENTRANT]

_(undocumented)_

### ErrMsg (db: C.MutPtr) : C.ConstPtr [REENTRANT]

_(undocumented)_

### ErrStr (rc: C.Int) : C.ConstPtr [REENTRANT]

_(undocumented)_

### Step (stmt: C.MutPtr) : C.Int [REENTRANT]

_(undocumented)_

### Finalize (stmt: C.MutPtr) : C.Int [REENTRANT]

_(undocumented)_

### ColumnCount (stmt: C.MutPtr) : C.Int [REENTRANT]

_(undocumented)_

### ColumnType (stmt: C.MutPtr ; i: C.Int) : C.Int [REENTRANT]

_(undocumented)_

### ColumnInt (stmt: C.MutPtr ; i: C.Int) : C.SSizeT [REENTRANT]

_(undocumented)_

### ColumnDouble (stmt: C.MutPtr ; i: C.Int) : C.Double [REENTRANT]

_(undocumented)_

### ColumnText (stmt: C.MutPtr ; i: C.Int) : C.ConstPtr [REENTRANT]

_(undocumented)_

### ColumnBlob (stmt: C.MutPtr ; i: C.Int) : C.ConstPtr [REENTRANT]

_(undocumented)_

### ColumnBytes (stmt: C.MutPtr ; i: C.Int) : C.Int [REENTRANT]

_(undocumented)_

### ColumnName (stmt: C.MutPtr ; i: C.Int) : C.ConstPtr [REENTRANT]

_(undocumented)_

### Changes (db: C.MutPtr) : C.Int [REENTRANT]

_(undocumented)_

### LastRow (db: C.MutPtr) : C.SSizeT [REENTRANT]

_(undocumented)_

### CLen (s: C.ConstPtr) : C.SSizeT [REENTRANT]

_(undocumented)_

### CCopy (d: C.MutPtr ; s: C.ConstPtr ; n: C.SizeT) : C.MutPtr [REENTRANT]

_(undocumented)_

### Threadsafe () : C.Int [REENTRANT]

_(undocumented)_
