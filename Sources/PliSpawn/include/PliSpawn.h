#ifndef PLI_SPAWN_H
#define PLI_SPAWN_H

#include <sys/types.h>

/// Where a spawn failed. Stages from SESSION to EXEC happen in the child and reach the parent through a pipe.
enum {
    PLI_SPAWN_STAGE_NONE = 0,
    PLI_SPAWN_STAGE_OPEN_MASTER = 1,
    PLI_SPAWN_STAGE_GRANT = 2,
    PLI_SPAWN_STAGE_UNLOCK = 3,
    PLI_SPAWN_STAGE_SLAVE_NAME = 4,
    PLI_SPAWN_STAGE_OPEN_SLAVE = 5,
    PLI_SPAWN_STAGE_TERMINAL_MODES = 6,
    PLI_SPAWN_STAGE_WINDOW_SIZE = 7,
    PLI_SPAWN_STAGE_REPORT_PIPE = 8,
    PLI_SPAWN_STAGE_FORK = 9,
    PLI_SPAWN_STAGE_SESSION = 10,
    PLI_SPAWN_STAGE_CONTROLLING_TERMINAL = 11,
    PLI_SPAWN_STAGE_STANDARD_STREAMS = 12,
    PLI_SPAWN_STAGE_DIRECTORY = 13,
    PLI_SPAWN_STAGE_EXEC = 14,
    PLI_SPAWN_STAGE_REPORT = 15,
    PLI_SPAWN_STAGE_NONBLOCKING = 16,
};

typedef struct {
    int master;
    pid_t pid;
    int stage;
    int error;
} pli_spawn_result;

/// A function that opens a PTY master the way `posix_openpt` does: a descriptor, or -1 with `errno` set.
typedef int (*pli_open_function)(void);

/// Opens a PTY master. An open that races with others fails now and then on macOS 27 with -6, the kernel's private
/// EREDRIVEOPEN (xnu bsd/sys/errno.h), which asks for the open to be made again, and with EINTR. Both are tried again,
/// up to 16 opens in all. Any other error ends the attempts with `errno` as that open left it.
int pli_open_master(void);

/// `pli_open_master` with the open supplied, so the retry can be tested without waiting for the kernel to fail.
int pli_open_master_using(pli_open_function open_function);

/// Starts `path` in a new session whose controlling terminal is a new PTY of the given size.
///
/// Between fork and execve the child calls only async-signal-safe functions: it resets every signal to its
/// default action and unblocks them, becomes a session leader, takes the PTY as its controlling terminal and its
/// standard streams, closes every other descriptor, changes to `directory` and executes `path`. Every argument is
/// prepared by the caller before the call. On success `stage` is zero and the master is non-blocking and
/// close-on-exec. On failure `stage` names the step, `error` holds its errno, and no descriptor or child is left.
pli_spawn_result pli_spawn_pty(
    const char *path, char *const argv[], char *const envp[], const char *directory,
    unsigned short rows, unsigned short columns, unsigned short pixel_width, unsigned short pixel_height);

#endif
