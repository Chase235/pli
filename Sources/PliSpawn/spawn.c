#include "PliSpawn.h"

#include <errno.h>
#include <fcntl.h>
#include <libproc.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/proc_info.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

static pli_spawn_result failed(int stage, int error) {
    pli_spawn_result result = {-1, -1, stage, error};
    return result;
}

static int close_on_exec(int fd) {
    return fcntl(fd, F_SETFD, FD_CLOEXEC);
}

// Read before fork, because the child may not allocate. A descriptor another thread opens after this call can
// still reach the child when it lacks close-on-exec, which only a multi-threaded caller such as a test risks.
static int highest_descriptor(void) {
    int bytes = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, NULL, 0);
    if (bytes > 0) {
        int capacity = bytes + 64 * (int)sizeof(struct proc_fdinfo);
        struct proc_fdinfo *list = malloc((size_t)capacity);
        if (list != NULL) {
            int filled = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, list, capacity);
            int highest = -1;
            for (int index = 0; filled > 0 && index < filled / (int)sizeof(struct proc_fdinfo); index++) {
                if (list[index].proc_fd > highest) highest = list[index].proc_fd;
            }
            free(list);
            if (filled > 0) return highest + 64;
        }
    }
    int table = getdtablesize();
    return table > 0 ? table - 1 : 4095;
}

static void reap(pid_t pid) {
    int status = 0;
    while (waitpid(pid, &status, 0) < 0 && errno == EINTR) {
    }
}

// Async-signal-safe: write and _exit only.
static void report_and_exit(int report, int stage) {
    int message[2] = {stage, errno};
    ssize_t written = write(report, message, sizeof message);
    (void)written;
    _exit(127);
}

static void run_child(
    int slave, int report, int highest, const struct sigaction *defaults, const sigset_t *unblocked,
    const char *path, char *const argv[], char *const envp[], const char *directory) {
    for (int number = 1; number < NSIG; number++) {
        if (number == SIGKILL || number == SIGSTOP) continue;
        sigaction(number, defaults, NULL);
    }
    sigprocmask(SIG_SETMASK, unblocked, NULL);
    if (setsid() < 0) report_and_exit(report, PLI_SPAWN_STAGE_SESSION);
    if (ioctl(slave, TIOCSCTTY, 0) < 0) report_and_exit(report, PLI_SPAWN_STAGE_CONTROLLING_TERMINAL);
    if (dup2(slave, STDIN_FILENO) < 0 || dup2(slave, STDOUT_FILENO) < 0 || dup2(slave, STDERR_FILENO) < 0) {
        report_and_exit(report, PLI_SPAWN_STAGE_STANDARD_STREAMS);
    }
    for (int fd = STDERR_FILENO + 1; fd <= highest; fd++) {
        if (fd != report) close(fd);
    }
    if (chdir(directory) < 0) report_and_exit(report, PLI_SPAWN_STAGE_DIRECTORY);
    execve(path, argv, envp);
    report_and_exit(report, PLI_SPAWN_STAGE_EXEC);
}

static int open_pty(void) { return posix_openpt(O_RDWR | O_NOCTTY); }

// Opens of /dev/ptmx that race fail about once in a hundred on macOS 27 with -6, the kernel's private
// EREDRIVEOPEN (xnu bsd/sys/errno.h), which asks for the open to be made again.
int pli_open_master_using(pli_open_function open_function) {
    int master = -1;
    for (int attempt = 0; attempt < 16; attempt++) {
        master = open_function();
        if (master >= 0 || (errno != -6 && errno != EINTR)) break;
    }
    return master;
}

int pli_open_master(void) { return pli_open_master_using(open_pty); }

pli_spawn_result pli_spawn_pty(
    const char *path, char *const argv[], char *const envp[], const char *directory,
    unsigned short rows, unsigned short columns, unsigned short pixel_width, unsigned short pixel_height) {
    int master = pli_open_master();
    if (master < 0) return failed(PLI_SPAWN_STAGE_OPEN_MASTER, errno);
    if (close_on_exec(master) < 0) {
        int error = errno;
        close(master);
        return failed(PLI_SPAWN_STAGE_OPEN_MASTER, error);
    }
    int stage = PLI_SPAWN_STAGE_NONE;
    if (grantpt(master) < 0) stage = PLI_SPAWN_STAGE_GRANT;
    else if (unlockpt(master) < 0) stage = PLI_SPAWN_STAGE_UNLOCK;
    char name[128];
    if (stage == PLI_SPAWN_STAGE_NONE && ptsname_r(master, name, sizeof name) != 0) stage = PLI_SPAWN_STAGE_SLAVE_NAME;
    if (stage != PLI_SPAWN_STAGE_NONE) {
        int error = errno;
        close(master);
        return failed(stage, error);
    }

    int slave = open(name, O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (slave < 0) {
        int error = errno;
        close(master);
        return failed(PLI_SPAWN_STAGE_OPEN_SLAVE, error);
    }
    // macOS leaves IUTF8 off, so a line editor would erase one byte of a multibyte character.
    struct termios modes;
    if (tcgetattr(slave, &modes) == 0) {
        modes.c_iflag |= IUTF8;
        if (tcsetattr(slave, TCSANOW, &modes) != 0) stage = PLI_SPAWN_STAGE_TERMINAL_MODES;
    } else {
        stage = PLI_SPAWN_STAGE_TERMINAL_MODES;
    }
    struct winsize window = {rows, columns, pixel_width, pixel_height};
    if (stage == PLI_SPAWN_STAGE_NONE && ioctl(master, TIOCSWINSZ, &window) < 0) stage = PLI_SPAWN_STAGE_WINDOW_SIZE;

    int report[2] = {-1, -1};
    if (stage == PLI_SPAWN_STAGE_NONE) {
        int made[2];
        if (pipe(made) < 0) {
            stage = PLI_SPAWN_STAGE_REPORT_PIPE;
        } else {
            // Above the standard streams, so the child's dup2 calls cannot replace the report end.
            report[0] = fcntl(made[0], F_DUPFD_CLOEXEC, STDERR_FILENO + 1);
            report[1] = fcntl(made[1], F_DUPFD_CLOEXEC, STDERR_FILENO + 1);
            close(made[0]);
            close(made[1]);
            if (report[0] < 0 || report[1] < 0) stage = PLI_SPAWN_STAGE_REPORT_PIPE;
        }
    }
    if (stage != PLI_SPAWN_STAGE_NONE) {
        int error = errno;
        if (report[0] >= 0) close(report[0]);
        if (report[1] >= 0) close(report[1]);
        close(slave);
        close(master);
        return failed(stage, error);
    }

    struct sigaction defaults;
    memset(&defaults, 0, sizeof defaults);
    defaults.sa_handler = SIG_DFL;
    sigemptyset(&defaults.sa_mask);
    sigset_t unblocked;
    sigemptyset(&unblocked);
    int highest = highest_descriptor();

    pid_t pid = fork();
    if (pid == 0) {
        run_child(slave, report[1], highest, &defaults, &unblocked, path, argv, envp, directory);
    }
    int fork_error = errno;
    close(report[1]);
    close(slave);
    if (pid < 0) {
        close(report[0]);
        close(master);
        return failed(PLI_SPAWN_STAGE_FORK, fork_error);
    }

    int message[2] = {0, 0};
    size_t received = 0;
    int read_error = 0;
    while (received < sizeof message) {
        ssize_t count = read(report[0], (char *)message + received, sizeof message - received);
        if (count > 0) {
            received += (size_t)count;
        } else if (count == 0) {
            break;
        } else if (errno != EINTR) {
            read_error = errno;
            break;
        }
    }
    close(report[0]);
    if (received == sizeof message) {
        reap(pid);
        close(master);
        return failed(message[0], message[1]);
    }
    if (received != 0 || read_error != 0) {
        kill(pid, SIGKILL);
        reap(pid);
        close(master);
        return failed(PLI_SPAWN_STAGE_REPORT, read_error != 0 ? read_error : EIO);
    }

    int flags = fcntl(master, F_GETFL);
    if (flags < 0 || fcntl(master, F_SETFL, flags | O_NONBLOCK) < 0) {
        int error = errno;
        kill(pid, SIGKILL);
        reap(pid);
        close(master);
        return failed(PLI_SPAWN_STAGE_NONBLOCKING, error);
    }
    pli_spawn_result result = {master, pid, PLI_SPAWN_STAGE_NONE, 0};
    return result;
}
