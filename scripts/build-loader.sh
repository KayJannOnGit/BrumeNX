#!/bin/sh
# Brume - rebuild the qlaunch-ext LOADER (atmosphere/contents/0100000000001000/exefs/main) with our changes.
#   wsl -d archlinux -u root -- sh <checkout>/scripts/build-loader.sh
#   sh scripts/build-loader.sh      (macOS: ~/Dev/brume-deps/qlaunch-ext with sources/qlaunch-ext/loader-brumenx.patch
#                                    applied; UNDEF= and OLD_EXPORTS= as below, see docs/DEVELOPPEMENT.md)
# UNDEF: the menus' imports the loader must link in (WSL: sLaunch's sMenu.undef.all). OLD_EXPORTS: the reference list of
# exports when there is no previous loader.elf (e.g. the released loader's, read from its NSO by tools/nso_exports.py).
# Changes (idempotent, applied to qlaunch-ext on top of sLaunch's loader.patch):
#   v42.4 - the loader no longer keeps the « avm » service open for its whole life: it never used it, and avm takes
#           very few sessions, so installers (sphaira) failed at the last step with 2021-0003 (sm: OutOfSessions).
# Safety: the exports of the new loader must include every export of the old one (else the menus would not link),
# and the old loader is kept next to the new one (loader.nso.precedent) - the SD copy is made by hand afterwards.
set -eu
export DEVKITPRO=${DEVKITPRO:-/opt/devkitpro}
if [ "$(uname -s)" = Darwin ]; then
    DEPS=${DEPS:-$HOME/Dev/brume-deps}; JOBS=$(sysctl -n hw.ncpu)
    MAKE=${MAKE:-gmake}   # GNU make 4 (brew install make): macOS's make 3.81 stops on libnx-dlink's Makefile (UTF-8 BOM)
else
    DEPS=${DEPS:-/root}; JOBS=$(nproc)
fi
MAKE=${MAKE:-make}
export QEXT=${QEXT:-$DEPS/qlaunch-ext}
LIBNX=${LIBNX:-$DEPS/libnx-master-install/opt/devkitpro/libnx}
UNDEF=${UNDEF:-$DEPS/slaunch-build/projects/sMenu/build-qext/sMenu.undef.all}
NM=$DEVKITPRO/devkitA64/bin/aarch64-none-elf-nm
OUT=${OUT:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)/builds/loader}   # (next to the checkout)
TMP=$(mktemp -d)
cd "$QEXT/loader"
[ -f "$UNDEF" ] || { echo "ERREUR : $UNDEF manquant" >&2; exit 1; }

# the old one, kept (or, with no previous build here, the reference list OLD_EXPORTS)
if [ -n "${OLD_EXPORTS:-}" ]; then
    [ -f "$OLD_EXPORTS" ] || { echo "ERREUR : $OLD_EXPORTS manquant" >&2; exit 1; }
    LC_ALL=C sort -u "$OLD_EXPORTS" > "$TMP/loader-old.exports"
else
    [ -f loader.elf ] || { echo "ERREUR : pas de loader.elf précédent : donne OLD_EXPORTS=<liste des exports>" >&2; exit 1; }
    "$NM" -D --defined-only loader.elf | awk '{print $NF}' | LC_ALL=C sort -u > "$TMP/loader-old.exports"
fi
[ -f loader.nso ] && cp loader.nso loader.nso.precedent
[ -f loader.npdm ] && cp loader.npdm loader.npdm.precedent

python3 -I - <<'EOF'
import os
p = os.path.join(os.environ['QEXT'], 'loader/src/main.cpp')
s = open(p, encoding='utf-8').read()
a = '    avmInitialize();\n'
b = '    /* Brume v42.4: avm is not kept open (never used here; installers need its few sessions) */\n'
if a in s:
    assert s.count(a) == 1
    s = s.replace(a, b)
e = '    avmExit();\n'
if e in s:
    assert s.count(e) == 1
    s = s.replace(e, '')
open(p, 'w', encoding='utf-8').write(s)
print('main.cpp: avm', 'still there' if 'avmInitialize();' in s else 'removed')

# v2.0 (GitHub #3, #5, #6) - the loader's « the game has the foreground » flag follows the real foreground.
# Before: waking up from sleep in a game called appletRequestToGetForeground() without clearing the flag, so the menu
# came in front but was never drawn (the last frame before the game stayed on screen: the « loading » screen of #5/#6),
# and every HOME / Power press while the flag was wrong went to the wrong place (#3) until something else fixed it.
# Now: the menu coming to the front clears it, the menu going to the back while a game runs (and no applet of ours is
# open) sets it, and the wake-up goes through sys::SetForeground() (which clears it too).
a = '''        case AppletMessage::ChangeIntoForeground:
            if (!g_displayApproved) {'''
b = '''        case AppletMessage::ChangeIntoForeground:
            if (app::g_hasFocus) logging::LogLine("[qlaunch-ext] menu in front: game focus cleared");
            app::g_hasFocus = false;                  /* BrumeNX v2.0: the menu is in front */
            if (!g_displayApproved) {'''
if 'BrumeNX v2.0: the menu is in front' not in s:
    assert s.count(a) == 1, 'ChangeIntoForeground'
    s = s.replace(a, b)
a = '''        case AppletMessage::ChangeIntoBackground:
            break;'''
b = '''        case AppletMessage::ChangeIntoBackground:
            if (app::IsActive() && !la::IsActive() && !app::g_hasFocus) {   /* BrumeNX v2.0: the game went back in front */
                app::g_hasFocus = true;
                logging::LogLine("[qlaunch-ext] menu behind: game focus set");
            }
            break;'''
if 'BrumeNX v2.0: the game went back in front' not in s:
    assert s.count(a) == 1, 'ChangeIntoBackground'
    s = s.replace(a, b)
a = '''        case AppletMessage::FinishedSleepSequence:
            appletRequestToGetForeground();'''
b = '''        case AppletMessage::FinishedSleepSequence:
            sys::SetForeground();                     /* BrumeNX v2.0: also clears the game's focus (the lock screen shows) */'''
if 'BrumeNX v2.0: also clears' not in s:
    assert s.count(a) == 1, 'FinishedSleepSequence'
    s = s.replace(a, b)
# v2.0 (GitHub #3, research 2026-12-14) - the flag is a guess; AM knows. On every focus change, and when HOME is pressed, ask
# AM (ICommonStateGetter 9, GetCurrentFocusState: 1 in focus, 2 out of focus, 3 background) instead of trusting the flag alone:
# a wrong flag left the menu drawing behind the game (its frame waiting forever for a buffer: HOME and Power seemed dead until a
# dock / controller change), or sent HOME to the menu while the game was in front. In focus always wins for the menu; only
# « background » (clearly hidden) gives the game the focus - an overlay on top (out of focus) changes nothing.
a = '''        case AppletMessage::FocusStateChanged:
            break;'''
b = '''        case AppletMessage::FocusStateChanged: {   /* BrumeNX v2.0: AM's own answer */
            const int fs = sys::FocusState();
            logging::LogLine("[qlaunch-ext] focus state %d t=%llu", fs, (unsigned long long)now_ms());
            if (fs == 1 && app::g_hasFocus && !la::IsActive()) {
                app::g_hasFocus = false;
                logging::LogLine("[qlaunch-ext] menu in focus: game focus cleared");
            } else if (fs == 3 && app::IsActive() && !la::IsActive() && !app::g_hasFocus) {
                app::g_hasFocus = true;
                logging::LogLine("[qlaunch-ext] menu in background: game focus set");
            }
            break;
        }'''
if "BrumeNX v2.0: AM's own answer" not in s:
    assert s.count(a) == 1, 'FocusStateChanged'
    s = s.replace(a, b)
a = '''    if (app::IsActive() && app::HasForeground()) {
        if (s_beforeHome)'''
b = '''    /* BrumeNX v2.0: the flag may be wrong - AM says whether the menu is really in front (2 / 3: it is not) */
    const int fs = (app::IsActive() && !app::HasForeground()) ? sys::FocusState() : 0;
    if (fs == 2 || fs == 3)
        logging::LogLine("[qlaunch-ext] home: flag said menu, AM says %d: game in front", fs);
    if (app::IsActive() && (app::HasForeground() || fs == 2 || fs == 3)) {
        if (s_beforeHome)'''
if 'AM says whether the menu is really in front' not in s:
    assert s.count(a) == 1, 'do_home'
    s = s.replace(a, b)
open(p, 'w', encoding='utf-8').write(s)
print('main.cpp: v2.0 focus fix in')
# v2.0 (test of 2026-12-19: « la mise en veille est brusque », « le jeu s'affiche une milliseconde puis le lockscreen ») - Power
# in a game: the screen fades out over the game (backlight, 250 ms) instead of being cut, the menu prepares (onPowerButton:
# it notes the game, the lock screen), then comes to the front behind the dark screen (the wake-up shows the lock screen,
# never a frame of the game), and only then the sleep. A sleep asked during a change of foreground is refused (0x3E880, seen
# in the logs): the menu's foreground is waited for (AM's focus state, 600 ms at most) and the sleep tried again. Safety:
# the backlight is switched on again if the sleep fails, and at every wake-up.
a = """    plugins::PowerAll();
    /* Lets the menu stop presenting before vi and nvservices power down. */
    if (g_booted && s_onPowerButton)
        s_onPowerButton();
    sys::EnterSleep();
}"""
b = """    plugins::PowerAll();
    /* BrumeNX v2.0: in a game, a soft fade, then the menu in front (behind the dark screen) before the sleep */
    const bool game = app::IsActive() && app::HasForeground() && !la::IsActive();
    if (game && R_SUCCEEDED(lblSwitchBacklightOff(250000000ULL))) {
        g_backlightOff = true;
        svcSleepThread(250000000ULL);
    }
    /* Lets the menu stop presenting before vi and nvservices power down. */
    if (g_booted && s_onPowerButton)
        s_onPowerButton();
    if (game && R_SUCCEEDED(sys::SetForeground())) {
        int fs = 0;
        for (int i = 0; i < 30 && (fs = sys::FocusState()) != 1; i++)
            svcSleepThread(20000000ULL);
        logging::LogLine("[qlaunch-ext] sleep: menu in front first (focus %d) t=%llu", fs, (unsigned long long)now_ms());
    }
    Result rc = sys::EnterSleep();
    for (int i = 0; R_FAILED(rc) && game && i < 5; i++) {   /* (refused during the change of foreground: again) */
        svcSleepThread(100000000ULL);
        rc = sys::EnterSleep();
    }
    if (R_FAILED(rc) && g_backlightOff) {                   /* never a dark screen on a console that did not sleep */
        lblSwitchBacklightOn(0);
        g_backlightOff = false;
    }
}"""
if 'BrumeNX v2.0: in a game, a soft fade' not in s:
    assert s.count(a) == 1, 'do_sleep'
    s = s.replace(a, b)
a = "static bool g_homePending = false;\n"
b = "static bool g_homePending = false;\nstatic bool g_backlightOff = false;   /* BrumeNX v2.0: switched off by do_sleep's fade */\n"
if 'g_backlightOff = false;   /* BrumeNX' not in s:
    assert s.count(a) == 1, 'g_homePending'
    s = s.replace(a, b)
a = """        case AppletMessage::FinishedSleepSequence:
            sys::SetForeground();"""
b = """        case AppletMessage::FinishedSleepSequence:
            if (g_backlightOff) {                     /* BrumeNX v2.0: the fade of do_sleep, undone (whatever the system did) */
                lblSwitchBacklightOn(0);
                g_backlightOff = false;
            }
            sys::SetForeground();"""
if 'the fade of do_sleep, undone' not in s:
    assert s.count(a) == 1, 'FinishedSleepSequence backlight'
    s = s.replace(a, b)
open(p, 'w', encoding='utf-8').write(s)
print('main.cpp: v2.0 soft sleep in')
# sys::FocusState (AM's ICommonStateGetter 9, as libnx's own _appletGetCurrentFocusState; 0 = could not ask)
p2 = p.replace('main.cpp', 'sys.cpp'); t = open(p2, encoding='utf-8').read()
if 'int FocusState()' not in t:
    a = '''void EnterSleep()'''
    assert t.count(a) == 1, 'sys.cpp'
    t = t.replace(a, '''int FocusState()   /* BrumeNX v2.0 */
{
    u8 s = 0;
    if (R_FAILED(serviceDispatchOut(appletGetServiceSession_CommonStateGetter(), 9, s)))
        return 0;
    return s;
}

void EnterSleep()''')
    open(p2, 'w', encoding='utf-8').write(t)
p3 = p.replace('main.cpp', 'sys.hpp'); t = open(p3, encoding='utf-8').read()
if 'int FocusState();' not in t:
    assert t.count('void EnterSleep();') == 1, 'sys.hpp'
    t = t.replace('void EnterSleep();', 'void EnterSleep();\nint FocusState();   /* BrumeNX v2.0: 1 in focus, 2 out of focus, 3 background, 0 unknown */')
    open(p3, 'w', encoding='utf-8').write(t)
print('sys: FocusState in')
p2 = p.replace('main.cpp', 'sys.cpp'); t = open(p2, encoding='utf-8').read()
a = """void EnterSleep()
{
    Result rc = appletStartSleepSequence(true);
    logging::LogLine("[sys] sleep sequence rc=0x%X", rc);
}"""
b = """Result EnterSleep()   /* BrumeNX v2.0: returns the result (do_sleep tries again) */
{
    Result rc = appletStartSleepSequence(true);
    logging::LogLine("[sys] sleep sequence rc=0x%X", rc);
    return rc;
}"""
if 'Result EnterSleep()' not in t:
    assert t.count(a) == 1, 'sys.cpp EnterSleep'
    t = t.replace(a, b)
    open(p2, 'w', encoding='utf-8').write(t)
p3 = p.replace('main.cpp', 'sys.hpp'); t = open(p3, encoding='utf-8').read()
if 'Result EnterSleep();' not in t:
    assert t.count('void EnterSleep();') == 1, 'sys.hpp EnterSleep'
    t = t.replace('void EnterSleep();', 'Result EnterSleep();')
    open(p3, 'w', encoding='utf-8').write(t)
print('sys: EnterSleep returns its result')
EOF

rm -f loader.elf loader.nso loader.nsp
"$MAKE" -j"$JOBS" QEXT_EXTRA_UNDEF="$UNDEF" LIBNX="$LIBNX"
"$NM" -D --defined-only loader.elf | awk '{print $NF}' | LC_ALL=C sort -u > "$TMP/loader-new.exports"
LOST=$(LC_ALL=C comm -23 "$TMP/loader-old.exports" "$TMP/loader-new.exports" || true)
if [ -n "$LOST" ]; then
    echo "ERREUR : le nouveau loader a perdu des exports :" >&2
    echo "$LOST" | head -20 >&2
    [ -f loader.nso.precedent ] && cp loader.nso.precedent loader.nso
    [ -f loader.npdm.precedent ] && cp loader.npdm.precedent loader.npdm
    exit 1
fi
echo "exports : $(wc -l < "$TMP/loader-new.exports") (aucun perdu sur $(wc -l < "$TMP/loader-old.exports"))"
mkdir -p "$OUT"
cp loader.nso "$OUT/main"
cp loader.npdm "$OUT/main.npdm"
[ -f loader.nso.precedent ] && cp loader.nso.precedent "$OUT/main.precedent"
[ -f loader.npdm.precedent ] && cp loader.npdm.precedent "$OUT/main.npdm.precedent"
git -C "$QEXT" diff -- loader/src/main.cpp > "$OUT/loader-main.diff" || true
rm -rf "$TMP"
ls -l "$OUT"
