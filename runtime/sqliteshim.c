/* SPDX-License-Identifier: GPL-3.0-or-later WITH Classpath-exception-2.0 */
/* sqliteshim.c makes the two SQLite calls an M9 FOR "C" unit cannot
 * express: they answer a handle through a pointer to a pointer.
 *
 * It is corpus/Sqlite.m9's, as pgshim.c is Pg's.  It is NOT in m9c's
 * runtime list and not in libm9rt.a: it names SQLite, which a program
 * that does not import Sqlite must not need.  Sqlite's foreign unit
 * links both, `sqliteshim.c' and `sqlite3'.
 *
 * The parameters of a statement come as ONE block of NUL-terminated
 * strings, the convention of System.Exec and pgshim.c.  A parameter
 * that is the one octet 0x01 alone is SQL NULL: no text that is valid
 * UTF-8 and means anything is that.
 *
 * Only the prototypes this file needs are declared, by hand, so no
 * header of SQLite is needed to build it.
 */

#include <stddef.h>
#include <string.h>

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;

extern int sqlite3_open_v2 (const char *filename, sqlite3 **db, int flags, const char *vfs);
extern int sqlite3_close_v2 (sqlite3 *db);
extern int sqlite3_prepare_v2 (sqlite3 *db, const char *sql, int n, sqlite3_stmt **stmt, const char **tail);
extern int sqlite3_bind_text (sqlite3_stmt *stmt, int i, const char *text, int n, void (*destructor) (void *));
extern int sqlite3_bind_null (sqlite3_stmt *stmt, int i);
extern int sqlite3_bind_parameter_count (sqlite3_stmt *stmt);
extern int sqlite3_finalize (sqlite3_stmt *stmt);
extern int sqlite3_exec (sqlite3 *db, const char *sql, void *callback, void *arg, char **err);
extern int sqlite3_busy_timeout (sqlite3 *db, int ms);

#define M9_SQLITE_OPEN_READWRITE 0x00000002
#define M9_SQLITE_OPEN_CREATE    0x00000004
#define M9_SQLITE_OPEN_READONLY  0x00000001
#define M9_SQLITE_TRANSIENT      ((void (*) (void *)) -1)
#define M9_SQLITE_RANGE          25

/* how: 0 read and write, made when it is not there; 1 read and write,
 * it must be there; 2 only read.  Answers the handle, or NULL with the
 * code in *rc.  A handle is answered for some failures too, so that the
 * message can be read: *rc says which. */
void *m9_sqlite_open (const char *path, int how, int *rc)
{
  sqlite3 *db = NULL;
  int flags = how == 2 ? M9_SQLITE_OPEN_READONLY
            : how == 1 ? M9_SQLITE_OPEN_READWRITE
            : M9_SQLITE_OPEN_READWRITE | M9_SQLITE_OPEN_CREATE;
  *rc = sqlite3_open_v2 (path, &db, flags, NULL);
  if (db != NULL) sqlite3_busy_timeout (db, 5000);
  return db;
}

/* the statement, with its n parameters bound; NULL with the code in
 * *rc.  More or fewer parameters than the statement has is a refusal:
 * SQLITE_RANGE. */
void *m9_sqlite_prepare (void *db, const char *sql, const void *block, int n, int *rc)
{
  sqlite3_stmt *stmt = NULL;
  const char *p = (const char *) block;
  int k;

  *rc = sqlite3_prepare_v2 ((sqlite3 *) db, sql, -1, &stmt, NULL);
  if (*rc != 0) return NULL;
  if (stmt == NULL) { *rc = M9_SQLITE_RANGE; return NULL; }       /* no statement in the text */
  if (sqlite3_bind_parameter_count (stmt) != n) {
    sqlite3_finalize (stmt);
    *rc = M9_SQLITE_RANGE;
    return NULL;
  }
  for (k = 0; k < n; k++) {
    size_t len = strlen (p);
    if (len == 1 && p[0] == 1) *rc = sqlite3_bind_null (stmt, k + 1);
    else *rc = sqlite3_bind_text (stmt, k + 1, p, (int) len, M9_SQLITE_TRANSIENT);
    if (*rc != 0) { sqlite3_finalize (stmt); return NULL; }
    p += len + 1;
  }
  return stmt;
}

/* several statements, no parameters; the code */
int m9_sqlite_script (void *db, const char *sql)
{
  return sqlite3_exec ((sqlite3 *) db, sql, NULL, NULL, NULL);
}
