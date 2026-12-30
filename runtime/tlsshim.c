/* SPDX-License-Identifier: GPL-3.0-or-later WITH Classpath-exception-2.0 */
/* tlsshim.c is the TLS half of csock, over OpenSSL.

   It is a separate file from tcpshim.c on purpose.  This is the whole
   of the OpenSSL surface, and a link line that has it says so.
   Anything using Http now links -lssl -lcrypto, because Http declares
   these symbols whether or not a given program calls them.

   THE HANDLE IS AN INT, not a pointer.  M9 sees the same shape it
   already has for a socket: a small non-negative number, -1 for
   failure.  No SSL * ever crosses the boundary.

   It is THREAD-SAFE SINCE 2026-08-30.  The M9 declarations say
   [REENTRANT] because of what is below rather than as a hope.
   OpenSSL 3 is thread-safe per SSL object, and its library
   initialisation is thread-safe.  This file's own bookkeeping was
   not safe here, and it is now:

     * ONE SHARED SSL_CTX is built once under pthread_once.  Every
       connection used to make its own, which re-read the system CA
       bundle per connection.  That was a few hundred kilobytes of
       parsing that eight threads did eight times.  A context is
       designed to be shared and is safe for creating SSL objects
       concurrently.
     * THE SLOT TABLE IS UNDER A MUTEX, held only to claim or release
       a slot.  It is never held across the handshake, and never
       across a read or a write.  That is the whole point: the
       waiting must overlap.
     * A slot's SSL object belongs to whoever claimed it, so read and
       write touch it without the lock.  Two threads using ONE handle
       is a caller's bug and always was.

   The cost of the lock is a few instructions on connect and close.
   Measured concurrently, eight HTTPS fetches of a slow page overlap
   like the plain ones (runtime/test/threads.sh).

   THE CERTIFICATE IS VERIFIED.  A TLS client that skips verification
   is worse than a plain socket, because it looks encrypted.  The
   default verify paths are loaded, and SSL_VERIFY_PEER is on.
   expect_host makes the hostname part of the handshake rather than
   something a caller is trusted to check afterwards.  SNI is set from
   the same name, because most hosts worth reaching are virtual.

   WINDOWS (2026-09-06) uses the same file, with three substitutions
   and one addition.  SRWLOCK and INIT_ONCE stand in for the pthread
   pair (both are {0} by contract, tcpshim's idiom).  The socket is
   closed through tcp_close.  A Winsock SOCKET is a kernel handle and
   not a C-runtime descriptor, so libc's close does not apply to it.
   That was the step-4 finding, and the POSIX side calls tcp_close too
   so there is one code path.  The results are int64_t, which is what
   the generated C declares for C.SSizeT on both platforms.  The
   addition is where the TRUST comes from.  OpenSSL's default verify
   paths are its BUILD's OPENSSLDIR.  For the MSYS2 packages that is
   the package prefix's etc/ssl: `openssl.exe version -d` on the
   mingw64 build answers "/mingw64/etc/ssl", the ucrt64 twin
   "/ucrt64/etc/ssl".  That directory exists on no user's machine.
   So on Windows the roots are imported from the system's own ROOT
   store through crypt32.  Measured under wine: with the default paths
   alone a public host fails verification (20, unable to get local
   issuer certificate).  With the import it is trusted, and the three
   badssl.com negatives (wrong host, expired, self-signed) are still
   refused, line for line as on Linux.  The default paths are still
   loaded, because they are also how $SSL_CERT_FILE is honoured.  That
   is how threads.sh trusts its self-signed server on every platform.
   Link: -lssl -lcrypto -lcrypt32 -lws2_32 there, -lssl -lcrypto here. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200112L
#ifdef __APPLE__
/* Darwin hides everything past POSIX once _POSIX_C_SOURCE is named */
#define _DARWIN_C_SOURCE
#endif
#endif
#ifdef _WIN32
/* Include wincrypt.h BEFORE the OpenSSL headers.  It defines
   X509_NAME and a few more as integer macros, and openssl/types.h
   undefines them.  That only works in this order. */
#include <windows.h>
#include <wincrypt.h>
#endif
#include <openssl/ssl.h>
#include <openssl/err.h>
#include <openssl/x509v3.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#ifndef _WIN32
#include <pthread.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <time.h>
#endif

int tcp_connect (const char *host, int port);   /* tcpshim.c */
int tcp_connect_ms (const char *host, int port, int64_t ms);  /* tcpshim.c */
int tcp_close (int fd);                         /* tcpshim.c */
int tcp_rcvtimeo (int fd, int64_t ms);          /* tcpshim.c */

/* A TASK WAITS FOR ITS TLS SOCKET IN THE POLLER (stage 3 of
   docs/task-plan.md).  A handle made in a task has a non-blocking
   socket.  OpenSSL then answers WANT_READ or WANT_WRITE where a
   thread's call would block, and the task parks until the socket is
   ready, then calls again.  A handle made by a THREAD keeps its
   blocking socket and the code it had.  The two come from m9rt.c. */
#ifndef _WIN32
int m9_in_task (void);
int m9_task_wait_fd (int fd, int write, int64_t ms);
#endif

/* Sixty-four was the limit until tasks.  One task per connection
   holds thousands at once.  The table is zero pages until a slot is
   used, so 16,384 costs nothing a program does not touch. */
#define TLS_MAX 16384

static struct {
  SSL *ssl;
  int fd;
  int used;
  int nb;      /* the socket is non-blocking: made in a task */
} slots[TLS_MAX];
static int next_free;   /* where claim starts looking */

static SSL_CTX *shared_ctx;

#ifdef _WIN32
static SRWLOCK slot_lock = SRWLOCK_INIT;
static INIT_ONCE ctx_once = INIT_ONCE_STATIC_INIT;
#define LOCK()   AcquireSRWLockExclusive (&slot_lock)
#define UNLOCK() ReleaseSRWLockExclusive (&slot_lock)
#else
static pthread_mutex_t slot_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_once_t ctx_once = PTHREAD_ONCE_INIT;
#define LOCK()   pthread_mutex_lock (&slot_lock)
#define UNLOCK() pthread_mutex_unlock (&slot_lock)
#endif

#ifdef _WIN32
/* add_windows_roots puts every certificate in the machine's ROOT
   store, DER as crypt32 holds it, into the context's own store.  A
   certificate the parser refuses
   is skipped, and whatever that left on OpenSSL's per-thread error
   queue is cleared at the end: SSL_get_error reads that queue, and a
   stale entry would turn a later clean shutdown into an error. */
static void add_windows_roots (SSL_CTX *c)
{
  HCERTSTORE st = CertOpenSystemStoreA (0, "ROOT");
  X509_STORE *xs = SSL_CTX_get_cert_store (c);
  PCCERT_CONTEXT cc = NULL;
  if (st == NULL) return;
  while ((cc = CertEnumCertificatesInStore (st, cc)) != NULL)
  {
    const unsigned char *p = cc->pbCertEncoded;
    X509 *x = d2i_X509 (NULL, &p, (long) cc->cbCertEncoded);
    if (x != NULL) { X509_STORE_add_cert (xs, x); X509_free (x); }
  }
  CertCloseStore (st, 0);
  ERR_clear_error ();
}
#endif

static void make_ctx (void)
{
  SSL_CTX *c = SSL_CTX_new (TLS_client_method ());
  if (c == NULL) return;
  SSL_CTX_set_min_proto_version (c, TLS1_2_VERSION);
  if (!SSL_CTX_set_default_verify_paths (c))
  {
    SSL_CTX_free (c);
    return;
  }
#ifdef _WIN32
  add_windows_roots (c);
#endif
  SSL_CTX_set_verify (c, SSL_VERIFY_PEER, NULL);
  shared_ctx = c;
}

#ifdef _WIN32
static BOOL CALLBACK make_ctx_once (PINIT_ONCE o, PVOID p, PVOID *c)
{
  (void) o; (void) p; (void) c;
  make_ctx ();
  return TRUE;
}
static void ctx_init (void)
{
  InitOnceExecuteOnce (&ctx_once, make_ctx_once, NULL, NULL);
}
#else
static void ctx_init (void)
{
  pthread_once (&ctx_once, make_ctx);
}
#endif

/* claim answers a free slot.  It marks the slot used before the lock
   is dropped, so no other thread can take it while this one
   handshakes. */
static int claim (void)
{
  int i, h = -1;
  LOCK ();
  for (i = 0; i < TLS_MAX; i++) {
    int k = (next_free + i) % TLS_MAX;
    if (!slots[k].used) { h = k; break; }
  }
  if (h >= 0) {
    slots[h].used = 1; slots[h].ssl = NULL; slots[h].fd = -1; slots[h].nb = 0;
    next_free = (h + 1) % TLS_MAX;
  }
  UNLOCK ();
  return h;
}

static void release (int h)
{
  LOCK ();
  slots[h].ssl = NULL;
  slots[h].fd = -1;
  slots[h].used = 0;
  if (h < next_free) next_free = h;
  UNLOCK ();
}

/* wait_ssl waits until fd can do what OpenSSL asked for (e is
   SSL_get_error's answer), for at most ms milliseconds (ms < 0: no
   limit).  It answers 1 when the call should be made again.  A task
   parks in the poller.  A thread that has a task's handle waits in
   poll. */
static int wait_ssl (int fd, int e, int64_t ms)
{
#ifdef _WIN32
  (void) fd; (void) e; (void) ms;
  return 0;
#else
  struct pollfd p;
  int w = e == SSL_ERROR_WANT_WRITE, r;
  if (e != SSL_ERROR_WANT_READ && e != SSL_ERROR_WANT_WRITE) return 0;
  r = m9_task_wait_fd (fd, w, ms);
  if (r >= 0) return r;
  p.fd = fd;
  p.events = w ? POLLOUT : POLLIN;
  p.revents = 0;
  do r = poll (&p, 1, ms < 0 ? -1 : (int) ms); while (r < 0 && errno == EINTR);
  return r > 0;
#endif
}

/* rcv_ms answers the socket's SO_RCVTIMEO in ms, or -1 for none, so a
   task's read ends where a thread's would. */
static int64_t rcv_ms (int fd)
{
#ifdef _WIN32
  (void) fd;
  return -1;
#else
  struct timeval tv;
  socklen_t l = sizeof tv;
  if (getsockopt (fd, SOL_SOCKET, SO_RCVTIMEO, &tv, &l) != 0) return -1;
  if (tv.tv_sec == 0 && tv.tv_usec == 0) return -1;
  return (int64_t) tv.tv_sec * 1000 + tv.tv_usec / 1000;
#endif
}

/* go_nonblocking makes a task's socket non-blocking and answers 1.
   A thread's stays as it is, and the answer is 0. */
static int go_nonblocking (int fd)
{
#ifdef _WIN32
  (void) fd;
  return 0;
#else
  int f;
  if (!m9_in_task ()) return 0;
  f = fcntl (fd, F_GETFL);
  if (f < 0 || fcntl (fd, F_SETFL, f | O_NONBLOCK) != 0) return 0;
  return 1;
#endif
}

/* handshake runs SSL_connect to the end.  OpenSSL's error queue is
   per thread, and a task shares its carrier's with other tasks.  A
   stale entry makes SSL_get_error answer SSL_ERROR_SSL, so the queue
   is cleared before every call.  It answers 1 when the handshake
   succeeded. */
/* expect_host tells the handshake which name the certificate must
   carry: an address literal as an address, anything else as a DNS
   name.  It is what SSL_set1_host did, which OpenSSL 4.0 deprecates
   (Arch's build refused it, 2026-11-14).  These two calls are in
   every OpenSSL from 1.1.0 on. */
static void expect_host (SSL *ssl, const char *host)
{
  X509_VERIFY_PARAM *vp = SSL_get0_param (ssl);
  if (X509_VERIFY_PARAM_set1_ip_asc (vp, host) != 1)
    X509_VERIFY_PARAM_set1_host (vp, host, 0);
}

/* now_ms answers a monotonic clock in ms, for a handshake's
   deadline, as tcpshim.c's does for a connect's. */
static int64_t now_ms (void)
{
#ifdef _WIN32
  return (int64_t) GetTickCount64 ();
#else
  struct timespec t;
  clock_gettime (CLOCK_MONOTONIC, &t);
  return (int64_t) t.tv_sec * 1000 + t.tv_nsec / 1000000;
#endif
}

/* The handshake ends by `end' on the monotonic clock, or never when
   end is negative.  The deadline holds only where the socket is
   non-blocking (nb).  A blocking one waits in the socket. */
/* A handshake that failed because the peer's certificate was not
   verified answers -3, not -1, and keeps OpenSSL's reason here for
   tls_refusal.  The reason is the calling thread's: a caller reads it
   right after the call that failed (2026-12-28; a refused certificate
   read as "connect failed", like a server that is down). */
static _Thread_local char refusal[160];

static int refused (SSL *ssl)
{
  long v = SSL_get_verify_result (ssl);
  if (v == X509_V_OK) return 0;
  snprintf (refusal, sizeof refusal, "%s", X509_verify_cert_error_string (v));
  return 1;
}

/* tls_refusal copies the last refusal's reason into buf, at most cap
   octets, and answers how many it copied. */
size_t tls_refusal (char *buf, size_t cap)
{
  size_t n = strlen (refusal);
  if (n > cap) n = cap;
  memcpy (buf, refusal, n);
  return n;
}

static int handshake (SSL *ssl, int fd, int nb, int64_t end)
{
  int r;
  int64_t left;
  for (;;) {
    ERR_clear_error ();
    r = SSL_connect (ssl);
    if (r == 1) return 1;
    left = -1;
    if (end >= 0 && (left = end - now_ms ()) <= 0) return 0;
    if (!nb || !wait_ssl (fd, SSL_get_error (ssl, r), left)) return 0;
  }
}

/* connect_tls is tls_connect with a limit of ms for the connection
   and the handshake together; ms <= 0 is no limit.  It answers -2
   when the limit ran out.  A thread's socket is made non-blocking for
   the handshake alone, so that the handshake keeps the deadline as
   a task's does.  Windows has no poll here: its socket waits at most
   ms in each read of the handshake instead (SO_RCVTIMEO). */
static int connect_tls (const char *host, int port, int64_t ms)
{
  int h, fd, nb, tmp = 0, ok, timed;
  int64_t end = ms > 0 ? now_ms () + ms : -1;
#ifndef _WIN32
  int f = 0;
#endif
  SSL *ssl;

  ctx_init ();
  if (shared_ctx == NULL) return -1;

  h = claim ();
  if (h < 0) return -1;

  /* Everything below is OUTSIDE the lock.  The handshake is the
     expensive part, and serialising it would defeat the exercise. */
  fd = ms > 0 ? tcp_connect_ms (host, port, ms) : tcp_connect (host, port);
  if (fd < 0) { release (h); return fd; }

  ssl = SSL_new (shared_ctx);
  if (ssl == NULL) { tcp_close (fd); release (h); return -1; }

  nb = go_nonblocking (fd);
  if (ms > 0 && !nb) {
#ifndef _WIN32
    f = fcntl (fd, F_GETFL);
    tmp = f >= 0 && fcntl (fd, F_SETFL, f | O_NONBLOCK) == 0;
#else
    tcp_rcvtimeo (fd, ms);
#endif
  }
  SSL_set_fd (ssl, fd);
  SSL_set_tlsext_host_name (ssl, host);
  expect_host (ssl, host);
  ok = handshake (ssl, fd, nb || tmp, nb || tmp ? end : -1);
#ifndef _WIN32
  if (tmp) fcntl (fd, F_SETFL, f);
#else
  if (ms > 0 && !nb) tcp_rcvtimeo (fd, 0);
#endif
  if (!ok)
  {
    int no;
    timed = end >= 0 && now_ms () >= end;
#ifdef _WIN32
    timed = timed || (ms > 0 && WSAGetLastError () == WSAETIMEDOUT);
#endif
    no = !timed && refused (ssl);
    SSL_free (ssl);
    tcp_close (fd);
    release (h);
    return timed ? -2 : no ? -3 : -1;
  }

  slots[h].ssl = ssl;
  slots[h].fd = fd;
  slots[h].nb = nb;
  return h;
}

int tls_connect (const char *host, int port)
{
  return connect_tls (host, port, 0);
}

/* tls_connect_ms answers -2 when ms ran out (2026-11-27, Http's
   connect timeout), and -3 for a certificate refused. */
int tls_connect_ms (const char *host, int port, int64_t ms)
{
  return connect_tls (host, port, ms);
}

/* tls_wrap runs TLS over a socket the caller already has and has
   already talked on: STARTTLS (SMTP's 587, RFC 3207).  It does the
   handshake alone.  The handle then owns the fd as after tls_connect,
   and tls_close closes it.  -1 leaves the fd the caller's, still
   open.                                                             */
int tls_wrap_ms (int fd, const char *host, int64_t ms);

int tls_wrap (int fd, const char *host)
{
  return tls_wrap_ms (fd, host, 0);
}

/* tls_wrap_ms is tls_wrap with a limit of ms for the handshake (ms <= 0:
   no limit), for Tcp.ConnectTls (2026-12-23).  A peer that takes the
   connection and then says nothing held tls_wrap for ever.  A thread's
   socket is made non-blocking for the handshake alone, as tls_accept
   does.  It answers -2 when the limit ran out, -3 for a certificate
   refused, -1 for another failure; on all three the fd is the
   caller's, open, as it came. */
int tls_wrap_ms (int fd, const char *host, int64_t ms)
{
  int h, nb, tmp = 0, ok;
  SSL *ssl;
  int64_t end = ms > 0 ? now_ms () + ms : -1;

  ctx_init ();
  if (shared_ctx == NULL || fd < 0) return -1;
  h = claim ();
  if (h < 0) return -1;
  ssl = SSL_new (shared_ctx);
  if (ssl == NULL) { release (h); return -1; }
  nb = go_nonblocking (fd);
#ifndef _WIN32
  if (!nb && end >= 0) {
    int f = fcntl (fd, F_GETFL);
    if (f >= 0 && fcntl (fd, F_SETFL, f | O_NONBLOCK) == 0) tmp = 1;
  }
#else
  if (!nb && end >= 0) tcp_rcvtimeo (fd, ms);
#endif
  SSL_set_fd (ssl, fd);
  SSL_set_tlsext_host_name (ssl, host);
  expect_host (ssl, host);
  ok = handshake (ssl, fd, nb || tmp, nb || tmp ? end : -1);
#ifdef _WIN32
  if (!nb && end >= 0) tcp_rcvtimeo (fd, 0);
#endif
  if (!ok)
  {
    int timed = end >= 0 && now_ms () >= end;
    int no = !timed && refused (ssl);
    SSL_free (ssl);
#ifndef _WIN32
    /* the fd goes back to the caller as it came */
    if (nb || tmp) fcntl (fd, F_SETFL, fcntl (fd, F_GETFL) & ~O_NONBLOCK);
#endif
    release (h);
    return timed ? -2 : no ? -3 : -1;
  }
#ifndef _WIN32
  if (tmp) fcntl (fd, F_SETFL, fcntl (fd, F_GETFL) & ~O_NONBLOCK);
#endif
  slots[h].ssl = ssl;
  slots[h].fd = fd;
  slots[h].nb = nb;
  return h;
}

/* THE SERVER SIDE (2026-12-06, for m9bus's MQTT over TLS: a WIS2
   node's broker must speak it to WMO's global brokers).

   One server context, made by tls_server_init from a certificate
   chain and its key, both PEM files, TLS 1.2 or later, no client
   certificate asked for.  It is set once, under the slot lock, and a
   second call answers -1: a process serves one identity.  tls_accept
   runs the server's handshake on a socket the caller has accepted, by
   a deadline, waiting as the client side waits (a task parks).  Its
   handle is the client's kind: tls_read_to, tls_write, tls_rcvtimeo
   and tls_close serve both. */
static SSL_CTX *server_ctx;

int tls_server_init (const char *cert, const char *key)
{
  SSL_CTX *c;
  int rc = -1;
  LOCK ();
  if (server_ctx == NULL) {
    c = SSL_CTX_new (TLS_server_method ());
    if (c != NULL) {
      SSL_CTX_set_min_proto_version (c, TLS1_2_VERSION);
      if (SSL_CTX_use_certificate_chain_file (c, cert) == 1 &&
          SSL_CTX_use_PrivateKey_file (c, key, SSL_FILETYPE_PEM) == 1 &&
          SSL_CTX_check_private_key (c) == 1) {
        server_ctx = c;
        rc = 0;
      } else {
        SSL_CTX_free (c);
      }
    }
  }
  UNLOCK ();
  ERR_clear_error ();
  return rc;
}

/* accept_handshake runs SSL_accept to the end, as handshake runs
   SSL_connect. */
static int accept_handshake (SSL *ssl, int fd, int nb, int64_t end)
{
  int r;
  int64_t left;
  for (;;) {
    ERR_clear_error ();
    r = SSL_accept (ssl);
    if (r == 1) return 1;
    left = -1;
    if (end >= 0 && (left = end - now_ms ()) <= 0) return 0;
    if (!nb || !wait_ssl (fd, SSL_get_error (ssl, r), left)) return 0;
  }
}

/* tls_accept answers a handle for the server's side of fd, after a
   handshake ended within ms (ms <= 0: no limit), or -1.  On -1 the fd
   is the caller's still, open, as it came.  A thread's socket is made
   non-blocking for the handshake alone, as connect_tls does, so the
   deadline holds there too. */
int tls_accept (int fd, int64_t ms)
{
  int h, nb, tmp = 0;
  SSL *ssl;
  int64_t end = ms > 0 ? now_ms () + ms : -1;

  if (server_ctx == NULL || fd < 0) return -1;
  h = claim ();
  if (h < 0) return -1;
  ssl = SSL_new (server_ctx);
  if (ssl == NULL) { release (h); return -1; }
  nb = go_nonblocking (fd);
#ifndef _WIN32
  if (!nb && end >= 0) {
    int f = fcntl (fd, F_GETFL);
    if (f >= 0 && fcntl (fd, F_SETFL, f | O_NONBLOCK) == 0) tmp = 1;
  }
#endif
  SSL_set_fd (ssl, fd);
  if (!accept_handshake (ssl, fd, nb || tmp, end))
  {
    SSL_free (ssl);
#ifndef _WIN32
    if (nb || tmp) fcntl (fd, F_SETFL, fcntl (fd, F_GETFL) & ~O_NONBLOCK);
#endif
    release (h);
    return -1;
  }
#ifndef _WIN32
  if (tmp) fcntl (fd, F_SETFL, fcntl (fd, F_GETFL) & ~O_NONBLOCK);
#endif
  slots[h].ssl = ssl;
  slots[h].fd = fd;
  slots[h].nb = nb;
  return h;
}

/* tls_read and tls_write call again after a wait only on a task's
   handle.  On a thread's, WANT_READ means SO_RCVTIMEO ran out, and
   the answer is -1 as before. */
static int64_t read_tls (int h, void *buf, size_t n, int *timed)
{
  int got, e;
  SSL *ssl;
  *timed = 0;
  if (h < 0 || h >= TLS_MAX || !slots[h].used || slots[h].ssl == NULL)
    return -1;
  ssl = slots[h].ssl;
  for (;;) {
    ERR_clear_error ();
    got = SSL_read (ssl, buf, (int) n);
    if (got > 0) return got;
    e = SSL_get_error (ssl, got);
    /* a clean shutdown is end of data, not an error */
    if (e == SSL_ERROR_ZERO_RETURN) return 0;
    if (!slots[h].nb || !wait_ssl (slots[h].fd, e, rcv_ms (slots[h].fd))) {
      /* WANT_READ here means the wait ran out.  Windows reports the
         socket's own timeout as a failed call. */
      *timed = e == SSL_ERROR_WANT_READ || e == SSL_ERROR_WANT_WRITE;
#ifdef _WIN32
      *timed = *timed || (e == SSL_ERROR_SYSCALL && WSAGetLastError () == WSAETIMEDOUT);
#endif
      return got == 0 ? 0 : -1;
    }
  }
}

int64_t tls_read (int h, void *buf, size_t n)
{
  int timed;
  return read_tls (h, buf, n, &timed);
}

/* tls_read_to is tls_read that tells a timeout apart, as tcp_read_to
   does: -2 when the receive timeout ran out, -1 for any other
   failure. */
int64_t tls_read_to (int h, void *buf, size_t n)
{
  int timed;
  int64_t r = read_tls (h, buf, n, &timed);
  return r < 0 && timed ? -2 : r;
}

int64_t tls_write (int h, const void *buf, size_t n)
{
  int put;
  SSL *ssl;
  if (h < 0 || h >= TLS_MAX || !slots[h].used || slots[h].ssl == NULL)
    return -1;
  ssl = slots[h].ssl;
  for (;;) {
    ERR_clear_error ();
    put = SSL_write (ssl, buf, (int) n);
    if (put > 0) return put;
    if (!slots[h].nb || !wait_ssl (slots[h].fd, SSL_get_error (ssl, put), -1))
      return -1;
  }
}

/* tls_rcvtimeo sets the receive timeout of the handle's socket, as
   tcp_rcvtimeo does for a plain one: tls_read then fails after ms of
   silence.  Smtp sets it, so that a silent server ends the dialogue
   (2026-11-20). */
int tls_rcvtimeo (int h, int64_t ms)
{
  if (h < 0 || h >= TLS_MAX || !slots[h].used) return -1;
  return tcp_rcvtimeo (slots[h].fd, ms);
}

int tls_close (int h)
{
  SSL *ssl;
  int fd;
  if (h < 0 || h >= TLS_MAX || !slots[h].used) return -1;
  ssl = slots[h].ssl;
  fd = slots[h].fd;
  /* The slot is released FIRST, so a concurrent connect may take it
     while this one tears down.  The SSL object is this caller's. */
  release (h);
  if (ssl != NULL) { SSL_shutdown (ssl); SSL_free (ssl); }
  if (fd >= 0) tcp_close (fd);
  return 0;
}

/* ---- RSA signature verification (2026-10-07; corpus/Rsa.m9) ----------
   It is here and not in a file of its own because this file IS the
   OpenSSL surface of the runtime: a link line that has tlsshim has
   libcrypto.  m9_rsa_verify is one call with no state.  It parses the
   key's DER per verification (microseconds against OpenSSL's own
   ~10 us for the modular exponentiation).  It was written after an
   RSA verifier in M9 measured 70x slower than this
   (docs/library-plan-2.md, section 13).

   der, dlen     SubjectPublicKeyInfo (pkcs1_key 0) or RSAPublicKey
                 (pkcs1_key 1)
   digest, hlen  the SHA-256 of the message, 32 octets
   sig, slen     the signature
   pss           0 for PKCS#1 v1.5, 1 for PSS with MGF1-SHA-256 and a
                 32-octet salt
   answers       1 verified, 0 not (a wrong signature, length or
                 range), -1 the key could not be read, -2 the digest
                 length or scheme is not one this takes                 */
#include <openssl/evp.h>
#include <openssl/rsa.h>
#include <openssl/x509.h>

int m9_rsa_verify (const unsigned char *der, size_t dlen, int pkcs1_key,
                   const unsigned char *digest, size_t hlen,
                   const unsigned char *sig, size_t slen, int pss)
{
  EVP_PKEY *key = NULL;
  EVP_PKEY_CTX *ctx = NULL;
  const unsigned char *p = der;
  int rc = 0;

  if (hlen != 32 || (pss != 0 && pss != 1)) return -2;
  if (pkcs1_key)
    key = d2i_PublicKey (EVP_PKEY_RSA, NULL, &p, (long) dlen);
  else
    key = d2i_PUBKEY (NULL, &p, (long) dlen);
  if (key == NULL) return -1;
  ctx = EVP_PKEY_CTX_new (key, NULL);
  if (ctx == NULL) { EVP_PKEY_free (key); return -1; }
  if (EVP_PKEY_verify_init (ctx) <= 0 ||
      EVP_PKEY_CTX_set_signature_md (ctx, EVP_sha256 ()) <= 0 ||
      EVP_PKEY_CTX_set_rsa_padding (ctx, pss ? RSA_PKCS1_PSS_PADDING : RSA_PKCS1_PADDING) <= 0 ||
      (pss && (EVP_PKEY_CTX_set_rsa_mgf1_md (ctx, EVP_sha256 ()) <= 0 ||
               EVP_PKEY_CTX_set_rsa_pss_saltlen (ctx, 32) <= 0)))
    rc = -1;
  else
    rc = EVP_PKEY_verify (ctx, sig, slen, digest, hlen) == 1 ? 1 : 0;
  EVP_PKEY_CTX_free (ctx);
  EVP_PKEY_free (key);
  return rc;
}
