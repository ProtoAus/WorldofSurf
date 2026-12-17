"""Revision-checked, slot-preserving writes to the configured Story catalogue."""
import contextlib
import hashlib
import os
from pathlib import Path
import re
import stat
import tempfile

import inventory

try:
    import fcntl
except ImportError:  # The live service and the shared publication lock are Linux-only.
    fcntl = None

MEDALS = ("bronze", "silver", "gold", "platinum")
PAYLOAD_MAX = 2048
RULE_MAX = 160
# Match the public MENU ladder's bounds: an appended map must be visible there.
LEVELS_MAX = 256


class Rejected(ValueError):
    def __init__(self, text, status=400):
        super().__init__(text)
        self.status = status


def allowed(db, pub):
    return db.execute(
        "SELECT 1 FROM keylinks k JOIN accounts a USING(steamid)"
        " JOIN account_cosmetics c USING(steamid) WHERE k.pub=? AND a.banned_at=0"
        " AND (c.badges & ?) != 0", (pub, inventory.ROLES["developer"])).fetchone() is not None


@contextlib.contextmanager
def _locked(path):
    fd = os.open(str(path) + ".lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise Rejected("The catalogue is being published. Try again shortly.", 409) from None
        yield
    finally:
        os.close(fd)


def _read(path, limit):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(fd, "rb") as src:
        mode = os.fstat(src.fileno()).st_mode
        if not stat.S_ISREG(mode):
            raise Rejected("The catalogue is not a regular file.", 503)
        data = src.read(limit + 1)
    if len(data) > limit:
        raise Rejected("The catalogue is too large to edit.", 503)
    return data, stat.S_IMODE(mode)


def _index(lines, words):
    """Return authored chapter/slot boundaries. Blank and comment lines stay in place."""
    lists, groups, group, slot = {}, None, None, None
    for i, line in enumerate(lines):
        w = words(line)
        if not w:
            continue
        key = w[0].lower()
        if key == "list":
            groups = lists.setdefault(w[1], [])
            group = slot = None
        elif key in ("chapter", "level"):
            if key == "chapter" or group is None:
                group = {"header": i if key == "chapter" else None, "end": i + 1, "slots": []}
                groups.append(group)
                slot = None
            if key == "level":
                slot = {"start": i, "end": i + 1, "rules": {}, "off": None, "none": None}
                group["slots"].append(slot)
        elif slot is not None:
            if key in MEDALS:
                slot["rules"][key] = i
            elif key == "unlisted":
                slot["off"] = i
            elif key == "no_medals":
                slot["none"] = i
            slot["end"] = i + 1
        if group is not None:
            group["end"] = i + 1
    return lists


def _rule(raw, words):
    if type(raw) is not str or len(raw.encode("utf-8")) > RULE_MAX \
            or (raw and not raw.isprintable()) or "//" in raw:
        raise Rejected("Medal requirements must be a single challenge, e.g. time 1:30.250.")
    raw = raw.strip()
    if raw and not words(raw):
        raise Rejected("Enter a challenge or leave the requirement empty.")
    return raw


def _int(v, lo, hi):
    if type(v) is not int or not lo <= v <= hi:
        raise Rejected("Invalid chapter, slot, bonus, medal or unlock number.")
    return v


def _heading(words, raw, key):
    # Keep the original spelling/comments on untouched lines. Use a lexical
    # quote for edited low-volume directives, including any inline label text.
    w = words(raw)
    return w[1:] if w and w[0].lower() == key else []


def _counts(chapters, live):
    reserved = listed = hidden = 0
    missing = [0] * len(MEDALS)
    for group in chapters:
        for lv in group["levels"]:
            if lv.get("unlisted"):
                hidden += 1
            elif not lv["map"]:
                reserved += 1
            else:
                listed += 1
                active = {ch["m"] for ch in lv["ch"] if live(ch, lv)}
                for i, m in enumerate("bsgp"):
                    missing[i] += m not in active
    return dict(reserved=reserved, listed=listed, hidden=hidden, missing=missing)


def _snapshot(data, lists, loc, letter, chapter, lines, words, live):
    chapters = next(L for L in lists if L["id"] == letter)["chapters"]
    c = chapters[chapter]
    tier = [group for group in chapters if group["title"] == c["title"]] if c["title"] else [c]
    out = []
    for v in loc["slots"]:
        h = _heading(words, lines[v["start"]], "level")
        mapname = h[0].lower() if h and h[0] != "soon" else ""
        rule = []
        for name in MEDALS:
            idx = v["rules"].get(name)
            if idx is None:
                rule.append("")
            else:
                args = _heading(words, lines[idx], name)
                # shlex round trip without retaining source comments in a field.
                rule.append(" ".join(a if re.fullmatch(r"[\w.:%-]+", a, re.ASCII) else
                                     '"' + a.replace('\\', '\\\\').replace('"', '\\"') + '"' for a in args))
        if mapname and not v["rules"] and v["none"] is None:
            rule[0] = "finish"  # The existing parser supplies bronze by default.
        out.append({"map": mapname, "track": int(h[2]) if mapname and len(h) == 3 else 0,
                    "off": int(v["off"] is not None), "rules": rule})
    return dict(ok=1, rev=hashlib.sha256(data).hexdigest(), slots=out,
                title=c["title"], chapters=[g["title"] for g in chapters],
                counts=_counts([c], live), tier=_counts(tier, live), tier_chapters=len(tier),
                unlock="" if c["unlock"] is None else str(c["unlock"]))


def edit(payload, path, limit, parse, words, maps, clean_map, track_max, live):
    """Return one actual chapter. `slot`/`group` mutate against its full revision."""
    if type(payload) is not dict or payload.get("action") not in ("read", "slot", "group"):
        raise Rejected("Unknown catalogue action.")
    action = payload["action"]
    path = Path(path)
    with (_locked(path) if action != "read" else contextlib.nullcontext()):
        data, mode = _read(path, limit)
        try:
            text = data.decode("utf-8")
        except UnicodeDecodeError:
            raise Rejected("The catalogue is not valid UTF-8.", 503) from None
        lists, problems = parse(text)
        if problems or not lists:
            raise Rejected("Fix the existing catalogue before editing.", 409)
        lines = text.splitlines(keepends=True)
        index = _index(lines, words)
        lid = payload.get("list")
        if type(lid) is not str or lid not in index or not index[lid]:
            raise Rejected("That ladder has no editable chapter.")
        chapter = _int(payload.get("chapter"), 0, len(index[lid]) - 1)
        loc = index[lid][chapter]
        old = _snapshot(data, lists, loc, lid, chapter, lines, words, live)
        if action == "read":
            return old
        if payload.get("rev") != old["rev"]:
            raise Rejected("The catalogue changed. Reload the chapter before publishing.", 409)
        newline = "\r\n" if lines and lines[0].endswith("\r\n") else "\n"
        changes = {}
        insert = {}

        def insert_at(i, line):
            insert.setdefault(i, []).append(line + newline)

        def rule_change(v, medal, prior, new):
            i = v["rules"].get(medal)
            if prior == new and (i is not None or not new):
                return
            directive = f"  {medal} {new}"
            if i is not None:
                changes[i] = directive + newline if new else ""
            elif new:
                insert_at(v["end"], directive)

        def set_rules(v, base, rules):
            if rules == base["rules"]:
                return
            if any(rules):
                if v["none"] is not None:
                    changes[v["none"]] = ""
            elif v["none"] is None:
                insert_at(v["end"], "  no_medals")
            for m, prior, new in zip(MEDALS, base["rules"], rules):
                rule_change(v, m, prior, new)

        try:
            if action == "slot":
                slot = _int(payload.get("slot"), 0, len(loc["slots"]))
                base = old["slots"][slot] if slot < len(old["slots"]) else None
                mapname = payload.get("map")
                if type(mapname) is not str or not mapname or clean_map(mapname) != mapname or mapname == "soon":
                    raise Rejected("Enter an exact map name from the game catalogue.")
                track = _int(payload.get("track"), 0, track_max)
                off = _int(payload.get("off"), 0, 1)
                if base and base["map"]:
                    if (mapname, track) != (base["map"], base["track"]):
                        raise Rejected("Unlist the old course and add the new course in a free slot.")
                else:
                    if base is None and sum(len(g["slots"]) for g in index[lid]) >= LEVELS_MAX:
                        raise Rejected("The ladder is full. Fill an existing reserved slot instead.")
                    if off or mapname not in maps():
                        raise Rejected("Choose a map listed in the server's map catalogue.")
                    if any((s["map"], s["track"]) == (mapname, track) for s in old["slots"]):
                        raise Rejected("This course already has a slot in this chapter. Relist it there.")
                if base and base["off"] and not off and mapname not in maps():
                    raise Rejected("That map is not in the server's map catalogue yet.")
                rules = payload.get("rules")
                if not isinstance(rules, list) or len(rules) != len(MEDALS):
                    raise Rejected("Send all four medal requirements (empty is allowed).")
                rules = [_rule(r, words) for r in rules]
                heading = "level " + mapname + (f" bonus {track}" if track else "")
                if base is None:
                    insert_at(loc["end"], heading)
                    if not any(rules):
                        insert_at(loc["end"], "  no_medals")
                    for m, r in zip(MEDALS, rules):
                        if r:
                            insert_at(loc["end"], f"  {m} {r}")
                else:
                    v = loc["slots"][slot]
                    if not base["map"]:
                        # Keep notes on reserved slots even after filling them.
                        changes[v["start"]] = "// Replaced: " + lines[v["start"]].rstrip("\r\n") + newline + heading + newline
                    if off != base["off"]:
                        if off:
                            insert_at(v["end"], "  unlisted")
                        else:
                            changes[v["off"]] = ""
                    if not base["map"] and not any(rules):
                        insert_at(v["end"], "  no_medals")
                    else:
                        set_rules(v, base, rules)
            else:
                unlock = payload.get("unlock")
                if type(unlock) is not str or unlock and not re.fullmatch(r"[0-9]{1,4}", unlock):
                    raise Rejected("Unlock must be a trophy number or empty for automatic.")
                if unlock != old["unlock"]:
                    if not chapter or loc["header"] is None:
                        raise Rejected("The first chapter is always open.")
                    h = loc["header"]
                    title = next(L for L in lists if L["id"] == lid)["chapters"][chapter]["title"]
                    title = title.replace('\\', '\\\\').replace('"', '\\"')
                    changes[h] = f'chapter "{title}"' + (f" unlock {int(unlock)}" if unlock else "") + newline
                medal = _int(payload.get("medal"), -1, len(MEDALS) - 1)
                if medal >= 0:
                    rule = _rule(payload.get("rule"), words)
                    for v, base in zip(loc["slots"], old["slots"]):
                        if base["map"] and not base["off"]:
                            rules = list(base["rules"])
                            rules[medal] = rule
                            set_rules(v, base, rules)
        except ValueError as err:
            if isinstance(err, Rejected):
                raise
            raise Rejected("Unbalanced quotes in a medal requirement.") from None

        new_lines = []
        for i in range(len(lines) + 1):
            if i in insert:
                if new_lines and not new_lines[-1].endswith(("\r", "\n")):
                    new_lines.append(newline)
                new_lines.extend(insert[i])
            if i < len(lines):
                new_lines.append(changes.get(i, lines[i]))
        text = "".join(new_lines)
        updated = text.encode("utf-8")
        updated_lists, problems = parse(text)
        if problems or len(updated) > limit:
            raise Rejected(problems[0] if problems else "Catalogue is too large.")
        # Prove the result is readable before committing its bytes.
        new_lines = text.splitlines(keepends=True)
        result = _snapshot(updated, updated_lists, _index(new_lines, words)[lid][chapter],
                           lid, chapter, new_lines, words, live)
        if updated != data:
            _replace(path, updated, mode)
        return result


def _replace(path, data, mode):
    fd, tmp = tempfile.mkstemp(prefix=".story-edit-", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as out:
            os.fchmod(out.fileno(), mode)
            out.write(data)
            out.flush()
            os.fsync(out.fileno())
        os.replace(tmp, path)
        fd = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)
