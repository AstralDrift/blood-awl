/* bawl's C shim: only what Blood (0.0.19) cannot express.
 *
 *  - calls whose arguments are structs holding pointers (execve's argv/envp, writev's iovec,
 *    seccomp's sock_fprog) or that musl has no wrapper for (statx, getdents64, renameat2,
 *    close_range, pidfd_*, open_tree, move_mount): the syscall numbers come from the libc
 *    headers, so x86_64 and aarch64 need no table in Blood;
 *  - errno, the process's real argv and environment as bytes, raw memory at an mmap address;
 *  - the panic contract: a Blood trap prints one line "bawl: panic: ..." and exits 134
 *    (tests/check.sh), with no backtrace and no crash-signal handlers, as the Zig build had.
 *
 * Everything here is async-signal-safe or runs before main; nothing allocates.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/random.h>
#include <sys/resource.h>
#include <sys/signalfd.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <sched.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

/* ---- errno ------------------------------------------------------------------------------ */

int bawl_errno(void) { return errno; }
void bawl_errno_set(int e) { errno = e; }

/* The errno of the last failed bawl.sys.check (Zig: sys.last_errno). */
static int bawl_last;
int bawl_last_errno(void) { return bawl_last; }
void bawl_last_errno_set(int e) { bawl_last = e; }

/* ---- argv and the environment ------------------------------------------------------------- */

/* The kernel lays the initial stack out as argc, argv[0..argc), NULL, envp[0..), NULL. musl gives
 * constructors no arguments, so argv is found by walking back from the first environ: the word
 * that equals the count of words walked is argc (no pointer is that small). Taken once, before
 * anything can call setenv. */
static char **bawl_argv;
static int bawl_argc_v;
static char **bawl_envp;

__attribute__((constructor)) static void bawl_init(void) {
    char **e = environ;
    bawl_envp = e;
    if (!e || e[-1] != NULL) return;
    for (long n = 0; n < 1 << 20; n++) {
        if ((uintptr_t)e[-2 - n] == (uintptr_t)n) {
            bawl_argc_v = (int)n;
            bawl_argv = e - 1 - n;
            return;
        }
    }
}

int bawl_argc(void) { return bawl_argc_v; }
/* Length of argument i (-1: none). */
long bawl_arg_len(int i) { return i >= 0 && i < bawl_argc_v ? (long)strlen(bawl_argv[i]) : -1; }
/* Copy argument i into buf (cut at len); returns the bytes copied. */
long bawl_arg(int i, unsigned char *buf, size_t len) {
    if (i < 0 || i >= bawl_argc_v) return -1;
    size_t n = strlen(bawl_argv[i]);
    if (n > len) n = len;
    memcpy(buf, bawl_argv[i], n);
    return (long)n;
}
/* Blank argument i in place (main.zig takeArg: a prompt must not show in ps). */
void bawl_arg_blank(int i) {
    if (i >= 0 && i < bawl_argc_v) memset(bawl_argv[i], 0, strlen(bawl_argv[i]));
}
int bawl_env_count(void) {
    int n = 0;
    if (bawl_envp) while (bawl_envp[n]) n++;
    return n;
}
long bawl_env_len(int i) { return (long)strlen(bawl_envp[i]); }
long bawl_env(int i, unsigned char *buf, size_t len) {
    size_t n = strlen(bawl_envp[i]);
    if (n > len) n = len;
    memcpy(buf, bawl_envp[i], n);
    return (long)n;
}

/* ---- exec ------------------------------------------------------------------------------- */

/* argv and envp arrive as blobs of NUL-terminated strings (Blood cannot build a char*[]).
 * `path` is NUL-terminated by the caller. The pointer arrays live on this stack. */
static size_t bawl_count(const char *b, size_t n) {
    size_t k = 0;
    for (size_t i = 0; i < n; i++) if (b[i] == 0) k++;
    return k;
}
static void bawl_split(const char *b, size_t n, char **out) {
    size_t k = 0, at = 0;
    for (size_t i = 0; i < n; i++) if (b[i] == 0) { out[k++] = (char *)b + at; at = i + 1; }
    out[k] = NULL;
}
int bawl_execve(const char *path, const char *argv, size_t argv_len, const char *envp, size_t envp_len) {
    size_t na = bawl_count(argv, argv_len), ne = bawl_count(envp, envp_len);
    char *av[na + 1], *ev[ne + 1];
    bawl_split(argv, argv_len, av);
    bawl_split(envp, envp_len, ev);
    return execve(path, av, ev);
}
/* The same with the environment this process was started with (Zig: sys.envp.ptr). */
int bawl_execve_env(const char *path, const char *argv, size_t argv_len) {
    size_t na = bawl_count(argv, argv_len);
    char *av[na + 1];
    bawl_split(argv, argv_len, av);
    return execve(path, av, bawl_envp);
}

/* ---- calls that are libc's own here; src/shim_mac.c has the same names for macOS --------------- */

#define SAME(type, name, params, args) type bawl_##name params { return name args; }
SAME(int, wait4, (int p, int *s, int o, void *u), (p, s, o, u))
SAME(int, waitid, (int t, unsigned id, void *i, int o), ((idtype_t)t, id, i, o))
SAME(int, kill, (int p, int s), (p, s))
SAME(int, prctl, (int o, uint64_t a, uint64_t b, uint64_t c, uint64_t d), (o, a, b, c, d))
SAME(int, setns, (int f, int t), (f, t))
SAME(int, getrlimit, (int l, void *r), (l, r))
SAME(int, setrlimit, (int l, const void *r), (l, r))
SAME(int, uname, (void *u), (u))
SAME(int, clock_gettime, (int c, void *t), (c, t))
SAME(long, getrandom, (void *b, size_t n, unsigned f), (b, n, f))
SAME(long, read, (int f, void *b, size_t n), (f, b, n))
SAME(long long, lseek, (int f, long long o, int w), (f, o, w))
SAME(int, close, (int f), (f))
SAME(int, dup, (int f), (f))
SAME(int, dup2, (int a, int b), (a, b))
SAME(int, fcntl, (int f, int c, int a), (f, c, a))
SAME(int, pipe2, (int *p, int f), (p, f))
SAME(int, memfd_create, (const char *n, unsigned f), (n, f))
SAME(int, inotify_init1, (int f), (f))
SAME(int, inotify_add_watch, (int f, const char *p, unsigned m), (f, p, m))
SAME(int, mkdirat, (int d, const char *p, unsigned m), (d, p, m))
SAME(int, unlinkat, (int d, const char *p, int f), (d, p, f))
SAME(int, renameat, (int a, const char *o, int b, const char *n), (a, o, b, n))
SAME(int, linkat, (int a, const char *o, int b, const char *n, int f), (a, o, b, n, f))
SAME(int, symlinkat, (const char *t, int d, const char *l), (t, d, l))
SAME(int, utimensat, (int d, const char *p, const void *t, int f), (d, p, t, f))
SAME(long, readlinkat, (int d, const char *p, char *b, size_t n), (d, p, b, n))
SAME(int, faccessat, (int d, const char *p, int m, int f), (d, p, m, f))
SAME(int, fchmodat, (int d, const char *p, unsigned m, int f), (d, p, m, f))
SAME(int, socket, (int f, int t, int p), (f, t, p))
SAME(int, socketpair, (int f, int t, int p, int *s), (f, t, p, s))
SAME(int, accept4, (int f, uint64_t a, uint64_t l, int g), (f, (void *)a, (void *)l, g))
SAME(int, setsockopt, (int f, int l, int n, const int *v, unsigned k), (f, l, n, v, k))
SAME(int, getsockopt, (int f, int l, int n, int *v, unsigned *k), (f, l, n, v, k))
SAME(int, signalfd, (int f, const void *m, int g), (f, m, g))
SAME(int, sigprocmask, (int h, const void *s, void *o), (h, s, o))
uint64_t bawl_mmap(uint64_t a, uint64_t n, int p, int f, int d, int64_t o) { return (uint64_t)mmap((void *)a, n, p, f, d, o); }
SAME(int, madvise, (uint64_t a, uint64_t n, int v), ((void *)a, n, v))
int bawl_sigprocmask_get(int h, const void *s, void *o) { return sigprocmask(h, s, o); }
int bawl_ioctl_winsize(int f, uint64_t r, void *w) { return ioctl(f, (int)r, w); }
int bawl_ioctl_termios(int f, uint64_t r, void *t) { return ioctl(f, (int)r, t); }
int bawl_ioctl_int(int f, uint64_t r, int *v) { return ioctl(f, (int)r, v); }
int bawl_ioctl_arg(int f, uint64_t r, uint64_t a) { return ioctl(f, (int)r, a); }
int bawl_connect_in(int f, const void *a, unsigned n) { return connect(f, a, n); }
int bawl_connect_un(int f, const void *a, unsigned n) { return connect(f, a, n); }
int bawl_bind_in(int f, const void *a, unsigned n) { return bind(f, a, n); }
int bawl_bind_un(int f, const void *a, unsigned n) { return bind(f, a, n); }
int bawl_getsockname_in(int f, void *a, unsigned *n) { return getsockname(f, a, n); }
long bawl_send(int f, const void *b, size_t n, int g, uint64_t a, unsigned l) { return sendto(f, b, n, g, (void *)a, l); }
long bawl_sendto_in(int f, const void *b, size_t n, int g, const void *a, unsigned l) { return sendto(f, b, n, g, a, l); }
long bawl_recv(int f, void *b, size_t n, int g, uint64_t a, uint64_t l) { return recvfrom(f, b, n, g, (void *)a, (void *)l); }

/* ---- files -------------------------------------------------------------------------------- */

/* bawl.os O_* constants have x86_64's values; four bits differ on aarch64. */
static int bawl_oflags(int f) {
    int o = f & ~(0x4000 | 0x8000 | 0x10000 | 0x20000);
    if (f & 0x4000) o |= O_DIRECT;
    if (f & 0x8000) o |= O_LARGEFILE;
    if (f & 0x10000) o |= O_DIRECTORY;
    if (f & 0x20000) o |= O_NOFOLLOW;
    return o;
}
int bawl_openat(int dirfd, const char *path, int flags, unsigned mode) {
    return openat(dirfd, path, bawl_oflags(flags), mode);
}
int bawl_statx(int dirfd, const char *path, int flags, unsigned mask, void *stx) {
    return (int)syscall(SYS_statx, dirfd, path, flags, mask, stx);
}
long bawl_getdents64(int fd, void *buf, size_t len) { return syscall(SYS_getdents64, fd, buf, len); }
int bawl_renameat2(int od, const char *o, int nd, const char *n, unsigned flags) {
    return (int)syscall(SYS_renameat2, od, o, nd, n, flags);
}
int bawl_close_range(unsigned first, unsigned last, unsigned flags) {
    return (int)syscall(SYS_close_range, first, last, flags);
}
long bawl_writev2(int fd, const void *a, size_t alen, const void *b, size_t blen) {
    struct iovec v[2] = { { (void *)a, alen }, { (void *)b, blen } };
    return writev(fd, v, 2);
}
#ifndef SYS_open_tree
#define SYS_open_tree 428
#endif
#ifndef SYS_move_mount
#define SYS_move_mount 429
#endif
int bawl_open_tree(int dirfd, const char *path, unsigned flags) {
    return (int)syscall(SYS_open_tree, dirfd, path, flags);
}
int bawl_move_mount(int from_fd, const char *from, int to_fd, const char *to, unsigned flags) {
    return (int)syscall(SYS_move_mount, from_fd, from, to_fd, to, flags);
}

/* ---- the window's size --------------------------------------------------------------------- */

/* One size for a whole frame: read again halfway, it moved the cursor too far up over printed lines. */
static struct winsize bawl_held;
static int bawl_holds;
int bawl_winsize(int fd, struct winsize *ws) {
    if (bawl_holds) *ws = bawl_held;
    return bawl_holds ? 0 : ioctl(fd, TIOCGWINSZ, ws);
}
int bawl_hold_winsize(int fd, int on) {
    if (on == bawl_holds) return 0;
    if (on && ioctl(fd, TIOCGWINSZ, &bawl_held) < 0) return 0;
    bawl_holds = on;
    return 1;
}

/* ---- processes ---------------------------------------------------------------------------- */

#ifndef SYS_landlock_create_ruleset
#define SYS_landlock_create_ruleset 444
#define SYS_landlock_restrict_self 446
#endif
#ifndef SYS_pidfd_open
#define SYS_pidfd_open 434
#endif
#ifndef SYS_pidfd_send_signal
#define SYS_pidfd_send_signal 424
#endif
int bawl_pidfd_open(int pid, unsigned flags) { return (int)syscall(SYS_pidfd_open, pid, flags); }
/* the default action again for a signal the Blood runtime put a handler on */
int bawl_signal_default(int sig) { return signal(sig, SIG_DFL) == SIG_ERR ? -1 : 0; }
int bawl_signal_ignore(int sig) { return signal(sig, SIG_IGN) == SIG_ERR ? -1 : 0; }
int bawl_pidfd_send_signal(int pidfd, int sig) { return (int)syscall(SYS_pidfd_send_signal, pidfd, sig, NULL, 0); }
/* seccomp(SECCOMP_SET_MODE_FILTER, 0, &prog): f is n sock_filter records of 8 bytes. */
int bawl_seccomp(const void *f, size_t n) {
    struct { unsigned short len; const void *filter; } prog = { (unsigned short)n, f };
    return (int)syscall(SYS_seccomp, 1, 0, &prog);
}
/* Landlock's scope for abstract Unix sockets (Linux 6.12): this process and what it starts connect to none made
 * outside it. 0: done (`on` 0: it could be); 1: this kernel has no such scope; -1: it failed. */
int bawl_scope_abstract(int on) {
    struct { uint64_t fs, net, scoped; } rules = { 0, 0, 1 };
    int fd = (int)syscall(SYS_landlock_create_ruleset, &rules, sizeof rules, 0);
    if (fd < 0) return errno == ENOSYS || errno == EOPNOTSUPP || errno == E2BIG || errno == EINVAL ? 1 : -1;
    int r = on ? (int)syscall(SYS_landlock_restrict_self, fd, 0) : 0;
    close(fd);
    return r < 0 ? -1 : 0;
}
/* A sock_fprog needs the filter's address: write {len, pad, ptr} (16 bytes) for it into `out`.
 * The filter must stay where it is while the fprog is used (a memfd for bwrap --seccomp takes the
 * filter bytes themselves, not this). */
int bawl_is_macos(void) { return 0; }
int bawl_is_x86_64(void) {
#if defined(__x86_64__)
    return 1;
#else
    return 0;
#endif
}
long bawl_page_size(void) { return sysconf(_SC_PAGESIZE); }

/* ---- raw memory at an address (mmap regions: MAP_SHARED state, a mapped file) --------------- */

void bawl_mem_read(uint64_t addr, void *dst, size_t len) { memcpy(dst, (const void *)addr, len); }
void bawl_mem_write(uint64_t addr, const void *src, size_t len) { memcpy((void *)addr, src, len); }
/* A flag and a length two processes share. memcpy orders nothing: on aarch64 a reader could see the
 * length of a text before the text itself. */
uint64_t bawl_mem_load(uint64_t addr) { return __atomic_load_n((const uint64_t *)addr, __ATOMIC_ACQUIRE); }
void bawl_mem_store(uint64_t addr, uint64_t v) { __atomic_store_n((uint64_t *)addr, v, __ATOMIC_RELEASE); }

/* ---- the panic contract ------------------------------------------------------------------- */

/* The Blood runtime, on a trap: dprintf(2, "blood trap: KIND in FN at FILE:LINE\n"), then the
 * registered exit cleanup (std.os.ExitCleanup: the terminal put back), then a backtrace with
 * write(2), then _exit(101). The three functions below turn that into bawl's: one line
 * "bawl: panic: KIND in FN at FILE:LINE", exit 134, no backtrace.
 *
 * getenv: the runtime asks for BLOOD_BACKTRACE once, in a constructor; "0" also keeps it from
 * installing SIGSEGV/SIGBUS/... handlers (Zig build: enable_segfault_handler = false). */
char *getenv(const char *name) {
    if (!strcmp(name, "BLOOD_BACKTRACE")) return (char *)"0";
    size_t n = strlen(name);
    if (!environ || !n) return NULL;
    for (char **e = environ; *e; e++)
        if (!strncmp(*e, name, n) && (*e)[n] == '=') return *e + n + 1;
    return NULL;
}

static volatile int bawl_trapped;

int dprintf(int fd, const char *fmt, ...) {
    char b[1024];
    va_list ap;
    va_start(ap, fmt);
    int own = 0, skip = 0; /* bytes of ours in b, bytes of fmt they stand for */
    if (fd == 2 && !strncmp(fmt, "blood trap: ", 12)) {
        bawl_trapped = 1;
        skip = 12;
        own = 13;
        memcpy(b, "bawl: panic: ", 13);
    } else if (fd == 2 && bawl_trapped) {
        va_end(ap);
        return 0; /* the hint lines after a trap's first line */
    }
    int n = vsnprintf(b + own, sizeof b - (size_t)own, fmt + skip, ap);
    va_end(ap);
    if (n < 0) return n;
    size_t len = (size_t)n + (size_t)own;
    if (len > sizeof b - 1) len = sizeof b - 1;
    size_t at = 0;
    while (at < len) {
        ssize_t w = write(fd, b + at, len - at);
        if (w < 0) { if (errno == EINTR) continue; break; }
        at += (size_t)w;
    }
    return (int)len;
}

_Noreturn void _exit(int code) {
    if (code == 101 && bawl_trapped) code = 134;
    for (;;) syscall(SYS_exit_group, code);
}
