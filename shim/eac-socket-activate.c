/* Does what systemd's easyanticheat_eos.socket does: listens on the abstract socket
 * @easyanticheat_eos and, when a game connects, starts the Easy Anti-Cheat service with the
 * socket as fd 3 (LISTEN_FDS=1). Run by runit; when the service exits, runit starts this again.
 * Source: https://github.com/crafer32/easyanticheat-voidlinux
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

int main(int argc, char **argv) {
    static const char name[] = "easyanticheat_eos";
    if (argc < 2) {
        fprintf(stderr, "usage: %s /path/to/service [args]\n", argv[0]);
        return 2;
    }
    int s = socket(AF_UNIX, SOCK_SEQPACKET, 0);
    if (s < 0) { perror("socket"); return 1; }
    struct sockaddr_un addr = {.sun_family = AF_UNIX};
    memcpy(addr.sun_path + 1, name, sizeof name - 1);           /* leading 0 = abstract */
    socklen_t len = offsetof(struct sockaddr_un, sun_path) + 1 + sizeof name - 1;
    if (bind(s, (struct sockaddr *)&addr, len) < 0) { perror("bind @easyanticheat_eos"); return 1; }
    if (listen(s, SOMAXCONN) < 0) { perror("listen"); return 1; }
    if (s != 3) {
        if (dup2(s, 3) < 0) { perror("dup2"); return 1; }
        close(s);
    }
    fcntl(3, F_SETFL, fcntl(3, F_GETFL) | O_NONBLOCK);          /* NonBlocking=yes */
    struct pollfd p = {.fd = 3, .events = POLLIN};
    while (poll(&p, 1, -1) < 0)                                 /* wait for a game */
        if (errno != EINTR) { perror("poll"); return 1; }
    char pid[16];
    snprintf(pid, sizeof pid, "%d", (int)getpid());
    setenv("LISTEN_FDS", "1", 1);
    setenv("LISTEN_PID", pid, 1);
    setenv("LISTEN_FDNAMES", "easyanticheat_eos.socket", 1);
    setenv("EAC_MODE_SERVICE", "1", 1);
    execv(argv[1], argv + 1);
    perror("execv");
    return 1;
}
