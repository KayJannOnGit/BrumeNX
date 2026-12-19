// The menu's own folder on the SD card: sdmc:/brume for Brume, sdmc:/halcyon for Halcyon. Halcyon sets it first thing in
// its onBoot, so the shared engine (the sounds, the emulators' detection, the launch's files) never reads or writes the
// other menu's folder: the two menus are separate products, each installed alone (Yass, 2026-12-01).
#pragma once
#include <cstdio>

namespace brume {
    inline char g_root[32] = "sdmc:/brume";
    inline const char *Root() { return g_root; }
    // "<root>/<rest>", in one of 8 rotating buffers (a few can be alive at once; no TLS in the menu)
    inline const char *RootFile(const char *rest) {
        static char buf[8][112];
        static unsigned n = 0;
        char *b = buf[__atomic_fetch_add(&n, 1u, __ATOMIC_RELAXED) & 7];
        snprintf(b, sizeof buf[0], "%s/%s", g_root, rest);
        return b;
    }
}
