/* Private to apace-live. Only load output from the local live compiler.
 * The format checks protect the call boundary, not against hostile code. */
#define _GNU_SOURCE
#include <errno.h>
#include <setjmp.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

enum { INPUT = 6145, OUTPUT = 6144, USED = (INPUT + 3) & ~3,
       STATUS = USED + 4, DATA = STATUS + 4, COUNT = DATA + OUTPUT,
       FRAME = COUNT + 4, MAX_IMAGE = 16 << 20, MAX_WORK = 448 << 20 };

struct header {
    uint32_t magic, machine, size, storage, base, input, output, entry;
    uint32_t page[7], reserved;
};
_Static_assert(sizeof(struct header) == 64, "live header size");

struct image {
    struct header h;
    unsigned char *text;
};
static struct image slots[2];

static int valid(const struct header *h, size_t size) {
    if (h->magic != 0x314c5041 || h->reserved || h->size != size ||
        h->entry >= size || h->input != INPUT || h->output != OUTPUT ||
        h->storage > MAX_WORK || (h->storage | h->base) % 4 ||
        h->base > h->storage || h->storage - h->base < FRAME) return 0;
#ifdef __APPLE__
    if (h->machine != 2 || h->entry < 464 || (h->entry | size) % 4) return 0;
    for (int i = 0; i < 7; i++)
        if (h->page[i] > h->storage / 16384) return 0;
#else
    if (h->machine != 1 || h->entry < 321) return 0;
    for (int i = 0; i < 7; i++)
        if (h->page[i]) return 0;
#endif
    return 1;
}

static void release(struct image *slot) {
    if (slot->text) munmap(slot->text, slot->h.size);
    *slot = (struct image){0};
}

static int load(struct image *slot, int fd) {
    struct stat st;
    if (slot->text) return -1;
    if (fstat(fd, &st) || !S_ISREG(st.st_mode) ||
        st.st_size < (off_t)sizeof(struct header) || st.st_size > MAX_IMAGE) return -1;
    size_t size = (size_t)st.st_size;
    unsigned char *text = mmap(NULL, size, PROT_READ | PROT_WRITE,
                               MAP_PRIVATE | MAP_ANON, -1, 0);
    if (text == MAP_FAILED) return -1;
    for (size_t pos = 0; pos < size;) {
        ssize_t n = pread(fd, text + pos, size - pos, pos);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) goto failed;
        pos += n;
    }
    struct header h;
    memcpy(&h, text, sizeof(h));
    if (!valid(&h, size)) goto failed;
    __builtin___clear_cache((char *)text, (char *)text + size);
    if (mprotect(text, size, PROT_READ | PROT_EXEC)) goto failed;
    *slot = (struct image){h, text};
    return 0;
failed:
    munmap(text, size);
    return -1;
}

/* The live host is single-threaded. Only pure generated instructions run
 * with the deadline armed. A timeout abandons the whole private call. */
extern int live_enter(const void *, void *, void *const *);
static sigjmp_buf escape;
static volatile sig_atomic_t running;

static void timeout(int signal_number) {
    (void)signal_number;
    if (running) siglongjmp(escape, 1);
}

static int setup_deadline(void) {
    static int installed;
    if (installed) return 0;
    struct sigaction action = {0};
    action.sa_handler = timeout;
    sigemptyset(&action.sa_mask);
    sigset_t timer;
    sigemptyset(&timer);
    sigaddset(&timer, SIGALRM);
    if (sigaction(SIGALRM, &action, NULL) || sigprocmask(SIG_UNBLOCK, &timer, NULL)) return -1;
    installed = 1;
    return 0;
}

static int enter(const struct image *slot, unsigned char *work) {
    void *pages[7];
    for (int i = 0; i < 7; i++) pages[i] = work + slot->h.page[i] * 16384;
    if (sigsetjmp(escape, 1)) {
        running = 0;
        alarm(0);
        return -1;
    }
    running = 1;
    alarm(5);
    int status = live_enter(slot->text + slot->h.entry, work, pages);
    running = 0;
    alarm(0);
    return status;
}

static int invoke(const struct image *slot, const void *input, uint32_t used, void *output) {
    if (!slot->text || used > INPUT) return -1;
    size_t size = slot->h.storage;
    void *hint = NULL;
#ifndef __APPLE__
    /* The x86-64 templates form addresses in 32-bit registers. */
    hint = (void *)0x40000000;
#endif
    unsigned char *work = mmap(hint, size, PROT_READ | PROT_WRITE,
                               MAP_ANON | MAP_PRIVATE, -1, 0);
    if (work == MAP_FAILED) return -1;
#ifndef __APPLE__
    if ((uintptr_t)work + size > (1ULL << 32)) {
        munmap(work, size);
        return -1;
    }
#endif
    int result = -1;
    unsigned char *frame = work + slot->h.base;
    memcpy(frame, input, used);
    memcpy(frame + USED, &used, 4);
    if (!enter(slot, work)) {
        uint32_t status, count;
        memcpy(&status, frame + STATUS, 4);
        memcpy(&count, frame + COUNT, 4);
        if (!status && count <= OUTPUT) {
            memcpy(output, frame + DATA, count);
            result = (int)count;
        }
    }
    munmap(work, size);
    return result;
}

int apace_live(uint32_t action, uint32_t index, uint32_t arg,
               const void *input, void *output) {
    if (index >= 2) return -1;
    struct image *slot = &slots[index];
    switch (action) {
    case 0: return setup_deadline() ? -1 : load(slot, (int)arg);
    case 1: return invoke(slot, input, arg, output);
    case 2: release(slot); return 0;
    default: return -1;
    }
}
