/*
 * android_container — run an Android userspace rootfs as an invisible container on
 * OpenHarmony (shared kernel, no hypervisor). No LXC dependency: namespaces + pivot_root.
 *
 *   android_container <rootfs-dir> [-- <init-and-args>]
 *
 * Inside the new namespaces it provides what Android's init expects:
 *   private tmpfs /dev (+ null/zero/random/urandom/console/pts)
 *   binder: binderfs when CONFIG_ANDROID_BINDERFS is on, else legacy 10:122/123/124 nodes
 *   /dev/ashmem, /dev/dri (GPU passthrough), proc, sys
 * docs/ANDROID_CONTAINER.md M1.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sched.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#include <linux/unistd.h>

#define STACK_SZ (1 << 20)

struct ctx {
  const char *rootfs;
  char **argv; /* what to exec after pivot (default /init) */
};

static void logit(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  fputs("[ac] ", stderr);
  vfprintf(stderr, fmt, ap);
  fputs("\n", stderr);
  va_end(ap);
}

static int mount_at(const char *src, const char *target, const char *fstype,
                    unsigned long flags, const char *data) {
  if (mount(src, target, fstype, flags, data) != 0) {
    logit("mount %s -> %s (%s): %s", src, target, fstype, strerror(errno));
    return -1;
  }
  return 0;
}

static void mkdir_at(const char *path) {
  if (mkdir(path, 0755) != 0 && errno != EEXIST)
    logit("mkdir %s: %s", path, strerror(errno));
}

static void touch_node(const char *path) {
  int fd = open(path, O_CREAT | O_WRONLY, 0666);
  if (fd >= 0)
    close(fd);
}

/* bind a host path to a container path (target already absolute inside rootfs) */
static void bind_into(const char *rootfs, const char *host, const char *rel) {
  char to[512];
  snprintf(to, sizeof(to), "%s%s", rootfs, rel);
  if (access(host, F_OK) != 0)
    return;
  struct stat st;
  if (stat(host, &st) == 0 && S_ISDIR(st.st_mode))
    mkdir_at(to);
  else
    touch_node(to);
  mount_at(host, to, NULL, MS_BIND | MS_REC, NULL);
}

static void setup_dev(const char *rootfs) {
  char dev[512], p[512];
  snprintf(dev, sizeof(dev), "%s/dev", rootfs);
  mkdir_at(dev);
  if (mount_at("tmpfs", dev, "tmpfs", MS_NOSUID | MS_STRICTATIME, "mode=755,size=16m") != 0)
    return;

  struct { const char *n; mode_t t; int maj, min; mode_t m; } nodes[] = {
      {"null", S_IFCHR, 1, 3, 0666},   {"zero", S_IFCHR, 1, 5, 0666},
      {"random", S_IFCHR, 1, 8, 0666}, {"urandom", S_IFCHR, 1, 9, 0666},
      {"full", S_IFCHR, 1, 7, 0666},   {"console", S_IFCHR, 5, 1, 0600},
      {"tty", S_IFCHR, 5, 0, 0666},
  };
  for (unsigned i = 0; i < sizeof(nodes) / sizeof(nodes[0]); i++) {
    snprintf(p, sizeof(p), "%s/dev/%s", rootfs, nodes[i].n);
    if (mknod(p, nodes[i].t | nodes[i].m, makedev(nodes[i].maj, nodes[i].min)) != 0 &&
        errno != EEXIST)
      logit("mknod %s: %s", nodes[i].n, strerror(errno));
  }
  snprintf(p, sizeof(p), "%s/dev/pts", rootfs);
  mkdir_at(p);
  mount_at("devpts", p, "devpts", MS_NOSUID | MS_NOEXEC, "gid=5,mode=620,ptmxmode=0666");
  snprintf(p, sizeof(p), "%s/dev/shm", rootfs);
  mkdir_at(p);
  mount_at("tmpfs", p, "tmpfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, "mode=755,size=64m");

  /* binder first: binderfs, else legacy nodes */
  snprintf(p, sizeof(p), "%s/dev/binderfs", rootfs);
  mkdir_at(p);
  if (mount_at("binder", p, "binder", 0, "stats=10000") == 0) {
    const char *names[] = {"binder", "hwbinder", "vndbinder"};
    for (unsigned i = 0; i < 3; i++) {
      char from[600], to[600];
      snprintf(from, sizeof(from), "%s/dev/binderfs/%s", rootfs, names[i]);
      snprintf(to, sizeof(to), "%s/dev/%s", rootfs, names[i]);
      touch_node(to);
      if (mount_at(from, to, NULL, MS_BIND, NULL) != 0)
        logit("bind %s failed", names[i]);
    }
  } else {
    struct { const char *n; int min; } legacy[] = {{"binder", 122}, {"vndbinder", 123},
                                                   {"hwbinder", 124}};
    for (unsigned i = 0; i < 3; i++) {
      snprintf(p, sizeof(p), "%s/dev/%s", rootfs, legacy[i].n);
      touch_node(p);
      if (mount_at("/dev/binder", p, NULL, MS_BIND, NULL) != 0 &&
          mknod(p, S_IFCHR | 0666, makedev(10, legacy[i].min)) != 0 && errno != EEXIST)
        logit("binder node %s: %s", legacy[i].n, strerror(errno));
    }
  }

  bind_into(rootfs, "/dev/ashmem", "/dev/ashmem");
  bind_into(rootfs, "/dev/dri", "/dev/dri");       /* GPU: Waydroid rootfs ships Mesa */
  bind_into(rootfs, "/dev/ion", "/dev/ion");
  bind_into(rootfs, "/dev/hwbinder", "/dev/hwbinder");
}

static int child_main(void *arg) {
  struct ctx *c = arg;
  const char *rootfs = c->rootfs;
  char old[512];

  if (mount_at(NULL, "/", NULL, MS_REC | MS_PRIVATE, NULL) != 0)
    return 1;
  if (mount_at(rootfs, rootfs, NULL, MS_BIND | MS_REC, NULL) != 0)
    return 1;
  snprintf(old, sizeof(old), "%s/.old_root", rootfs);
  mkdir_at(old);

  setup_dev(rootfs);

  if (chdir(rootfs) != 0) {
    logit("chdir rootfs: %s", strerror(errno));
    return 1;
  }
#ifdef __x86_64__
#ifndef __NR_pivot_root
#define __NR_pivot_root 155
#endif
  if (syscall(__NR_pivot_root, ".", ".old_root") != 0) {
    logit("pivot_root: %s", strerror(errno));
    return 1;
  }
#endif
  if (chdir("/") != 0) {
    logit("chdir /: %s", strerror(errno));
    return 1;
  }
  if (umount2("/.old_root", MNT_DETACH) != 0)
    logit("detach old root: %s", strerror(errno));
  rmdir("/.old_root");

  mount_at("proc", "/proc", "proc", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
  mount_at("sysfs", "/sys", "sysfs", MS_NOSUID | MS_NODEV | MS_NOEXEC, NULL);
  if (sethostname("android", 7) != 0)
    logit("sethostname: %s", strerror(errno));

  execv(c->argv[0], c->argv);
  logit("exec %s: %s", c->argv[0], strerror(errno));
  return 127;
}

int main(int argc, char **argv) {
  if (argc < 2) {
    fprintf(stderr, "usage: %s <rootfs-dir> [-- <init args>]\n", argv[0]);
    return 2;
  }
  struct ctx c = {argv[1], (char **)(argc > 3 ? argv + 3 : (char *[]){"/init", NULL})};
  char *stack = malloc(STACK_SZ);
  if (!stack)
    return 1;

  int flags = CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWIPC | CLONE_NEWUTS | CLONE_NEWNET | SIGCHLD;
  pid_t pid = clone(child_main, stack + STACK_SZ, flags, &c);
  if (pid < 0) {
    logit("clone: %s (need CONFIG_NAMESPACES; run as root)", strerror(errno));
    free(stack);
    return 1;
  }
  int status = 0;
  waitpid(pid, &status, 0);
  free(stack);
  if (WIFEXITED(status))
    return WEXITSTATUS(status);
  return 1;
}
