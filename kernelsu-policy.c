/* KernelSU 3.3.2 UAPI v7. Run as root; drops to the manager UID for ioctls. */
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <unistd.h>

struct root_profile {
  int32_t uid, gid;
  uint32_t groups_count;
  int32_t groups[32];
  struct { uint64_t effective, permitted, inheritable; } capabilities;
  char domain[64];
  int32_t namespaces;
  uint64_t flags;
};
struct app_profile {
  uint32_t version;
  char key[256];
  int32_t uid;
  bool allow;
  union {
    struct { bool use_default; char name[256]; struct root_profile profile; } root;
    struct { bool use_default; bool umount; } nonroot;
  };
};
struct info { uint32_t version, flags, features, uapi; };
struct allowlist { uint16_t count, total; uint32_t uids[65535]; };

static int fail(const char *message) { perror(message); return 1; }
static int number(const char *s, unsigned long *value) {
  char *end;
  errno = 0;
  *value = strtoul(s, &end, 10);
  return errno || !*s || *end || *value > INT32_MAX;
}
int main(int argc, char **argv) {
  unsigned long manager, uid;
  if (argc < 3 || number(argv[1], &manager) || manager < 10000) return 2;
  if (setgid((gid_t)manager) || setuid((uid_t)manager)) return fail("setuid");
  int fd = -1;
  syscall(SYS_reboot, 0xdeadbeef, 0xcafebabe, 0, &fd);
  if (fd < 0) return fail("KernelSU driver");
  struct info info = {0};
  if (ioctl(fd, _IOR('K', 2, struct info), &info)) return fail("KernelSU info");
  if (info.uapi != 7) { fprintf(stderr, "Unsupported KernelSU UAPI %u\n", info.uapi); return 1; }
  if (!strcmp(argv[2], "list") && argc == 3) {
    struct allowlist list = {.count = UINT16_MAX};
    if (ioctl(fd, _IOC(_IOC_READ | _IOC_WRITE, 'K', 6, 4), &list)) return fail("list");
    if (list.count != list.total) { fprintf(stderr, "Incomplete allowlist\n"); return 1; }
    for (unsigned i = 0; i < list.count; i++) {
      struct app_profile p = {.uid = (int32_t)list.uids[i]};
      if (ioctl(fd, _IOC(_IOC_READ | _IOC_WRITE, 'K', 11, 0), &p)) return fail("get profile");
      if (p.version != 4 || !memchr(p.key, 0, sizeof(p.key))) { fprintf(stderr, "Unsupported profile\n"); return 1; }
      if (p.allow) printf("%s %d\n", p.key, p.uid);
    }
    return 0;
  }
  if (argc != 5 || number(argv[3], &uid) || strlen(argv[4]) >= 256 || !*argv[4]) return 2;
  if (strcmp(argv[2], "grant") && strcmp(argv[2], "revoke")) return 2;
  struct app_profile p = {.uid = (int32_t)uid};
  int found = ioctl(fd, _IOC(_IOC_READ | _IOC_WRITE, 'K', 11, 0), &p) == 0;
  if (!found && errno != ENOENT) return fail("get profile");
  if (found && (p.version != 4 || !memchr(p.key, 0, sizeof(p.key)) || strcmp(p.key, argv[4]))) {
    fprintf(stderr, "Profile identity or version mismatch\n"); return 1;
  }
  bool grant = !strcmp(argv[2], "grant");
  if (found && p.allow == grant) return 0;
  memset(&p, 0, sizeof(p));
  p.version = 4;
  p.uid = (int32_t)uid;
  strcpy(p.key, argv[4]);
  p.allow = grant;
  if (grant) {
    p.root.use_default = true;
    strcpy(p.root.profile.domain, "u:r:ksu:s0");
  } else {
    p.nonroot.use_default = true;
  }
  if (ioctl(fd, _IOC(_IOC_WRITE, 'K', 12, 0), &p)) return fail("set profile");
  return 0;
}
