/* Pointer-bearing libc calls shared by the two process adapters.
 * The caller supplies one borrowed block and owns the result buffer. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <spawn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#endif

enum { BLOCK = 8192 };
extern char **environ;

static int fail(int error) {
    errno = error;
    return -1;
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

/* Use posix_spawn on explicit candidates. Some spawnp implementations
 * interpret text files with a shell when the kernel rejects the image. */
static int launch(pid_t *pid, const posix_spawn_file_actions_t *actions,
                  char *const argv[]) {
    if (strchr(argv[0], '/'))
        return posix_spawn(pid, argv[0], actions, NULL, argv, environ);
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
            int rc = posix_spawn(pid, file, actions, NULL, argv, environ);
            if (rc == EACCES) failure = rc;
            else if (rc != ENOENT && rc != ENOTDIR) return rc;
        }
        if (!sep) return failure;
        dir = sep + 1;
    }
}

int apace_run(uint32_t count, int input, int output, int error, const char *block) {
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
        if (fcntl(streams[i], F_GETFD) < 0) return -1;
    posix_spawn_file_actions_t actions;
    int rc = posix_spawn_file_actions_init(&actions);
    if (rc) return fail(rc);
    int copy[] = {-1, -1, -1};
    for (int i = 0; i < 3 && !rc; ++i) {
        copy[i] = fcntl(streams[i], F_DUPFD_CLOEXEC, 3);
        if (copy[i] < 0) rc = errno;
        else rc = posix_spawn_file_actions_adddup2(&actions, copy[i], i);
    }
    pid_t pid;
    if (!rc) rc = launch(&pid, &actions, argv);
    for (int i = 0; i < 3; ++i)
        if (copy[i] >= 0) close(copy[i]);
    posix_spawn_file_actions_destroy(&actions);
    if (rc) return fail(rc);
    int status;
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) return -1;
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return fail(ECHILD);
}
