/* bawl's C shim on macOS (arm64): what src/shim.c is on Linux, and Linux's side of what differs.
 *
 * Blood speaks to one system, Linux x86_64 as src/os.blood has it: its constants, its structs, its
 * errno and signal numbers, and signalfd, pidfd, memfd and a few files of /proc. Everything here
 * takes and gives those. What macOS has nothing for (namespaces, seccomp, inotify) fails with ENOSYS.
 */
#define _DARWIN_C_SOURCE
#include <crt_externs.h>
#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/event.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/proc.h>
#include <sys/random.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/uio.h>
#include <sys/un.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

/* ---- errno ---------------------------------------------------------------------------------- */

static const struct { int mac, lin; } errnos[] = {
    { EDEADLK, 35 }, { EAGAIN, 11 }, { EINPROGRESS, 115 }, { EALREADY, 114 }, { ENOTSOCK, 88 }, { EDESTADDRREQ, 89 },
    { EMSGSIZE, 90 }, { EPROTOTYPE, 91 }, { ENOPROTOOPT, 92 }, { EPROTONOSUPPORT, 93 }, { ENOTSUP, 95 }, { EOPNOTSUPP, 95 },
    { EAFNOSUPPORT, 97 }, { EADDRINUSE, 98 }, { EADDRNOTAVAIL, 99 }, { ENETDOWN, 100 }, { ENETUNREACH, 101 },
    { ENETRESET, 102 }, { ECONNABORTED, 103 }, { ECONNRESET, 104 }, { ENOBUFS, 105 }, { EISCONN, 106 }, { ENOTCONN, 107 },
    { ETIMEDOUT, 110 }, { ECONNREFUSED, 111 }, { ELOOP, 40 }, { ENAMETOOLONG, 36 }, { EHOSTDOWN, 112 },
    { EHOSTUNREACH, 113 }, { ENOTEMPTY, 39 }, { EDQUOT, 122 }, { ESTALE, 116 }, { ENOLCK, 37 }, { ENOSYS, 38 },
    { EOVERFLOW, 75 }, { ECANCELED, 125 }, { EILSEQ, 84 }, { ENODATA, 61 }, { ENOATTR, 61 },
};
#define COUNT(a) (sizeof(a) / sizeof((a)[0]))
static int to_linux(int e) {
    for (size_t i = 0; i < COUNT(errnos); i++) if (errnos[i].mac == e) return errnos[i].lin;
    return e;
}
static int to_mac(int e) {
    for (size_t i = 0; i < COUNT(errnos); i++) if (errnos[i].lin == e) return errnos[i].mac;
    return e;
}
int bawl_errno(void) { return to_linux(errno); }
void bawl_errno_set(int e) { errno = to_mac(e); }
static int bawl_last;
int bawl_last_errno(void) { return bawl_last; }
void bawl_last_errno_set(int e) { bawl_last = e; }
static int none(void) { errno = ENOSYS; return -1; }

/* ---- signals -------------------------------------------------------------------------------- */

static const struct { int lin, mac; } signals[] = {
    { 7, SIGBUS }, { 10, SIGUSR1 }, { 12, SIGUSR2 }, { 17, SIGCHLD }, { 18, SIGCONT }, { 19, SIGSTOP }, { 20, SIGTSTP },
    { 23, SIGURG }, { 29, SIGIO }, { 31, SIGSYS },
};
static int sig_mac(int s) {
    for (size_t i = 0; i < COUNT(signals); i++) if (signals[i].lin == s) return signals[i].mac;
    return s;
}
static int sig_linux(int s) {
    for (size_t i = 0; i < COUNT(signals); i++) if (signals[i].mac == s) return signals[i].lin;
    return s;
}
static sigset_t set_mac(const uint64_t *words) {
    sigset_t s;
    sigemptyset(&s);
    for (int i = 1; i <= 31; i++) if (words[0] >> (i - 1) & 1 && i != 16 && i != 30) sigaddset(&s, sig_mac(i));
    return s;
}
int bawl_sigprocmask(int how, const uint64_t *set, uint64_t *old) {
    static const int hows[] = { SIG_BLOCK, SIG_UNBLOCK, SIG_SETMASK };
    sigset_t s, o;
    if (set) s = set_mac(set);
    if (sigprocmask(hows[how], set ? &s : NULL, &o) < 0) return -1;
    if (old) {
        memset(old, 0, 128);
        for (int i = 1; i < 32; i++) if (sigismember(&o, i)) old[0] |= 1ull << (sig_linux(i) - 1);
    }
    return 0;
}
int bawl_sigprocmask_get(int how, const uint64_t *set, uint64_t *old) { return bawl_sigprocmask(how, set, old); }
int bawl_kill(int pid, int sig) { return kill(pid, sig_mac(sig)); }
int bawl_signal_default(int sig) { return signal(sig_mac(sig), SIG_DFL) == SIG_ERR ? -1 : 0; }
int bawl_signal_ignore(int sig) { return signal(sig_mac(sig), SIG_IGN) == SIG_ERR ? -1 : 0; }

/* ---- fds that stand for something ------------------------------------------------------------ */

#define FDS 4096
enum { PLAIN, SIGNALS, PROCESS, PROCS, OWN_FDS, PACKETS };
static struct { unsigned char kind; int pid; int at; sigset_t mask; DIR *dir; } fds[FDS];
static int known(int fd) { return fd >= 0 && fd < FDS; }
static void forget(int fd) {
    if (!known(fd)) return;
    if (fds[fd].dir) closedir(fds[fd].dir);
    memset(&fds[fd], 0, sizeof fds[fd]);
}
int bawl_close(int fd) { forget(fd); return close(fd); }
static int same(int from, int to) { /* `to` is a copy of `from` */
    if (!known(to) || from == to) return to;
    forget(to);
    if (known(from) && fds[from].kind != PROCS && fds[from].kind != OWN_FDS) { fds[to] = fds[from]; fds[to].dir = NULL; }
    return to;
}
int bawl_dup(int fd) { return same(fd, dup(fd)); }
int bawl_dup2(int a, int b) { return same(a, dup2(a, b)); }
static int with(int fd, int cloexec, int nonblock) {
    if (fd < 0) return fd;
    if (cloexec) fcntl(fd, F_SETFD, FD_CLOEXEC);
    if (nonblock) fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
    return fd;
}
#define L_NONBLOCK 0x800
#define L_CLOEXEC 0x80000

static void on_signal(int s) { (void)s; }

/* signalfd: a kqueue that says when, sigpending and sigwait that say which. */
int bawl_signalfd(int fd, const uint64_t *words, int flags) {
    sigset_t mask = set_mac(words);
    if (fd < 0) fd = with(kqueue(), 1, 0);
    if (!known(fd)) { if (fd >= 0) { close(fd); errno = EMFILE; } return -1; }
    (void)flags;
    for (int s = 1; s < 32; s++) {
        struct kevent k;
        int want = sigismember(&mask, s), had = fds[fd].kind == SIGNALS && sigismember(&fds[fd].mask, s);
        if (want == had) continue;
        struct sigaction now;
        /* A signal that is ignored, by its default or by who started bawl, never waits; one with a handler does. The
         * others wait as they are, and keep their default for a child that unblocks them. */
        int dropped = s == SIGCHLD || s == SIGCONT || s == SIGURG || s == SIGIO || s == SIGWINCH || s == SIGINFO;
        if (want && sigaction(s, NULL, &now) == 0 && (now.sa_handler == SIG_IGN || (dropped && now.sa_handler == SIG_DFL))) {
            struct sigaction a = { .sa_handler = dropped ? on_signal : SIG_DFL, .sa_flags = SA_RESTART };
            sigaction(s, &a, NULL);
        }
        EV_SET(&k, (uintptr_t)s, EVFILT_SIGNAL, want ? EV_ADD | EV_CLEAR : EV_DELETE, 0, 0, NULL);
        kevent(fd, &k, 1, NULL, 0, NULL);
    }
    fds[fd].kind = SIGNALS;
    fds[fd].mask = mask;
    return fd;
}
static ssize_t read_signals(int fd, unsigned char *buf, size_t len) {
    size_t n = 0;
    for (;;) {
        sigset_t waiting;
        int any = 0;
        sigpending(&waiting);
        for (int s = 1; s < 32; s++) {
            if (!sigismember(&fds[fd].mask, s) || !sigismember(&waiting, s)) continue;
            if (n + 128 > len) return (ssize_t)n;
            sigset_t one;
            int got = 0;
            sigemptyset(&one);
            sigaddset(&one, s);
            if (sigwait(&one, &got) != 0) continue;
            any = 1;
            memset(buf + n, 0, 128);
            uint32_t no = (uint32_t)sig_linux(got);
            memcpy(buf + n, &no, 4);
            n += 128;
        }
        struct kevent k[32];
        struct timespec now = { 0, 0 };
        kevent(fd, NULL, 0, k, 32, &now);
        if (!any) break;
    }
    if (n == 0) { errno = EAGAIN; return -1; }
    return (ssize_t)n;
}
long bawl_read(int fd, void *buf, size_t len) {
    if (known(fd) && fds[fd].kind == SIGNALS) return read_signals(fd, buf, len);
    if (known(fd) && fds[fd].kind == PACKETS) { /* the end is told once, as a reset */
        if (fds[fd].at || recv(fd, buf, len, MSG_PEEK | MSG_DONTWAIT) == 0) return 0; /* (left there: see shutdown) */
        ssize_t n = read(fd, buf, len);
        if (n >= 0 || errno != ECONNRESET) return n;
        fds[fd].at = 1;
        return 0;
    }
    return read(fd, buf, len);
}

/* pidfd: a kqueue on the process's end; one that has ended already is a pipe nobody holds. */
int bawl_pidfd_open(int pid, unsigned flags) {
    (void)flags;
    int q = with(kqueue(), 1, 0);
    if (q < 0) return -1;
    struct kevent k;
    EV_SET(&k, (uintptr_t)pid, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    if (kevent(q, &k, 1, NULL, 0, NULL) < 0) {
        int why = errno, p[2];
        close(q);
        if (why != ESRCH || kill(pid, 0) != 0 || pipe(p) < 0) { errno = why; return -1; }
        close(p[1]);
        q = with(p[0], 1, 0);
    }
    if (known(q)) { forget(q); fds[q].kind = PROCESS; fds[q].pid = pid; }
    return q;
}
int bawl_pidfd_send_signal(int fd, int sig) {
    if (!known(fd) || fds[fd].kind != PROCESS) { errno = EBADF; return -1; }
    return bawl_kill(fds[fd].pid, sig);
}

int bawl_memfd_create(const char *name, unsigned flags) {
    (void)name;
    char p[PATH_MAX];
    size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, p, sizeof p);
    if (n == 0 || n + 16 > sizeof p) strcpy(p, "/tmp/");
    strcat(p, "bawl.XXXXXXXX");
    int fd = mkstemp(p);
    if (fd < 0) return -1;
    unlink(p);
    forget(fd);
    return with(fd, flags & 1, 0);
}
int bawl_pipe2(int *p, int flags) {
    if (pipe(p) < 0) return -1;
    for (int i = 0; i < 2; i++) { forget(p[i]); with(p[i], flags & L_CLOEXEC, flags & L_NONBLOCK); }
    return 0;
}
int bawl_fcntl(int fd, int cmd, int arg) {
    if (cmd == 1030) { return same(fd, fcntl(fd, F_DUPFD_CLOEXEC, arg)); }
    if (cmd == F_DUPFD) { return same(fd, fcntl(fd, F_DUPFD, arg)); }
    if (cmd == F_SETFL) return fcntl(fd, F_SETFL, (arg & L_NONBLOCK ? O_NONBLOCK : 0) | (arg & 0x400 ? O_APPEND : 0));
    int r = fcntl(fd, cmd, arg);
    if (cmd != F_GETFL || r < 0) return r;
    return (r & O_ACCMODE) | (r & O_NONBLOCK ? L_NONBLOCK : 0) | (r & O_APPEND ? 0x400 : 0);
}
int bawl_close_range(unsigned first, unsigned last, unsigned flags) {
    int size = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, NULL, 0);
    if (size <= 0) return none();
    struct proc_fdinfo open_[(size_t)size / sizeof(struct proc_fdinfo) + 16];
    size = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, open_, (int)sizeof open_);
    for (size_t i = 0; i < (size_t)(size > 0 ? size : 0) / sizeof open_[0]; i++) {
        unsigned fd = (unsigned)open_[i].proc_fd;
        if (fd < first || fd > last) continue;
        if (flags & 4) fcntl((int)fd, F_SETFD, FD_CLOEXEC); else bawl_close((int)fd);
    }
    return 0;
}

/* ---- argv, the environment, exec -------------------------------------------------------------- */

static char **bawl_envp;
__attribute__((constructor)) static void bawl_init(void) { bawl_envp = *_NSGetEnviron(); }
int bawl_argc(void) { return *_NSGetArgc(); }
long bawl_arg_len(int i) { return i >= 0 && i < bawl_argc() ? (long)strlen((*_NSGetArgv())[i]) : -1; }
static long copy(const char *s, unsigned char *buf, size_t len) {
    size_t n = strlen(s);
    if (n > len) n = len;
    memcpy(buf, s, n);
    return (long)n;
}
long bawl_arg(int i, unsigned char *buf, size_t len) { return i < 0 || i >= bawl_argc() ? -1 : copy((*_NSGetArgv())[i], buf, len); }
void bawl_arg_blank(int i) {
    if (i >= 0 && i < bawl_argc()) memset((*_NSGetArgv())[i], 0, strlen((*_NSGetArgv())[i]));
}
int bawl_env_count(void) { int n = 0; while (bawl_envp && bawl_envp[n]) n++; return n; }
long bawl_env_len(int i) { return (long)strlen(bawl_envp[i]); }
long bawl_env(int i, unsigned char *buf, size_t len) { return copy(bawl_envp[i], buf, len); }

/* /tmp, /var and /etc are links into /private here. The rules in Blood know them as folders, so that is
 * what they are to it: every real path (`path_of`, getcwd, own_file) has the short name, and these are no
 * links, also as names in the folder / . */
static const char *const places[] = { "/tmp", "/var", "/etc" };
static int place(int dir, const char *p) {
    for (size_t i = 0; i < COUNT(places); i++) {
        if (!strcmp(p, places[i])) return 1;
        struct stat a, b;
        if (!strcmp(p, places[i] + 1)) return (dir == -100 ? stat(".", &a) : fstat(dir, &a)) == 0 && stat("/", &b) == 0 && a.st_dev == b.st_dev && a.st_ino == b.st_ino;
    }
    return 0;
}
static void short_name(char *p) {
    if (strncmp(p, "/private/", 9)) return;
    for (size_t i = 0; i < COUNT(places); i++) {
        size_t n = strlen(places[i]);
        if (strncmp(p + 8, places[i], n) || (p[8 + n] && p[8 + n] != '/')) continue;
        memmove(p, p + 8, strlen(p + 8) + 1);
        return;
    }
}
/* The real path of what `fd` is open on, into `p` of PATH_MAX bytes. */
static int path_of(int fd, char *p) {
    if (known(fd) && fds[fd].kind == PROCS) { strcpy(p, "/proc"); return 0; }
    if (fcntl(fd, F_GETPATH, p) < 0) return -1;
    short_name(p);
    return 0;
}

/* The program's own file, links followed. */
static const char *own_file(void) {
    static char real[PATH_MAX];
    char p[PATH_MAX];
    uint32_t n = sizeof p;
    if (!real[0] && (_NSGetExecutablePath(p, &n) != 0 || !realpath(p, real))) real[0] = 0;
    short_name(real);
    return real;
}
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
/* Started by a program that ignores SIGPIPE (GitHub's runner), commands would ignore it too, and macOS's tr then
 * writes for ever to a reader that is gone. */
static int run(const char *path, char **av, char **ev) {
    signal(SIGPIPE, SIG_DFL);
    return execve(strcmp(path, "/proc/self/exe") ? path : own_file(), av, ev);
}
int bawl_execve(const char *path, const char *argv, size_t argv_len, const char *envp, size_t envp_len) {
    char *av[bawl_count(argv, argv_len) + 1], *ev[bawl_count(envp, envp_len) + 1];
    bawl_split(argv, argv_len, av);
    bawl_split(envp, envp_len, ev);
    return run(path, av, ev);
}
int bawl_execve_env(const char *path, const char *argv, size_t argv_len) {
    char *av[bawl_count(argv, argv_len) + 1];
    bawl_split(argv, argv_len, av);
    return run(path, av, bawl_envp);
}

/* ---- processes ------------------------------------------------------------------------------- */

static int status_linux(int s) {
    if (WIFSIGNALED(s)) return sig_linux(WTERMSIG(s)) | (WCOREDUMP(s) ? 0x80 : 0);
    if (WIFSTOPPED(s)) return 0x7f | sig_linux(WSTOPSIG(s)) << 8;
    return s;
}
int bawl_wait4(int pid, int *status, int options, void *usage) {
    int s = 0, r = wait4(pid, &s, options & (WNOHANG | WUNTRACED), usage);
    if (r > 0 && status) *status = status_linux(s);
    return r;
}
struct linux_siginfo { int signo, err, code, pad0, pid; unsigned uid; int status; unsigned pad[25]; };
int bawl_waitid(int type, unsigned id, struct linux_siginfo *out, int options) {
    static const idtype_t types[] = { P_ALL, P_PID, P_PGID };
    siginfo_t i;
    memset(&i, 0, sizeof i);
    if (type == 3) { /* P_PIDFD */
        if (!known((int)id) || fds[id].kind != PROCESS) { errno = EBADF; return -1; }
        type = 1;
        id = (unsigned)fds[id].pid;
    }
    if (type < 0 || type > 2) { errno = EINVAL; return -1; }
    int o = (options & 1 ? WNOHANG : 0) | (options & 4 ? WEXITED : 0) | (options & 0x1000000 ? WNOWAIT : 0);
    if (waitid(types[type], id, &i, o) < 0) return -1;
    memset(out, 0, sizeof *out);
    if (i.si_pid == 0) return 0;
    out->signo = 17;
    out->code = i.si_code; /* CLD_EXITED, KILLED, DUMPED: 1, 2, 3 on both */
    out->pid = i.si_pid;
    out->uid = i.si_uid;
    out->status = i.si_code == CLD_EXITED ? i.si_status : sig_linux(i.si_status);
    return 0;
}
/* A process of its own that waits for `parent` or `child` to end. No system call does this here. */
static int die_with(int sig) {
    pid_t child = getpid(), parent = getppid(), first = fork();
    if (first < 0) return -1;
    if (first > 0) { while (waitpid(first, NULL, 0) < 0 && errno == EINTR) {} return 0; }
    setsid();
    if (fork() != 0) _exit(0);
    bawl_close_range(0, ~0u, 0);
    int q = kqueue();
    struct kevent k[2], got;
    EV_SET(&k[0], (uintptr_t)child, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    EV_SET(&k[1], (uintptr_t)parent, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    if (kevent(q, &k[0], 1, NULL, 0, NULL) < 0) _exit(0);
    if (kevent(q, &k[1], 1, NULL, 0, NULL) < 0) { kill(child, sig); _exit(0); }
    while (kevent(q, NULL, 0, &got, 1, NULL) < 0 && errno == EINTR) {}
    if (got.ident == (uintptr_t)parent) kill(child, sig);
    _exit(0);
}
int bawl_prctl(int opt, uint64_t a, uint64_t b, uint64_t c, uint64_t d) {
    (void)b, (void)c, (void)d;
    return opt == 1 ? die_with(sig_mac((int)a)) : none();
}
int bawl_setns(int fd, int type) { (void)fd, (void)type; return none(); }
int bawl_seccomp(const void *f, size_t n) { (void)f, (void)n; return none(); }
int bawl_scope_abstract(int on) { (void)on; return 0; } /* macOS has no abstract sockets */
int bawl_is_x86_64(void) { return 0; }
int bawl_is_macos(void) { return 1; }
long bawl_page_size(void) { return 4096; } /* asked only for Linux's longest argument, 32 pages: the same limit here */

static int limit_mac(int l) { return l == 7 ? RLIMIT_NOFILE : l == 9 ? RLIMIT_AS : l; }
int bawl_getrlimit(int l, uint64_t *r) {
    struct rlimit m;
    if (getrlimit(limit_mac(l), &m) < 0) return -1;
    r[0] = m.rlim_cur == RLIM_INFINITY ? ~0ull : m.rlim_cur;
    r[1] = m.rlim_max == RLIM_INFINITY ? ~0ull : m.rlim_max;
    return 0;
}
int bawl_setrlimit(int l, const uint64_t *r) {
    struct rlimit m = { r[0] > RLIM_INFINITY ? RLIM_INFINITY : r[0], r[1] > RLIM_INFINITY ? RLIM_INFINITY : r[1] };
    if (l == 7 && m.rlim_cur > OPEN_MAX) m.rlim_cur = OPEN_MAX; /* macOS refuses more */
    return setrlimit(limit_mac(l), &m);
}
int bawl_uname(char (*out)[65]) {
    struct utsname u;
    if (uname(&u) < 0) return -1;
    memset(out, 0, 6 * 65);
    const char *from[] = { u.sysname, u.nodename, u.release, u.version, u.machine };
    for (int i = 0; i < 5; i++) strlcpy(out[i], from[i], 65);
    return 0;
}

/* ---- time, randomness ------------------------------------------------------------------------- */

int bawl_clock_gettime(int clk, struct timespec *ts) {
    /* Linux's MONOTONIC stops while the machine sleeps, as macOS's UPTIME does; BOOTTIME does not */
    return clock_gettime(clk == 1 ? CLOCK_UPTIME_RAW : clk == 7 ? CLOCK_MONOTONIC : CLOCK_REALTIME, ts);
}
long bawl_getrandom(unsigned char *buf, size_t len, unsigned flags) {
    (void)flags;
    for (size_t at = 0; at < len; at += 256) if (getentropy(buf + at, len - at < 256 ? len - at : 256) < 0) return -1;
    return (long)len;
}

/* ---- files -------------------------------------------------------------------------------------- */

static int dirfd_mac(int fd) { return fd == -100 ? AT_FDCWD : fd; }

char *getcwd(char *buf, size_t len) {
    char p[PATH_MAX];
    int fd = open(".", O_SEARCH | O_DIRECTORY | O_CLOEXEC);
    if (fd < 0) return NULL;
    int r = path_of(fd, p);
    close(fd);
    if (r < 0) return NULL;
    if (!buf) return strdup(p);
    if (strlen(p) >= len) { errno = ERANGE; return NULL; }
    return strcpy(buf, p);
}
/* N of "/proc/self/fd/N", else -1. */
static int own_fd(const char *path) {
    int n, end = 0;
    return sscanf(path, "/proc/self/fd/%d%n", &n, &end) == 1 && path[end] == 0 && n >= 0 ? n : -1;
}

/* What bawl reads of /proc, as a pipe that holds the text. */
static int text_fd(const char *s) {
    int p[2];
    if (pipe(p) < 0) return -1;
    ssize_t n = write(p[1], s, strlen(s));
    close(p[1]);
    if (n < 0) { close(p[0]); return -1; }
    forget(p[0]);
    return with(p[0], 1, 0);
}
static int open_proc(const char *path) {
    char s[256];
    int pid, end = 0;
    int own = !strcmp(path, "/proc/self/fd");
    if (own || !strcmp(path, "/proc")) {
        int fd = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (known(fd)) { forget(fd); fds[fd].kind = own ? OWN_FDS : PROCS; }
        return fd;
    }
    if (!strcmp(path, "/proc/self/status")) {
        struct rusage u;
        getrusage(RUSAGE_SELF, &u);
        snprintf(s, sizeof s, "Name:\tbawl\nVmHWM:\t%ld kB\n", u.ru_maxrss / 1024);
        return text_fd(s);
    }
    if (sscanf(path, "/proc/%d/stat%n", &pid, &end) == 1 && path[end] == 0 && end > 0) {
        struct proc_bsdinfo b;
        if (proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &b, sizeof b) == (int)sizeof b) {
            snprintf(s, sizeof s, "%d (x) %c %u %u 0\n", pid, b.pbi_status == SZOMB ? 'Z' : 'S', b.pbi_ppid, b.pbi_pgid);
            return text_fd(s);
        }
    }
    errno = ENOENT;
    return -1;
}
/* What /etc/os-release would say: the system's name for the model's prompt. */
static int os_release(void) {
    char v[64] = "", s[128];
    size_t n = sizeof v - 1;
    sysctlbyname("kern.osproductversion", v, &n, 0, 0);
    snprintf(s, sizeof s, "NAME=\"macOS\"\nPRETTY_NAME=\"macOS%s%s\"\n", v[0] ? " " : "", v);
    return text_fd(s);
}
int bawl_openat(int dir, const char *path, int f, unsigned mode) {
    char tty[32];
    int n, end = 0;
    char real[PATH_MAX];
    if (own_fd(path) >= 0) { /* opened anew, as Linux does; what has no path is only copied */
        if (path_of(own_fd(path), real) < 0) return same(own_fd(path), fcntl(own_fd(path), F_DUPFD_CLOEXEC, 0));
        path = real;
    } else if (!strcmp(path, "/proc/self/exe")) {
        path = own_file();
    }
    if (!strncmp(path, "/proc", 5) && (path[5] == 0 || path[5] == '/')) return open_proc(path);
    if (!strcmp(path, "/etc/os-release")) return os_release();
    if (place(dir, path)) f &= ~0x20000;
    if (sscanf(path, "/dev/pts/%d%n", &n, &end) == 1 && path[end] == 0) {
        snprintf(tty, sizeof tty, "/dev/ttys%03d", n);
        path = tty;
    }
    int o = f & O_ACCMODE;
    if (f & 0x40) o |= O_CREAT;
    if (f & 0x80) o |= O_EXCL;
    if (f & 0x100) o |= O_NOCTTY;
    if (f & 0x200) o |= O_TRUNC;
    if (f & 0x400) o |= O_APPEND;
    if (f & 0x800) o |= O_NONBLOCK;
    if (f & 0x1000) o |= O_DSYNC;
    if (f & 0x10000) o |= O_DIRECTORY;
    if (f & 0x20000) o |= O_NOFOLLOW;
    if (f & L_CLOEXEC) o |= O_CLOEXEC;
    int fd;
    if (f & 0x200000) { /* O_PATH: a place, not its content */
        o = (o & (O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)) | (f & 0x10000 ? O_SEARCH : O_EVTONLY | O_NONBLOCK); /* else a named pipe waits for a writer */
        if (!(f & 0x10000) && f & 0x20000) o = (o & ~O_NOFOLLOW) | O_SYMLINK;
        fd = openat(dirfd_mac(dir), path, o);
        if (fd < 0 && errno == ELOOP && (f & 0x30000) == 0x30000) errno = ENOTDIR; /* as Linux says it */
    } else {
        fd = openat(dirfd_mac(dir), path, o, mode);
    }
    forget(fd);
    if (fd >= 0 && !strcmp(path, "/dev/ptmx")) { /* no terminal calls on it before its other side was open once */
        if (grantpt(fd) == 0 && unlockpt(fd) == 0) close(open(ptsname(fd), O_RDWR | O_NOCTTY | O_CLOEXEC));
    }
    return fd;
}
struct linux_statx {
    uint32_t mask, blksize; uint64_t attributes; uint32_t nlink, uid, gid; uint16_t mode, pad1;
    uint64_t ino, size, blocks, attributes_mask;
    struct { int64_t sec; uint32_t nsec; int32_t pad; } atime, btime, ctime, mtime;
    uint32_t rdev_major, rdev_minor, dev_major, dev_minor;
    uint64_t spare[14];
};
_Static_assert(sizeof(struct linux_statx) == 256, "statx");
int bawl_statx(int dir, const char *path, int flags, unsigned mask, struct linux_statx *x) {
    struct stat s;
    (void)mask;
    int r = flags & 0x1000 && !path[0] ? (dir == -100 ? stat(".", &s) : fstat(dir, &s))
                                       : fstatat(dirfd_mac(dir), path, &s, flags & 0x100 && !place(dir, path) ? AT_SYMLINK_NOFOLLOW : 0);
    if (r < 0) return -1;
    memset(x, 0, sizeof *x);
    x->mask = 0xfff;
    x->blksize = (uint32_t)s.st_blksize;
    x->nlink = s.st_nlink;
    x->uid = s.st_uid;
    x->gid = s.st_gid;
    x->mode = s.st_mode;
    x->ino = s.st_ino;
    x->size = (uint64_t)s.st_size;
    x->blocks = (uint64_t)s.st_blocks;
#define TIME(to, from) x->to.sec = s.from.tv_sec, x->to.nsec = (uint32_t)s.from.tv_nsec
    TIME(atime, st_atimespec); TIME(btime, st_birthtimespec); TIME(ctime, st_ctimespec); TIME(mtime, st_mtimespec);
    x->rdev_major = (uint32_t)major(s.st_rdev);
    x->rdev_minor = (uint32_t)minor(s.st_rdev);
    x->dev_major = (uint32_t)major(s.st_dev);
    x->dev_minor = (uint32_t)minor(s.st_dev);
    return 0;
}
/* One linux_dirent64; its length, 0 when it does not fit. */
static size_t put_dirent(unsigned char *b, size_t room, uint64_t ino, unsigned char type, const char *name) {
    size_t n = strlen(name), len = (19 + n + 1 + 7) & ~(size_t)7;
    if (len > room) return 0;
    uint16_t reclen = (uint16_t)len;
    memset(b, 0, len);
    memcpy(b, &ino, 8);
    memcpy(b + 16, &reclen, 2);
    b[18] = type; /* DT_* have the same numbers */
    memcpy(b + 19, name, n);
    return len;
}
long bawl_getdents64(int fd, unsigned char *buf, size_t len) {
    size_t n = 0, k;
    if (!known(fd)) { errno = EBADF; return -1; }
    if (fds[fd].kind == PROCS) {
        static int pids[8192];
        int got = proc_listallpids(pids, sizeof pids);
        for (; fds[fd].at < got; fds[fd].at++) {
            char s[16];
            snprintf(s, sizeof s, "%d", pids[fds[fd].at]);
            if (!(k = put_dirent(buf + n, len - n, (uint64_t)pids[fds[fd].at] + 1, DT_DIR, s))) break;
            n += k;
        }
        return (long)n;
    }
    if (fds[fd].kind == OWN_FDS) {
        for (; fds[fd].at < FDS; fds[fd].at++) {
            char s[16];
            if (fcntl(fds[fd].at, F_GETFD) < 0) continue;
            snprintf(s, sizeof s, "%d", fds[fd].at);
            if (!(k = put_dirent(buf + n, len - n, (uint64_t)fds[fd].at + 1, DT_LNK, s))) break;
            n += k;
        }
        return (long)n;
    }
    if (!fds[fd].dir) {
        int own = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
        if (own < 0) return -1;
        if (!(fds[fd].dir = fdopendir(own))) { close(own); return -1; }
    }
    for (;;) {
        long at = telldir(fds[fd].dir);
        errno = 0;
        struct dirent *d = readdir(fds[fd].dir);
        if (!d) return n || !errno ? (long)n : -1;
        if (!(k = put_dirent(buf + n, len - n, d->d_ino, d->d_type, d->d_name))) {
            seekdir(fds[fd].dir, at);
            if (n) return (long)n;
            errno = EINVAL;
            return -1;
        }
        n += k;
    }
}
long long bawl_lseek(int fd, long long off, int whence) {
    if (known(fd) && fds[fd].dir && off == 0 && whence == SEEK_SET) { rewinddir(fds[fd].dir); return 0; }
    return lseek(fd, off, whence);
}
int bawl_mkdirat(int d, const char *p, unsigned mode) { return mkdirat(dirfd_mac(d), p, (mode_t)mode); }
int bawl_unlinkat(int d, const char *p, int flags) {
    int r = unlinkat(dirfd_mac(d), p, flags & 0x200 ? AT_REMOVEDIR : 0);
    if (r < 0 && errno == EPERM && !(flags & 0x200)) { /* a folder: Linux says so */
        struct stat s;
        errno = fstatat(dirfd_mac(d), p, &s, AT_SYMLINK_NOFOLLOW) == 0 && S_ISDIR(s.st_mode) ? EISDIR : EPERM;
    }
    return r;
}
int bawl_renameat(int a, const char *o, int b, const char *n) { return renameat(dirfd_mac(a), o, dirfd_mac(b), n); }
int bawl_renameat2(int a, const char *o, int b, const char *n, unsigned flags) {
    return renameatx_np(dirfd_mac(a), o, dirfd_mac(b), n, (flags & 1 ? RENAME_EXCL : 0) | (flags & 2 ? RENAME_SWAP : 0));
}
int bawl_linkat(int a, const char *o, int b, const char *n, int flags) {
    return linkat(dirfd_mac(a), o, dirfd_mac(b), n, flags & 0x400 ? AT_SYMLINK_FOLLOW : 0);
}
int bawl_symlinkat(const char *to, int d, const char *link) { return symlinkat(to, dirfd_mac(d), link); }
int bawl_utimensat(int d, const char *p, const struct timespec *t, int flags) {
    return utimensat(dirfd_mac(d), p, t, flags & 0x100 ? AT_SYMLINK_NOFOLLOW : 0);
}
long bawl_readlinkat(int d, const char *p, char *buf, size_t len) {
    if (!strcmp(p, "/proc/self/exe")) return copy(own_file(), (unsigned char *)buf, len);
    if (own_fd(p) >= 0) {
        char real[PATH_MAX];
        return path_of(own_fd(p), real) < 0 ? -1 : copy(real, (unsigned char *)buf, len);
    }
    if (place(d, p)) { errno = EINVAL; return -1; }
    return readlinkat(dirfd_mac(d), p, buf, len);
}
int bawl_faccessat(int d, const char *p, int mode, int flags) {
    int pid, end = 0;
    (void)flags;
    if (sscanf(p, "/proc/%d%n", &pid, &end) == 1 && p[end] == 0) return kill(pid, 0) == 0 || errno == EPERM ? 0 : (errno = ENOENT, -1);
    if (!(mode & ~R_OK) && (!strcmp(p, "/etc/os-release") || !strcmp(p, "/proc/self/status") || !strcmp(p, "/proc/self/exe"))) return 0;
    return faccessat(dirfd_mac(d), p, mode, 0);
}
int bawl_fchmodat(int d, const char *p, unsigned mode, int flags) {
    return fchmodat(dirfd_mac(d), p, (mode_t)mode, flags & 0x100 ? AT_SYMLINK_NOFOLLOW : 0);
}
int bawl_open_tree(int d, const char *p, unsigned flags) { (void)d, (void)p, (void)flags; return none(); }
int bawl_move_mount(int a, const char *o, int b, const char *n, unsigned flags) { (void)a, (void)o, (void)b, (void)n, (void)flags; return none(); }
int bawl_inotify_init1(int flags) { (void)flags; return none(); }
int bawl_inotify_add_watch(int fd, const char *p, unsigned mask) { (void)fd, (void)p, (void)mask; return none(); }
long bawl_writev2(int fd, const void *a, size_t alen, const void *b, size_t blen) {
    struct iovec v[2] = { { (void *)a, alen }, { (void *)b, blen } };
    return writev(fd, v, 2);
}

/* ---- the terminal --------------------------------------------------------------------------------- */

struct linux_termios { uint32_t iflag, oflag, cflag, lflag; uint8_t line, cc[19], pad[28]; };
static const struct { uint32_t lin; tcflag_t mac; } iflags[] = {
    { 0x1, IGNBRK }, { 0x2, BRKINT }, { 0x4, IGNPAR }, { 0x8, PARMRK }, { 0x10, INPCK }, { 0x20, ISTRIP }, { 0x40, INLCR },
    { 0x80, IGNCR }, { 0x100, ICRNL }, { 0x400, IXON }, { 0x800, IXANY }, { 0x1000, IXOFF }, { 0x2000, IMAXBEL }, { 0x4000, IUTF8 },
}, oflags[] = { { 0x1, OPOST }, { 0x4, ONLCR } },
  lflags[] = {
    { 0x1, ISIG }, { 0x2, ICANON }, { 0x8, ECHO }, { 0x10, ECHOE }, { 0x20, ECHOK }, { 0x40, ECHONL }, { 0x80, NOFLSH },
    { 0x100, TOSTOP }, { 0x200, ECHOCTL }, { 0x400, ECHOPRT }, { 0x800, ECHOKE }, { 0x8000, IEXTEN },
};
static const uint8_t ccs[][2] = { /* Linux's place, macOS's */
    { 0, VINTR }, { 1, VQUIT }, { 2, VERASE }, { 3, VKILL }, { 4, VEOF }, { 5, VTIME }, { 6, VMIN }, { 8, VSTART },
    { 9, VSTOP }, { 10, VSUSP }, { 11, VEOL }, { 12, VREPRINT }, { 13, VDISCARD }, { 14, VWERASE }, { 15, VLNEXT }, { 16, VEOL2 },
};
#define OUT(to, from, t) do { to = 0; for (size_t i = 0; i < COUNT(t); i++) if ((from) & t[i].mac) to |= t[i].lin; } while (0)
#define IN(to, from, t) for (size_t i = 0; i < COUNT(t); i++) to = (from) & t[i].lin ? to | t[i].mac : to & ~t[i].mac
int bawl_ioctl_termios(int fd, uint64_t req, struct linux_termios *l) {
    struct termios t;
    if (tcgetattr(fd, &t) < 0) return -1;
    if (req == 0x5401) {
        memset(l, 0, sizeof *l);
        OUT(l->iflag, t.c_iflag, iflags);
        OUT(l->oflag, t.c_oflag, oflags);
        OUT(l->lflag, t.c_lflag, lflags);
        for (size_t i = 0; i < COUNT(ccs); i++) l->cc[ccs[i][0]] = t.c_cc[ccs[i][1]];
        return 0;
    }
    IN(t.c_iflag, l->iflag, iflags);
    IN(t.c_oflag, l->oflag, oflags);
    IN(t.c_lflag, l->lflag, lflags);
    for (size_t i = 0; i < COUNT(ccs); i++) t.c_cc[ccs[i][1]] = l->cc[ccs[i][0]];
    return tcsetattr(fd, req == 0x5403 ? TCSADRAIN : TCSANOW, &t);
}
int bawl_ioctl_winsize(int fd, uint64_t req, struct winsize *ws) { return ioctl(fd, req == 0x5414 ? TIOCSWINSZ : TIOCGWINSZ, ws); }
int bawl_ioctl_int(int fd, uint64_t req, int *v) {
    if (req == 0x5411) return ioctl(fd, TIOCOUTQ, v);
    if (req == 0x40045431) return grantpt(fd) == 0 ? unlockpt(fd) : -1;
    if (req == 0x80045430) {
        const char *s = ptsname(fd);
        return s && sscanf(s, "/dev/ttys%d", v) == 1 ? 0 : -1;
    }
    return none();
}
int bawl_ioctl_arg(int fd, uint64_t req, uint64_t arg) { (void)fd, (void)req, (void)arg; return none(); }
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

/* ---- sockets ---------------------------------------------------------------------------------------- */

struct linux_in { uint16_t family, port; unsigned char addr[4], zero[8]; };
struct linux_un { uint16_t family; char path[108]; };
static int family_mac(int f) { return f == 10 ? AF_INET6 : f == 40 ? AF_VSOCK : f; }
int bawl_socket(int f, int type, int proto) {
    int fd = socket(family_mac(f), type & 0xff, proto);
    forget(fd);
    return with(fd, type & L_CLOEXEC, type & L_NONBLOCK);
}
int bawl_socketpair(int f, int type, int proto, int *p) {
    int packets = (type & 0xff) == SOCK_SEQPACKET; /* not here for AF_UNIX: datagrams, and bawl_read tells the end */
    if (socketpair(family_mac(f), packets ? SOCK_DGRAM : type & 0xff, proto, p) < 0) return -1;
    for (int i = 0; i < 2; i++) {
        forget(p[i]);
        with(p[i], type & L_CLOEXEC, type & L_NONBLOCK);
        if (!packets) continue;
        int room = 1 << 20; /* a datagram is at most the sender's buffer, 2 KB as it comes */
        setsockopt(p[i], SOL_SOCKET, SO_SNDBUF, &room, sizeof room);
        setsockopt(p[i], SOL_SOCKET, SO_RCVBUF, &room, sizeof room);
        if (known(p[i])) fds[p[i]].kind = PACKETS;
    }
    return 0;
}
static struct sockaddr_in in_mac(const struct linux_in *a) {
    struct sockaddr_in m = { .sin_len = sizeof m, .sin_family = AF_INET, .sin_port = a->port };
    memcpy(&m.sin_addr, a->addr, 4);
    return m;
}
static int un_mac(const struct linux_un *a, struct sockaddr_un *m) {
    size_t n = strnlen(a->path, sizeof a->path);
    memset(m, 0, sizeof *m);
    if (n >= sizeof m->sun_path) { errno = ENAMETOOLONG; return -1; }
    m->sun_len = sizeof *m;
    m->sun_family = AF_UNIX;
    memcpy(m->sun_path, a->path, n);
    return 0;
}
int bawl_connect_in(int fd, const struct linux_in *a, unsigned len) { struct sockaddr_in m = in_mac(a); (void)len; return connect(fd, (struct sockaddr *)&m, sizeof m); }
int bawl_bind_in(int fd, const struct linux_in *a, unsigned len) { struct sockaddr_in m = in_mac(a); (void)len; return bind(fd, (struct sockaddr *)&m, sizeof m); }
int bawl_connect_un(int fd, const struct linux_un *a, unsigned len) { struct sockaddr_un m; (void)len; return un_mac(a, &m) < 0 ? -1 : connect(fd, (struct sockaddr *)&m, sizeof m); }
int bawl_bind_un(int fd, const struct linux_un *a, unsigned len) { struct sockaddr_un m; (void)len; return un_mac(a, &m) < 0 ? -1 : bind(fd, (struct sockaddr *)&m, sizeof m); }
int bawl_accept4(int fd, uint64_t addr, uint64_t len, int flags) {
    (void)addr, (void)len;
    int n = accept(fd, NULL, NULL);
    forget(n);
    if (n >= 0) fcntl(n, F_SETFL, fcntl(n, F_GETFL) & ~O_NONBLOCK); /* here it takes after `fd` */
    return with(n, flags & L_CLOEXEC, flags & L_NONBLOCK);
}
int bawl_getsockname_in(int fd, struct linux_in *a, unsigned *len) {
    struct sockaddr_in m;
    socklen_t n = sizeof m;
    if (getsockname(fd, (struct sockaddr *)&m, &n) < 0) return -1;
    memset(a, 0, sizeof *a);
    a->family = 2;
    a->port = m.sin_port;
    memcpy(a->addr, &m.sin_addr, 4);
    *len = sizeof *a;
    return 0;
}
int bawl_setsockopt(int fd, int level, int name, const int *v, unsigned len) {
    if (level == 1 && name == 2) return setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, v, len);
    if (level == IPPROTO_TCP && name != TCP_NODELAY) return 0; /* TCP_QUICKACK: a hint */
    return level == IPPROTO_TCP ? setsockopt(fd, level, name, v, len) : none();
}
int bawl_getsockopt(int fd, int level, int name, int *v, unsigned *len) {
    if (level == IPPROTO_TCP && name == TCP_NODELAY) return getsockopt(fd, level, name, v, len);
    if (level != 1 || name != 4) return none();
    if (getsockopt(fd, SOL_SOCKET, SO_ERROR, v, len) < 0) return -1;
    *v = to_linux(*v);
    return 0;
}
/* A datagram socket's other end is not told: an empty packet stands for the end, which `bawl_read` leaves there. */
int shutdown(int fd, int how) {
    static int (*libc)(int, int);
    if (known(fd) && fds[fd].kind == PACKETS && how != SHUT_RD) send(fd, "", 0, 0);
    if (!libc) libc = (int (*)(int, int))dlsym(RTLD_NEXT, "shutdown");
    return libc(fd, how);
}
static int msg_mac(int f) { return f & 0x40 ? MSG_DONTWAIT : 0; } /* SIGPIPE is blocked: NOSIGNAL needs nothing */
long bawl_send(int fd, const void *b, size_t n, int f, uint64_t addr, unsigned len) { (void)addr, (void)len; return send(fd, b, n, msg_mac(f)); }
long bawl_sendto_in(int fd, const void *b, size_t n, int f, const struct linux_in *a, unsigned len) {
    struct sockaddr_in m = in_mac(a);
    (void)len;
    return sendto(fd, b, n, msg_mac(f), (struct sockaddr *)&m, sizeof m);
}
long bawl_recv(int fd, void *b, size_t n, int f, uint64_t addr, uint64_t len) { (void)addr, (void)len; return f ? recv(fd, b, n, msg_mac(f)) : bawl_read(fd, b, n); }

/* ---- memory ------------------------------------------------------------------------------------------- */

uint64_t bawl_mmap(uint64_t addr, uint64_t len, int prot, int flags, int fd, int64_t off) {
    int f = (flags & 3) | (flags & 0x20 ? MAP_ANON : 0) | (flags & 0x4000 ? MAP_NORESERVE : 0);
    return (uint64_t)mmap((void *)addr, len, prot, f, flags & 0x20 ? -1 : fd, off);
}
/* DONTNEED gives the pages back and they read as zeros after; macOS's own keeps what they held. */
int bawl_madvise(uint64_t addr, uint64_t len, int advice) {
    if (advice != 4) return 0;
    return mmap((void *)addr, len, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_FIXED, -1, 0) == MAP_FAILED ? -1 : 0;
}
void bawl_mem_read(uint64_t addr, void *dst, size_t len) { memcpy(dst, (const void *)addr, len); }
void bawl_mem_write(uint64_t addr, const void *src, size_t len) { memcpy((void *)addr, src, len); }
uint64_t bawl_mem_load(uint64_t addr) { return __atomic_load_n((const uint64_t *)addr, __ATOMIC_ACQUIRE); }
void bawl_mem_store(uint64_t addr, uint64_t v) { __atomic_store_n((uint64_t *)addr, v, __ATOMIC_RELEASE); }

/* ---- the panic contract: see src/shim.c ----------------------------------------------------------------- */

char *getenv(const char *name) {
    if (!strcmp(name, "BLOOD_BACKTRACE")) return (char *)"0";
    size_t n = strlen(name);
    char **e = *_NSGetEnviron();
    if (!e || !n) return NULL;
    for (; *e; e++)
        if (!strncmp(*e, name, n) && (*e)[n] == '=') return *e + n + 1;
    return NULL;
}
static volatile int bawl_trapped;
int dprintf(int fd, const char *fmt, ...) {
    char b[1024];
    va_list ap;
    int own = 0, skip = 0;
    if (fd == 2 && !strncmp(fmt, "blood trap: ", 12)) {
        bawl_trapped = 1;
        skip = 12;
        own = 13;
        memcpy(b, "bawl: panic: ", 13);
    } else if (fd == 2 && bawl_trapped) {
        return 0;
    }
    va_start(ap, fmt);
    int n = vsnprintf(b + own, sizeof b - (size_t)own, fmt + skip, ap);
    va_end(ap);
    if (n < 0) return n;
    size_t len = (size_t)(n + own) < sizeof b - 1 ? (size_t)(n + own) : sizeof b - 1;
    for (size_t at = 0; at < len;) {
        ssize_t w = write(fd, b + at, len - at);
        if (w < 0 && errno != EINTR) break;
        if (w > 0) at += (size_t)w;
    }
    return (int)len;
}
extern void __exit(int) __attribute__((noreturn));
_Noreturn void _exit(int code) { __exit(code == 101 && bawl_trapped ? 134 : code); }
