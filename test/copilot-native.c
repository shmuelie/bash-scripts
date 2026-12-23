#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(void) {
    char line[64];
    const char *wt = getenv("WT_SESSION");
    const char *mux = getenv("COPILOT_MULTIPLEXER");
    printf("MOCK_READY pid=%ld pgid=%ld foreground=%ld wrapper=%ld wt=%s mux=%s\n",
           (long)getpid(), (long)getpgrp(), (long)tcgetpgrp(STDIN_FILENO), (long)getppid(),
           wt ? wt : "", mux ? mux : "");
    fflush(stdout);
    if (!fgets(line, sizeof(line), stdin)) return 9;
    const char *status = getenv("MOCK_EXIT");
    return status ? atoi(status) : 0;
}
