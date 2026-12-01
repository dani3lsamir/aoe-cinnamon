#!/usr/bin/env bash
# Empire Cinnamon — Mist Edition: undo the installer.
#
#   ./restore.sh                 back to the state before the FIRST install ("original")
#   ./restore.sh --list          list the backups
#   ./restore.sh --from DIR      back to the state saved in a given backup
#                                (DIR or just its name, e.g. 20261201-093000)
#
# Settings are restored key by key: changes you made later to other settings
# are kept. Only what the installer created is deleted; backups are kept.
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/common.sh
source "$REPO_DIR/lib/common.sh"

FROM=""
LIST=0

usage() {
    cat <<EOF
Empire Cinnamon — Mist Edition: restore

Usage: ./restore.sh [options]

  (no option)     Restore the state before Empire Cinnamon was first installed.
  --list          List the backups in $EMPIRE_BACKUPS
  --from BACKUP   Restore the state saved in BACKUP (a path or a name from --list).
  -y, --yes       Do not ask for confirmation.
  -h, --help      This help.
EOF
}

while (( $# )); do
    case $1 in
        --list) LIST=1 ;;
        --from) FROM=${2:-}; [[ -n $FROM ]] || die "--from needs a backup"; shift ;;
        --from=*) FROM=${1#*=} ;;
        -y|--yes) ASSUME_YES=1 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; die "Unknown option: $1" ;;
    esac
    shift
done

(( EUID != 0 )) || [[ ${EMPIRE_ALLOW_ROOT:-0} == 1 ]] || die "Run as your normal user, not root."

if (( LIST )); then
    step "Backups"
    original=$(original_backup)
    found=0
    while read -r name; do
        [[ -n $name ]] || continue
        found=1
        dir="$EMPIRE_BACKUPS/$name"
        tag=""
        [[ $dir == "$original" ]] && tag="  ← original (default for ./restore.sh)"
        cinn=$(awk -F'\t' '$1 == "cinnamon" { print $2 }' "$dir/info.tsv" 2>/dev/null || true)
        opts=$(awk -F'\t' '$1 == "options" { print $2 }' "$dir/info.tsv" 2>/dev/null || true)
        say "  $name  Cinnamon ${cinn:-?}  $opts$tag"
    done < <(list_backups)
    (( found )) || info "No backups yet."
    exit 0
fi

for cmd in gsettings dconf gdbus python3; do
    have "$cmd" || die "Missing '$cmd'."
done

if [[ -n $FROM ]]; then
    [[ -d $FROM ]] || FROM="$EMPIRE_BACKUPS/$FROM"
    [[ -d $FROM ]] || die "No such backup: $FROM (see ./restore.sh --list)"
    BACKUP=$(readlink -f -- "$FROM")
else
    BACKUP=$(original_backup)
    [[ -n $BACKUP ]] || die "No original backup in $EMPIRE_HOME: Empire Cinnamon was not installed for this user."
fi
MANIFEST="$BACKUP/manifest.tsv"
[[ -f $MANIFEST ]] || die "$BACKUP has no manifest.tsv"

step "Restoring from $BACKUP"
count() { awk -F'\t' -v k="$1" '$1 == k' "$MANIFEST" | wc -l; }
info "$(count key) setting(s), $(count json) applet setting(s), $(count created) installed item(s), $(count rcblock) shell rc block(s)"
ask "Restore this state? (Cinnamon restarts once)" y || die "Cancelled: nothing was changed."

# 1. Applet settings files that disappeared (Cinnamon deletes the settings of
#    applets taken off a panel). Done first, so the old applets find them when
#    the panel keys come back. Files that exist are left alone here.
if [[ -d $BACKUP/spices ]]; then
    restored_files=0
    while IFS= read -r -d '' file; do
        rel=${file#"$BACKUP/spices/"}
        target="$SPICES_DIR/$rel"
        if [[ ! -e $target ]]; then
            mkdir -p -- "$(dirname -- "$target")"
            cp -a -- "$file" "$target"
            restored_files=$((restored_files + 1))
        fi
    done < <(find "$BACKUP/spices" -type f -name '*.json' -print0)
    (( restored_files )) && ok "Applet settings files put back: $restored_files"
fi

# 2. Individual applet settings that the installer changed (menu icon, clock format…).
while IFS=$'\t' read -r kind file key value; do
    [[ $kind == json ]] || continue
    py spices.py restore "$file" "$key" "$value"
done < "$MANIFEST"
# Files whose settings now match the backup get the backup's exact bytes back.
while IFS= read -r file; do
    saved="$BACKUP/spices/${file#"$SPICES_DIR/"}"
    py spices.py settle "$file" "$saved"
done < <(awk -F'\t' '$1 == "json" { print $2 }' "$MANIFEST" | sort -u)
ok "Applet settings restored"

# 3. gsettings/dconf keys, one by one.
keys=0
while IFS=$'\t' read -r kind path value; do
    [[ $kind == key ]] || continue
    if [[ $value == "$UNSET" ]]; then
        dconf reset "$path"
    else
        dconf write "$path" "$value"
    fi
    keys=$((keys + 1))
done < "$MANIFEST"
ok "Settings restored: $keys"

# 4. dconf directories the installer created (the GNOME Terminal profile).
while IFS=$'\t' read -r kind path; do
    [[ $kind == dconfdir ]] || continue
    [[ $path == "$TERMINAL_PROFILES:"*/ ]] || { warn "not resetting $path"; continue; }
    dconf reset -f "$path"
    ok "Removed dconf $path"
done < "$MANIFEST"

# 5. Shell rc files: only the marked block is removed; the rest of the file
#    (including your later edits) stays.
while IFS=$'\t' read -r kind rc created; do
    [[ $kind == rcblock ]] || continue
    rc_remove_block "$rc"
    if [[ $created == 1 && -f $rc && -z $(tr -d '[:space:]' < "$rc") ]]; then
        rm -f -- "$rc"
    fi
    ok "Prompt removed from $rc"
done < "$MANIFEST"

# 6. Files and folders the installer created.
while IFS=$'\t' read -r kind path; do
    [[ $kind == created ]] || continue
    [[ -e $path || -L $path ]] || continue
    safe_remove "$path"
done < "$MANIFEST"
ok "Installed files removed"

# 7. Folders the installer had to create, deepest first, only if now empty.
while IFS= read -r dir; do
    [[ -d $dir && $dir == "$HOME"/* ]] || continue
    rmdir -- "$dir" 2>/dev/null || true
done < <(awk -F'\t' '$1 == "createddir" { print length($2) "\t" $2 }' "$MANIFEST" | sort -rn | cut -f2-)

step "Reloading Cinnamon"
if cinnamon_reload; then
    ok "Cinnamon reloaded"
fi

step "Done"
say "  The backups stay in $EMPIRE_BACKUPS (delete them yourself when you no longer need them)."
say "  Open a new terminal to get your previous prompt back."
