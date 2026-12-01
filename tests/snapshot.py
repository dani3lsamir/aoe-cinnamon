#!/usr/bin/env python3
"""Print a stable fingerprint of a directory tree (type, mode, sha256 / link target).

Used by the tests to prove that restore.sh leaves $HOME byte-for-byte as it was.
Usage: snapshot.py ROOT [EXCLUDE_RELATIVE_PATH …]
"""
import hashlib
import os
import stat
import sys

root = sys.argv[1]
excluded = {os.path.normpath(p) for p in sys.argv[2:]}

for dirpath, dirnames, filenames in os.walk(root, followlinks=False):
    rel_dir = os.path.relpath(dirpath, root)
    dirnames[:] = sorted(d for d in dirnames if os.path.normpath(os.path.join(rel_dir, d)) not in excluded)
    if rel_dir != ".":
        print("D %s %o" % (rel_dir, stat.S_IMODE(os.lstat(dirpath).st_mode)))
    for name in sorted(filenames + [d for d in os.listdir(dirpath) if os.path.islink(os.path.join(dirpath, d)) and os.path.isdir(os.path.join(dirpath, d))]):
        rel = os.path.normpath(os.path.join(rel_dir, name))
        if rel in excluded:
            continue
        full = os.path.join(dirpath, name)
        st = os.lstat(full)
        if stat.S_ISLNK(st.st_mode):
            print("L %s -> %s" % (rel, os.readlink(full)))
        else:
            with open(full, "rb") as fh:
                digest = hashlib.sha256(fh.read()).hexdigest()[:20]
            print("F %s %o %s" % (rel, stat.S_IMODE(st.st_mode), digest))
