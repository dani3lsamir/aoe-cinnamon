#!/usr/bin/env python3
"""Plan the Empire bar for Cinnamon's org.cinnamon panel/applet keys.

Part of Empire Cinnamon — Mist Edition. Standard library only.

Formats (Cinnamon 6.x, js/ui/appletManager.js and js/ui/panel.js):
  enabled-applets  as  'panel<P>:<left|center|right>:<order>:<uuid>:<instance-id>'
  panels-enabled   as  '<P>:<monitor>:<top|bottom|left|right>'
  panels-height    as  '<P>:<px>'      (same "<P>:<value>" shape for panels-autohide…)
  panel-zone-*-sizes s  JSON list of {"panelId": P, "left": …, "center": …, "right": …}

Sub-commands (all print to stdout; errors exit 1 with a message on stderr):
  plan --applets GV --panels GV --next N --mode replace|keep --battery 0|1
       --applet-dir DIR [--extra-uuid UUID …]
      -> tab-separated records, see emit() below.
  upsert-strv GV PANEL VALUE          -> GVariant 'as' with "<PANEL>:<VALUE>" set
  upsert-zone JSON PANEL L C R        -> GVariant string with the zone entry set
  strv-get GV PANEL                   -> value stored for PANEL, or empty
  append-strv GV ITEM                 -> GVariant 'as' with ITEM appended (if missing)
"""

import ast
import json
import os
import sys

EMPIRE_AGES = "empire-ages@empire-mist"
EMPIRE_POWER = "empire-power@empire-mist"
EMPIRE_UUIDS = {EMPIRE_AGES, EMPIRE_POWER}

# uuid -> max-instances when metadata.json cannot be read (Cinnamon 6.6 values;
# a missing key means 1).
FALLBACK_MAX = {
    "menu@cinnamon.org": -1,
    "grouped-window-list@cinnamon.org": -1,
    "calendar@cinnamon.org": -1,
    "xapp-status@cinnamon.org": -1,
    "keyboard@cinnamon.org": -1,
    EMPIRE_AGES: -1,
}


def layout(battery):
    """The Empire bar, left to right."""
    right = [
        "systray@cinnamon.org",        # legacy tray icons (XEmbed)
        "xapp-status@cinnamon.org",    # Steam, Discord, Bluetooth… (StatusNotifier/XApp)
        "keyboard@cinnamon.org",
        "network@cinnamon.org",
        "sound@cinnamon.org",
    ]
    if battery:
        right.append("power@cinnamon.org")
    right += ["notifications@cinnamon.org", EMPIRE_POWER]
    return (
        [("left", u) for u in ("menu@cinnamon.org", EMPIRE_AGES, "grouped-window-list@cinnamon.org")]
        + [("center", "calendar@cinnamon.org")]
        + [("right", u) for u in right]
    )


# ------------------------------------------------------------------ GVariant

def parse_strv(text):
    text = (text or "").strip()
    if text.startswith("@as"):
        text = text[3:].strip()
    if not text:
        return []
    value = ast.literal_eval(text)
    if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
        raise ValueError("not a string array: %r" % text)
    return value


def gv_string(s):
    return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"


def gv_strv(items):
    if not items:
        return "@as []"
    return "[" + ", ".join(gv_string(i) for i in items) + "]"


# ------------------------------------------------------------------ helpers

def max_instances(uuid, applet_dir):
    if uuid in EMPIRE_UUIDS:
        return -1 if uuid == EMPIRE_AGES else 1
    meta = os.path.join(applet_dir, uuid, "metadata.json")
    try:
        with open(meta, encoding="utf-8") as fh:
            value = json.load(fh).get("max-instances")
        return int(value) if value is not None else 1
    except (OSError, ValueError):
        return FALLBACK_MAX.get(uuid, 1)


def applet_available(uuid, applet_dir):
    if uuid in EMPIRE_UUIDS:
        return True
    return os.path.isdir(os.path.join(applet_dir, uuid))


def parse_applet(entry):
    parts = entry.split(":")
    if len(parts) < 5 or not parts[0].startswith("panel"):
        return None
    try:
        panel = int(parts[0][5:])
        order = int(parts[2])
    except ValueError:
        return None
    return {"panel": panel, "zone": parts[1], "order": order,
            "uuid": parts[3].lstrip("!"), "id": parts[4], "raw": entry}


def parse_panel(entry):
    parts = entry.split(":")
    if len(parts) != 3:
        return None
    try:
        return {"id": int(parts[0]), "monitor": int(parts[1]), "pos": parts[2], "raw": entry}
    except ValueError:
        return None


def emit(*fields):
    print("\t".join(str(f) for f in fields))


# ------------------------------------------------------------------ plan

def plan(args):
    applets = [a for a in (parse_applet(e) for e in parse_strv(args["applets"])) if a]
    raw_applets = parse_strv(args["applets"])
    panels = [p for p in (parse_panel(e) for e in parse_strv(args["panels"])) if p]
    next_id = int(args["next"])
    mode = args["mode"]
    battery = args["battery"] == "1"
    applet_dir = args["applet_dir"]

    # A previous Empire bar is recognised by its Empire Ages applet.
    empire_panels = sorted({a["panel"] for a in applets if a["uuid"] == EMPIRE_AGES})
    empire_panel = empire_panels[0] if empire_panels else None

    if mode == "replace":
        if empire_panel is not None:
            panel_id = empire_panel
        else:
            panel_id = 1
        monitor = min(panels, key=lambda p: p["id"])["monitor"] if panels else 0
        if empire_panel is not None:
            monitor = next((p["monitor"] for p in panels if p["id"] == empire_panel), monitor)
        kept_panels = []
    else:  # keep
        kept_panels = [p for p in panels if p["id"] != empire_panel]
        if empire_panel is not None:
            panel_id = empire_panel
            monitor = next((p["monitor"] for p in panels if p["id"] == empire_panel), 0)
        else:
            panel_id = max([p["id"] for p in panels] + [0]) + 1
            monitor = 0
        clash = [p for p in kept_panels if p["monitor"] == monitor and p["pos"] == "top"]
        if clash:
            sys.stderr.write("panel %d already uses the top edge of monitor %d; "
                             "remove it or run without --keep-panels\n" % (clash[0]["id"], monitor))
            return 1

    kept_panel_ids = {p["id"] for p in kept_panels}

    # Existing instances that may be reused, in their current order.
    pool = {}
    for a in applets:
        pool.setdefault(a["uuid"], []).append(a)

    used_ids = set()
    new_entries = []
    taken_raw = set()
    counters = {"left": 0, "center": 0, "right": 0}

    for zone, uuid in layout(battery):
        if not applet_available(uuid, applet_dir):
            emit("skipped", uuid, "not installed on this system")
            continue
        candidates = [a for a in pool.get(uuid, []) if a["raw"] not in taken_raw]
        reuse = None
        if candidates:
            on_empire = [a for a in candidates if a["panel"] == empire_panel]
            if mode == "replace" or on_empire:
                reuse = (on_empire or candidates)[0]
            elif max_instances(uuid, applet_dir) == 1:
                reuse = candidates[0]           # single-instance: must be moved
        if reuse is not None:
            instance = reuse["id"]
            taken_raw.add(reuse["raw"])
            state = "reused" if reuse["panel"] == panel_id or mode == "replace" else "moved"
        else:
            instance = str(next_id)
            next_id += 1
            state = "new"
        used_ids.add(instance)
        new_entries.append("panel%d:%s:%d:%s:%s" % (panel_id, zone, counters[zone], uuid, instance))
        counters[zone] += 1
        emit("instance", uuid, instance, state)

    # Entries that survive: those on kept panels that we did not move.
    survivors = []
    for raw in raw_applets:
        a = parse_applet(raw)
        if a is None:                      # unknown format: leave it alone in keep mode
            if mode == "keep":
                survivors.append(raw)
            continue
        if raw in taken_raw:
            continue
        if mode == "keep" and a["panel"] in kept_panel_ids:
            survivors.append(raw)
        else:
            emit("dropped", raw)

    new_panels = [p["raw"] for p in kept_panels] + ["%d:%d:top" % (panel_id, monitor)]

    emit("panel", panel_id, monitor)
    emit("panels_enabled", gv_strv(new_panels))
    emit("enabled_applets", gv_strv(survivors + new_entries))
    emit("next_applet_id", next_id)
    return 0


# ------------------------------------------------------------------ upserts

def upsert_strv(gv, panel, value):
    items = [i for i in parse_strv(gv) if i.split(":", 1)[0] != str(panel)]
    items.append("%s:%s" % (panel, value))
    return gv_strv(items)


def strv_get(gv, panel):
    for item in parse_strv(gv):
        key, _, value = item.partition(":")
        if key == str(panel):
            return value
    return ""


def upsert_zone(text, panel, left, center, right):
    text = (text or "").strip()
    # gsettings prints the JSON as a quoted GVariant string.
    if text[:1] in ("'", '"'):
        text = ast.literal_eval(text)
    try:
        zones = json.loads(text) if text else []
    except ValueError:
        zones = []
    if not isinstance(zones, list):
        zones = []
    zones = [z for z in zones if not (isinstance(z, dict) and z.get("panelId") == int(panel))]

    def num(v):
        return float(v) if "." in v else int(v)

    zones.append({"panelId": int(panel), "left": num(left), "center": num(center), "right": num(right)})
    return gv_string(json.dumps(zones, separators=(", ", ": ")))


def main(argv):
    if not argv:
        print(__doc__, file=sys.stderr)
        return 2
    cmd, rest = argv[0], argv[1:]
    if cmd == "plan":
        opts = {"battery": "0", "mode": "replace"}
        i = 0
        while i < len(rest):
            key = rest[i].lstrip("-").replace("-", "_")
            opts[key] = rest[i + 1]
            i += 2
        for needed in ("applets", "panels", "next", "applet_dir"):
            if needed not in opts:
                print("missing --%s" % needed.replace("_", "-"), file=sys.stderr)
                return 2
        return plan(opts)
    if cmd == "upsert-strv" and len(rest) == 3:
        print(upsert_strv(*rest))
        return 0
    if cmd == "append-strv" and len(rest) == 2:
        items = parse_strv(rest[0])
        if rest[1] not in items:
            items.append(rest[1])
        print(gv_strv(items))
        return 0
    if cmd == "strv-get" and len(rest) == 2:
        print(strv_get(*rest))
        return 0
    if cmd == "upsert-zone" and len(rest) == 5:
        print(upsert_zone(*rest))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except (ValueError, SyntaxError) as exc:
        print("layout.py: %s" % exc, file=sys.stderr)
        sys.exit(1)
