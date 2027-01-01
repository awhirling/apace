/* Pointer-bearing libc calls shared by the two process adapters.
 * The caller supplies one borrowed block and owns the result buffer. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

enum { BLOCK = 8192, CLOSED = -3 };  /* io_closed() as a signed descriptor */
extern char **environ;

static int fail(int error) {
    errno = error;
    return -1;
}

/* Each assembly adapter owns 16 of these slots and checks the index. */
struct vector {
    void *data;
    uint32_t records;
};
_Static_assert(sizeof(struct vector) == 16, "scratch slot layout");

/* Small buffers stay on the heap. Anonymous mappings let a table use
 * the two ends of a large address range without clearing the gap. */
enum { RECORD = 512, MAP_AT = 64 * 1024 };

static int release_records(void *data, size_t bytes) {
    if (bytes >= MAP_AT) return munmap(data, bytes);
    free(data);
    return 0;
}

int apace_resize(struct vector *slot, uint32_t records) {
    if (records == slot->records) return 0;
    size_t old = (size_t)slot->records * RECORD;
    size_t bytes = (size_t)records * RECORD;
    void *data = NULL;
    if (bytes >= MAP_AT) {
        data = mmap(NULL, bytes, PROT_READ | PROT_WRITE,
                    MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (data == MAP_FAILED) return -1;
    } else if (bytes) {
        data = calloc(records, RECORD);
        if (!data) return -1;
    }
    /* Raw scratch resizes and scalar growth retain their common prefix.
     * A record table only goes from empty to backed and back to empty. */
    if (old && bytes) memcpy(data, slot->data, old < bytes ? old : bytes);
    if (old && release_records(slot->data, old) < 0) {
        int error = errno;
        release_records(data, bytes);
        return fail(error);
    }
    slot->data = data;
    slot->records = records;
    return 0;
}

int apace_env(const char *name, char *result) {
    if (!*name || !memchr(name, 0, BLOCK) || strchr(name, '='))
        return fail(EINVAL);
    const char *value = getenv(name);
    if (!value) return fail(ENOENT);
    size_t len = strnlen(value, BLOCK);
    if (len == BLOCK) return fail(E2BIG);
    memcpy(result, value, len + 1);
    return (int)len;
}

int apace_setenv(const char *name) {
    const char *end = memchr(name, 0, BLOCK);
    if (!end || !memchr(end + 1, 0, name + BLOCK - (end + 1)))
        return fail(EINVAL);
    return setenv(name, end + 1, 1);
}

int apace_executable(char *result) {
#ifdef __APPLE__
    char path[BLOCK];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0) return fail(ENAMETOOLONG);
    if (!realpath(path, result)) return -1;
    return (int)strlen(result);
#else
    ssize_t len = readlink("/proc/self/exe", result, BLOCK);
    if (len == BLOCK) return fail(ENAMETOOLONG);
    if (len >= 0) result[len] = 0;
    return (int)len;
#endif
}

int apace_getcwd(char *result) {
    return getcwd(result, BLOCK) ? (int)strlen(result) : -1;
}

/* Both words come from one reading, even across a second boundary. */
uint32_t apace_clock(uint32_t *nanoseconds) {
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) < 0) return UINT32_MAX;
    if ((uint64_t)now.tv_sec >= UINT32_MAX) return fail(EOVERFLOW);
    *nanoseconds = (uint32_t)now.tv_nsec;
    return (uint32_t)now.tv_sec;
}

/* Use posix_spawn on explicit candidates. Some spawnp implementations
 * interpret text files with a shell when the kernel rejects the image. */
static int launch(pid_t *pid, const posix_spawn_file_actions_t *actions,
                  const posix_spawnattr_t *attr, char *const argv[]) {
    if (strchr(argv[0], '/'))
        return posix_spawn(pid, argv[0], actions, attr, argv, environ);
    const char *dir = getenv("PATH");
    if (!dir) dir = "/usr/bin:/bin";
    int failure = ENOENT;
    size_t size = strlen(argv[0]) + 1;
    for (;;) {
        const char *sep = strchr(dir, ':');
        size_t len = sep ? (size_t)(sep - dir) : strlen(dir);
        char file[PATH_MAX];
        if (len + (len != 0) + size <= sizeof file) {
            memcpy(file, dir, len);
            if (len) file[len++] = '/';
            memcpy(file + len, argv[0], size);
            int rc = posix_spawn(pid, file, actions, attr, argv, environ);
            if (rc == EACCES) failure = rc;
            else if (rc != ENOENT && rc != ENOTDIR) return rc;
        }
        if (!sep) return failure;
        dir = sep + 1;
    }
}

static int spawn(uint32_t count, int input, int output, int error,
                 const char *block, const posix_spawnattr_t *attr) {
    if (!count || count > BLOCK || !*block) return fail(EINVAL);
    char *argv[BLOCK + 1];
    const char *arg = block;
    for (uint32_t i = 0; i < count; ++i) {
        const char *end = memchr(arg, 0, block + BLOCK - arg);
        if (!end) return fail(EINVAL);
        argv[i] = (char *)arg;
        arg = end + 1;
    }
    argv[count] = NULL;

    /* Validate before making any copies: dup must not make a previously
     * invalid descriptor valid. Independent copies allow e.g. swapping
     * stdout with stderr without changing either parent descriptor. */
    int streams[] = {input, output, error};
    for (int i = 0; i < 3; ++i)
        if (streams[i] != CLOSED && fcntl(streams[i], F_GETFD) < 0) return -1;
    posix_spawn_file_actions_t actions;
    int rc = posix_spawn_file_actions_init(&actions);
    if (rc) return fail(rc);
    int copy[] = {-1, -1, -1};
    for (int i = 0; i < 3 && !rc; ++i) {
        if (streams[i] == CLOSED) {
            rc = posix_spawn_file_actions_addclose(&actions, i);
            continue;
        }
        copy[i] = fcntl(streams[i], F_DUPFD_CLOEXEC, 3);
        if (copy[i] < 0) rc = errno;
        else rc = posix_spawn_file_actions_adddup2(&actions, copy[i], i);
    }
    pid_t pid;
    if (!rc) rc = launch(&pid, &actions, attr, argv);
    for (int i = 0; i < 3; ++i)
        if (copy[i] >= 0) close(copy[i]);
    posix_spawn_file_actions_destroy(&actions);
    return rc ? fail(rc) : pid;
}

int apace_spawn(uint32_t count, int input, int output, int error, const char *block) {
    return spawn(count, input, output, error, block, NULL);
}

static int exit_code(int status) {
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return fail(ECHILD);
}

int apace_wait(int pid) {
    if (pid <= 0) return fail(EINVAL);
    int status;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) return -1;
    return exit_code(status);
}

int apace_run(uint32_t count, int input, int output, int error, const char *block) {
    int pid = apace_spawn(count, input, output, error, block);
    return pid < 0 ? -1 : apace_wait(pid);
}

/* Timed commands own a process group, so a terminal interrupt only
 * reaches the parent. Reap the command before propagating the signal. */
static volatile sig_atomic_t interrupted;

static void interrupt(int sig) {
    interrupted = sig;
}

static int timed_run(uint32_t request, int input, int output, int error, const char *block) {
    struct timespec deadline, now;
    if (!(request >> 14)) return fail(EINVAL);
    if (clock_gettime(CLOCK_MONOTONIC, &deadline) < 0) return -1;
    deadline.tv_sec += request >> 14;

    posix_spawnattr_t attr;
    int rc = posix_spawnattr_init(&attr);
    if (rc) return fail(rc);
    rc = posix_spawnattr_setpgroup(&attr, 0);
    if (!rc) rc = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETPGROUP);
    int pid = rc ? fail(rc) : spawn(request & 0x3fff, input, output, error, block, &attr);
    int code = errno;
    posix_spawnattr_destroy(&attr);
    if (pid < 0) return fail(code);

    for (;;) {
        int status;
        if (interrupted) {
            code = EINTR;
            break;
        }
        int done = waitpid(pid, &status, WNOHANG);
        if (done == pid) return exit_code(status);
        if (done < 0 && errno != EINTR) return -1;
        if (clock_gettime(CLOCK_MONOTONIC, &now) < 0) {
            code = errno;
            break;
        }
        if (now.tv_sec > deadline.tv_sec ||
            (now.tv_sec == deadline.tv_sec && now.tv_nsec >= deadline.tv_nsec)) {
            code = ETIMEDOUT;
            break;
        }
        nanosleep(&(struct timespec){.tv_nsec = 100000}, NULL);
    }
    kill(-pid, SIGKILL);
    apace_wait(pid);
    return code == ETIMEDOUT ? -2 : fail(code);
}

/* The argument count fits in 14 bits. The rest of the word holds the
 * deadline in whole seconds. The process runtime is single-threaded. */
int apace_run_timeout(uint32_t request, int input, int output, int error, const char *block) {
    struct sigaction action = {0}, previous;
    if (sigaction(SIGINT, NULL, &previous) < 0) return -1;
    if (previous.sa_handler != SIG_DFL)
        return timed_run(request, input, output, error, block);
    action.sa_handler = interrupt;
    sigemptyset(&action.sa_mask);
    interrupted = 0;
    if (sigaction(SIGINT, &action, NULL) < 0) return -1;
    int result = timed_run(request, input, output, error, block);
    int code = errno;
    if (sigaction(SIGINT, &previous, NULL) < 0) return -1;
    if (interrupted) raise(SIGINT);
    errno = code;
    return result;
}

int apace_kill(int pid, int sig) {
    /* Only signal one of our own children. Never reinterpret zero or a
     * failed spawn as a request to signal a process group. */
    if (pid <= 0 || sig <= 0) return fail(EINVAL);
    siginfo_t info;
    if (waitid(P_PID, pid, &info, WEXITED | WNOHANG | WNOWAIT) < 0) return -1;
    return kill(pid, sig);
}

static int poll_ready(int fd, uint32_t milliseconds, short events) {
    if (fd < 0) return fail(EBADF);
    if (milliseconds > INT_MAX) return fail(EINVAL);
    struct pollfd p = {.fd = fd, .events = events};
    int ready = poll(&p, 1, (int)milliseconds);
    if (ready < 0) return errno == EINTR ? 0 : -1;
    if (p.revents & POLLNVAL) return fail(EBADF);
    /* Read or write reports the actual outcome on hangup or error. */
    return ready;
}

int apace_poll(int fd, uint32_t milliseconds) {
    return poll_ready(fd, milliseconds, POLLIN);
}

int apace_poll_write(int fd, uint32_t milliseconds) {
    return poll_ready(fd, milliseconds, POLLOUT);
}

int apace_set_blocking(int fd, uint32_t blocking) {
    if (blocking > 1) return fail(EINVAL);
    int flags = fcntl(fd, F_GETFL);
    if (flags < 0) return -1;
    return fcntl(fd, F_SETFL, blocking ? flags & ~O_NONBLOCK : flags | O_NONBLOCK);
}

/* A single successful write settles one offer, even on short progress.
 * The process runtime is single threaded. Keep SIGPIPE local to this call. */
int apace_write_some(int fd, uint32_t count, const char *data) {
    if (!count || count > BLOCK) return fail(EINVAL);
    struct sigaction ignore = {0}, previous;
    ignore.sa_handler = SIG_IGN;
    sigemptyset(&ignore.sa_mask);
    if (sigaction(SIGPIPE, &ignore, &previous) < 0) return -1;
    ssize_t n;
    do n = write(fd, data, count); while (n < 0 && errno == EINTR);
    int error = errno;
    if (sigaction(SIGPIPE, &previous, NULL) < 0) return -1;
    if (n > 0) return (int)n;
    if (!n) return fail(EIO);
    if (error == EAGAIN || error == EWOULDBLOCK) return 0;
    if (error == EPIPE || error == ECONNRESET) return -2;
    return fail(error);
}

int apace_pipe(int *writer) {
    int fds[2];
    if (pipe(fds) < 0) return -1;
    /* A child only gets the ends explicitly mapped to its streams. */
    if (fcntl(fds[0], F_SETFD, FD_CLOEXEC) < 0 ||
        fcntl(fds[1], F_SETFD, FD_CLOEXEC) < 0) {
        int code = errno;
        close(fds[0]);
        close(fds[1]);
        return fail(code);
    }
    *writer = fds[1];
    return fds[0];
}

int apace_file_limit(uint32_t size) {
    struct rlimit limit;
    if (getrlimit(RLIMIT_FSIZE, &limit) < 0) return -1;
    limit.rlim_cur = size;
    /* A short or failed write should be observable by the caller. */
    struct sigaction ignore = {0}, previous;
    ignore.sa_handler = SIG_IGN;
    sigemptyset(&ignore.sa_mask);
    if (sigaction(SIGXFSZ, &ignore, &previous) < 0) return -1;
    if (setrlimit(RLIMIT_FSIZE, &limit) == 0) return 0;
    int code = errno;
    sigaction(SIGXFSZ, &previous, NULL);
    return fail(code);
}
