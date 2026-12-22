#include "my_application.h"

#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// media_kit dlopens libmpv.so.2 by name. The bundled copy lives in
// lib/ next to this binary, which the dynamic loader only searches
// when LD_LIBRARY_PATH points there. Launching the ELF directly
// (mon_campus.bin, file manager, desktop icon) therefore broke ALL
// music while the wrapper script worked. Fix inside the binary
// itself: re-exec once with LD_LIBRARY_PATH set, so every launch
// path behaves identically.
static void ensure_bundled_libmpv(int argc, char** argv) {
  if (getenv("MON_CAMPUS_LIBMPV_READY") != nullptr) return;
  char exe[PATH_MAX];
  ssize_t len = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
  if (len <= 0) return;
  exe[len] = '\0';
  char* slash = strrchr(exe, '/');
  if (slash == nullptr) return;
  *slash = '\0';
  char libdir[PATH_MAX];
  snprintf(libdir, sizeof(libdir), "%s/lib", exe);
  const char* old = getenv("LD_LIBRARY_PATH");
  char combined[PATH_MAX * 2];
  if (old != nullptr && old[0] != '\0') {
    snprintf(combined, sizeof(combined), "%s:%s", libdir, old);
  } else {
    snprintf(combined, sizeof(combined), "%s", libdir);
  }
  setenv("LD_LIBRARY_PATH", combined, 1);
  if (getenv("XDG_CACHE_HOME") == nullptr) {
    const char* home = getenv("HOME");
    if (home != nullptr) {
      char cache[PATH_MAX];
      snprintf(cache, sizeof(cache), "%s/.cache/mon-campus", home);
      setenv("XDG_CACHE_HOME", cache, 1);
    }
  }
  setenv("MON_CAMPUS_LIBMPV_READY", "1", 1);
  char self[PATH_MAX];
  snprintf(self, sizeof(self), "%s/%s", exe, slash + 1);
  execv(self, argv);
  // exec failed: fall through and run anyway (system libmpv may exist).
}

int main(int argc, char** argv) {
  ensure_bundled_libmpv(argc, argv);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
