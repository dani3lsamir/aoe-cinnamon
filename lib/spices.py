#!/usr/bin/env python3
"""Read and edit Cinnamon applet settings files (~/.config/cinnamon/spices/<uuid>/<id>.json).

Part of Empire Cinnamon — Mist Edition. Standard library only.

Cinnamon stores each setting as {"type": …, "default": …, "value": …, …} plus a
"__md5__" of the applet's settings-schema.json. When the md5 is missing or
different, Cinnamon runs its "upgrade" step on load: it rebuilds the file from
the schema and keeps every stored "value" that passes its sanity check. So we
only ever touch "value" and drop "__md5__", and Cinnamon does the rest.

Usage:
  spices.py get     FILE KEY          -> JSON of the value, or __ABSENT__
  spices.py set     FILE KEY JSON     -> set value (creates the file if needed)
  spices.py unset   FILE KEY          -> remove the key's stored value
  spices.py restore FILE KEY JSON|__ABSENT__
  spices.py settle  FILE BACKUP       -> if FILE now holds the same settings as
                                         BACKUP (ignoring "__md5__"), copy BACKUP
                                         over it byte for byte
"""

import json
import os
import shutil
import sys
import tempfile

ABSENT = "__ABSENT__"


def load(path):
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        return data if isinstance(data, dict) else {}
    except FileNotFoundError:
        return {}
    except (OSError, ValueError):
        # Corrupt file: Cinnamon would rebuild it anyway.
        return {}


def save(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".empire-", suffix=".json")
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=4, ensure_ascii=False)
        fh.write("\n")
    os.replace(tmp, path)


def cmd_get(path, key):
    data = load(path)
    entry = data.get(key)
    if isinstance(entry, dict) and "value" in entry:
        print(json.dumps(entry["value"], ensure_ascii=False))
    else:
        print(ABSENT)


def cmd_set(path, key, raw):
    value = json.loads(raw)
    data = load(path)
    entry = data.get(key)
    if not isinstance(entry, dict):
        entry = {}
    entry["value"] = value
    data[key] = entry
    data.pop("__md5__", None)
    save(path, data)


def cmd_unset(path, key):
    if not os.path.exists(path):
        return
    data = load(path)
    entry = data.get(key)
    if isinstance(entry, dict) and "value" in entry:
        if set(entry) == {"value"}:
            del data[key]
        else:
            entry.pop("value", None)
        data.pop("__md5__", None)
        save(path, data)


def cmd_settle(path, backup):
    if not (os.path.isfile(path) and os.path.isfile(backup)):
        return
    current, saved = load(path), load(backup)
    current.pop("__md5__", None)
    saved.pop("__md5__", None)
    if current == saved:
        shutil.copy2(backup, path)


def main(argv):
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    cmd, path, key = argv[0], argv[1], argv[2]
    if cmd == "get":
        cmd_get(path, key)
    elif cmd == "set" and len(argv) == 4:
        cmd_set(path, key, argv[3])
    elif cmd == "settle":
        cmd_settle(path, key)
    elif cmd == "unset":
        cmd_unset(path, key)
    elif cmd == "restore" and len(argv) == 4:
        if argv[3] == ABSENT:
            cmd_unset(path, key)
        elif os.path.exists(path):
            cmd_set(path, key, argv[3])
    else:
        print(__doc__, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
