// What OpenReliant needs of the Switch's system and of newlib, as plain functions for `io.zig`
// and `main.zig`.
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <malloc.h>
#include <stdalign.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <unistd.h>

#include <switch.h>

// The order of `io.zig`'s `Code`.
enum { UNEXPECTED = 1, NOT_FOUND, EXISTS, NOT_DIR, IS_DIR, ACCESS, NO_SPACE, READ_ONLY, NOT_EMPTY, NAME_TOO_LONG, MEMORY, TOO_MANY_FILES, INPUT_OUTPUT, BUSY };

static int failed(void)
{
    switch (errno) {
    case ENOENT: return -NOT_FOUND;
    case EEXIST: return -EXISTS;
    case ENOTDIR: return -NOT_DIR;
    case EISDIR: return -IS_DIR;
    case EACCES:
    case EPERM: return -ACCESS;
    case ENOSPC: return -NO_SPACE;
    case EROFS: return -READ_ONLY;
    case ENOTEMPTY: return -NOT_EMPTY;
    case ENAMETOOLONG: return -NAME_TOO_LONG;
    case ENOMEM: return -MEMORY;
    case EMFILE:
    case ENFILE: return -TOO_MANY_FILES;
    case EIO: return -INPUT_OUTPUT;
    case EBUSY: return -BUSY;
    default: return -UNEXPECTED;
    }
}

// Files. newlib has no positional reads and writes, so each one seeks first, with the file held.
static RMutex file_locks[32];

static RMutex *file_lock(int fd)
{
    return &file_locks[(unsigned)fd % 32];
}

int nx_open(const char *path, bool read, bool write, bool create, bool truncate, bool exclusive)
{
    int flags = write ? (read ? O_RDWR : O_WRONLY) : O_RDONLY;
    if (create) flags |= O_CREAT;
    if (truncate) flags |= O_TRUNC;
    if (exclusive) flags |= O_EXCL;
    int fd = open(path, flags, 0666);
    if (fd < 0) return failed();
    // io.zig takes 1 and 2 for the terminal, so no file keeps one of the first three.
    int low[3], taken = 0;
    while (fd >= 0 && fd < 3) {
        low[taken++] = fd;
        fd = open(path, flags & ~(O_CREAT | O_EXCL | O_TRUNC), 0666);
    }
    if (fd < 0) fd = failed();
    while (taken > 0) close(low[--taken]);
    return fd;
}

void nx_close(int fd)
{
    close(fd);
}

// `offset` is -1 to go on from where the file stands.
int64_t nx_read(int fd, void *data, size_t size, int64_t offset)
{
    rmutexLock(file_lock(fd));
    int64_t done = 0;
    if (offset >= 0 && lseek(fd, offset, SEEK_SET) < 0) done = failed();
    while (done >= 0 && (size_t)done < size) {
        ssize_t got = read(fd, (char *)data + done, size - done);
        if (got < 0 && done == 0) done = failed();
        if (got <= 0) break;
        done += got;
    }
    rmutexUnlock(file_lock(fd));
    return done;
}

int64_t nx_write(int fd, const void *data, size_t size, int64_t offset)
{
    rmutexLock(file_lock(fd));
    int64_t done = 0;
    if (offset >= 0 && lseek(fd, offset, SEEK_SET) < 0) done = failed();
    while (done >= 0 && (size_t)done < size) {
        ssize_t put = write(fd, (const char *)data + done, size - done);
        if (put < 0 && done == 0) done = failed();
        if (put <= 0) break;
        done += put;
    }
    rmutexUnlock(file_lock(fd));
    return done;
}

int nx_seek(int fd, int64_t offset, bool relative)
{
    return lseek(fd, offset, relative ? SEEK_CUR : SEEK_SET) < 0 ? failed() : 0;
}

int nx_sync(int fd)
{
    return fsync(fd) < 0 ? failed() : 0;
}

int nx_truncate(int fd, int64_t length)
{
    return ftruncate(fd, length) < 0 ? failed() : 0;
}

typedef struct {
    uint64_t size;
    int64_t modified;
    bool directory;
} Found;

static int described(int result, const struct stat *from, Found *found)
{
    if (result < 0) return failed();
    found->size = from->st_size;
    found->modified = from->st_mtime;
    found->directory = S_ISDIR(from->st_mode);
    return 0;
}

int nx_stat(const char *path, Found *found)
{
    struct stat from;
    return described(stat(path, &from), &from, found);
}

int nx_fstat(int fd, Found *found)
{
    struct stat from;
    return described(fstat(fd, &from), &from, found);
}

// Writes the folder's entries after the first `skip` into `out`, as many as fit: for each, whether
// it is a folder, then its name with a 0. Returns the bytes written, and how many entries in
// `count`.
int nx_list(const char *path, size_t skip, unsigned char *out, size_t room, size_t *count)
{
    DIR *folder = opendir(path);
    if (!folder) return failed();
    size_t used = 0;
    *count = 0;
    for (struct dirent *entry; (entry = readdir(folder));) {
        if (strcmp(entry->d_name, ".") == 0 || strcmp(entry->d_name, "..") == 0) continue;
        if (skip > 0) {
            skip--;
            continue;
        }
        size_t length = strlen(entry->d_name) + 1;
        if (used + 1 + length > room) break;
        bool directory = entry->d_type == DT_DIR;
        if (entry->d_type == DT_UNKNOWN) {
            char whole[FS_MAX_PATH * 2];
            struct stat from;
            snprintf(whole, sizeof whole, "%s/%s", path, entry->d_name);
            directory = stat(whole, &from) == 0 && S_ISDIR(from.st_mode);
        }
        out[used] = directory;
        memcpy(out + used + 1, entry->d_name, length);
        used += 1 + length;
        ++*count;
    }
    closedir(folder);
    return used;
}

int nx_mkdir(const char *path)
{
    return mkdir(path, 0777) < 0 ? failed() : 0;
}

int nx_unlink(const char *path)
{
    return unlink(path) < 0 ? failed() : 0;
}

int nx_rmdir(const char *path)
{
    return rmdir(path) < 0 ? failed() : 0;
}

// The SD card's file system doesn't rename over a file that is there.
int nx_rename(const char *from, const char *to, bool replace)
{
    struct stat there;
    if (stat(to, &there) == 0) {
        if (!replace) return -EXISTS;
        if (S_ISDIR(there.st_mode)) return -IS_DIR;
        if (unlink(to) < 0) return failed();
    }
    return rename(from, to) < 0 ? failed() : 0;
}

int nx_cwd(char *out, size_t room)
{
    return getcwd(out, room) ? 0 : failed();
}

// Time and random numbers.
int64_t nx_monotonic(void)
{
    return armTicksToNs(armGetSystemTick());
}

int64_t nx_real(void)
{
    struct timeval now;
    gettimeofday(&now, NULL);
    return now.tv_sec * 1000000000LL + now.tv_usec * 1000LL;
}

void nx_sleep(int64_t nanoseconds)
{
    svcSleepThread(nanoseconds);
}

void nx_random(void *out, size_t size)
{
    randomGet(out, size);
}

// Waiting on an address. `nanoseconds` is -1 to wait for as long as it takes.
void nx_wait(const uint32_t *address, uint32_t expected, int64_t nanoseconds)
{
    svcWaitForAddress((void *)address, ArbitrationType_WaitIfEqual, expected, nanoseconds);
}

void nx_wake(const uint32_t *address, int32_t count)
{
    svcSignalToAddress((void *)address, SignalType_Signal, 0, count);
}

uint64_t nx_memory_free(void);

// Threads. The system never shares a core's time between threads of the same priority, and it runs
// the threads that newlib's pthreads start, those of SDL and the driver, on the first core at a
// low priority. So the game's two threads keep to the other cores, and the rest take any.
typedef struct Running {
    Thread thread;
    void (*entry)(void *);
    void *argument;
    struct Running *next;
} Running;

enum { GAME_PRIORITY = 0x2C, WORKER_PRIORITY = 0x2D };

static Mutex detached_lock;
static Running *detached;
static atomic_uint next_core;

static void run(void *raw)
{
    Running *running = raw;
    running->entry(running->argument);
}

static u32 process_cores(void)
{
    u64 mask = 0;
    if (R_FAILED(svcGetInfo(&mask, InfoType_CoreMask, CUR_PROCESS_HANDLE, 0))) mask = 1;
    return mask & 7 ? mask & 7 : mask;
}

unsigned nx_core_count(void)
{
    return __builtin_popcount(process_cores());
}

static void reap_detached(void)
{
    mutexLock(&detached_lock);
    for (Running **at = &detached; *at;) {
        Running *running = *at;
        if (R_SUCCEEDED(waitSingleHandle(running->thread.handle, 0))) {
            *at = running->next;
            threadClose(&running->thread);
            free(running);
        } else {
            at = &running->next;
        }
    }
    mutexUnlock(&detached_lock);
}

// Returns null when there is no memory or no thread left.
Running *nx_thread_start(void (*entry)(void *), void *argument, size_t stack, bool game)
{
    reap_detached();
    Running *running = calloc(1, sizeof *running);
    if (!running) return NULL;
    running->entry = entry;
    running->argument = argument;
    u32 cores = process_cores();
    if (game && (cores & ~1u)) cores &= ~1u;
    unsigned skip = atomic_fetch_add(&next_core, 1) % __builtin_popcount(cores);
    u32 left = cores;
    while (skip-- > 0) left &= left - 1;
    int core = __builtin_ctz(left);
    if (R_FAILED(threadCreate(&running->thread, run, running, NULL, stack, game ? GAME_PRIORITY : WORKER_PRIORITY, core))) {
        free(running);
        return NULL;
    }
    svcSetThreadCoreMask(running->thread.handle, core, cores);
    if (R_FAILED(threadStart(&running->thread))) {
        threadClose(&running->thread);
        free(running);
        return NULL;
    }
    return running;
}

void nx_thread_join(Running *running)
{
    threadWaitForExit(&running->thread);
    threadClose(&running->thread);
    free(running);
}

void nx_thread_detach(Running *running)
{
    mutexLock(&detached_lock);
    running->next = detached;
    detached = running;
    mutexUnlock(&detached_lock);
}

static __thread void *current_task;

void *nx_current_task(void)
{
    return current_task;
}

void nx_set_current_task(void *task)
{
    current_task = task;
}

// Called before and after each wait for the display's next picture: logs the frames a second and how
// much of the time went into waiting.
void nx_frame(bool acquired)
{
    static int64_t since, before, waited, longest, last;
    static int frames;
    int64_t now = nx_monotonic();
    if (!acquired) {
        before = now;
        return;
    }
    waited += now - before;
    frames++;
    if (last && now - last > longest) longest = now - last;
    last = now;
    if (!since) since = now;
    if (now - since < 5000000000LL) return;
    fprintf(stderr, "frames: %.1f a second, %.0f%% waiting for the display, longest %.0f ms, %llu MiB free\n",
            frames * 1e9 / (now - since), waited * 100.0 / (now - since), longest / 1e6, (unsigned long long)(nx_memory_free() >> 20));
    fflush(stderr);
    since = now;
    waited = longest = frames = 0;
}

// Thread storage by key, in place of libnx's (the linker's --wrap), which has room for 12 keys:
// SDL and the driver take most of them, and OpenAL needs more. One of libnx's keys is left, whose
// destructor runs those of all the others.
enum { MOST_KEYS = 128 };

static _Atomic(void (*)(void *)) key_destructors[MOST_KEYS];
static atomic_bool key_taken[MOST_KEYS];
static __thread void *key_values[MOST_KEYS];
static s32 thread_end_key = -1;

s32 __real_threadTlsAlloc(void (*destructor)(void *));
void __real_threadTlsSet(s32 key, void *value);

static void end_thread(void *unused)
{
    for (bool again = true; again;) {
        again = false;
        for (int key = 0; key < MOST_KEYS; key++) {
            void *value = key_values[key];
            void (*destructor)(void *) = atomic_load(&key_destructors[key]);
            if (!value || !destructor) continue;
            key_values[key] = NULL;
            destructor(value);
            again = true;
        }
    }
}

s32 __wrap_threadTlsAlloc(void (*destructor)(void *))
{
    static Mutex lock;
    mutexLock(&lock);
    if (thread_end_key < 0) thread_end_key = __real_threadTlsAlloc(end_thread);
    mutexUnlock(&lock);
    for (int key = 0; key < MOST_KEYS; key++) {
        if (atomic_exchange(&key_taken[key], true)) continue;
        atomic_store(&key_destructors[key], destructor);
        return key;
    }
    return -1;
}

void *__wrap_threadTlsGet(s32 key)
{
    return key_values[key];
}

void __wrap_threadTlsSet(s32 key, void *value)
{
    key_values[key] = value;
    if (value && thread_end_key >= 0) __real_threadTlsSet(thread_end_key, key_values);
}

void __wrap_threadTlsFree(s32 key)
{
    atomic_store(&key_destructors[key], NULL);
    atomic_store(&key_taken[key], false);
}

// The memory left to the program.
uint64_t nx_memory_free(void)
{
    u64 total = 0, used = 0;
    svcGetInfo(&total, InfoType_TotalMemorySize, CUR_PROCESS_HANDLE, 0);
    svcGetInfo(&used, InfoType_UsedMemorySize, CUR_PROCESS_HANDLE, 0);
    // newlib's heap takes all the memory as the program starts, so what it hasn't given out counts.
    extern char *fake_heap_start, *fake_heap_end;
    struct mallinfo heap = mallinfo();
    return (total - used) + (size_t)(fake_heap_end - fake_heap_start) - (size_t)heap.uordblks;
}

// What the program and the C libraries write to the terminal goes to a file beside the program.
void nx_open_terminal(const char *path)
{
    freopen(path, "w", stderr);
    setvbuf(stderr, NULL, _IOLBF, 1024);
}

void nx_terminal(const void *data, size_t size)
{
    fwrite(data, 1, size, stderr);
    fflush(stderr);
}

extern int main(int argc, char **argv);

static void trace(uintptr_t frame)
{
    fprintf(stderr, "main is at %p\n", (void *)main);
    for (int i = 0; i < 40 && frame && !(frame & 7); i++) {
        uintptr_t *pair = (uintptr_t *)frame;
        fprintf(stderr, "  %p\n", (void *)pair[1]);
        if (pair[0] <= frame) break;
        frame = pair[0];
    }
    fflush(stderr);
    fsync(fileno(stderr));
}

_Noreturn void nx_panic(const char *message, size_t size, uintptr_t from)
{
    fprintf(stderr, "panic: %.*s\n  at %p\n", (int)size, message, (void *)from);
    trace((uintptr_t)__builtin_frame_address(0));
    fclose(stderr);
    svcBreak(BreakReason_Panic, 0, 0);
    __builtin_unreachable();
}

alignas(16) u8 __nx_exception_stack[0x8000];
u64 __nx_exception_stack_size = sizeof __nx_exception_stack;

void __libnx_exception_handler(ThreadExceptionDump *dump)
{
    fprintf(stderr, "fault 0x%x at %p, address %p, called from %p\n", dump->error_desc, (void *)dump->pc.x, (void *)dump->far.x, (void *)dump->lr.x);
    trace(dump->fp.x);
    fclose(stderr);
    svcBreak(BreakReason_Panic, 0, 0);
}

// NVK takes the Switch's GPU only when asked to.
void nx_prepare(void)
{
    setenv("NVK_I_WANT_A_BROKEN_VULKAN_DRIVER", "1", 1);
}
