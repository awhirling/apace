/* First native process on a host without apace-process.
 * This adapter feeds files to the stream-only seed until it can link
 * bootstrap/setup.draft. All source transformations are Apace programs.
 * Run from a trusted checkout with a fresh, private .build directory. */
#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

extern char **environ;

static _Noreturn void stop(const char *step) {
    fprintf(stderr, "Cannot start Apace at %s. Use a fresh .build directory.\n", step);
    exit(1);
}

static void feed(const char *in, const char *out, char *const args[]) {
    posix_spawn_file_actions_t io;
    pid_t pid;
    int status;
    int fd = out ? open(out, O_WRONLY|O_CREAT|O_EXCL|O_CLOEXEC, 0600) : -1;
    if (out && fd < 0) {
        perror(out);
        stop(out);
    }
    int err = posix_spawn_file_actions_init(&io);
    if (!err && in) err = posix_spawn_file_actions_addopen(&io, 0, in, O_RDONLY, 0);
    if (!err && out) err = posix_spawn_file_actions_adddup2(&io, fd, 1);
    if (!err) err = posix_spawnp(&pid, args[0], &io, NULL, args, environ);
    if (err) {
        fprintf(stderr, "%s: %s\n", args[0], strerror(err));
        stop(out ? out : args[0]);
    }
    posix_spawn_file_actions_destroy(&io);
    if (fd >= 0) close(fd);
    while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) stop(args[0]);
    if (WIFSIGNALED(status))
        fprintf(stderr, "%s received signal %d\n", args[0], WTERMSIG(status));
    else if (WIFEXITED(status) && WEXITSTATUS(status))
        fprintf(stderr, "%s exited with status %d\n", args[0], WEXITSTATUS(status));
    else if (WIFEXITED(status)) return;
    stop(out ? out : args[0]);
}
#define run(in,out,...) feed(in,out,(char*[]){__VA_ARGS__,NULL})
#define join(out,...) run(NULL,out,"cat",__VA_ARGS__)
#define P ".build/"
#define S "compiler/process/"

static void verify(char *file, const char *expected) {
    char hex[65];
#ifdef __APPLE__
    run(file,P "digest","shasum","-a","256");
#else
    run(file,P "digest","sha256sum");
#endif
    FILE *fp = fopen(P "digest", "r");
    if (!fp || fscanf(fp, "%64s", hex) != 1 || strcmp(hex, expected) ||
        fclose(fp) || unlink(P "digest")) stop(file);
}
#ifdef __APPLE__
#define stream(compiler,src,name) do { \
    run(src,name ".o",compiler); \
    run(NULL,NULL,"cc","-arch","arm64","-mmacosx-version-min=11.0","-Wl,-adhoc_codesign",name ".o","-o",name); \
} while (0)
#define TARGET "macos"
#else
static void executable(const char *file) { if (chmod(file, 0700)) stop(file); }
#define stream(compiler,src,name) do { run(src,name,compiler); executable(name); } while (0)
#define TARGET "linux"
static void seed(void) {
    run(NULL,NULL,"sha256sum","--quiet","-c","bootstrap/seed/0/sha256sums");
    join(P "expand","bootstrap/seed/0/expander.elf");
    executable(P "expand");
    stream(P "expand","bootstrap/seed/0/planner.plan",P "plan");
    verify(P "plan","d42ec622066b4e8e98f0fa217bd68c5e9b0e16c5d275586d2eb8890f0f747f92");
    run("compiler/b.apace",P "b.plan",P "plan");
    verify(P "b.plan","6f37cbee8b7005ccca76e64d0b0f01430e81fc4e90170aa3eee22661ec7369f5");
    stream(P "expand",P "b.plan",P "b0");
    verify(P "b0","d412db4eced0b8afbf3a83659e1da774354c925132794e1a1ad35f6e78cd111c");
    stream(P "b0","compiler/b.apace",P "b1");
    verify(P "b1","bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874");
    stream(P "b1","bootstrap/bridge.apace",P "capacity");
    run("compiler/b.apace",P "bridge.apace",P "capacity");
    verify(P "bridge.apace","8bf2f5affdcc778b73e9fcae15f8fcfdf135d63e69029a11f2f7a031de6d4963");
    stream(P "b1",P "bridge.apace",P "bridge");
    verify(P "bridge","f82b4e5c6be1fa602bd939fe288b9eaa862fa210e6b7f134d0d59a58aecab112");
}
#endif

int main(int argc, char **argv) {
    umask(077);
    if (argc > 2 || (argc == 2 && !argv[1][0])) {
        fputs("Usage: .build/start [TRUSTED_C2]\n", stderr);
        return 2;
    }
    if (setenv("LC_ALL", "C", 1)) stop("locale");
    char *first = argv[1];
#ifdef __APPLE__
    if (!first) {
        verify(P "c0.o","47420b72b1e78ee7c84a131c0ec41a56aa8634e57147c6b1f600c2bddc42283c");
        run(NULL,NULL,"cc","-arch","arm64","-mmacosx-version-min=11.0","-Wl,-adhoc_codesign",P "c0.o","-o",P "c0");
        first = P "c0";
    }
#else
    if (!first) { seed(); first = P "bridge"; }
#endif
    stream(first,"bootstrap/normalize.apace",P "normalize");
    join(P "records","compiler/c/driver.apace","compiler/c/diagnostic.apace",
        "compiler/c/grammar.apace","compiler/c/names.apace","compiler/c/operations.apace",
        "compiler/c/records.apace","compiler/c/rows.apace","compiler/c/scan.apace",
        "compiler/c/specialize.apace","compiler/c/storage.apace","compiler/c/types.apace",
#ifdef __APPLE__
        "compiler/c/macos/frames.apace","compiler/c/macos/lower.apace","compiler/c/macos/views.apace",
        "compiler/macos/memory.apace","compiler/macos/optimize.apace","compiler/macos/words.apace",
        "compiler/macos/arm64.apace","compiler/macos/layout.apace","compiler/macos/macho.apace");
#else
        "compiler/c/linux/elf.apace","compiler/c/linux/lower.apace");
#endif
    run(P "records",P "flat",P "normalize");
    run(P "flat",P "c.apace","sort","-k2,2");
    stream(first,P "c.apace",P "c1");
#ifdef __APPLE__
    verify(P "c1.o","47420b72b1e78ee7c84a131c0ec41a56aa8634e57147c6b1f600c2bddc42283c");
#else
    verify(P "c1","42707461e2a1d8f4bac81c0b08e385a4ce860ef09361b03ecb8fa2133003e127");
#endif
    stream(P "c1",P "c.apace",P "c2");
#ifdef __APPLE__
    run(NULL,NULL,"cmp",P "c1.o",P "c2.o");
#else
    run(NULL,NULL,"cmp",P "c1",P "c2");
#endif
    stream(P "c2",S "assemble.apace",P "profile");
    join(P "inputs",S "import.apace",S TARGET "/profile.txt",S "frames.txt",
        P "c.apace",S "frames.apace",
#ifdef __APPLE__
        S "macos/process.apace");
#else
        S "linux/object.apace");
#endif
    run(P "inputs",P "process.apace",P "profile");
    stream(P "c2",P "process.apace",P "process");
#ifdef __APPLE__
    verify(P "process.o","b97a53555643523d2918cc530bb7898c883c33c8003e69182a0db5fed193c59b");
#else
    verify(P "process","652f9009efe48617e82e3a6b5641282a91b5f235912b6ae933f0b305b2524d85");
#endif
    run("apps/author/author.apace",P "author.apace",P "normalize");
    run("apps/author/expand.apace",P "bytes.apace",P "normalize");
    stream(P "c2",P "author.apace",P "author");
    stream(P "c2",P "bytes.apace",P "byte-expand");
    run("bootstrap/request.apace",P "request.expanded",P "byte-expand");
    run(P "request.expanded",P "request.apace",P "normalize");
    stream(P "c2",P "request.apace",P "request");
    join(P "library.apace",S "import.apace",S "io.apace",S "stat.apace",S "buffers.apace");
    join(P "source","bootstrap/setup.draft","bootstrap/build.draft",
         "apps/author/syntax.draft","apps/author/spans.draft","apps/cli.draft",P "library.apace");
    run(P "source",P "expanded",P "byte-expand");
    run(P "expanded",P "request.in",P "request");
    run(P "request.in",P "setup.apace",P "author");
    run(P "setup.apace",P "setup.o",P "process");
#ifdef __APPLE__
    run(NULL,NULL,"cc","-arch","arm64","-mmacosx-version-min=11.0","-nostdlib","-r",S "darwin.S",S "host.c","-o",P "host.o");
    run(NULL,NULL,"cc","-arch","arm64","-mmacosx-version-min=11.0","-Wl,-adhoc_codesign",P "setup.o",P "host.o","-o",P "setup");
#else
    run(NULL,NULL,"cc","-r",S "linux.S",S "host.c","-o",P "host.o");
    run(NULL,NULL,"cc","-no-pie",P "setup.o",P "host.o","-o",P "setup");
#endif
    execl(P "setup", P "setup", "bootstrap", (char*)NULL);
    stop("setup");
}
