# shellcheck shell=bash disable=SC2034  # variables are used by the sourcing scripts
# Shared helpers for install.sh and restore.sh. Sourced, never executed.
#
# Empire Cinnamon — Mist Edition. MIT licence.

CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

# Only the test-suite sets this: it points /etc, /sys and /usr/share at a fake tree.
SYSROOT="${EMPIRE_SYSROOT:-}"

EMPIRE_HOME="$DATA_HOME/empire-cinnamon"          # installed assets + backups
EMPIRE_BACKUPS="$EMPIRE_HOME/backups"
EMPIRE_ORIGINAL="$EMPIRE_HOME/original"           # symlink → the pre-install backup
THEME_NAME="Empire-Mist"
THEME_DIR="$HOME/.themes/$THEME_NAME"
APPLETS_DIR="$DATA_HOME/cinnamon/applets"
SPICES_DIR="$CONFIG_HOME/cinnamon/spices"
SYSTEM_APPLETS_DIR="$SYSROOT/usr/share/cinnamon/applets"
SYSTEM_THEMES_DIR="$SYSROOT/usr/share/themes"
MARKER_FILE=".empire-cinnamon"                    # dropped in every directory we create

UNSET="__EMPIRE_UNSET__"                          # key had no user value (schema default)
ABSENT="__ABSENT__"                               # JSON setting had no stored value
ASSUME_YES="${ASSUME_YES:-0}"

EMPIRE_APPLETS=("empire-ages@empire-mist" "empire-power@empire-mist")
TERMINAL_PROFILE_ID="5e1d3c2b-8f4a-4b6e-9c7d-0a1b2c3d4e5f"   # fixed: reinstalls reuse it
TERMINAL_PROFILES="/org/gnome/terminal/legacy/profiles:/"

# ── output ────────────────────────────────────────────────────────────────
if [[ -t 1 ]]; then
    C_MIST=$'\e[38;2;184;213;224m'; C_DIM=$'\e[38;2;134;160;172m'
    C_BOLD=$'\e[1m'; C_RESET=$'\e[0m'
else
    C_MIST=""; C_DIM=""; C_BOLD=""; C_RESET=""
fi

say()     { printf '%s\n' "$*"; }
step()    { printf '\n%s%sΛ %s%s\n' "$C_BOLD" "$C_MIST" "$*" "$C_RESET"; }
info()    { printf '  %s·%s %s\n' "$C_DIM" "$C_RESET" "$*"; }
ok()      { printf '  %s✓%s %s\n' "$C_MIST" "$C_RESET" "$*"; }
warn()    { printf '  %s!%s %s\n' "$C_BOLD" "$C_RESET" "$*" >&2; }
die()     { printf '\n%s✗ %s%s\n' "$C_BOLD" "$*" "$C_RESET" >&2; exit 1; }

# ask "question" [default y|n] → 0 for yes
ask() {
    local question=$1 default=${2:-n} answer hint="[y/N]"
    [[ $default == y ]] && hint="[Y/n]"
    if [[ $ASSUME_YES == 1 ]]; then
        info "$question $hint → yes (--yes)"
        return 0
    fi
    if [[ ! -t 0 ]]; then
        info "$question $hint → $default (no terminal)"
        [[ $default == y ]]
        return
    fi
    read -r -p "  ? $question $hint " answer || answer=""
    answer=${answer:-$default}
    [[ $answer == [yYsS]* ]]
}

have() { command -v "$1" >/dev/null 2>&1; }

py() { python3 "$REPO_DIR/lib/$1" "${@:2}"; }

# ── gsettings / dconf ─────────────────────────────────────────────────────
# Every key is recorded by its dconf path, so restore.sh can put back the old
# value — or reset the key to its default if it never had a user value.

schema_path() {  # schema_path SCHEMA → dconf directory of a (non-relocatable) schema
    case $1 in
        org.cinnamon)                        printf '/org/cinnamon/' ;;
        org.cinnamon.theme)                  printf '/org/cinnamon/theme/' ;;
        org.cinnamon.muffin)                 printf '/org/cinnamon/muffin/' ;;
        org.cinnamon.desktop.interface)      printf '/org/cinnamon/desktop/interface/' ;;
        org.cinnamon.desktop.wm.preferences) printf '/org/cinnamon/desktop/wm/preferences/' ;;
        org.x.apps.portal)                   printf '/org/x/apps/portal/' ;;
        org.gnome.Terminal.ProfilesList)     printf '%s' "$TERMINAL_PROFILES" ;;
        *:/*)                                printf '%s' "${1#*:}" ;;   # relocatable schema:path
        *) return 1 ;;
    esac
}

gs_has() {  # gs_has SCHEMA KEY → 0 if the schema is installed and has KEY
    gsettings list-keys "$1" 2>/dev/null | grep -qxF -- "$2"
}

gs_get() { gsettings get "$1" "$2" 2>/dev/null; }

manifest_add() {  # tab-separated record in the current backup's manifest
    local IFS=$'\t'
    printf '%s\n' "$*" >> "$CUR_BACKUP/manifest.tsv"
}

manifest_has() {  # manifest_has PREFIX [FILE] → FILE has a line starting with PREFIX
    local file=${2:-$CUR_BACKUP/manifest.tsv}
    [[ -f $file ]] || return 1
    PREFIX=$1 awk 'index($0, ENVIRON["PREFIX"]) == 1 { found = 1; exit } END { exit !found }' "$file"
}

manifest_has_line() {  # exact line match
    [[ -f $CUR_BACKUP/manifest.tsv ]] && grep -qxF -- "$*" "$CUR_BACKUP/manifest.tsv"
}

record_key() {  # record_key DCONF_PATH → store its current user value once per backup
    local path=$1 value
    manifest_has "key"$'\t'"$path"$'\t' && return 0
    value=$(dconf read "$path" 2>/dev/null || true)
    [[ -n $value ]] || value=$UNSET
    manifest_add key "$path" "$value"
}

gs_set() {  # gs_set SCHEMA KEY GVARIANT
    local schema=$1 key=$2 value=$3 dir
    dir=$(schema_path "$schema") || die "internal: unknown schema $schema"
    record_key "$dir$key"
    gsettings set "$schema" "$key" "$value"
}

gs_set_if() {  # like gs_set, but skips keys this Cinnamon version does not have
    if gs_has "$1" "$2"; then
        gs_set "$@"
    else
        info "skipped $1 $2 (not in this version)"
    fi
}

# ── applet settings (JSON) ─────────────────────────────────────────────────

json_set() {  # json_set FILE KEY JSON  (records the old value first)
    local file=$1 key=$2 value=$3 old
    ensure_dir "$(dirname -- "$file")"
    if [[ ! -e $file ]]; then
        manifest_has_line "created"$'\t'"$file" || manifest_add created "$file"
    elif ! manifest_has "json"$'\t'"$file"$'\t'"$key"$'\t'; then
        old=$(py spices.py get "$file" "$key")
        manifest_add json "$file" "$key" "$old"
    fi
    py spices.py set "$file" "$key" "$value"
}

# ── files we create ────────────────────────────────────────────────────────

ensure_dir() {  # ensure_dir DIR → mkdir -p, recording every level that did not exist
    local dir=$1 missing=()
    while [[ ! -d $dir && $dir == "$HOME"/* ]]; do
        missing=("$dir" "${missing[@]}")
        dir=$(dirname -- "$dir")
    done
    local d
    for d in "${missing[@]}"; do
        mkdir -- "$d"
        manifest_has_line "createddir"$'\t'"$d" || manifest_add createddir "$d"
    done
    mkdir -p -- "$1"
}

mark_created() {  # mark_created PATH → restore.sh will delete it
    manifest_has_line "created"$'\t'"$1" || manifest_add created "$1"
}

install_tree() {  # install_tree SRC DEST  (replaces DEST, adds our marker)
    local src=$1 dest=$2
    if [[ -e $dest && ! -e $dest/$MARKER_FILE ]]; then
        die "$dest exists and was not created by Empire Cinnamon; move it away first"
    fi
    rm -rf -- "$dest"
    ensure_dir "$(dirname -- "$dest")"
    cp -R -- "$src" "$dest"
    printf 'Installed by Empire Cinnamon — Mist Edition. Removed by restore.sh.\n' > "$dest/$MARKER_FILE"
    mark_created "$dest"
}

# Removal is limited to the places the installer writes to.
safe_remove() {
    local target=$1
    case $target in
        "$THEME_DIR"|"$APPLETS_DIR"/empire-*@empire-mist|"$SPICES_DIR"/*|"$EMPIRE_HOME"/icons|"$EMPIRE_HOME"/shell|"$CONFIG_HOME"/fish/config.fish)
            ;;
        *) warn "not removing $target (outside the paths Empire Cinnamon manages)"; return 0 ;;
    esac
    [[ $target == "$EMPIRE_BACKUPS"* ]] && return 0
    rm -rf -- "$target"
}

# ── shell rc blocks ────────────────────────────────────────────────────────
BLOCK_BEGIN="# >>> empire-cinnamon prompt >>>"
BLOCK_END="# <<< empire-cinnamon prompt <<<"

rc_has_block() { [[ -f $1 ]] && grep -qF "$BLOCK_BEGIN" "$1"; }

rc_add_block() {  # rc_add_block RCFILE SOURCE_LINE
    local rc=$1 line=$2 created=0
    [[ -e $rc ]] || created=1
    ensure_dir "$(dirname -- "$rc")"
    if rc_has_block "$rc"; then
        rc_remove_block "$rc"
    fi
    manifest_has "rcblock"$'\t'"$rc"$'\t' || manifest_add rcblock "$rc" "$created"
    {
        [[ -s $rc ]] && printf '\n'
        printf '%s\n%s\n%s\n' "$BLOCK_BEGIN" "$line" "$BLOCK_END"
    } >> "$rc"
}

rc_remove_block() {
    [[ -f $1 ]] || return 0
    local tmp
    tmp=$(mktemp)
    # Drops the block and the single blank line the installer puts before it.
    awk -v b="$BLOCK_BEGIN" -v e="$BLOCK_END" '
        $0 == b { skip = 1; held = 0; next }
        $0 == e { skip = 0; next }
        skip { next }
        held { print ""; held = 0 }
        $0 == "" { held = 1; next }
        { print }
        END { if (held) print "" }
    ' "$1" > "$tmp"
    cat "$tmp" > "$1"
    rm -f "$tmp"
}

# ── Cinnamon over D-Bus ────────────────────────────────────────────────────

cinnamon_call() {  # cinnamon_call METHOD [ARGS…]
    gdbus call --session --timeout 5 --dest org.Cinnamon --object-path /org/Cinnamon \
        --method "org.Cinnamon.$1" "${@:2}"
}

cinnamon_running() {
    gdbus call --session --timeout 2 --dest org.Cinnamon --object-path /org/Cinnamon \
        --method org.freedesktop.DBus.Properties.Get org.Cinnamon CinnamonVersion >/dev/null 2>&1
}

# Restart Cinnamon in place (X11 only: on Wayland it would end the session).
cinnamon_reload() {
    if ! cinnamon_running; then
        warn "Cinnamon is not running on this session bus: changes apply at the next login"
        return 1
    fi
    if [[ ${XDG_SESSION_TYPE:-x11} == wayland ]]; then
        info "Wayland session: reloading the theme and applets instead of restarting Cinnamon"
        cinnamon_call ReloadTheme >/dev/null 2>&1 || true
        local uuid
        for uuid in menu@cinnamon.org calendar@cinnamon.org grouped-window-list@cinnamon.org "${EMPIRE_APPLETS[@]}"; do
            cinnamon_call ReloadXlet "$uuid" APPLET >/dev/null 2>&1 || true
        done
        return 0
    fi
    # The process re-executes itself, so the call may not get an answer.
    cinnamon_call RestartCinnamon false >/dev/null 2>&1 || true
    local i
    sleep 2
    for i in $(seq 1 40); do
        cinnamon_running && return 0
        sleep 0.5
    done
    warn "Cinnamon did not answer within 20 s after the restart (press Ctrl+Alt+Esc to restart it)"
    return 1
}

cinnamon_running_applets() {  # → one uuid per line (empty if Cinnamon is not reachable)
    cinnamon_call GetRunningXletUUIDs applet 2>/dev/null | grep -o "'[^']*'" | tr -d "'" || true
}

# ── backups ────────────────────────────────────────────────────────────────

list_backups() {
    [[ -d $EMPIRE_BACKUPS ]] || return 0
    find "$EMPIRE_BACKUPS" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort
}

original_backup() {  # prints the path of the "original" backup, if any
    if [[ -L $EMPIRE_ORIGINAL && -d $EMPIRE_ORIGINAL ]]; then
        readlink -f -- "$EMPIRE_ORIGINAL"
    fi
}
