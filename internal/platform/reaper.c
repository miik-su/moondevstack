#define _GNU_SOURCE
#include <moonbit.h>

#ifdef __linux__
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;
static volatile sig_atomic_t stop_requested;

static void request_stop(int signo) {
  (void)signo;
  stop_requested = 1;
}

MOONBIT_FFI_EXPORT int32_t moondev_linux_reaper_available(void) {
  return 1;
}

MOONBIT_FFI_EXPORT int32_t moondev_reaper_prepare(void) {
  struct sigaction stop = { .sa_handler = request_stop };
  struct sigaction normal = { .sa_handler = SIG_DFL };
  sigemptyset(&stop.sa_mask);
  sigemptyset(&normal.sa_mask);
  if (sigaction(SIGTERM, &stop, NULL) || sigaction(SIGINT, &stop, NULL) ||
      sigaction(SIGCHLD, &normal, NULL) || setsid() < 0 ||
      prctl(PR_SET_CHILD_SUBREAPER, 1L, 0L, 0L, 0L) < 0)
    return 0;
  FILE *children = fopen("/proc/thread-self/children", "re");
  if (!children) return 0;
  fclose(children);
  return 1;
}

MOONBIT_FFI_EXPORT int32_t moondev_reaper_stopping(void) {
  struct pollfd control = { .fd = STDIN_FILENO, .events = POLLIN };
  return stop_requested ||
    (poll(&control, 1, 0) > 0 && control.revents != 0);
}

MOONBIT_FFI_EXPORT int32_t moondev_reaper_spawn(moonbit_bytes_t image, moonbit_bytes_t packed, int32_t len) {
  if (len < 2 || packed[0] == 0 || packed[len - 1] != 0) return -EINVAL;
  size_t count = 0;
  for (int32_t i = 0; i < len; ++i) if (packed[i] == 0) ++count;
  char **args = calloc(count + 1, sizeof(*args));
  if (!args) return -ENOMEM;
  args[0] = (char *)packed;
  for (int32_t i = 0, index = 1; i + 1 < len; ++i)
    if (packed[i] == 0) args[index++] = (char *)packed + i + 1;

  posix_spawn_file_actions_t files;
  int err = posix_spawn_file_actions_init(&files);
  pid_t child = 0;
  if (!err) {
    err = posix_spawn_file_actions_addopen(&files, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    if (!err) {
      posix_spawnattr_t attr;
      err = posix_spawnattr_init(&attr);
      if (!err) {
        sigset_t normal, mask;
        sigemptyset(&normal);
        sigaddset(&normal, SIGINT);
        sigaddset(&normal, SIGTERM);
        sigaddset(&normal, SIGCHLD);
        sigaddset(&normal, SIGPIPE);
        sigemptyset(&mask);
        err = posix_spawnattr_setsigdefault(&attr, &normal);
        if (!err) err = posix_spawnattr_setsigmask(&attr, &mask);
        if (!err) err = posix_spawnattr_setflags(&attr, POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK);
        if (!err) err = posix_spawn(&child, (const char *)image, &files, &attr, args, environ);
        posix_spawnattr_destroy(&attr);
      }
    }
    posix_spawn_file_actions_destroy(&files);
  }
  free(args);
  if (err == ENOENT || err == ENOTDIR || err == EACCES) return 0;
  return err ? -err : child;
}

MOONBIT_FFI_EXPORT int32_t moondev_reaper_announce(moonbit_bytes_t marker) {
  int fd = open((const char *)marker, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
  if (fd < 0) return 0;
  close(fd);
  return 1;
}

/* Only the worker waits on its children. An unreaped child reserves its PID. */
MOONBIT_FFI_EXPORT int32_t moondev_reaper_poll_root(int32_t root) {
  for (int i = 0; i < 128; ++i) {
    int status;
    pid_t pid = waitpid(-1, &status, WNOHANG | __WALL);
    if (pid == root)
      return WIFEXITED(status) ? WEXITSTATUS(status) : -WTERMSIG(status);
    if (pid == 0) return 256;
    if (pid < 0 && errno != EINTR) return 125;
  }
  return 256;
}

MOONBIT_FFI_EXPORT void moondev_reaper_stop_root(int32_t root, int32_t force) {
  kill(root, force ? SIGKILL : SIGTERM);
}

/* Return 0 only when the kernel confirms that no child remains. A scan can
 * miss an exiting sibling, so keep waiting and scanning until ECHILD. */
MOONBIT_FFI_EXPORT int32_t moondev_reaper_sweep(void) {
  for (int i = 0; i < 128; ++i) {
    pid_t pid = waitpid(-1, NULL, WNOHANG | __WALL);
    if (pid == 0) break;
    if (pid < 0 && errno != EINTR) return errno == ECHILD ? 0 : -1;
  }
  FILE *children = fopen("/proc/thread-self/children", "re");
  if (!children) return -1;
  int pid;
  while (fscanf(children, "%d", &pid) == 1) {
    siginfo_t info = {0};
    /* Verify ownership immediately before signaling. No concurrent waiter can
     * recycle this PID between waitid(WNOWAIT) and kill(). */
    if (pid > 0 && waitid(P_PID, (id_t)pid, &info, WEXITED | WNOHANG | WNOWAIT | __WALL) == 0 &&
        info.si_pid == 0)
      kill((pid_t)pid, SIGKILL);
  }
  int failed = ferror(children);
  fclose(children);
  return failed ? -1 : 1;
}

MOONBIT_FFI_EXPORT void moondev_reaper_tick(void) {
  struct timespec tick = { .tv_nsec = 20 * 1000 * 1000 };
  while (nanosleep(&tick, &tick) && errno == EINTR) {}
}

MOONBIT_FFI_EXPORT void moondev_reaper_exit_signal(int32_t signo) {
  signal(signo, SIG_DFL);
  sigset_t mask;
  sigemptyset(&mask);
  sigaddset(&mask, signo);
  sigprocmask(SIG_UNBLOCK, &mask, NULL);
  raise(signo);
}
#else
MOONBIT_FFI_EXPORT int32_t moondev_linux_reaper_available(void) { return 0; }
MOONBIT_FFI_EXPORT int32_t moondev_reaper_prepare(void) { return 0; }
MOONBIT_FFI_EXPORT int32_t moondev_reaper_stopping(void) { return 1; }
MOONBIT_FFI_EXPORT int32_t moondev_reaper_spawn(moonbit_bytes_t image, moonbit_bytes_t packed, int32_t len) {
  (void)image;
  (void)packed;
  (void)len;
  return -1;
}
MOONBIT_FFI_EXPORT int32_t moondev_reaper_announce(moonbit_bytes_t marker) {
  (void)marker;
  return 0;
}
MOONBIT_FFI_EXPORT int32_t moondev_reaper_poll_root(int32_t root) { (void)root; return 125; }
MOONBIT_FFI_EXPORT void moondev_reaper_stop_root(int32_t root, int32_t force) {
  (void)root;
  (void)force;
}
MOONBIT_FFI_EXPORT int32_t moondev_reaper_sweep(void) { return 0; }
MOONBIT_FFI_EXPORT void moondev_reaper_tick(void) {}
MOONBIT_FFI_EXPORT void moondev_reaper_exit_signal(int32_t signo) { (void)signo; }
#endif
