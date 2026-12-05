#!/usr/bin/env python3
"""Two-client loopback qualification of the Developer movement picker.

Use fresh QC progs and a server built with lobbymode_switch. The loopback HTTP
fixture models account/inventory responses only; it does not seed or alter QC
fields. No production account, lobby, map assets or writable install are used.
"""
import argparse
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import pty
import re
import shutil
import socket
import subprocess
import threading
import time
from urllib.parse import parse_qs

from test_ui_modern import make_map

ROOT = Path(__file__).resolve().parents[1]
TOKENS = {"ModeDev": "a" * 64, "ModeGuest": "b" * 64}
WHO = {"ModeDev": "a1a2a3a4", "ModeGuest": "b1b2b3b4"}
STATUS = r'hud_gamemode: open \d mode %d \S+ why "%s"'
START_X, END_X = (-420, -260), (260, 420)   # the run walks +x from the start slab to the end slab
# Headless runners keep drifting at the air cap once a key is released, so the course is wide in y: a run that strafes
# out of the start along +y is in progress and never reaches the end, and the end slab spans the whole width.
WIDE = 3000


def run_map():
    return ('{\n"classname" "worldspawn"\n{\n'
            f'( -512 -{WIDE} -32 ) ( -512 {WIDE} -32 ) ( 512 {WIDE} -32 ) stone 0 0 0 1 1\n'
            f'( -512 -{WIDE} 0 ) ( 512 -{WIDE} 0 ) ( 512 {WIDE} 0 ) stone 0 0 0 1 1\n'
            f'( -512 -{WIDE} -32 ) ( 512 -{WIDE} -32 ) ( 512 -{WIDE} 0 ) stone 0 0 0 1 1\n'
            f'( 512 {WIDE} -32 ) ( -512 {WIDE} -32 ) ( -512 {WIDE} 0 ) stone 0 0 0 1 1\n'
            f'( -512 {WIDE} -32 ) ( -512 -{WIDE} -32 ) ( -512 -{WIDE} 0 ) stone 0 0 0 1 1\n'
            f'( 512 -{WIDE} -32 ) ( 512 {WIDE} -32 ) ( 512 {WIDE} 0 ) stone 0 0 0 1 1\n'
            '}\n}\n{\n"classname" "info_player_start"\n"origin" "0 0 128"\n"angle" "0"\n}\n')


def slab(x0, x1, dest=None, half=120):
    # tall: the HL2 profile falls through a generated .map world, and its run must still cross both slabs
    region = dict(points=[[x0, -half], [x0, half], [x1, half], [x1, -half]], bottom=-200000, height=200160)
    if dest is not None:
        region.update(teleDestPos=[dest, 0, 1], teleDestYaw=0)
    return dict(regions=[region])


ZONES = json.dumps(dict(formatVersion=1, tracks=dict(main=dict(zones=dict(
    segments=[dict(limitStartGroundSpeed=False, checkpointsRequired=True, checkpointsOrdered=True,
                   checkpoints=[slab(*START_X, dest=-340)])],
    end=slab(*END_X, half=WIDE - 100)), stagesEndAtStageStarts=True), bonuses=[])), indent=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("runtime", "client", "server"):
        parser.add_argument(f"--{name}", type=Path, required=True)
    parser.add_argument("--progs", type=Path, default=ROOT / "ftesurf")
    a = parser.parse_args()
    root = a.runtime.resolve()
    if not any((p / "OWNER.md").is_file() for p in root.parents):
        parser.error("--runtime must be under an owned task root")
    root.mkdir(parents=True)
    roles = {TOKENS["ModeDev"]: 5, TOKENS["ModeGuest"]: 1}
    requested = []
    pubs = {}
    proving = ""

    def inventory(token):
        return dict(roles=roles.get(token, 0), outline=0, hat=0, santa=0, revision=0, items=[])

    class Fixture(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            form = parse_qs(self.rfile.read(int(self.headers.get("Content-Length", "0"))).decode())
            form = {k: v[0] for k, v in form.items()}
            reply = {"ok": 0}
            requested.append((self.path, form.get("token", ""), form.get("op", ""),
                              len(form.get("rec", "")) if self.path == "/api/run" else 0))
            if self.path == "/api/account":
                # Only this private fixture substitutes for verification. Each
                # client still sends a real proof for its own installation.
                pub = form.get("pub", "")
                if re.fullmatch(r"[a-f0-9]{64}", pub) and proving:
                    pubs.setdefault(pub, proving)
                name = pubs.get(pub)
                reply = (dict(acct=1, ok=1, linked=1, name=name, social=TOKENS[name], social_who=WHO[name])
                         if name else dict(acct=1, ok=1, linked=0))
            elif self.path == "/api/social/poll":
                reply = dict(ok=1, players=[dict(token=r["token"], inventory=inventory(r["token"]))
                                            for r in json.loads(form.get("roster", "[]")) if r["token"] in roles])
            elif self.path == "/api/social/inventory" and form.get("op") == "get" and form.get("token") in roles:
                reply = dict(ok=1, inventory=1, **inventory(form["token"]))
            body = json.dumps(reply).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    backend = HTTPServer(("127.0.0.1", 0), Fixture)
    worker = threading.Thread(target=backend.serve_forever, daemon=True)
    worker.start()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.bind(("127.0.0.1", 0))
        port = udp.getsockname()[1]
    url = f"http://127.0.0.1:{backend.server_port}"
    processes = []

    def launch(label, exe, cfg, flags):
        base = root / label
        game = base / "ftesurf"
        (game / "maps").mkdir(parents=True)
        (game / "cfg").mkdir()
        (game / "models/ftesurf").mkdir(parents=True)
        (base / "home").mkdir()
        shutil.copy2(ROOT / "default.fmf", base / "default.fmf")
        shutil.copy2(ROOT / "ftesurf/models/ftesurf/muzzle.md3", game / "models/ftesurf/")
        for leaf in ("qwprogs.dat", "csprogs.dat", "menu.dat"):
            shutil.copy2(a.progs / leaf, game / leaf)
        (game / "maps/lobbymode.map").write_text(run_map())
        (game / "maps/lobbymode2.map").write_text(make_map())  # a second map: the mode lasts one map
        (game / "maps/zones/local").mkdir(parents=True)
        (game / "maps/zones/local/lobbymode.map.json").write_text(ZONES)  # mapname keeps the .map suffix
        (game / "cfg/default.cfg").write_text("cfg_save_auto 0\n")
        (game / "test.cfg").write_text(cfg)
        path = root / (label + ".log")
        command = [str(exe.resolve()), "-basedir", str(base), "-nohome", "-ip", "127.0.0.1",
                   "-nobrowse", "-nosound", "-noplugins", "-noreset", *flags,
                   "+set", "update_enabled", "0", "+set", "update_autocheck", "0", "+exec", "test.cfg"]
        console, tty = pty.openpty()
        with path.open("wb") as out:
            p = subprocess.Popen(command, cwd=base, env=dict(os.environ, HOME=str(base / "home")),
                                 stdin=tty, stdout=out, stderr=subprocess.STDOUT)
        os.close(tty)
        processes.append((p, console))
        return p, path, console

    def text(actor):
        return re.sub(r"\x1b\[[0-9;]*m", "", actor[1].read_text(errors="replace"))

    def send(actor, line):
        os.write(actor[2], (line + "\n").encode())

    def await_line(actor, pattern, cmd=None, timeout=20):
        offset = len(text(actor)) if cmd else 0
        until = time.monotonic() + timeout
        while time.monotonic() < until and actor[0].poll() is None:
            if cmd:
                send(actor, cmd)
            time.sleep(0.3 if cmd else 0.1)
            if re.search(pattern, text(actor)[offset:]):
                return
        raise AssertionError(f"{actor[1]}: no {pattern!r}")

    def once(actor, command, pattern):
        offset = len(text(actor))
        send(actor, command)
        until = time.monotonic() + 10
        while time.monotonic() < until and actor[0].poll() is None:
            if re.search(pattern, text(actor)[offset:]):
                return
            time.sleep(0.1)
        raise AssertionError(f"{actor[1]}: {command!r} did not produce {pattern!r}")

    def status(actor, mode, reason=""):
        await_line(actor, STATUS % (mode, reason), "hud_gamemode status")

    def viewpos(actor):
        offset = len(text(actor))
        send(actor, "cmd viewpos")
        until = time.monotonic() + 5
        while time.monotonic() < until:
            m = re.search(r"setpos ([-\d.]+) ([-\d.]+) [-\d.]+", text(actor)[offset:])
            if m:
                return float(m.group(1)), float(m.group(2))
            time.sleep(0.05)
        raise AssertionError(f"{actor[1]}: no viewpos reply")

    def viewx(actor):
        return viewpos(actor)[0]

    def walk(actor, to, key="forward", axis=0, timeout=40):
        send(actor, "+" + key)
        try:
            until = time.monotonic() + timeout
            while (v := viewpos(actor)[axis]) < to:
                assert time.monotonic() < until, f"{actor[1]}: +{key} reached only {v:.0f}, wanted {to}"
                time.sleep(0.1)
        finally:
            send(actor, "-" + key)
        return v

    def wait_for(cond, why, timeout=10):
        end = time.monotonic() + timeout
        while not cond():
            assert time.monotonic() < end, why
            time.sleep(0.1)

    def submits():
        return len(re.findall(r"board:\S* submitting", text(server)))

    def posts():
        return [r for r in requested if r[0] == "/api/run"]

    def run(actor, finish_line, sideways=False):
        """zone_goto the start, then walk out of it: to the end slab, or sideways (+y) into a run that never ends."""
        offset = len(text(actor))
        send(actor, "cmd zone_goto 0")
        time.sleep(1.5)
        assert viewx(actor) < START_X[1], "zone_goto did not put the runner in the start slab"
        if sideways:
            walk(actor, 200, key="moveleft", axis=1)
        else:
            walk(actor, END_X[0] + 40)
        if not sideways:
            until = time.monotonic() + 10
            while not re.search(finish_line, text(actor)[offset:]):
                assert time.monotonic() < until, f"{actor[1]}: no finish line {finish_line!r}"
                time.sleep(0.1)

    try:
        server = launch("server", a.server,
                        f'sv_public 0\nset lobby_enable 1\nset lobby_norec 0\nset lobby_nopb 1\n'
                        f'set lobby_cycle 3600\nset sv_guidkey p1903-fixture\nset lobby_master "{url}"\nset lobby_master_key fixture\n'
                        f'set lobby_dir "{url}"\nset sv_dlURL "{url}"\nset rec_enable 1\nset run_resume_countdown 3\nset run_resume_min 5\n'
                        'set developer 1\nsv_maxclients 4\nmap lobbymode.map\n',
                        ["-port", str(port)])
        await_line(server, r"lobbymode\.map")

        def join(name):
            return launch(name, a.client, f'name {name}\nset lobby_dir "{url}"\nset cl_board_url "{url}"\n'
                          f'cl_idlefps 0\nvid_headless_sleep 0\ncl_maxfps 66.6667\nconnect 127.0.0.1:{port}\n',
                          ["-headless", "+set", "vid_renderer", "headless"])

        dev, guest = join("ModeDev"), join("ModeGuest")
        for name, player in (("ModeDev", dev), ("ModeGuest", guest)):
            await_line(player, "welcome to World of Surf")
            once(player, "cmd lobby_gamemode hl2-pre", "link your Developer account first")
            proving = name  # issue the first two proofs serially; later proofs use the same public keys
            offset = len(text(server))
            send(player, "cmd acct_hello")
            until = time.monotonic() + 10
            while "answered 1 ok 1 linked 1" not in text(server)[offset:]:
                assert time.monotonic() < until, f"{name}: no successful account proof"
                time.sleep(0.1)
            proving = ""
        status(dev, 1)
        status(guest, 1, "Lobby-wide changes require a linked account with the Developer tag\\.")
        once(guest, "cmd timer", "replay recording allowed 1")
        once(guest, "cmd lobby_gamemode hl2-pre", "Developer tag is required")
        once(dev, "cmd lobby_gamemode other", "choose a mode in hud_gamemode")
        status(dev, 1)
        status(guest, 1, "Lobby-wide changes require a linked account with the Developer tag\\.")

        # Revocation is checked directly, even if a previous HUD badge is still present.
        roles[TOKENS["ModeDev"]] = 1
        once(dev, "cmd lobby_gamemode hl2-pre", "Developer tag is required")
        roles[TOKENS["ModeDev"]] = 5
        time.sleep(2.2)  # server's per-connection request pacing
        status(dev, 1)

        def switch(picker, sel_line, reload_line):
            """A switch warns in chat, does not reload during the warning, then reloads."""
            offset = len(text(server))
            send(dev, picker)
            await_line(server, sel_line, timeout=8)
            warned = time.monotonic()
            await_line(guest, r"is switching this map to .* in 10 seconds", timeout=5)
            while time.monotonic() - warned < 7:
                assert not re.search(reload_line, text(server)[offset:]), "reloaded before its warning ran out"
                time.sleep(0.2)
            await_line(server, reload_line, timeout=15)
            return warned

        def relink():
            # headless clients do not run the per-view account retry, and a hello sent before begin is dropped: retry
            # each until the server answers it
            for player in (dev, guest):
                for _ in range(10):
                    offset = len(text(server))
                    send(player, "cmd acct_hello")
                    end = time.monotonic() + 3
                    while time.monotonic() < end and "answered 1 ok 1 linked 1" not in text(server)[offset:]:
                        time.sleep(0.1)
                    if "answered 1 ok 1 linked 1" in text(server)[offset:]:
                        break
                else:
                    raise AssertionError(f"{player[1]}: account proof not answered")

        # Real runs. Default: the finish is submitted with its recording.
        n, m = submits(), len(posts())
        run(guest, r"lobby -- saved on your PC")
        wait_for(lambda: submits() > n and len(posts()) > m, "Default run was not submitted")
        assert posts()[-1][3] > 0, "Default run posted without its recording"
        # A Default run left mid-course: the switch's reload parks it for !resume.
        run(guest, None, sideways=True)
        g_before_switch = len(text(guest))

        fresh = len(re.findall(r"vote: first player in an empty lobby", text(server)))
        t0 = switch("hud_gamemode 2", r"lobby mode: ModeDev \(account [^)]*\) chose hl2-pre", r"movementprofile: hl2-pre, reloading the map")
        await_line(server, r"Experimental hl2-pre-v1", timeout=15)
        await_line(server, r"resume: parked ModeGuest's run", timeout=5)
        m_keep = re.search(r"lobby mode: lobbymode\.map keeps (\d+) s of its rotation", text(server))
        assert m_keep and int(m_keep.group(1)) < 3600 - 20, "the reload did not carry the rotation time"
        status(guest, 2, "Lobby-wide changes require a linked account with the Developer tag\\.")
        await_line(guest, "replay recording allowed 0", "cmd timer")
        relink()
        status(dev, 2)
        assert len(re.findall(r"vote: first player in an empty lobby", text(server))) == fresh, \
            "a re-joiner after the switch reset the rotation to a whole period"
        # Under the mode: a full run finishes, records nothing and submits nothing; the Default slot is not offered.
        n, m = submits(), len(posts())
        for attempt in range(3):   # the falling runner sometimes trips the start-packet check, which makes it practice
            offset = len(text(guest))
            run(guest, r"experimental movement -- unranked, not recorded on lobbies|lobby -- saved on your PC|practice -- not saved")
            time.sleep(5)
            assert submits() == n and len(posts()) == m, "a run under hl2-pre was submitted"
            if not re.search(r"practice -- not saved", text(guest)[offset:]):
                break
        else:
            raise AssertionError("no clean hl2-pre run in 3 attempts")
        assert "your run here is paused" not in text(guest)[g_before_switch:], "the Default slot was offered under hl2-pre"
        once(dev, "cmd lobby_gamemode hl2-pre", r"already Half-Life 2 \(pre\)")
        time.sleep(2.2)  # per-connection request pacing
        once(dev, "cmd lobby_gamemode default", r"wait \d+ s before the next switch")  # spacing survives the reload
        time.sleep(max(0, t0 + 121 - time.monotonic()))

        t1 = switch("hud_gamemode 1", r"lobby mode: ModeDev \(account [^)]*\) chose default", r"movementprofile: default, reloading the map")
        status(guest, 1, "Lobby-wide changes require a linked account with the Developer tag\\.")
        once(guest, "cmd timer", "replay recording allowed 1")
        relink()
        status(dev, 1)
        # Back in Default: the parked Default run resumes, finishes and is submitted with its recording.
        await_line(guest, r"your run here is paused at", timeout=20)
        offset = len(text(guest))
        send(guest, "say !resume")
        time.sleep(6)   # run_resume_countdown 3, plus the restore
        n, m = submits(), len(posts())
        walk(guest, END_X[0] + 40)
        wait_for(lambda: re.search(r"lobby -- saved on your PC", text(guest)[offset:]), "resumed run did not finish")
        wait_for(lambda: submits() > n and len(posts()) > m, "resumed Default run was not submitted")
        assert posts()[-1][3] > 0, "resumed Default run posted without its recording"
        time.sleep(max(0, t1 + 121 - time.monotonic()))

        # One switch away from Default per map: a second one waits for the next map.
        send(dev, "hud_gamemode 2")
        await_line(dev, r"this map has had its mode; the next map can have another", timeout=12)
        # The next map may have its own mode, which ends when another map loads.
        welcomed = {id(pl): text(pl).count("FTESurf CSQC loaded") for pl in (dev, guest)}
        send(server, "changelevel lobbymode2.map")
        for player in (dev, guest):
            wait_for(lambda: text(player).count("FTESurf CSQC loaded") > welcomed[id(player)],
                     f"{player[1]}: not back after the changelevel", timeout=30)
            await_line(player, "replay recording allowed", "cmd timer")   # spawned: an earlier acct_hello is dropped
        relink()
        status(dev, 1)
        switch("hud_gamemode 2", r"lobby mode: ModeDev \(account [^)]*\) chose hl2-pre", r"movementprofile: hl2-pre, reloading the map")
        await_line(guest, "replay recording allowed 0", "cmd timer")
        relink()
        welcomed = {id(pl): text(pl).count("FTESurf CSQC loaded") for pl in (dev, guest)}
        send(server, "changelevel lobbymode.map")
        await_line(server, r"lobby mode hl2-pre ended with lobbymode2\.map; lobbymode\.map loads in Default", timeout=15)
        for player in (dev, guest):
            wait_for(lambda: text(player).count("FTESurf CSQC loaded") > welcomed[id(player)],
                     f"{player[1]}: not back after the changelevel", timeout=30)
            await_line(player, "replay recording allowed", "cmd timer")
        relink()
        status(guest, 1, "Lobby-wide changes require a linked account with the Developer tag\\.")
        await_line(guest, "replay recording allowed 1", "cmd timer")
        print("PASS: Developer picker, denials, two clients, warned switch, spacing across the reload, Default restore, one-map revert, "
              "experimental replay recording disabled; real runs: Default submitted with its recording, hl2-pre run neither recorded "
              "nor submitted, Default run parked by the switch and resumed after the restore, then submitted; rotation time carried "
              "across the reload; one switch per map")
    finally:
        for p, _ in reversed(processes):
            if p.poll() is None:
                p.terminate()
        for p, console in processes:
            try:
                p.wait(timeout=5)
            except subprocess.TimeoutExpired:
                p.kill()
                p.wait()
            os.close(console)
        backend.shutdown()
        worker.join()
        backend.server_close()
        (root / "requests.json").write_text(json.dumps(requested, indent=2) + "\n")


if __name__ == "__main__":
    main()
