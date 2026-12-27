/* SPDX-License-Identifier: GPL-3.0-or-later WITH Classpath-exception-2.0 */
/* m9wasm.h -- what the runtime asks of POSIX that WebAssembly has not
   (docs/gui-plan.md).  m9rt.h includes it, and only where __wasm__ is
   defined, so no other platform reads a line of it.

   A WASM PROGRAM IS ONE THREAD.  The libc is wasi-libc.  It has files,
   clocks and memory, and no threads, no processes and no signals.  So
   here a lock is a flag, and what cannot be had FAILS as it fails on a
   machine that has run out of it: a THREAD or a TASK raises
   OutOfMemory, with a line on stderr that says why, and an Exec
   answers -1, which System.Exec raises as Io.IOError.  Nothing is
   accepted and then not done.

   Every name is a macro over a name of our own, because some versions
   of wasi-libc declare the pthread types without the functions. */
#ifndef M9WASM_H
#define M9WASM_H

#define _WASI_EMULATED_SIGNAL 1
#define _WASI_EMULATED_PROCESS_CLOCKS 1
#define _WASI_EMULATED_MMAN 1

/* GENERATED CODE SEES THIS HALF: a monitor's two types, and the
   trylock and unlock its fast paths are made of.  It includes one
   header, <sys/types.h>, before the macros below: wasi-libc declares
   the pthread types there.  <stdio.h> here made `stderr' a macro in
   every module, and Stats has a field of that name (wasm.sh,
   2026-12-24). */
#include <sys/types.h>

typedef int m9w_mutex;
typedef int m9w_cond;

static inline int m9w_trylock (m9w_mutex *m)
{ if (*m) return 1; *m = 1; return 0; }
static inline int m9w_unlock (m9w_mutex *m) { *m = 0; return 0; }

#define pthread_mutex_t m9w_mutex
#define pthread_cond_t m9w_cond
#define pthread_mutex_trylock(m) m9w_trylock (m)
#define pthread_mutex_unlock(m) m9w_unlock (m)

/* THE RUNTIME SEES THE REST.  m9rt.c defines M9WASM_RUNTIME. */
#ifdef M9WASM_RUNTIME

#include <errno.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

typedef int m9w_once;
typedef int m9w_thread;
typedef int m9w_attr;

/* A lock taken twice waits for ever where there are threads.  Here
   nobody could ever give it back, so it stops the program by name. */
static inline int m9w_lock (m9w_mutex *m)
{
  if (*m) {
    fprintf (stderr, "m9: a lock is waited for, and this program has one thread (WebAssembly)\n");
    abort ();
  }
  *m = 1;
  return 0;
}
static inline int m9w_wait (m9w_cond *c, m9w_mutex *m)
{
  (void) c; (void) m;
  fprintf (stderr, "m9: WAIT, and no other thread can SIGNAL (WebAssembly)\n");
  abort ();
}
static inline int m9w_run_once (m9w_once *o, void (*f) (void))
{ if (!*o) { *o = 1; f (); } return 0; }
static inline int m9w_create (m9w_thread *t, const m9w_attr *a,
                              void *(*f) (void *), void *arg)
{
  (void) t; (void) a; (void) f; (void) arg;
  fprintf (stderr, "m9: THREAD and TASK are not available in a WebAssembly program\n");
  return EAGAIN;
}
static inline int m9w_ok (void *p) { (void) p; return 0; }

#define pthread_once_t m9w_once
#define pthread_t m9w_thread
#define pthread_attr_t m9w_attr
#undef PTHREAD_MUTEX_INITIALIZER
#undef PTHREAD_ONCE_INIT
#define PTHREAD_MUTEX_INITIALIZER 0
#define PTHREAD_ONCE_INIT 0
#define pthread_mutex_init(m, a) (*(m) = 0)
#define pthread_mutex_destroy(m) ((void) (m), 0)
#define pthread_cond_destroy(c) ((void) (c), 0)
#define pthread_mutex_lock(m) m9w_lock (m)
#define pthread_cond_init(c, a) (*(c) = 0)
#define pthread_cond_wait(c, m) m9w_wait (c, m)
#define pthread_cond_timedwait(c, m, t) m9w_wait (c, m)
#define pthread_cond_signal(c) m9w_ok (c)
#define pthread_cond_broadcast(c) m9w_ok (c)
#define pthread_once(o, f) m9w_run_once (o, f)
#define pthread_create(t, a, f, x) m9w_create (t, a, f, x)
#define pthread_detach(t) ((void) (t), 0)
#define pthread_self() 1
#define pthread_attr_init(a) (*(a) = 0)
#define pthread_attr_setstacksize(a, n) ((void) (a), 0)
#define pthread_attr_destroy(a) ((void) (a), 0)

/* a stream has one user */
#define flockfile(f) ((void) (f))
#define funlockfile(f) ((void) (f))

#endif  /* M9WASM_RUNTIME */
#endif
