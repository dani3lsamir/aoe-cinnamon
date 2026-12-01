#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2317  # single quotes are on purpose; helpers are called through t()
# Empire Cinnamon test-suite. Runs in a container without a desktop:
#   - static checks: shellcheck, JS syntax (SpiderMonkey via gjs, and Node),
#     JSON, Python, CSS structure;
#   - applet behaviour with stubbed Cinnamon modules (tests/applets.test.js);
#   - install.sh / restore.sh end to end in a temporary $HOME, with the REAL
#     gsettings + dconf (schema subset in tests/fixtures), a fake Mint 22.1
#     file tree and a fake org.Cinnamon D-Bus service (tests/fake-cinnamon.js);
#   - prompt rendering in bash, zsh and fish.
#
# Needs: bash, shellcheck, python3, node, gjs, dconf, gsettings,
#        glib-compile-schemas, dbus-run-session; zsh and fish are optional.
set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d "${TMPDIR:-/tmp}/empire-tests.XXXXXX")
if [[ ${KEEP:-0} == 1 ]]; then echo "work dir: $WORK"; else trap 'rm -rf -- "$WORK"' EXIT; fi
export LC_ALL=C.UTF-8 LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1

PASS=0; FAIL=0
pass() { PASS=$((PASS + 1)); printf '  ✓ %s\n' "$*"; }
fail() { FAIL=$((FAIL + 1)); printf '  ✗ %s\n' "$*"; }
t() {  # t "description" command…
    local what=$1; shift
    if "$@" >"$WORK/last.log" 2>&1; then pass "$what"; else fail "$what"; sed 's/^/      /' "$WORK/last.log" | tail -n 25; fi
}
section() { printf '\n%s\n' "$*"; }

# ══════════════════════════════════════════════════════════════ static
section "Static checks"
cd "$REPO"
t "shellcheck (install, restore, common, bash prompt, tests)" \
    shellcheck -x install.sh restore.sh lib/common.sh config/shell/prompt.bash tests/run-tests.sh
t "Python compiles" python3 -m py_compile lib/layout.py lib/spices.py tests/snapshot.py
for f in applets/*/metadata.json applets/*/settings-schema.json; do
    [[ -f $f ]] && t "valid JSON: $f" python3 -m json.tool "$f"
done
cat > "$WORK/jscheck.js" <<'EOF'
// Parse (do not run) each file with SpiderMonkey, the engine Cinnamon's cjs uses.
const { GLib } = imports.gi;
let bad = 0;
for (const path of ARGV) {
    const [, bytes] = GLib.file_get_contents(path);
    try { new Function(new TextDecoder().decode(bytes)); } catch (e) { print(`${path}: ${e}`); bad++; }
}
if (bad) imports.system.exit(1);
EOF
t "JS syntax (gjs $(gjs --version | awk '{print $2}'), SpiderMonkey)" gjs "$WORK/jscheck.js" applets/*/applet.js tests/*.js
t "JS syntax (node --check)" bash -c 'for f in applets/*/applet.js; do node --check "$f" || exit 1; done'
t "Applets never call timers" bash -c '! grep -nE "timeout_add|setInterval|setTimeout" applets/*/applet.js'
css_check() {  # balanced braces, every declaration "name: value;", @BASE placeholders present
    python3 - "$@" <<'EOF'
import re, sys
bad = 0
for path in sys.argv[1:]:
    text = re.sub(r"/\*.*?\*/", "", open(path, encoding="utf-8").read(), flags=re.S)
    if text.count("{") != text.count("}"):
        print(path, "unbalanced braces"); bad += 1; continue
    for block in re.findall(r"\{([^{}]*)\}", text):
        for decl in filter(None, (d.strip() for d in block.split(";"))):
            if not re.match(r"^-?[a-z-]+\s*:\s*\S", decl):
                print(path, "bad declaration:", decl[:60]); bad += 1
    for col in re.findall(r"#[0-9A-Fa-f]+\b", text):
        if len(col) not in (4, 7, 9):
            print(path, "bad colour", col); bad += 1
sys.exit(1 if bad else 0)
EOF
}
t "CSS structure (Cinnamon, GTK 3, GTK 4, applets)" css_check \
    theme/Empire-Mist/cinnamon/cinnamon.css theme/Empire-Mist/gtk-3.0/gtk.css theme/Empire-Mist/gtk-4.0/gtk.css applets/*/stylesheet.css
t "Theme templates name their base theme" \
    grep -q '@BASE_THEME@/cinnamon/cinnamon.css' theme/Empire-Mist/cinnamon/cinnamon.css
t "No gold/burgundy/purple/neon in the theme" bash -c \
    '! grep -niE "#(ff[0-9a-f]{2}00|ffd700|800020|8b0000|800080|9b59b6|39ff14|00ff00|ff00ff)\b" theme/Empire-Mist/*/gtk.css theme/Empire-Mist/cinnamon/cinnamon.css applets/*/stylesheet.css'

gtk_css() {  # gtk_css VERSION TEMPLATE PLACEHOLDER → parse with an empty base theme
    local ver=$1 out="$WORK/gtk$1.css"
    : > "$WORK/empty-base.css"
    sed "s#file:///usr/share/themes/$3/gtk-$ver/gtk.css#file://$WORK/empty-base.css#" "$2" > "$out"
    xvfb-run -a gjs tests/gtkcss-check.js "$ver" "$out"
}
if command -v xvfb-run >/dev/null && gjs -c "imports.gi.versions.Gtk = '3.0'; imports.gi.Gtk" 2>/dev/null; then
    t "GTK 3 parser accepts gtk-3.0/gtk.css" gtk_css 3.0 theme/Empire-Mist/gtk-3.0/gtk.css @BASE_THEME@
    t "GTK 4 parser accepts gtk-4.0/gtk.css" gtk_css 4.0 theme/Empire-Mist/gtk-4.0/gtk.css @BASE_THEME_GTK4@
else
    printf '  - GTK typelibs or xvfb-run missing: GTK CSS parse skipped\n'
fi

section "Applet behaviour (stubbed Cinnamon API)"
if node tests/applets.test.js > "$WORK/applets.log" 2>&1; then
    sed 's/^/  /' "$WORK/applets.log" | grep -E "✓|passed" | tail -n 1
    PASS=$((PASS + $(grep -c "✓" "$WORK/applets.log")))
else
    cat "$WORK/applets.log"; FAIL=$((FAIL + 1))
fi

section "Layout planner"
APPLET_DIR="$WORK/sysroot/usr/share/cinnamon/applets"
mkdir -p "$APPLET_DIR"
for spec in menu:-1 grouped-window-list:-1 calendar:-1 xapp-status:-1 keyboard:-1 separator:-1 \
            favorites:-1 printers:-1 removable-drives:-1 cornerbar:-1 systray: network: sound: power: notifications:; do
    uuid="${spec%%:*}@cinnamon.org"; max=${spec#*:}
    mkdir -p "$APPLET_DIR/$uuid"
    if [[ -n $max ]]; then
        printf '{"uuid": "%s", "name": "%s", "max-instances": %s}\n' "$uuid" "$uuid" "$max" > "$APPLET_DIR/$uuid/metadata.json"
    else
        printf '{"uuid": "%s", "name": "%s"}\n' "$uuid" "$uuid" > "$APPLET_DIR/$uuid/metadata.json"
    fi
done
MINT_APPLETS="['panel1:left:0:menu@cinnamon.org:0', 'panel1:left:1:separator@cinnamon.org:1', 'panel1:left:2:grouped-window-list@cinnamon.org:2', 'panel1:right:0:systray@cinnamon.org:3', 'panel1:right:1:xapp-status@cinnamon.org:4', 'panel1:right:2:notifications@cinnamon.org:5', 'panel1:right:3:printers@cinnamon.org:6', 'panel1:right:4:removable-drives@cinnamon.org:7', 'panel1:right:5:keyboard@cinnamon.org:8', 'panel1:right:6:favorites@cinnamon.org:9', 'panel1:right:7:network@cinnamon.org:10', 'panel1:right:8:sound@cinnamon.org:11', 'panel1:right:9:power@cinnamon.org:12', 'panel1:right:10:calendar@cinnamon.org:13', 'panel1:right:11:cornerbar@cinnamon.org:14']"
plan() { python3 lib/layout.py plan --applets "$MINT_APPLETS" --panels "${2:-['1:0:bottom']}" --next 15 --mode "$1" --battery "${3:-0}" --applet-dir "$APPLET_DIR"; }
field() { awk -F'\t' -v k="$1" '$1 == k { print $2 }'; }
has() { grep -qF -- "$2" <<< "$1" || { printf 'missing: %s\n' "$2"; return 1; }; }
eq() { [[ $1 == "$2" ]] || { printf 'got:      [%s]\nexpected: [%s]\n' "$1" "$2"; return 1; }; }
expect_applets="['panel1:left:0:menu@cinnamon.org:0', 'panel1:left:1:empire-ages@empire-mist:15', 'panel1:left:2:grouped-window-list@cinnamon.org:2', 'panel1:center:0:calendar@cinnamon.org:13', 'panel1:right:0:systray@cinnamon.org:3', 'panel1:right:1:xapp-status@cinnamon.org:4', 'panel1:right:2:keyboard@cinnamon.org:8', 'panel1:right:3:network@cinnamon.org:10', 'panel1:right:4:sound@cinnamon.org:11', 'panel1:right:5:notifications@cinnamon.org:5', 'panel1:right:6:empire-power@empire-mist:16']"
P_REPLACE=$(plan replace)
P_KEEP=$(plan keep)
t "replace: exact left→right order, instance ids reused" eq "$(field enabled_applets <<< "$P_REPLACE")" "$expect_applets"
t "replace: one top panel on monitor 0" eq "$(field panels_enabled <<< "$P_REPLACE")" "['1:0:top']"
t "battery → power applet before notifications" has "$(plan replace "['1:0:bottom']" 1)" \
    "right:5:power@cinnamon.org:12', 'panel1:right:6:notifications"
t "keep: single-instance applets move" has "$P_KEEP" $'instance\tsound@cinnamon.org\t11\tmoved'
t "keep: multi-instance applets get new instances" has "$P_KEEP" $'instance\tmenu@cinnamon.org\t15\tnew'
t "keep: old panel stays, bar is panel 2" eq "$(field panels_enabled <<< "$P_KEEP")" "['1:0:bottom', '2:0:top']"
t "keep: refuses a second top panel" bash -c "! python3 lib/layout.py plan --applets \"\$1\" --panels \"['1:0:top']\" --next 15 --mode keep --battery 0 --applet-dir \"\$2\" 2>/dev/null" _ "$MINT_APPLETS" "$APPLET_DIR"
REPLACED=$(field enabled_applets <<< "$P_REPLACE")
t "reinstall keeps the Empire panel's instances" eq "$(python3 lib/layout.py plan --applets "$REPLACED" --panels "['1:0:top']" --next 17 --mode replace --battery 0 --applet-dir "$APPLET_DIR" | field enabled_applets)" "$REPLACED"
t "zone sizes JSON upsert" eq "$(python3 lib/layout.py upsert-zone "'[{\"panelId\": 1, \"left\": 0, \"center\": 0, \"right\": 24}]'" 1 18 0 16)" "'[{\"panelId\": 1, \"left\": 18, \"center\": 0, \"right\": 16}]'"

# ══════════════════════════════════════════════════════════════ end to end
section "install.sh / restore.sh in a temporary HOME (real gsettings + dconf, fake Cinnamon)"

SCHEMAS="$WORK/schemas"
mkdir -p "$SCHEMAS"
cp tests/fixtures/empire-test.gschema.xml "$SCHEMAS/"
glib-compile-schemas --strict "$SCHEMAS"

SYSROOT="$WORK/sysroot"
mkdir -p "$SYSROOT/etc/linuxmint" "$SYSROOT/sys/class/power_supply/AC"
printf 'NAME="Linux Mint"\nVERSION="22.1 (Xia)"\nID=linuxmint\nPRETTY_NAME="Linux Mint 22.1"\nVERSION_ID="22.1"\n' > "$SYSROOT/etc/os-release"
printf 'RELEASE=22.1\nCODENAME=xia\nEDITION="Cinnamon"\n' > "$SYSROOT/etc/linuxmint/info"
printf 'Mains\n' > "$SYSROOT/sys/class/power_supply/AC/type"
for t in Mint-Y-Dark-Grey Mint-Y-Dark; do
    mkdir -p "$SYSROOT/usr/share/themes/$t/"{gtk-2.0,gtk-3.0,gtk-4.0,cinnamon}
    printf '/* %s */\n' "$t" | tee "$SYSROOT/usr/share/themes/$t/gtk-3.0/gtk.css" \
        "$SYSROOT/usr/share/themes/$t/gtk-4.0/gtk.css" "$SYSROOT/usr/share/themes/$t/cinnamon/cinnamon.css" >/dev/null
    printf '# %s\n' "$t" > "$SYSROOT/usr/share/themes/$t/gtk-2.0/gtkrc"
done
rm -rf "$SYSROOT/usr/share/themes/Mint-Y-Dark-Grey/gtk-4.0"      # as in mint-themes 2.1.x
mkdir -p "$SYSROOT/usr/share/themes/Mint-Y/metacity-1"
printf '<metacity_theme/>\n' > "$SYSROOT/usr/share/themes/Mint-Y/metacity-1/metacity-theme-3.xml"

STUBS="$WORK/bin"
mkdir -p "$STUBS"
printf '#!/bin/sh\necho "Cinnamon 6.4.8"\n' > "$STUBS/cinnamon"
printf '#!/bin/sh\nexit 0\n' > "$STUBS/gnome-terminal"
# fc-list -q FAMILY: only "Hack" is "installed"
printf '#!/bin/sh\n[ "$1" = "-q" ] && [ "$2" = "Hack" ] && exit 0\nexit 1\n' > "$STUBS/fc-list"
printf '#!/bin/sh\necho "Monitors: 1"\necho " 0: +*DP-1 1920/527x1080/296+0+0  DP-1"\n' > "$STUBS/xrandr"
chmod +x "$STUBS"/*

T_HOME="$WORK/home"
fresh_home() {
    rm -rf "$T_HOME"; mkdir -p "$T_HOME/proyectos" "$T_HOME/.local/share"   # as in any Mint home
    local spices="$T_HOME/.config/cinnamon/spices"
    mkdir -p "$spices/menu@cinnamon.org" "$spices/grouped-window-list@cinnamon.org" \
             "$spices/calendar@cinnamon.org" "$spices/separator@cinnamon.org" "$spices/favorites@cinnamon.org"
    cat > "$spices/menu@cinnamon.org/0.json" <<'EOF'
{
    "menu-custom": {
        "type": "switch",
        "default": false,
        "description": "Use a custom icon and label",
        "value": false
    },
    "menu-icon": {
        "type": "iconfilechooser",
        "default": "cinnamon-symbolic",
        "description": "Icon",
        "value": "cinnamon-symbolic"
    },
    "menu-icon-size": {
        "type": "spinbutton",
        "default": 32,
        "min": 16,
        "max": 96,
        "description": "Icon size",
        "value": 32
    },
    "menu-label": {
        "type": "entry",
        "default": "Menu",
        "description": "Text",
        "value": "Menu"
    },
    "__md5__": "0f1e2d3c4b5a69788796a5b4c3d2e1f0"
}
EOF
    cat > "$spices/grouped-window-list@cinnamon.org/2.json" <<'EOF'
{
    "pinned-apps": {
        "type": "generic",
        "default": ["nemo.desktop", "firefox.desktop", "org.gnome.Terminal.desktop"],
        "value": ["nemo.desktop", "steam.desktop", "com.obsproject.Studio.desktop"]
    },
    "__md5__": "aa11bb22cc33dd44ee55ff6600778899"
}
EOF
    cat > "$spices/calendar@cinnamon.org/13.json" <<'EOF'
{
    "show-events": {"type": "switch", "default": true, "value": true},
    "use-custom-format": {"type": "switch", "default": false, "value": false},
    "custom-format": {"type": "entry", "default": "%A, %B %e, %H:%M", "value": "%A, %B %e, %H:%M"},
    "__md5__": "1234"
}
EOF
    printf '{"__md5__": "sep"}\n' > "$spices/separator@cinnamon.org/1.json"
    printf '{"__md5__": "fav"}\n' > "$spices/favorites@cinnamon.org/9.json"
    printf '# ~/.bashrc (Mint default, shortened)\ncase $- in *i*) ;; *) return;; esac\nHISTCONTROL=ignoreboth\nalias ll="ls -alF"\n' > "$T_HOME/.bashrc"
    chmod 644 "$T_HOME/.bashrc"
}

# Run a command inside an isolated session bus with dconf on it.
run_session() {  # run_session SCRIPT (bash code, run with the test env)
    env -i PATH="$STUBS:$PATH" HOME="$T_HOME" USER=tester SHELL=/bin/bash LANG=C.UTF-8 LC_ALL=C.UTF-8 \
        XDG_RUNTIME_DIR="$WORK/run" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=X-Cinnamon DISPLAY=:0 \
        GSETTINGS_SCHEMA_DIR="$SCHEMAS" GSETTINGS_BACKEND=dconf EMPIRE_SYSROOT="$SYSROOT" \
        REPO="$REPO" WORK="$WORK" EMPIRE_ALLOW_ROOT=1 \
        dbus-run-session -- bash -c "$1"
}
mkdir -p "$WORK/run"; chmod 700 "$WORK/run"

MINT_DCONF="[org/cinnamon]
enabled-applets=$MINT_APPLETS
next-applet-id=15
panels-enabled=['1:0:bottom']
panels-height=['1:40']
panel-zone-icon-sizes='[{\"panelId\": 1, \"left\": 0, \"center\": 0, \"right\": 24}]'

[org/cinnamon/theme]
name='Mint-Y-Dark-Aqua'

[org/cinnamon/desktop/interface]
gtk-theme='Mint-Y-Dark-Aqua'

[org/cinnamon/desktop/wm/preferences]
theme='Mint-Y'
"
SNAP_EXCLUDE=(.local/share/empire-cinnamon .config/dconf .cache)
snapshot() { python3 "$REPO/tests/snapshot.py" "$T_HOME" "${SNAP_EXCLUDE[@]}"; }

# The scenario script runs inside the session. It writes results to files that
# the assertions below read.
SCENARIO=$(cat <<'EOS'
set -euo pipefail
OUT="$WORK/out"; mkdir -p "$OUT"
dconf load / < "$WORK/mint.ini"
python3 "$REPO/tests/snapshot.py" "$HOME" .local/share/empire-cinnamon .config/dconf .cache > "$OUT/before.files"
dconf dump / > "$OUT/before.dconf"

if [[ ${FAKE_CINNAMON:-1} == 1 ]]; then
    : > "$OUT/cinnamon.log"
    gjs "$REPO/tests/fake-cinnamon.js" "$OUT/cinnamon.log" "$EMPIRE_SYSROOT/usr/share/cinnamon/applets" \
        "$HOME/.local/share/cinnamon/applets" "$HOME/.config/cinnamon/spices" &
    for _ in $(seq 1 50); do grep -q ready "$OUT/cinnamon.log" && break; sleep 0.1; done
fi

# 1. dry run changes nothing
"$REPO/install.sh" --dry-run > "$OUT/dry.log" 2>&1
python3 "$REPO/tests/snapshot.py" "$HOME" .local/share/empire-cinnamon .config/dconf .cache > "$OUT/dry.files"
dconf dump / > "$OUT/dry.dconf"

# 2. install
set +e
"$REPO/install.sh" --yes ${INSTALL_ARGS:-} > "$OUT/install.log" 2>&1; echo $? > "$OUT/install.rc"
set -e
dconf dump / > "$OUT/after.dconf"
gsettings get org.cinnamon enabled-applets > "$OUT/after.applets"
gsettings get org.cinnamon panels-enabled > "$OUT/after.panels"
gsettings get org.cinnamon panels-height > "$OUT/after.height"
gsettings get org.cinnamon panel-zone-icon-sizes > "$OUT/after.zones"
gsettings get org.cinnamon.desktop.wm.preferences workspace-names > "$OUT/after.wsnames"
gsettings get org.cinnamon.desktop.wm.preferences num-workspaces > "$OUT/after.ws"
gsettings get org.gnome.Terminal.ProfilesList list > "$OUT/after.profiles"
cp -a "$HOME" "$OUT/home-after"

# 3. reinstall (original backup must not change)
if [[ ${REINSTALL:-1} == 1 ]]; then
    orig=$(readlink -f "$HOME/.local/share/empire-cinnamon/original")
    cp "$orig/manifest.tsv" "$OUT/original-before.tsv"
    sha_before=$(sha256sum "$orig/manifest.tsv" | cut -c1-16)
    set +e
    "$REPO/install.sh" --yes ${INSTALL_ARGS:-} > "$OUT/reinstall.log" 2>&1; echo $? > "$OUT/reinstall.rc"
    set -e
    sha_after=$(sha256sum "$orig/manifest.tsv" | cut -c1-16)
    cp "$orig/manifest.tsv" "$OUT/original-after.tsv"
    [[ $sha_before == "$sha_after" ]] && echo same > "$OUT/original.unchanged" || echo changed > "$OUT/original.unchanged"
    "$REPO/restore.sh" --list > "$OUT/list.log" 2>&1
fi

# 4. restore
set +e
"$REPO/restore.sh" --yes > "$OUT/restore.log" 2>&1; echo $? > "$OUT/restore.rc"
set -e
sleep 0.3
python3 "$REPO/tests/snapshot.py" "$HOME" .local/share/empire-cinnamon .config/dconf .cache > "$OUT/restored.files"
dconf dump / > "$OUT/restored.dconf"
EOS
)

scenario() {  # scenario NAME [VAR=VALUE…] — fresh HOME, run the script
    local name=$1; shift
    fresh_home
    rm -rf "$WORK/out"
    printf '%s' "$MINT_DCONF" > "$WORK/mint.ini"
    local exports="" kv
    for kv in "$@"; do exports+="export ${kv%%=*}=$(printf '%q' "${kv#*=}"); "; done
    if ! run_session "$exports$SCENARIO" > "$WORK/$name.session.log" 2>&1; then
        fail "$name: scenario script failed"; grep -v "dbus-daemon" "$WORK/$name.session.log" | tail -n 30 | sed 's/^/      /'
        return 1
    fi
    rm -rf "$WORK/out-$name"; mv "$WORK/out" "$WORK/out-$name"
}

O="$WORK/out-main"
if scenario main INSTALL_ARGS= REINSTALL=1; then
    t "dry run: HOME unchanged" diff "$O/before.files" "$O/dry.files"
    t "dry run: dconf unchanged" diff "$O/before.dconf" "$O/dry.dconf"
    t "dry run prints the plan" grep -q "Dry run: nothing was changed" "$O/dry.log"
    t "install exits 0" grep -qx 0 "$O/install.rc"
    t "install: every verification passed" bash -c "! grep -q FAILED '$O/install.log'"
    t "install: Cinnamon restarted once over D-Bus" bash -c "grep -c '^RestartCinnamon false' '$O/cinnamon.log' | grep -qx 3"
    t "install: applet list is the Empire bar" grep -qxF "$expect_applets" "$O/after.applets"
    t "install: one top panel" grep -qxF "['1:0:top']" "$O/after.panels"
    t "install: 26 px" grep -qxF "['1:26']" "$O/after.height"
    t "install: icon sizes 18 (apps) / 16 (status)" grep -qF '"panelId": 1, "left": 18, "center": 0, "right": 16' "$O/after.zones"
    t "install: 3 named workspaces" bash -c "grep -qx 3 '$O/after.ws' && grep -qxF \"['Dark Age', 'Feudal Age', 'Castle Age']\" '$O/after.wsnames'"
    t "install: terminal profile added, default kept in the list" \
        grep -qxF "['b1dcc9dd-5262-4d8d-a863-c897e6d979b9', '5e1d3c2b-8f4a-4b6e-9c7d-0a1b2c3d4e5f']" "$O/after.profiles"
    t "install: terminal font = first installed of the list (Hack)" grep -q "font='Hack 11'" "$O/after.dconf"
    t "install: effects off, compositor keys untouched" bash -c \
        "grep -q 'desktop-effects-workspace=false' '$O/after.dconf' && grep -q 'startup-animation=false' '$O/after.dconf' && ! grep -qi 'unredirect\|compositing' '$O/after.dconf'"
    H="$O/home-after"
    t "install: theme files with the base theme filled in" bash -c \
        "grep -q 'file:///usr/share/themes/Mint-Y-Dark-Grey/cinnamon/cinnamon.css' '$H/.themes/Empire-Mist/cinnamon/cinnamon.css' && grep -q 'Mint-Y-Dark-Grey/gtk-3.0' '$H/.themes/Empire-Mist/gtk-3.0/gtk.css' && grep -q 'Mint-Y-Dark/gtk-4.0' '$H/.themes/Empire-Mist/gtk-4.0/gtk.css' && [[ -L '$H/.themes/Empire-Mist/gtk-2.0' ]]"
    t "install: applets in ~/.local/share/cinnamon/applets" \
        test -f "$H/.local/share/cinnamon/applets/empire-ages@empire-mist/applet.js" -a -f "$H/.local/share/cinnamon/applets/empire-power@empire-mist/applet.js"
    t "install: menu JSON — Λ icon, 18 px, no label, md5 dropped, other keys kept" python3 - "$H/.config/cinnamon/spices/menu@cinnamon.org/0.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["menu-custom"]["value"] is True
assert d["menu-icon"]["value"].endswith("/.local/share/empire-cinnamon/icons/empire-lambda-symbolic.svg")
assert d["menu-icon-size"]["value"] == 18 and d["menu-icon-size"]["min"] == 16
assert d["menu-label"]["value"] == ""
assert "__md5__" not in d
EOF
    t "install: calendar JSON — English 12 h format with ·" python3 - "$H/.config/cinnamon/spices/calendar@cinnamon.org/13.json" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["use-custom-format"]["value"] is True
assert d["custom-format"]["value"] == "%a %b %-e · %-l:%M", d["custom-format"]["value"]
assert d["custom-tooltip-format"]["value"] == "%A, %B %-e, %Y"
assert d["show-events"]["value"] is True
EOF
    t "install: window list keeps its pinned apps (same instance)" \
        grep -q steam.desktop "$H/.config/cinnamon/spices/grouped-window-list@cinnamon.org/2.json"
    t "install: Cinnamon deleted the settings of removed applets (as the real one does)" \
        bash -c "grep -q 'deleted-config separator@cinnamon.org/1' '$O/cinnamon.log' && [[ ! -e '$H/.config/cinnamon/spices/separator@cinnamon.org/1.json' ]]"
    t "install: Cinnamon created the Empire Ages settings file (as the real one does)" \
        grep -q 'created-config empire-ages@empire-mist/15' "$O/cinnamon.log"
    t "install: prompt block in .bashrc" grep -qF "# >>> empire-cinnamon prompt >>>" "$H/.bashrc"
    t "install: marked as original backup" bash -c "ls '$H/.local/share/empire-cinnamon/backups/'*/ORIGINAL >/dev/null"
    t "reinstall exits 0 and keeps the original backup" bash -c "grep -qx 0 '$O/reinstall.rc' && grep -qx same '$O/original.unchanged'"
    t "restore --list marks the original" grep -q "original" "$O/list.log"
    t "restore exits 0" grep -qx 0 "$O/restore.rc"
    t "restore: HOME byte-for-byte identical (backups aside)" diff "$O/before.files" "$O/restored.files"
    t "restore: dconf identical (set keys back, unset keys reset)" diff "$O/before.dconf" "$O/restored.dconf"
    t "restore: Cinnamon restarted" bash -c "grep -c '^RestartCinnamon' '$O/cinnamon.log' | grep -qx 3"
fi

O="$WORK/out-nocinnamon"
if scenario nocinnamon FAKE_CINNAMON=0 REINSTALL=0 INSTALL_ARGS=--thickness=32; then
    t "Cinnamon not running: install still applies and exits 0" grep -qx 0 "$O/install.rc"
    t "Cinnamon not running: says it applies at next login" grep -q "changes apply at the next login" "$O/install.log"
    t "--thickness 32 → 24 px app icons, 20 px status icons" grep -qxF "['1:32']" "$O/after.height"
    t "--thickness 32 zone sizes" grep -qF '"left": 24, "center": 0, "right": 20' "$O/after.zones"
    t "restore without Cinnamon: HOME identical" diff "$O/before.files" "$O/restored.files"
    t "restore without Cinnamon: dconf identical" diff "$O/before.dconf" "$O/restored.dconf"
fi

O="$WORK/out-keep"
if scenario keep INSTALL_ARGS="--keep-panels --no-shell --no-desktops" REINSTALL=0; then
    t "--keep-panels: old panel stays, bar added as panel 2" grep -qxF "['1:0:bottom', '2:0:top']" "$O/after.panels"
    t "--keep-panels: new window list copies the pinned apps" \
        grep -q steam.desktop "$O/home-after/.config/cinnamon/spices/grouped-window-list@cinnamon.org/17.json"
    t "--no-shell: .bashrc untouched" bash -c "! grep -q empire '$O/home-after/.bashrc'"
    t "--no-desktops: workspaces untouched" bash -c "! grep -q 'Dark Age' '$O/after.dconf'"
    t "--keep-panels restore: HOME identical" diff "$O/before.files" "$O/restored.files"
    t "--keep-panels restore: dconf identical" diff "$O/before.dconf" "$O/restored.dconf"
fi

# Battery present + no-panel
printf 'Battery\n' > "$WORK/bat-type"
mkdir -p "$SYSROOT/sys/class/power_supply/BAT0"; cp "$WORK/bat-type" "$SYSROOT/sys/class/power_supply/BAT0/type"
O="$WORK/out-battery"
if scenario battery REINSTALL=0 INSTALL_ARGS=; then
    t "battery: power applet in the bar" grep -q "power@cinnamon.org:12" "$O/after.applets"
    t "battery: restore identical" diff "$O/before.dconf" "$O/restored.dconf"
fi
O="$WORK/out-nopanel"
if scenario nopanel REINSTALL=0 INSTALL_ARGS=--no-panel; then
    t "--no-panel: panels untouched" grep -qxF "['1:0:bottom']" "$O/after.panels"
    t "--no-panel: no applets installed" test ! -e "$O/home-after/.local/share/cinnamon/applets/empire-ages@empire-mist"
    t "--no-panel: theme still applied" grep -q "name='Empire-Mist'" "$O/after.dconf"
    t "--no-panel restore: HOME identical" diff "$O/before.files" "$O/restored.files"
fi
rm -rf "$SYSROOT/sys/class/power_supply/BAT0"

section "Option handling"
t "--help" bash -c "'$REPO/install.sh' --help | grep -q -- '--thickness PX'"
t "--thickness 20 is refused" bash -c "! '$REPO/install.sh' --thickness 20 >/dev/null 2>&1"
t "--thickness 65 is refused" bash -c "! '$REPO/install.sh' --thickness 65 >/dev/null 2>&1"
t "unknown option is refused" bash -c "! '$REPO/install.sh' --bogus >/dev/null 2>&1"
t "restore --help" bash -c "'$REPO/restore.sh' --help | grep -q -- '--from'"

# ══════════════════════════════════════════════════════════════ prompts
section "Prompt rendering"
strip() { sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' -e 's/\x1b[()][A-Z0-9]//g' -e 's/\x1b\][^\x07]*\x07//g' -e 's/[\x01\x02\x0f\r]//g'; }
P_HOME="$WORK/phome"; mkdir -p "$P_HOME/proyectos"
bash_prompt() {
    HOME="$P_HOME" COLORTERM=truecolor bash --noprofile --norc -i -c \
        "source '$REPO/config/shell/prompt.bash'; cd ~/proyectos; ( exit $1 ); __empire_prompt; printf '%s' \"\${PS1@P}\"" 2>/dev/null | strip
}
t "bash: 'Λ ~/proyectos › '" eq "$(bash_prompt 0)" 'Λ ~/proyectos › '
t "bash: 'Λ ~/proyectos ×127 › '" eq "$(bash_prompt 127)" 'Λ ~/proyectos ×127 › '
if command -v zsh >/dev/null; then
    zsh_prompt() {
        HOME="$P_HOME" COLORTERM=truecolor zsh -f -i -c \
            "source '$REPO/config/shell/prompt.zsh'; cd ~/proyectos; ( exit $1 ); print -rnP -- \"\$PROMPT\"" 2>/dev/null | strip
    }
    t "zsh: 'Λ ~/proyectos › '" eq "$(zsh_prompt 0)" 'Λ ~/proyectos › '
    t "zsh: 'Λ ~/proyectos ×127 › '" eq "$(zsh_prompt 127)" 'Λ ~/proyectos ×127 › '
else
    printf '  - zsh not installed: skipped\n'
fi
if command -v fish >/dev/null; then
    fish_render() {
        HOME="$P_HOME" XDG_CONFIG_HOME="$WORK/fishconf" COLORTERM=truecolor fish --no-config -i -c \
            "source '$REPO/config/shell/prompt.fish'; cd ~/proyectos; sh -c 'exit $1'; fish_prompt" 2>/dev/null | strip
    }
    t "fish: 'Λ ~/proyectos › '" eq "$(fish_render 0)" 'Λ ~/proyectos › '
    t "fish: 'Λ ~/proyectos ×127 › '" eq "$(fish_render 127)" 'Λ ~/proyectos ×127 › '
else
    printf '  - fish not installed: skipped\n'
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
exit $(( FAIL > 0 ))
