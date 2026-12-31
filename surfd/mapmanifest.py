"""Shared map-list grammar and reversible pool policy. No BSP/zone deletion.

Pool entries are per BUILD, not per display group. Defaults admit surf maps
and bhop maps with a zone file; explicit admin disables still take precedence.
The catalogue's explicit `of` links are separate from zone compatibility.
"""
import os
import re

DDL = ("CREATE TABLE IF NOT EXISTS map_pool ("
       "map TEXT PRIMARY KEY, enabled INTEGER NOT NULL CHECK(enabled IN (0,1)),"
       "updated INTEGER NOT NULL)")
NAME = re.compile(r"[a-z0-9][a-z0-9_-]{0,63}")
MAX_LIST = 1000000
AHOP_ONLY = "ahop-only"   # raw mapwatch row: bhop is a download category, not a default-pool mode


def is_ahop(name, ahop_maps):
    return not name.endswith("_gs") and (name.startswith("ahop_") or name in ahop_maps)


def read_list(path):
    with open(path, encoding="utf-8") as fh:
        text = fh.read(MAX_LIST + 1)
    if len(text) > MAX_LIST or not text.startswith("FTESURF-MAPDL 1\n"):
        raise ValueError("map list unavailable or too large")
    rows = []
    seen = set()
    for line in text.splitlines():
        a = line.split()
        if not a or a[0] != "dl":
            continue
        if (len(a) < 10 or not NAME.fullmatch(a[1].lower())
                or a[2] not in ("surf", "bhop") or a[3] not in ("k", "m", "km", "-")
                or not all(re.fullmatch(r"[0-9]{1,8}", a[i]) for i in (4, 5, 7, 8, 9))):
            raise ValueError("invalid map list row")
        name = a[1].lower()
        if name in seen:
            raise ValueError("duplicate map list row")
        seen.add(name)
        base = a[10].lower() if len(a) > 10 and a[10] != "-" else ""
        if base and not NAME.fullmatch(base):
            raise ValueError("invalid map link")
        # A rollback to the pre-Ahop upload service heals from the transport-only store.
        # Its ten-column upload row has no source/link or KSF tier. Existing catalogued
        # nonprefix courses (including Momentum's ahop_coast) keep their own policy.
        legacy_upload = (len(a) == 10 and name.startswith("ahop_") and not name.endswith("_gs")
                         and a[2:4] == ["bhop", "-"] and a[7:10] == ["1", a[4], "0"])
        rows.append(dict(map=name, disp=a[1], mode=a[2], src=a[3], tier=int(a[4]),
                         kb=int(a[5]), first=a[6], new=int(a[7]), mt=int(a[8]),
                         kt=int(a[9]), of=base, line=" ".join(a[:10]),
                         ahop_only=legacy_upload or (len(a) > 11 and a[11] == AHOP_ONLY)))
    if not rows:
        raise ValueError("empty map list")
    return rows


def pool_policy(name, zone_files):
    """Empty if eligible, otherwise the automatic disable explanation."""
    mode = map_mode(name)
    if mode == "surf":
        return ""
    if mode == "bhop":
        return "" if name in zone_files else "Bhop map has no zone file"
    return "Not a surf or zoned bhop map"


MODES = ("surf", "bhop")

# P1595: mapwatch's list (surfd sets the path) carries the catalogue's mode for a native map named
# outside surf_/bhop_ (P1496: ahop_coast, kz_*, df_* ...). Without it those read "" and were disabled.
LIST_PATH = None
_listed = (None, {})


def listed_mode(name):
    """The map list's mode for `name`, else "". Re-read when the file's mtime or size changes."""
    global _listed
    try:
        st = os.stat(LIST_PATH) if LIST_PATH else None
    except OSError:
        st = None
    if st is None:
        return ""
    sig = (LIST_PATH, st.st_ino, st.st_mtime_ns, st.st_size)
    if _listed[0] != sig:
        try:
            modes = {r["map"]: r["mode"] for r in read_list(LIST_PATH) if not r["ahop_only"]}
        except OSError:
            return ""                   # transient: not cached, the next call reads again (review)
        except ValueError:
            modes = {}                  # this file's content; game_list refuses it too
        _listed = (sig, modes)
    return _listed[1].get(name.lower(), "")


def map_mode(name):
    """"surf" or "bhop" by prefix (the profile's filter, P853), else the map list's mode (P1595), else ""."""
    for mode in MODES:
        if name.startswith(mode + "_"):
            return mode
    return listed_mode(name)


def disabled(db, names=(), zone_files=frozenset()):
    off = {r[0] for r in db.execute("SELECT map FROM map_pool WHERE enabled=0")}
    return off | {name for name in names if pool_policy(name, zone_files)}


def manifest(path, db, bsp, zoned, zone_files):
    """One row per held build, with the menu's independent tiers and links."""
    try:
        rows = read_list(path)
    except FileNotFoundError:
        rows = []
    byname = {r["map"]: r for r in rows}
    for name in sorted(bsp):
        if name not in byname:
            byname[name] = dict(map=name, disp=bsp[name], mode=name.split("_")[0],
                                src="-", tier=0, mt=0, kt=0, kb=0, first="", new=0, of="")
    off = disabled(db, bsp, zone_files)
    out = []
    for name, row in sorted(byname.items()):
        if name not in bsp:
            continue
        out.append(dict(row, enabled=name not in off, zoned=name in zoned,
                        policy=pool_policy(name, zone_files)))
        out[-1].pop("line", None)
        out[-1].pop("ahop_only", None)
    return out


def game_list(path, db, bsp, zoned, zone_files, ahop_maps=frozenset()):
    """Append of / zoned / enabled / mode_enabled / optional Ahop membership.

    Disabled rows MUST stay in this list: omission cannot disable a mounted BSP.
    Older clients ignore the Ahop column but /api/join still enforces the pool.
    """
    rows = read_list(path)
    admin_off = disabled(db)
    out = ["FTESURF-MAPDL 1\n# of zoned enabled mode_enabled [ahop]: pool state is per build\n"]
    for r in rows:
        name = r["map"]
        mode_enabled = name not in admin_off
        enabled = mode_enabled and not r["ahop_only"] and not pool_policy(name, zone_files)
        ahop = " 1" if name in bsp and is_ahop(name, ahop_maps) else ""
        out.append("%s %s %d %d %d%s\n" % (r["line"], r["of"] or "-", name in zoned, enabled, mode_enabled, ahop))
    return "".join(out)
