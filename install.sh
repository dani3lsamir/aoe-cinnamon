#!/usr/bin/env bash
# Empire Cinnamon — Mist Edition installer for Linux Mint 22.x + Cinnamon 6.x (X11).
#
#   ./install.sh             detect → preview → ask → back up → apply → reload → verify
#   ./install.sh --dry-run   detect and preview only, change nothing
#   ./install.sh --help
#
# Everything it changes is backed up first; ./restore.sh puts it back.
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

DRY_RUN=0
DO_PANEL=1
REPLACE_PANELS=1
DO_SHELL=1
DO_DESKTOPS=1
THICKNESS=26
AGE_NAMES=("Dark Age" "Feudal Age" "Castle Age")
CLOCK_FORMAT='%a %b %-e · %-l:%M'          # Tue Dec 1 · 1:38
TOOLTIP_FORMAT='%A, %B %-e, %Y'            # Tuesday, December 1, 2026
MONO_CANDIDATES=("JetBrains Mono" "Hack" "Fira Code" "Noto Sans Mono" "DejaVu Sans Mono")

usage() {
    cat <<EOF
Empire Cinnamon — Mist Edition installer

Usage: ./install.sh [options]

  --dry-run          Detect the system and show what would change; touch nothing.
  -y, --yes          Answer "yes" to every question (still makes a backup).
  --keep-panels      Add the Empire bar but do not remove existing panels.
  --no-panel         No bar and no applets (theme, effects, terminal, prompt only).
  --no-shell         Do not add the prompt to any shell.
  --no-desktops      Do not change the number/names of workspaces.
  --thickness PX     Height of the bar in pixels, 24–64 (default: $THICKNESS).
                     App icons are the height minus 8 px: 26 → 18 px icons.
  -h, --help         This help.

Keyboard layouts, wallpaper, app icons, fonts, power settings, services and
packages are never touched.
EOF
}

while (( $# )); do
    case $1 in
        --dry-run) DRY_RUN=1 ;;
        -y|--yes) ASSUME_YES=1 ;;
        --keep-panels) REPLACE_PANELS=0 ;;
        --no-panel) DO_PANEL=0 ;;
        --no-shell) DO_SHELL=0 ;;
        --no-desktops) DO_DESKTOPS=0 ;;
        --thickness) THICKNESS=${2:-}; [[ -n $THICKNESS ]] || die "--thickness needs a value"; shift ;;
        --thickness=*) THICKNESS=${1#*=} ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "Unknown option: $1" ;;
    esac
    shift
done
if ! [[ $THICKNESS =~ ^[0-9]+$ ]] || (( THICKNESS < 24 || THICKNESS > 64 )); then
    die "--thickness must be a number from 24 to 64"
fi

ICON_COLOR=$(( THICKNESS - 8 ))                              # app icons: 26 → 18
ICON_SYMBOLIC=$(( (THICKNESS * 62 + 50) / 100 ))             # status icons: 26 → 16
(( ICON_SYMBOLIC < 16 )) && ICON_SYMBOLIC=16
MENU_ICON=$(( ICON_COLOR > 17 ? ICON_COLOR : 17 ))           # menu applet needs > 16

# ════════════════════════════════════════════════════════════════════════
# 1. Detection (read-only)
# ════════════════════════════════════════════════════════════════════════
step "Detecting the system"

(( EUID != 0 )) || [[ ${EMPIRE_ALLOW_ROOT:-0} == 1 ]] || die "Run as your normal user, not root: everything lives in your home directory."

for cmd in gsettings dconf gdbus python3; do
    have "$cmd" || die "Missing '$cmd' (it ships with every Linux Mint Cinnamon install)."
done
gs_has org.cinnamon enabled-applets || die "The org.cinnamon settings schema is not installed: is this Cinnamon?"

OS_ID="unknown"; OS_NAME="unknown"; MINT_RELEASE=""
if [[ -r $SYSROOT/etc/os-release ]]; then
    OS_ID=$(sed -n 's/^ID=//p' "$SYSROOT/etc/os-release" | tr -d '"')
    OS_NAME=$(sed -n 's/^PRETTY_NAME=//p' "$SYSROOT/etc/os-release" | tr -d '"')
fi
if [[ -r $SYSROOT/etc/linuxmint/info ]]; then
    MINT_RELEASE=$(sed -n 's/^RELEASE=//p' "$SYSROOT/etc/linuxmint/info" | tr -d '"')
fi
info "OS: ${OS_NAME:-unknown}"
if [[ $OS_ID != linuxmint ]]; then
    warn "Not Linux Mint ($OS_ID). Cinnamon elsewhere may work, but this was designed for Mint 22.x."
elif [[ -n $MINT_RELEASE && ${MINT_RELEASE%%.*} != 22 ]]; then
    warn "Linux Mint $MINT_RELEASE: designed and checked against Mint 22.x (Cinnamon 6.2–6.6)."
fi

CINNAMON_VERSION=""
if cinnamon_running; then
    CINNAMON_VERSION=$(gdbus call --session --timeout 2 --dest org.Cinnamon --object-path /org/Cinnamon \
        --method org.freedesktop.DBus.Properties.Get org.Cinnamon CinnamonVersion 2>/dev/null \
        | grep -o "[0-9][0-9.]*" | head -n1 || true)
    CINNAMON_LIVE=1
else
    CINNAMON_LIVE=0
fi
if [[ -z $CINNAMON_VERSION ]] && have cinnamon; then
    CINNAMON_VERSION=$(cinnamon --version 2>/dev/null | grep -o "[0-9][0-9.]*" | head -n1 || true)
fi
info "Cinnamon: ${CINNAMON_VERSION:-unknown}$( (( CINNAMON_LIVE )) && printf ' (running)' || printf ' (not reachable on D-Bus)')"
case ${CINNAMON_VERSION%.*} in
    6.0|6.2|6.4|6.6|6.8) ;;
    "") warn "Could not read the Cinnamon version." ;;
    *) warn "Cinnamon $CINNAMON_VERSION: designed and checked against 6.2–6.6." ;;
esac

SESSION_TYPE=${XDG_SESSION_TYPE:-unknown}
info "Session: $SESSION_TYPE (${XDG_CURRENT_DESKTOP:-no desktop})"
if [[ $SESSION_TYPE == wayland ]]; then
    warn "Cinnamon on Wayland is experimental; this was designed for X11. Cinnamon will not be restarted (log out and back in instead)."
fi

if have xrandr && [[ -n ${DISPLAY:-} ]]; then
    while read -r line; do info "Monitor: $line"; done < <(xrandr --listmonitors 2>/dev/null | tail -n +2 || true)
fi

CUR_PANELS=$(gs_get org.cinnamon panels-enabled)
CUR_APPLETS=$(gs_get org.cinnamon enabled-applets)
CUR_NEXT_ID=$(gs_get org.cinnamon next-applet-id); CUR_NEXT_ID=${CUR_NEXT_ID##* }
PANEL_COUNT=$(grep -o "'[^']*'" <<< "$CUR_PANELS" | wc -l)
APPLET_COUNT=$(grep -o "'[^']*'" <<< "$CUR_APPLETS" | wc -l)
info "Panels: $PANEL_COUNT  $CUR_PANELS"
info "Applets: $APPLET_COUNT"
while read -r entry; do
    [[ -n $entry ]] && info "    $entry"
done < <(grep -o "'[^']*'" <<< "$CUR_APPLETS" | tr -d "'" | awk -F: '{printf "%-8s %-7s %s\n", $1, $2, $4}')

CUR_WS=$(gs_get org.cinnamon.desktop.wm.preferences num-workspaces)
CUR_WS_NAMES=$(gs_get org.cinnamon.desktop.wm.preferences workspace-names)
info "Workspaces: $CUR_WS  $CUR_WS_NAMES"

HAS_BATTERY=0
for supply in "$SYSROOT"/sys/class/power_supply/*; do
    [[ -r $supply/type ]] || continue
    if [[ $(<"$supply/type") == Battery ]]; then
        scope=""; [[ -r $supply/scope ]] && scope=$(<"$supply/scope")
        [[ $scope == Device ]] || HAS_BATTERY=1   # Device = mouse/headset battery
    fi
done
info "Battery: $( (( HAS_BATTERY )) && printf 'yes' || printf 'no (no battery applet)')"

LOGIN_SHELL=$(basename -- "${SHELL:-bash}")
SHELLS=(bash)
have zsh && SHELLS+=(zsh)
have fish && SHELLS+=(fish)
info "Shell: $LOGIN_SHELL (installed: ${SHELLS[*]})"

BASE_THEME=""
for t in Mint-Y-Dark-Grey Mint-Y-Dark; do
    if [[ -f $SYSTEM_THEMES_DIR/$t/gtk-3.0/gtk.css && -f $SYSTEM_THEMES_DIR/$t/cinnamon/cinnamon.css ]]; then
        BASE_THEME=$t; break
    fi
done
[[ -n $BASE_THEME ]] || die "Neither Mint-Y-Dark-Grey nor Mint-Y-Dark is installed in $SYSTEM_THEMES_DIR (package mint-themes)."
BASE_THEME_GTK4=""
for t in "$BASE_THEME" Mint-Y-Dark; do
    [[ -f $SYSTEM_THEMES_DIR/$t/gtk-4.0/gtk.css ]] && { BASE_THEME_GTK4=$t; break; }
done
BASE_THEME_GTK2=""
for t in "$BASE_THEME" Mint-Y-Dark; do
    [[ -f $SYSTEM_THEMES_DIR/$t/gtk-2.0/gtkrc ]] && { BASE_THEME_GTK2=$t; break; }
done
info "Base theme: $BASE_THEME (GTK 4: ${BASE_THEME_GTK4:-none}, GTK 2: ${BASE_THEME_GTK2:-none})"
[[ -f $SYSTEM_THEMES_DIR/Mint-Y/metacity-1/metacity-theme-3.xml ]] \
    || warn "Window border theme Mint-Y not found: borders keep their current theme colours."
info "Current themes: cinnamon=$(gs_get org.cinnamon.theme name) gtk=$(gs_get org.cinnamon.desktop.interface gtk-theme) borders=$(gs_get org.cinnamon.desktop.wm.preferences theme)"

HAS_TERMINAL=0
if have gnome-terminal && gs_has org.gnome.Terminal.ProfilesList list; then HAS_TERMINAL=1; fi
MONO_FONT="Monospace"
if have fc-list; then
    for f in "${MONO_CANDIDATES[@]}"; do
        if fc-list -q "$f" 2>/dev/null; then MONO_FONT=$f; break; fi
    done
fi
info "GNOME Terminal: $( (( HAS_TERMINAL )) && printf 'yes' || printf 'not found (profile skipped)'); font: $MONO_FONT"

# ════════════════════════════════════════════════════════════════════════
# 2. Plan and preview
# ════════════════════════════════════════════════════════════════════════

PLAN_MODE=replace
(( REPLACE_PANELS )) || PLAN_MODE=keep

plan_panel() {  # fills PLAN_* from lib/layout.py
    local out record a b c
    out=$(py layout.py plan --applets "$CUR_APPLETS" --panels "$CUR_PANELS" --next "$CUR_NEXT_ID" \
        --mode "$PLAN_MODE" --battery "$HAS_BATTERY" --applet-dir "$SYSTEM_APPLETS_DIR") \
        || die "Could not plan the bar (see above)."
    PLAN_INSTANCES=(); PLAN_DROPPED=(); PLAN_SKIPPED=()
    while IFS=$'\t' read -r record a b c; do
        case $record in
            panel) PLAN_PANEL=$a; PLAN_MONITOR=$b ;;
            panels_enabled) PLAN_PANELS=$a ;;
            enabled_applets) PLAN_APPLETS=$a ;;
            next_applet_id) PLAN_NEXT_ID=$a ;;
            instance) PLAN_INSTANCES+=("$a"$'\t'"$b"$'\t'"$c") ;;
            dropped) PLAN_DROPPED+=("$a") ;;
            skipped) PLAN_SKIPPED+=("$a ($b)") ;;
        esac
    done <<< "$out"
}

instance_of() {  # instance_of UUID → planned instance id
    local line
    for line in "${PLAN_INSTANCES[@]}"; do
        [[ ${line%%$'\t'*} == "$1" ]] && { line=${line#*$'\t'}; printf '%s' "${line%%$'\t'*}"; return 0; }
    done
    return 1
}

preview() {
    step "What will change"
    if (( DO_PANEL )); then
        if [[ $PLAN_MODE == replace ]]; then
            say "  Bar: one panel at the top of monitor $PLAN_MONITOR, ${THICKNESS} px, opaque — replaces the $PANEL_COUNT current panel(s)"
        else
            say "  Bar: one panel at the top of monitor $PLAN_MONITOR, ${THICKNESS} px, opaque — current panels stay"
        fi
        say "       left:   Λ menu · I II III · window list (${ICON_COLOR} px icons)"
        say "       center: clock \"$CLOCK_FORMAT\" (native calendar applet), tooltip \"$TOOLTIP_FORMAT\""
        say "       right:  tray · keyboard · network · sound$( (( HAS_BATTERY )) && printf ' · battery') · notifications · ⏻"
        local line uuid id state
        for line in "${PLAN_INSTANCES[@]}"; do
            IFS=$'\t' read -r uuid id state <<< "$line"
            info "$(printf '%-34s instance %-4s %s' "$uuid" "$id" "$state")"
        done
        for line in "${PLAN_DROPPED[@]}"; do info "removed from the panels: ${line}"; done
        for line in "${PLAN_SKIPPED[@]}"; do warn "not available, left out: $line"; done
        say "  Applets installed: ${EMPIRE_APPLETS[*]} → $APPLETS_DIR"
    fi
    say "  Themes: Cinnamon + GTK 'Empire-Mist' (layer over $BASE_THEME) → $THEME_DIR"
    say "          window borders 'Mint-Y' recoloured, buttons minimize · maximize · close on the right, title centred"
    say "          dark preference for libadwaita apps (org.x.apps.portal), if available"
    say "  Effects: window/workspace/menu/dialog animations, startup animation and scroll fade off (compositor stays on)"
    if (( DO_DESKTOPS )); then
        say "  Workspaces: exactly 3 — $(printf '%s, ' "${AGE_NAMES[@]}" | sed 's/, $//'); static, names shown in tooltips and the OSD"
    fi
    if (( HAS_TERMINAL )); then
        say "  GNOME Terminal: profile 'Empire Mist' (default), background #101820 opaque, font $MONO_FONT 11"
    fi
    if (( DO_SHELL )); then
        say "  Prompt 'Λ ~/dir ›' for: ${SHELLS[*]} (a marked block in each rc file)"
    fi
    say "  Not touched: wallpaper, keyboard layouts, app icons, fonts, kernel, drivers, Steam, Proton, OBS, power, boot, services, packages"
}

if (( DO_PANEL )); then
    plan_panel
fi
preview

if (( DRY_RUN )); then
    step "Dry run: nothing was changed"
    exit 0
fi

# ════════════════════════════════════════════════════════════════════════
# 3. Confirm
# ════════════════════════════════════════════════════════════════════════
step "Confirm"
ask "Apply these changes? (a backup is made first)" n || die "Cancelled: nothing was changed."

if (( DO_PANEL )) && [[ $PLAN_MODE == replace ]] && (( PANEL_COUNT > 0 )); then
    if ! ask "Replace your $PANEL_COUNT current panel(s) with the Empire bar? (No = keep them and add the bar)" y; then
        PLAN_MODE=keep
        plan_panel
        preview
        ask "Continue with this plan?" y || die "Cancelled: nothing was changed."
    fi
fi

WS_TARGET=${#AGE_NAMES[@]}
if (( DO_DESKTOPS )) && [[ $CUR_WS =~ ^[0-9]+$ ]] && (( CUR_WS > WS_TARGET )); then
    if ! ask "You have $CUR_WS workspaces; go down to $WS_TARGET? (windows on the extra ones move to the last one)" y; then
        DO_DESKTOPS=0
        info "Workspaces left as they are."
    fi
fi

# ════════════════════════════════════════════════════════════════════════
# 4. Backup
# ════════════════════════════════════════════════════════════════════════
step "Backing up"
STAMP=$(date +%Y%m%d-%H%M%S)
CUR_BACKUP="$EMPIRE_BACKUPS/$STAMP"
while [[ -e $CUR_BACKUP ]]; do STAMP="$STAMP-1"; CUR_BACKUP="$EMPIRE_BACKUPS/$STAMP"; done
mkdir -p -- "$CUR_BACKUP/files"
: > "$CUR_BACKUP/manifest.tsv"

dconf dump /org/cinnamon/ > "$CUR_BACKUP/dconf-org-cinnamon.ini"
dconf dump /org/gnome/terminal/ > "$CUR_BACKUP/dconf-gnome-terminal.ini"
dconf dump /org/x/apps/portal/ > "$CUR_BACKUP/dconf-x-apps-portal.ini"
if [[ -d $SPICES_DIR ]]; then
    cp -a -- "$SPICES_DIR" "$CUR_BACKUP/spices"
fi
for rc in "$HOME/.bashrc" "$HOME/.zshrc" "$CONFIG_HOME/fish/config.fish"; do
    if [[ -f $rc ]]; then
        rel=${rc#"$HOME"/}
        mkdir -p -- "$CUR_BACKUP/files/$(dirname -- "$rel")"
        cp -a -- "$rc" "$CUR_BACKUP/files/$rel"
    fi
done
{
    printf 'date\t%s\n' "$(date -Iseconds)"
    printf 'os\t%s\n' "$OS_NAME"
    printf 'cinnamon\t%s\n' "${CINNAMON_VERSION:-unknown}"
    printf 'session\t%s\n' "$SESSION_TYPE"
    printf 'options\tpanel=%s mode=%s shell=%s desktops=%s thickness=%s\n' \
        "$DO_PANEL" "$PLAN_MODE" "$DO_SHELL" "$DO_DESKTOPS" "$THICKNESS"
} > "$CUR_BACKUP/info.tsv"

ORIGINAL=$(original_backup)
if [[ -z $ORIGINAL ]]; then
    printf 'This is the state before Empire Cinnamon was first installed.\n' > "$CUR_BACKUP/ORIGINAL"
    ln -sfn -- "backups/$STAMP" "$EMPIRE_ORIGINAL"
    ORIGINAL=$CUR_BACKUP
    ok "Backup: $CUR_BACKUP (marked as original)"
else
    ok "Backup: $CUR_BACKUP (the original stays $ORIGINAL)"
fi

# ════════════════════════════════════════════════════════════════════════
# 5. Apply
# ════════════════════════════════════════════════════════════════════════
step "Applying"
WORK=$(mktemp -d)
trap 'rm -rf -- "$WORK"' EXIT

# ── files ──────────────────────────────────────────────────────────────
mkdir -p -- "$WORK/theme"
cp -R -- "$REPO_DIR/theme/$THEME_NAME" "$WORK/theme/"
sed -i "s/@BASE_THEME@/$BASE_THEME/g" \
    "$WORK/theme/$THEME_NAME/cinnamon/cinnamon.css" "$WORK/theme/$THEME_NAME/gtk-3.0/gtk.css"
cp -- "$WORK/theme/$THEME_NAME/gtk-3.0/gtk.css" "$WORK/theme/$THEME_NAME/gtk-3.0/gtk-dark.css"
if [[ -n $BASE_THEME_GTK4 ]]; then
    sed -i "s/@BASE_THEME_GTK4@/$BASE_THEME_GTK4/g" "$WORK/theme/$THEME_NAME/gtk-4.0/gtk.css"
else
    rm -rf -- "$WORK/theme/$THEME_NAME/gtk-4.0"
fi
if [[ -n $BASE_THEME_GTK2 ]]; then
    # GTK 2 has no override layer worth having: reuse Mint's dark theme as is.
    ln -s -- "$SYSTEM_THEMES_DIR/$BASE_THEME_GTK2/gtk-2.0" "$WORK/theme/$THEME_NAME/gtk-2.0"
fi
if [[ -f $SYSTEM_THEMES_DIR/$BASE_THEME/cinnamon/thumbnail.png ]]; then
    cp -- "$SYSTEM_THEMES_DIR/$BASE_THEME/cinnamon/thumbnail.png" "$WORK/theme/$THEME_NAME/cinnamon/thumbnail.png"
fi
install_tree "$WORK/theme/$THEME_NAME" "$THEME_DIR"
ok "Theme Empire-Mist → $THEME_DIR"

mkdir -p -- "$EMPIRE_HOME"
install_tree "$REPO_DIR/assets/icons" "$EMPIRE_HOME/icons"
MENU_ICON_PATH="$EMPIRE_HOME/icons/empire-lambda-symbolic.svg"

if (( DO_SHELL )); then
    install_tree "$REPO_DIR/config/shell" "$EMPIRE_HOME/shell"
fi

if (( DO_PANEL )); then
    for uuid in "${EMPIRE_APPLETS[@]}"; do
        install_tree "$REPO_DIR/applets/$uuid" "$APPLETS_DIR/$uuid"
    done
    ok "Applets → $APPLETS_DIR"
fi

# ── applet settings (before the panel keys, so Cinnamon loads them) ───────
if (( DO_PANEL )); then
    if id=$(instance_of menu@cinnamon.org); then
        f="$SPICES_DIR/menu@cinnamon.org/$id.json"
        json_set "$f" menu-custom true
        json_set "$f" menu-icon "\"$MENU_ICON_PATH\""
        json_set "$f" menu-icon-size "$MENU_ICON"
        json_set "$f" menu-label '""'
        ok "Menu: Λ icon (${MENU_ICON} px), no label"
    fi
    if id=$(instance_of calendar@cinnamon.org); then
        f="$SPICES_DIR/calendar@cinnamon.org/$id.json"
        json_set "$f" use-custom-format true
        json_set "$f" custom-format "$(printf '"%s"' "$CLOCK_FORMAT")"
        json_set "$f" custom-tooltip-format "$(printf '"%s"' "$TOOLTIP_FORMAT")"
        ok "Clock: \"$CLOCK_FORMAT\", tooltip \"$TOOLTIP_FORMAT\""
    fi
    # A new window-list instance (--keep-panels) starts with the pins of the old one.
    if id=$(instance_of grouped-window-list@cinnamon.org); then
        f="$SPICES_DIR/grouped-window-list@cinnamon.org/$id.json"
        if [[ ! -e $f ]]; then
            pinned=$ABSENT
            for old in "$SPICES_DIR"/grouped-window-list@cinnamon.org/*.json; do
                [[ -f $old ]] || continue
                pinned=$(py spices.py get "$old" pinned-apps)
                [[ $pinned != "$ABSENT" ]] && break
            done
            if [[ $pinned != "$ABSENT" ]]; then
                json_set "$f" pinned-apps "$pinned"
                ok "Window list: pinned apps copied from the existing window list"
            fi
        fi
    fi
    # Applet instances we create: their settings files go away on restore.
    for line in "${PLAN_INSTANCES[@]}"; do
        IFS=$'\t' read -r uuid id state <<< "$line"
        [[ $state == new ]] && mark_created "$SPICES_DIR/$uuid/$id.json"
    done
    for uuid in "${EMPIRE_APPLETS[@]}"; do
        mark_created "$SPICES_DIR/$uuid"
    done
fi

# ── panel ─────────────────────────────────────────────────────────────
if (( DO_PANEL )); then
    gs_set org.cinnamon next-applet-id "$PLAN_NEXT_ID"
    gs_set org.cinnamon panels-height "$(py layout.py upsert-strv "$(gs_get org.cinnamon panels-height)" "$PLAN_PANEL" "$THICKNESS")"
    gs_set_if org.cinnamon panels-autohide "$(py layout.py upsert-strv "$(gs_get org.cinnamon panels-autohide)" "$PLAN_PANEL" false)"
    gs_set_if org.cinnamon panel-zone-icon-sizes \
        "$(py layout.py upsert-zone "$(gs_get org.cinnamon panel-zone-icon-sizes)" "$PLAN_PANEL" "$ICON_COLOR" 0 "$ICON_SYMBOLIC")"
    gs_set_if org.cinnamon panel-zone-symbolic-icon-sizes \
        "$(py layout.py upsert-zone "$(gs_get org.cinnamon panel-zone-symbolic-icon-sizes)" "$PLAN_PANEL" "$ICON_SYMBOLIC" "$ICON_SYMBOLIC" "$ICON_SYMBOLIC")"
    gs_set org.cinnamon panels-enabled "$PLAN_PANELS"
    gs_set org.cinnamon enabled-applets "$PLAN_APPLETS"
    ok "Panel $PLAN_PANEL at the top of monitor $PLAN_MONITOR, ${THICKNESS} px"
fi

# ── themes ────────────────────────────────────────────────────────────
gs_set org.cinnamon.theme name "'$THEME_NAME'"
gs_set org.cinnamon.desktop.interface gtk-theme "'$THEME_NAME'"
gs_set org.cinnamon.desktop.wm.preferences theme "'Mint-Y'"
gs_set org.cinnamon.desktop.wm.preferences button-layout "':minimize,maximize,close'"
if gs_has org.x.apps.portal color-scheme; then
    gs_set org.x.apps.portal color-scheme "'prefer-dark'"
fi
ok "Themes: Cinnamon + GTK Empire-Mist, borders Mint-Y, buttons on the right"

# ── effects (the compositor itself is not touched) ─────────────────────
for key in desktop-effects-workspace desktop-effects desktop-effects-on-menus \
           desktop-effects-on-dialogs desktop-effects-change-size startup-animation enable-vfade; do
    gs_set_if org.cinnamon "$key" false
done
ok "Animations off"

# ── workspaces ────────────────────────────────────────────────────────
if (( DO_DESKTOPS )); then
    names=$(printf "'%s', " "${AGE_NAMES[@]}"); names="[${names%, }]"
    gs_set_if org.cinnamon.muffin dynamic-workspaces false
    gs_set org.cinnamon.desktop.wm.preferences num-workspaces "$WS_TARGET"
    gs_set org.cinnamon.desktop.wm.preferences workspace-names "$names"
    gs_set_if org.cinnamon workspace-osd-visible true
    ok "Workspaces: ${AGE_NAMES[*]}"
fi

# ── GNOME Terminal ────────────────────────────────────────────────────
if (( HAS_TERMINAL )); then
    prof="org.gnome.Terminal.Legacy.Profile:$TERMINAL_PROFILES:$TERMINAL_PROFILE_ID/"
    if [[ -z $(dconf list "$TERMINAL_PROFILES:$TERMINAL_PROFILE_ID/" 2>/dev/null) ]]; then
        manifest_has_line "dconfdir"$'\t'"$TERMINAL_PROFILES:$TERMINAL_PROFILE_ID/" \
            || manifest_add dconfdir "$TERMINAL_PROFILES:$TERMINAL_PROFILE_ID/"
    fi
    list=$(gs_get org.gnome.Terminal.ProfilesList list)
    if [[ $list != *"$TERMINAL_PROFILE_ID"* ]]; then
        list=$(py layout.py append-strv "$list" "$TERMINAL_PROFILE_ID")
    fi
    palette="['#16212B', '#C48888', '#8AB6A0', '#CEB88C', '#7AA2BE', '#9C9FBF', '#7EB8C4', '#B8D5E0', \
'#405462', '#D6A2A2', '#A6CCB8', '#E0CEA8', '#98BCD4', '#B8BAD4', '#A0CED6', '#DCEBF1']"
    gs_set "$prof" visible-name "'Empire Mist'"
    gs_set "$prof" use-theme-colors false
    gs_set "$prof" background-color "'#101820'"
    gs_set "$prof" foreground-color "'#B8D5E0'"
    gs_set "$prof" palette "$palette"
    gs_set "$prof" bold-color-same-as-fg true
    gs_set "$prof" cursor-colors-set true
    gs_set "$prof" cursor-background-color "'#B8D5E0'"
    gs_set "$prof" cursor-foreground-color "'#101820'"
    gs_set "$prof" highlight-colors-set true
    gs_set "$prof" highlight-background-color "'#253846'"
    gs_set "$prof" highlight-foreground-color "'#DCEBF1'"
    gs_set "$prof" use-transparent-background false
    gs_set "$prof" cursor-shape "'ibeam'"
    gs_set "$prof" scrollbar-policy "'never'"
    if [[ $MONO_FONT != Monospace ]]; then
        gs_set "$prof" use-system-font false
        gs_set "$prof" font "'$MONO_FONT 11'"
    fi
    gs_set org.gnome.Terminal.ProfilesList list "$list"
    gs_set org.gnome.Terminal.ProfilesList default "'$TERMINAL_PROFILE_ID'"
    ok "GNOME Terminal: profile 'Empire Mist' is the default"
fi

# ── prompt ────────────────────────────────────────────────────────────
if (( DO_SHELL )); then
    for sh in "${SHELLS[@]}"; do
        case $sh in
            bash) rc="$HOME/.bashrc" ;;
            zsh)  rc="$HOME/.zshrc" ;;
            fish) rc="$CONFIG_HOME/fish/config.fish" ;;
        esac
        line="[ -r \"$EMPIRE_HOME/shell/prompt.$sh\" ] && source \"$EMPIRE_HOME/shell/prompt.$sh\""
        [[ $sh == fish ]] && line="test -r \"$EMPIRE_HOME/shell/prompt.fish\"; and source \"$EMPIRE_HOME/shell/prompt.fish\""
        rc_add_block "$rc" "$line"
        ok "Prompt → $rc"
    done
fi

# ── keep the original backup complete ────────────────────────────────────
# Keys and files first touched by this run (e.g. a battery that appeared later)
# get their pre-Empire value added to the original backup.
if [[ $ORIGINAL != "$CUR_BACKUP" ]]; then
    added=0
    while IFS= read -r line; do
        IFS=$'\t' read -r kind path key _ <<< "$line"
        case $kind in
            key|rcblock) prefix="$kind"$'\t'"$path"$'\t' ;;
            json) prefix="$kind"$'\t'"$path"$'\t'"$key"$'\t' ;;
            *) prefix="$kind"$'\t'"$path" ;;
        esac
        if [[ $kind == created || $kind == createddir || $kind == dconfdir ]]; then
            grep -qxF -- "$line" "$ORIGINAL/manifest.tsv" && continue
        elif manifest_has "$prefix" "$ORIGINAL/manifest.tsv"; then
            continue
        fi
        # Settings inside something Empire created are removed with it on restore.
        if [[ $kind == json ]] && grep -qxF -- "created"$'\t'"$path" "$ORIGINAL/manifest.tsv"; then
            continue
        fi
        if [[ $kind == key ]] && KEYPATH="$path" \
                awk -F'\t' '$1 == "dconfdir" && index(ENVIRON["KEYPATH"], $2) == 1 { f = 1 } END { exit !f }' \
                "$ORIGINAL/manifest.tsv"; then
            continue
        fi
        printf '%s\n' "$line" >> "$ORIGINAL/manifest.tsv"
        added=$((added + 1))
    done < "$CUR_BACKUP/manifest.tsv"
    if [[ -d $CUR_BACKUP/spices ]]; then
        mkdir -p -- "$ORIGINAL/spices"
        cp -an -- "$CUR_BACKUP/spices/." "$ORIGINAL/spices/"
    fi
    (( added )) && info "Added $added newly touched setting(s) to the original backup"
fi

# ════════════════════════════════════════════════════════════════════════
# 6. Reload
# ════════════════════════════════════════════════════════════════════════
step "Reloading Cinnamon"
RELOADED=0
if cinnamon_reload; then
    RELOADED=1
    ok "Cinnamon reloaded"
fi

# ════════════════════════════════════════════════════════════════════════
# 7. Verify
# ════════════════════════════════════════════════════════════════════════
step "Verifying"
FAILS=0
check() {  # check "description" command…
    local what=$1; shift
    if "$@"; then ok "$what"; else warn "FAILED: $what"; FAILS=$((FAILS + 1)); fi
}
# shellcheck disable=SC2317  # both are called through check()
key_is() { [[ $(gs_get "$1" "$2") == "$3" ]]; }
# shellcheck disable=SC2317
json_is() { [[ $(py spices.py get "$1" "$2") == "$3" ]]; }

check "Cinnamon theme is Empire-Mist" key_is org.cinnamon.theme name "'$THEME_NAME'"
check "GTK theme is Empire-Mist" key_is org.cinnamon.desktop.interface gtk-theme "'$THEME_NAME'"
check "Theme files in place" test -f "$THEME_DIR/cinnamon/cinnamon.css" -a -f "$THEME_DIR/gtk-3.0/gtk.css"
check "Theme imports $BASE_THEME" grep -q "/$BASE_THEME/cinnamon/cinnamon.css" "$THEME_DIR/cinnamon/cinnamon.css"
check "Base theme stylesheet exists" test -f "$SYSTEM_THEMES_DIR/$BASE_THEME/cinnamon/cinnamon.css"
check "Window buttons on the right" key_is org.cinnamon.desktop.wm.preferences button-layout "':minimize,maximize,close'"
check "Workspace animations off" key_is org.cinnamon desktop-effects-workspace false
if (( DO_PANEL )); then
    check "Panel list" key_is org.cinnamon panels-enabled "$PLAN_PANELS"
    check "Applet list" key_is org.cinnamon enabled-applets "$PLAN_APPLETS"
    check "Panel height ${THICKNESS} px" test "$(py layout.py strv-get "$(gs_get org.cinnamon panels-height)" "$PLAN_PANEL")" = "$THICKNESS"
    for uuid in "${EMPIRE_APPLETS[@]}"; do
        check "Applet $uuid installed" test -f "$APPLETS_DIR/$uuid/applet.js" -a -f "$APPLETS_DIR/$uuid/metadata.json"
    done
    if id=$(instance_of menu@cinnamon.org); then
        check "Menu uses the Λ icon" json_is "$SPICES_DIR/menu@cinnamon.org/$id.json" menu-icon "\"$MENU_ICON_PATH\""
    fi
    if id=$(instance_of calendar@cinnamon.org); then
        check "Clock format" json_is "$SPICES_DIR/calendar@cinnamon.org/$id.json" use-custom-format true
    fi
    if (( RELOADED )); then
        running=$(cinnamon_running_applets)
        for uuid in "${EMPIRE_APPLETS[@]}" calendar@cinnamon.org menu@cinnamon.org grouped-window-list@cinnamon.org; do
            check "Cinnamon is running $uuid" grep -qxF "$uuid" <<< "$running"
        done
    else
        info "Cinnamon not reloaded here: the running-applet check is skipped"
    fi
fi
if (( DO_DESKTOPS )); then
    check "3 workspaces" key_is org.cinnamon.desktop.wm.preferences num-workspaces "$WS_TARGET"
    check "Workspace names" key_is org.cinnamon.desktop.wm.preferences workspace-names "$names"
fi
if (( HAS_TERMINAL )); then
    check "Terminal profile is the default" key_is org.gnome.Terminal.ProfilesList default "'$TERMINAL_PROFILE_ID'"
    check "Terminal background #101820" key_is "$prof" background-color "'#101820'"
fi
if (( DO_SHELL )); then
    for sh in "${SHELLS[@]}"; do
        case $sh in bash) rc="$HOME/.bashrc" ;; zsh) rc="$HOME/.zshrc" ;; fish) rc="$CONFIG_HOME/fish/config.fish" ;; esac
        check "Prompt block in $rc" rc_has_block "$rc"
    done
fi

step "Done"
if (( FAILS )); then
    warn "$FAILS check(s) failed — see above. ./restore.sh puts everything back."
fi
say "  Backup: $CUR_BACKUP"
say "  Undo everything: ./restore.sh"
say ""
say "  Check by eye (no script can see these):"
say "   - the bar is at the top, ${THICKNESS} px, opaque; the clock is centred on the screen"
say "   - Λ opens the menu; I II III switch workspaces (click and mouse wheel); tooltips show the age names"
say "   - apps show their own icons; the running/active indicators are visible"
say "   - Steam/Discord appear in the tray; keyboard, network, sound$( (( HAS_BATTERY )) && printf ', battery') work"
say "   - ⏻ locks, sleeps, logs out, restarts and shuts down (the last three ask first)"
say "   - Steam, AoE II: DE and OBS behave as before"
(( DO_SHELL )) && say "  Open a new terminal to see the prompt."
exit $(( FAILS > 0 ))
