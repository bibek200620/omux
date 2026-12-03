#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

enum { ATTACH = 1, INPUT, RESIZE, STOP };
enum { HISTORY_LIMIT = 1024 * 1024, RESIZE_LIMIT = 4096 };
// The high bit distinguishes a reply with geometry from the original byte count.
#define GEOMETRY_REPLY UINT32_C(0x80000000)

typedef struct {
    uint32_t offset;
    uint16_t columns, rows;
} ReplayResize;

typedef struct {
    uint64_t offset;
    struct winsize window;
} Resize;

typedef struct {
    uint32_t bytes, count;
    ReplayResize sizes[RESIZE_LIMIT];
} ReplayHeader;

_Static_assert(sizeof(ReplayResize) == 8, "replay resize records must be eight bytes");

static size_t prepare_replay(ReplayHeader *header, uint64_t start, uint64_t end,
                             const Resize sizes[], uint64_t next, int geometry) {
    header->bytes = (uint32_t)(end - start);
    if (!geometry) return sizeof(header->bytes);
    header->bytes |= GEOMETRY_REPLY;
    header->count = 0;
    uint64_t index = next > RESIZE_LIMIT ? next - RESIZE_LIMIT : 0;
    // Include the size in effect at the start of the retained bytes.
    while (index + 1 < next && sizes[(index + 1) % RESIZE_LIMIT].offset <= start) index++;
    for (; index < next; index++) {
        Resize size = sizes[index % RESIZE_LIMIT];
        header->sizes[header->count++] = (ReplayResize){
            .offset = size.offset > start ? (uint32_t)(size.offset - start) : 0,
            .columns = size.window.ws_col, .rows = size.window.ws_row
        };
    }
    return sizeof(header->bytes) + sizeof(header->count) + header->count * sizeof(ReplayResize);
}

typedef struct {
    uint32_t kind;
    uint32_t size;
    uint64_t client;
    struct winsize window;
    unsigned char bytes[480];
} Message;

_Static_assert(sizeof(Message) <= _POSIX_PIPE_BUF, "messages must fit in one pipe write");

static int joined(char path[PATH_MAX], const char *directory, const char *name) {
    return snprintf(path, PATH_MAX, "%s/%s", directory, name) < PATH_MAX;
}

static int response_path(char path[PATH_MAX], const char *directory, uint64_t client) {
    char name[32];
    snprintf(name, sizeof(name), "view-%016llx", (unsigned long long)client);
    return joined(path, directory, name);
}

static int fifo_open(const char *path, int mode) {
    int fd = open(path, mode | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;
    struct stat info;
    if (fstat(fd, &info) == 0 && S_ISFIFO(info.st_mode) && info.st_uid == getuid()) return fd;
    close(fd);
    return -1;
}

static int write_all(int fd, const void *data, size_t count) {
    const unsigned char *bytes = data;
    while (count) {
        ssize_t written = write(fd, bytes, count);
        if (written < 0 && errno == EINTR) continue;
        if (written <= 0) return -1;
        bytes += written;
        count -= (size_t)written;
    }
    return 0;
}

static int control_message(int fd, const Message *message) {
    struct pollfd writer = { .fd = fd, .events = POLLOUT };
    if (poll(&writer, 1, 1500) <= 0 || !(writer.revents & POLLOUT)) return -1;
    return write(fd, message, sizeof(*message)) == sizeof(*message) ? 0 : -1;
}

static int control_open(const char *directory) {
    char path[PATH_MAX];
    if (!joined(path, directory, "control")) return -1;
    return fifo_open(path, O_WRONLY);
}

static void publish_pid(const char *directory, pid_t shell) {
    char path[PATH_MAX];
    if (!joined(path, directory, "shell-pid")) return;
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return;
    dprintf(fd, "%d\n", shell);
    close(fd);
}

static int serve(const char *directory, char *const command[], struct winsize window) {
    char control_path[PATH_MAX], pid_path[PATH_MAX];
    if (!joined(control_path, directory, "control") || !joined(pid_path, directory, "shell-pid")) return 1;

    unsigned char *history = malloc(HISTORY_LIMIT);
    if (!history) return 1;
    int master;
    pid_t shell = forkpty(&master, NULL, NULL, &window);
    if (shell == 0) {
        signal(SIGPIPE, SIG_DFL);
        execv(command[0], command);
        _exit(127);
    }
    if (shell < 0) { free(history); return 1; }
    fcntl(master, F_SETFL, O_NONBLOCK);

    publish_pid(directory, shell);
    if (mkfifo(control_path, 0600) != 0) {
        close(master);
        kill(shell, SIGHUP);
        waitpid(shell, NULL, 0);
        free(history);
        return 1;
    }
    int control = fifo_open(control_path, O_RDWR);
    int viewer = -1;
    int viewer_attached = 0;
    uint64_t viewer_id = 0;
    uint64_t end = 0, sent = 0;
    ReplayHeader replay;
    Resize sizes[RESIZE_LIMIT] = {{ .offset = 0, .window = window }};
    uint64_t next_size = 1;
    size_t replay_length = 0;
    size_t replay_header = 0;
    int running = control >= 0;
    int shell_open = 1;
    Message message;
    size_t received = 0;
    unsigned char input[65536];
    size_t queued = 0;

    while (running) {
        int waiting_output = viewer >= 0 && (sent < end || replay_header < replay_length);
        // A command can exit before the app attaches. Keep its diagnostics
        // available until the first viewer arrives or the poll timeout expires.
        if (!shell_open && !waiting_output && viewer_attached) break;
        struct pollfd fds[] = {
            { .fd = shell_open ? master : -1, .events = POLLIN | (queued ? POLLOUT : 0) },
            { .fd = control, .events = POLLIN },
            { .fd = viewer, .events = waiting_output ? POLLOUT : 0 }
        };
        int ready = poll(fds, 3, shell_open ? -1 : 1000);
        if (ready < 0 && errno == EINTR) continue;
        if (ready <= 0) break;

        if (fds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
            unsigned char chunk[8192];
            ssize_t count = read(master, chunk, sizeof(chunk));
            if (count > 0) {
                for (ssize_t i = 0; i < count; i++) history[(end + (uint64_t)i) % HISTORY_LIMIT] = chunk[i];
                end += (uint64_t)count;
            } else if (count == 0 || (errno != EINTR && errno != EAGAIN)) {
                shell_open = 0;
            }
        }
        if (queued && (fds[0].revents & POLLOUT)) {
            ssize_t written = write(master, input, queued);
            if (written > 0) {
                queued -= (size_t)written;
                memmove(input, input + written, queued);
            }
        }

        if (viewer >= 0 && (fds[2].revents & (POLLERR | POLLHUP) || end - sent > HISTORY_LIMIT)) {
            close(viewer);
            viewer = -1;
        }
        if (viewer >= 0 && (fds[2].revents & POLLOUT)) {
            const void *data;
            size_t count;
            if (replay_header < replay_length) {
                data = (const unsigned char *)&replay + replay_header;
                count = replay_length - replay_header;
            } else {
                size_t offset = (size_t)(sent % HISTORY_LIMIT);
                count = HISTORY_LIMIT - offset;
                if (end - sent < count) count = (size_t)(end - sent);
                data = history + offset;
            }
            ssize_t written = count ? write(viewer, data, count) : 0;
            if (written > 0) {
                if (replay_header < replay_length) replay_header += (size_t)written;
                else sent += (size_t)written;
            } else if (written < 0 && errno != EAGAIN && errno != EINTR) {
                close(viewer);
                viewer = -1;
            }
        }

        if (fds[1].revents & POLLIN) {
            ssize_t count = read(control, (unsigned char *)&message + received, sizeof(message) - received);
            if (count <= 0) continue;
            received += (size_t)count;
            if (received != sizeof(message)) continue;
            received = 0;
            switch (message.kind) {
                case ATTACH: {
                    char path[PATH_MAX];
                    if (!response_path(path, directory, message.client)) break;
                    int next = fifo_open(path, O_WRONLY);
                    if (next < 0) break;
                    if (viewer >= 0) close(viewer);
                    viewer = next;
                    viewer_id = message.client;
                    sent = end > HISTORY_LIMIT ? end - HISTORY_LIMIT : 0;
                    int geometry = message.size == GEOMETRY_REPLY;
                    if (geometry && !viewer_attached) {
                        // The first viewer must answer live startup queries.
                        replay.bytes = GEOMETRY_REPLY;
                        replay.count = 0;
                        replay_length = sizeof(replay.bytes) + sizeof(replay.count);
                    } else {
                        replay_length = prepare_replay(&replay, sent, end, sizes, next_size, geometry);
                    }
                    viewer_attached = 1;
                    replay_header = 0;
                    break;
                }
                case INPUT:
                    if (viewer >= 0 && viewer_id == message.client && message.size <= sizeof(message.bytes) && shell_open) {
                        if (message.size <= sizeof(input) - queued) {
                            memcpy(input + queued, message.bytes, message.size);
                            queued += message.size;
                        } else {
                            close(viewer);
                            viewer = -1;
                        }
                    }
                    break;
                case RESIZE:
                    if (viewer >= 0 && viewer_id == message.client && shell_open) {
                        if (ioctl(master, TIOCSWINSZ, &message.window) == 0 &&
                            (window.ws_col != message.window.ws_col || window.ws_row != message.window.ws_row)) {
                            uint64_t last = next_size - 1;
                            if (sizes[last % RESIZE_LIMIT].offset != end) last = next_size++;
                            sizes[last % RESIZE_LIMIT] = (Resize){ .offset = end, .window = message.window };
                            window = message.window;
                        }
                        if (message.size) {
                            pid_t foreground = tcgetpgrp(master);
                            if (foreground > 0) kill(-foreground, SIGWINCH);
                        }
                    }
                    break;
                case STOP:
                    running = 0;
                    break;
            }
        }
    }
    unlink(control_path);
    unlink(pid_path);
    if (viewer >= 0) close(viewer);
    if (control >= 0) close(control);
    close(master);
    kill(shell, SIGHUP);
    waitpid(shell, NULL, WNOHANG);
    free(history);
    return 0;
}

static int open_or_start(const char *directory, char *const command[], struct winsize window) {
    char lock_path[PATH_MAX], control_path[PATH_MAX];
    if (!joined(lock_path, directory, "startup") || !joined(control_path, directory, "control")) return -1;
    int lock = open(lock_path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (lock < 0) return -1;
    if (flock(lock, LOCK_EX) != 0) { close(lock); return -1; }
    int control = control_open(directory);
    if (control < 0) {
        unlink(control_path);
        pid_t host = fork();
        if (host == 0) {
            close(lock);
            if (setsid() < 0) _exit(1);
            int null = open("/dev/null", O_RDWR);
            if (null < 0) _exit(1);
            for (int fd = 0; fd < 3; fd++) dup2(null, fd);
            if (null > 2) close(null);
            _exit(serve(directory, command, window));
        }
        if (host > 0) {
            for (int attempt = 0; attempt < 100 && control < 0; attempt++) {
                usleep(10000);
                control = control_open(directory);
            }
        }
    }
    close(lock);
    return control;
}

static int read_exact(int fd, void *buffer, size_t size) {
    unsigned char *bytes = buffer;
    while (size) {
        struct pollfd reader = { .fd = fd, .events = POLLIN };
        if (poll(&reader, 1, 4000) <= 0) return -1;
        ssize_t count = read(fd, bytes, size);
        if (count < 0 && (errno == EINTR || errno == EAGAIN)) continue;
        if (count <= 0) return -1;
        bytes += count;
        size -= (size_t)count;
    }
    return 0;
}

// Restore terminal drawing without replaying clipboard access or desktop notifications.
static int restore_screen(int reply, uint32_t replay, ReplayResize sizes[], uint32_t count, int framed) {
    unsigned char *bytes = malloc(replay ? replay : 1);
    if (!bytes) return -1;
    int result = read_exact(reply, bytes, replay);
    if (result == 0) {
        uint32_t size = 0;
        size_t out = 0, i = 0;
        while (i < replay) {
            while (size < count && sizes[size].offset <= i) sizes[size++].offset = (uint32_t)out;
            size_t osc = i;
            if (bytes[i] == 0x1b && i + 1 < replay && bytes[i + 1] == ']') osc += 2;
            else if (bytes[i] == 0x9d) osc++;
            if (osc != i && ((replay - osc >= 3 && memcmp(bytes + osc, "52;", 3) == 0) ||
                             (replay - osc >= 4 && memcmp(bytes + osc, "777;", 4) == 0))) {
                i = osc;
                while (i < replay) {
                    unsigned char next = bytes[i++];
                    if (next == 0x07 || next == 0x9c) break;
                    if (next == 0x1b && i < replay && bytes[i] == 0x5c) { i++; break; }
                }
            } else {
                bytes[out++] = bytes[i++];
            }
        }
        while (size < count) sizes[size++].offset = (uint32_t)out;
        if (framed) {
            uint32_t header[] = { (uint32_t)out, count };
            if (write_all(STDOUT_FILENO, header, sizeof(header)) != 0 ||
                write_all(STDOUT_FILENO, sizes, count * sizeof(ReplayResize)) != 0) result = -1;
        }
        if (result == 0) result = write_all(STDOUT_FILENO, bytes, out);
    }
    free(bytes);
    return result;
}

static int attach(const char *directory, char *const command[], int framed) {
    struct winsize window = { .ws_row = 24, .ws_col = 80 };
    ioctl(STDIN_FILENO, TIOCGWINSZ, &window);
    int control = open_or_start(directory, command, window);
    if (control < 0) return 1;

    uint64_t client;
    arc4random_buf(&client, sizeof(client));
    char reply_path[PATH_MAX];
    if (!response_path(reply_path, directory, client) || mkfifo(reply_path, 0600) != 0) {
        close(control);
        return 1;
    }
    int reply = fifo_open(reply_path, O_RDONLY);
    int gate = reply < 0 ? -1 : fifo_open(reply_path, O_WRONLY);
    Message message = { .kind = ATTACH, .client = client, .size = framed ? GEOMETRY_REPLY : 0 };
    struct termios settings;
    if (tcgetattr(STDIN_FILENO, &settings) == 0) {
        cfmakeraw(&settings);
        tcsetattr(STDIN_FILENO, TCSANOW, &settings);
    }
    unsigned char output[8192];
    uint32_t replay;
    if (gate < 0 || control_message(control, &message) != 0 ||
        read_exact(reply, &replay, sizeof(replay)) != 0) {
        unlink(reply_path);
        if (reply >= 0) close(reply);
        if (gate >= 0) close(gate);
        close(control);
        return 1;
    }
    close(gate);
    unlink(reply_path);
    uint32_t count = 0;
    ReplayResize sizes[RESIZE_LIMIT];
    if (replay & GEOMETRY_REPLY) {
        replay &= ~GEOMETRY_REPLY;
        if (!framed || read_exact(reply, &count, sizeof(count)) != 0 || count > RESIZE_LIMIT ||
            read_exact(reply, sizes, count * sizeof(ReplayResize)) != 0) {
            close(reply); close(control); return 1;
        }
    }
    if (replay > HISTORY_LIMIT ||
        ((replay || framed) && restore_screen(reply, replay, sizes, count, framed) != 0)) {
        close(reply); close(control); return 1;
    }
    if (replay && !framed) tcflush(STDIN_FILENO, TCIFLUSH);
    ioctl(STDIN_FILENO, TIOCGWINSZ, &window);
    message = (Message){ .kind = RESIZE, .client = client, .window = window, .size = 1 };
    control_message(control, &message);

    while (1) {
        struct pollfd fds[] = {
            { .fd = STDIN_FILENO, .events = POLLIN },
            { .fd = reply, .events = POLLIN }
        };
        int ready = poll(fds, 2, 150);
        if (ready < 0 && errno == EINTR) continue;
        if (ready < 0) break;
        struct winsize updated;
        if (ioctl(STDIN_FILENO, TIOCGWINSZ, &updated) == 0 && memcmp(&updated, &window, sizeof(window)) != 0) {
            window = updated;
            message = (Message){ .kind = RESIZE, .client = client, .window = window };
            if (control_message(control, &message) != 0) break;
        }
        // macOS can miss the FIFO hangup when the last writer closes before
        // the first poll. A nonblocking read on timeout still observes EOF.
        if (ready == 0 || (fds[1].revents & (POLLIN | POLLHUP | POLLERR))) {
            ssize_t count = read(reply, output, sizeof(output));
            if (count == 0) break;
            if (count < 0 && errno != EAGAIN && errno != EINTR) break;
            if (count > 0 && write_all(STDOUT_FILENO, output, (size_t)count) != 0) break;
        }
        if (fds[0].revents & (POLLIN | POLLHUP | POLLERR)) {
            message = (Message){ .kind = INPUT, .client = client };
            ssize_t count = read(STDIN_FILENO, message.bytes, sizeof(message.bytes));
            if (count <= 0) break;
            message.size = (uint32_t)count;
            if (control_message(control, &message) != 0) break;
        }
    }
    close(reply);
    close(control);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    signal(SIGPIPE, SIG_IGN);
    umask(077);
    const char *directory = argv[2];
    int is_attach = strcmp(argv[1], "attach") == 0 && argc == 4;
    int framed = strcmp(argv[1], "launch-replay") == 0;
    int is_launch = (framed || strcmp(argv[1], "launch") == 0) && argc >= 4 && argv[3][0] == '/';
    if (is_attach || is_launch) mkdir(directory, 0700);
    struct stat info;
    if (lstat(directory, &info) != 0 || !S_ISDIR(info.st_mode) ||
        info.st_uid != getuid() || (info.st_mode & 0077)) return 1;
    if (is_attach) {
        char *command[] = {argv[3], "-l", NULL};
        return attach(directory, command, 0);
    }
    if (is_launch) return attach(directory, &argv[3], framed);
    if (strcmp(argv[1], "stop") == 0 && argc == 3) {
        int control = control_open(directory);
        if (control < 0) return 0;
        Message stop = { .kind = STOP };
        int result = control_message(control, &stop);
        close(control);
        return result != 0;
    }
    return 2;
}
