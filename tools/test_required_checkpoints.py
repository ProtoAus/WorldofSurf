#!/usr/bin/env python3
"""Exercise JSON checkpoint policies in a loopback WoS server and headless client.

Uses real timer packets, but deliberate setpos placements make these practice
runs, not proof of a playable route on any shipped BSP. Supply a fresh, owned
--runtime directory, native Linux --server/--client and --progs from -NoDeploy.
"""
import argparse
import json
import os
from pathlib import Path
import pty
import re
import shutil
import socket
import subprocess
import time

from test_ui_modern import make_map

ROOT = Path(__file__).resolve().parents[1]


def box(x, y=0, half=20):
    return {"regions": [dict(points=[[x-half, y-half], [x+half, y-half],
                                    [x+half, y+half], [x-half, y+half]],
                             bottom=-128, height=384)]}


def segment(*checkpoints, required=True, ordered=True):
    return dict(checkpoints=checkpoints, checkpointsRequired=required, checkpointsOrdered=ordered)


def zones(*segments, end=None):
    return dict(formatVersion=1, tracks=dict(main=dict(zones=dict(segments=segments, end=end or box(360)))))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for name in ("runtime", "server", "client", "progs"):
        p.add_argument(f"--{name}", type=Path, required=True)
    p.add_argument("--map-corpus", type=Path, help="optional ftesurf dir with shipped BSPs and curated zones; needs the Source plug-in beside each executable")
    a = p.parse_args()
    root = a.runtime.resolve()
    if not any((d / "OWNER.md").is_file() for d in root.parents):
        p.error("--runtime must be under an owned task root")
    root.mkdir()
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.bind(("127.0.0.1", 0))
        port = udp.getsockname()[1]

    start, first, second, third = (box(x) for x in (-360, -180, 0, 180))
    paired = dict(regions=first["regions"] + box(-180, 130)["regions"])
    world = make_map().replace('"0 0 128"', '"-360 0 48"')
    many = [(x, y) for y in (-300, -200, -100, 100) for x in range(-220, 341, 70)]
    courses = {
        "ordered": zones(segment(start, first, second, third)),
        "saved": zones(segment(start, first, second, third)),
        "unordered": zones(segment(start, paired, second, third, ordered=False)),
        "optional": zones(segment(start, first, required=False)),
        "legacy": zones(dict(checkpoints=[start, first])),
        "staged": zones(segment(start, first), segment(second, third)),
        "loop": zones(segment(box(-360, half=100), first, second, third), end=box(-416)),
        "many": zones(segment(start, *(box(x, y) for x, y in many))),
        "coincident": zones(segment(start, first, second, box(360)), end=box(360, half=90)),
    }
    real = {}
    if a.map_corpus:
        for name in ("bhop_anomalous", "agtricks", "bhop_cooksassistant"):
            bsp = a.map_corpus / f"maps/{name}.bsp"
            spec = a.map_corpus / f"data/maps/zones/curated/{name}.json"
            real[name] = (bsp, spec)
    actors = []

    def launch(label, exe, flags, cfg):
        base = root / label
        game = base / "ftesurf"
        (game / "maps/zones/local").mkdir(parents=True)
        (game / "models/ftesurf").mkdir(parents=True)
        (game / "cfg").mkdir()
        (game / "cfg/default.cfg").write_text("cfg_save_auto 0\n")
        (base / "home").mkdir()
        shutil.copy2(ROOT / "default.fmf", base / "default.fmf")
        shutil.copy2(ROOT / "ftesurf/models/ftesurf/muzzle.md3", game / "models/ftesurf")
        for leaf in ("qwprogs.dat", "csprogs.dat", "menu.dat"):
            shutil.copy2(a.progs / leaf, game / leaf)
        for name, data in courses.items():
            (game / f"maps/{name}.map").write_text(world)
            (game / f"maps/zones/local/{name}.map.json").write_text(json.dumps(data))
        for bsp, spec in real.values():
            shutil.copy2(bsp, game / "maps")
            shutil.copy2(spec, game / "maps/zones/local")
        (game / "test.cfg").write_text(cfg)
        plugin_flags = ["-noplugins"]
        if real:
            exe = exe.resolve()
            plugin = exe.with_name("fteplug_hl2_amd64.so")
            shutil.copy2(plugin, base)
            exe = Path(shutil.copy2(exe, base))
            plugin_flags = ["-pluginrootonly", "+plug_load", "hl2"]
        log = root / f"{label}.log"
        master, slave = pty.openpty()
        with log.open("wb") as out:
            proc = subprocess.Popen([str(exe.resolve()), "-basedir", str(base), "-nohome", "-ip", "127.0.0.1",
                                     "-nobrowse", "-nosound", "-noreset", *plugin_flags, *flags,
                                     "+set", "update_enabled", "0", "+set", "update_autocheck", "0",
                                     "+exec", "test.cfg"], cwd=base, stdin=slave, stdout=out, stderr=subprocess.STDOUT,
                                    env=dict(os.environ, HOME=str(base / "home")))
        os.close(slave)
        actor = (proc, log, master)
        actors.append(actor)
        return actor

    def text(actor):
        return re.sub(r"\x1b\[[0-9;]*m", "", actor[1].read_text(errors="replace"))

    def send(actor, cmd):
        os.write(actor[2], (cmd + "\n").encode())

    def wait(actor, regex, offset=0, timeout=8):
        end = time.monotonic() + timeout
        while time.monotonic() < end and actor[0].poll() is None:
            if m := re.search(regex, text(actor)[offset:]):
                return m
            time.sleep(0.04)
        raise AssertionError(f"{actor[1]}: did not see {regex!r}")

    def once(actor, cmd, regex):
        offset = len(text(actor))
        send(actor, cmd)
        return wait(actor, regex, offset)

    try:
        server = launch("server", a.server, ["-port", str(port)],
                        "sv_public 0\nset lobby_enable 0\nset rec_enable 0\n"
                        "sv_cheats 1\nset vbsp_entity_io 1\nset sv_dlURL http://127.0.0.1:1\nmap ordered.map\n")
        wait(server, r"ordered\.map")
        client = launch("client", a.client, ["-headless", "+set", "vid_renderer", "headless"],
                        f"name CheckpointProbe\ncl_maxfps 66.6667\nset cl_discord 0\n"
                        f"set lobby_dir http://127.0.0.1:1\nconnect 127.0.0.1:{port}\n")
        wait(client, "welcome to World of Surf", timeout=20)
        current = "ordered"

        def state(expect=None, seg=None):
            offset = len(text(client))
            send(client, "cmd timer")
            level = re.escape(current if current in real else current + ".map")
            result = wait(client, rf"timer: (\w+) on {level}[^\n]*\n[^\n]*seg (\d+) of", offset)
            if expect is not None:
                assert result[1] == expect, (current, result[1], expect)
            if seg is not None:
                assert int(result[2]) == seg, (current, result[2], seg)
            return result[1]

        def go(x, y=0, z=48):
            offset = len(text(client))
            send(client, f"cmd setpos {x:.3f} {y:.3f} {z:.3f} 0 0 0")
            wait(client, r"setpos:", offset)
            time.sleep(0.12)  # allow the acting packet after placement

        def begin(name, stage=False):
            nonlocal current
            if name != current:
                offset = len(text(client))
                current = name
                send(server, f"map {name}.map")
                wait(client, "Server sv_maxvelocity:", offset, timeout=20)
                time.sleep(0.8)  # wait for post-spawn movement and arming
            else:
                go(-360)
            if stage:
                send(client, "say !s 1")
                time.sleep(0.4)
            state("armed")
            go(-236 if name == "loop" else -248)
            state("running", 0)

        begin("ordered")
        go(360)  # shortcut from start to end
        state("running")
        go(180)  # future checkpoint does not count
        go(-180)
        go(0)
        go(360)
        state("running")
        go(180)
        go(360)
        state("finished")
        begin("ordered")  # no progress leak between attempts
        go(360)
        state("running")
        print("PASS ordered: early finish, out-of-order hit, full route, fresh attempt")

        begin("saved")
        go(-180)
        go(-100)  # save outside the checkpoint so load can't re-collect it
        once(client, "cmd sl_save", r"save 1 \(slot ")
        go(0)
        once(client, "cmd sl_load", r"run resumed at ")
        go(180)
        go(360)
        state("running")
        go(0)
        go(180)
        go(360)
        state("finished")
        print("PASS save/load: restores the saved gate, drops progress made after the save")

        begin("unordered")
        go(180)
        go(-180, 130)
        go(-180)  # second region of the same checkpoint, not the missing one
        go(360)
        state("running")
        go(0)
        go(360)
        state("finished")
        print("PASS unordered: reverse order and multiple regions of one logical checkpoint")

        for name in ("optional", "legacy"):
            begin(name)
            go(360)
            state("finished")
        print("PASS optional: false and absent flags don't require splits")

        begin("staged")
        go(0)
        state("running", 0)
        go(360)
        state("running", 0)
        go(-180)
        go(0)
        state("running", 1)
        go(360)
        state("running", 1)
        go(180)
        offset = len(text(client))
        send(client, "cmd zone_reset")
        wait(client, r"stage 2 restarted", offset)
        go(360)
        state("running", 1)  # reset cleared stage 2, but not stage 1
        go(180)
        go(360)
        state("finished", 1)
        begin("staged", stage=True)
        go(0)
        state("running", 0)
        go(-180)
        go(0)
        state("finished", 0)
        print("PASS staged: split, whole-track finish, stage restart and isolated stage gated")

        begin("loop")
        for x in (-180, 0, 180, -360):
            go(x)
        state("running")
        go(-416)
        state("finished")
        print("PASS loop: through START and into nested END on separate packets")

        begin("many")
        for x, y in many[:-1]:
            go(x, y)
        go(360)
        state("running")
        go(*many[-1])
        go(360)
        state("finished")
        print(f"PASS beyond split limit: {len(many)} checkpoints")

        begin("coincident")
        go(-180)
        go(0)
        go(300)  # inside END but short of last checkpoint
        state("running")
        go(360)
        state("finished")
        begin("coincident")
        go(-180)
        go(0)
        go(360)
        state("finished")
        print("PASS overlapping final checkpoint and END, same packet and separate packets")

        def center(checkpoint):
            region = checkpoint["regions"][0]
            xs, ys = zip(*region["points"])
            return sum(xs) / len(xs), sum(ys) / len(ys), region["bottom"] + region["height"] / 2

        for name, (_, spec) in real.items():
            if name == "bhop_cooksassistant":
                continue
            course = json.loads(spec.read_text())["tracks"]["main"]["zones"]
            start, *gates = map(center, course["segments"][0]["checkpoints"])
            end = center(course["end"])
            current = name
            offset = len(text(client))
            send(server, f"map {name}")
            wait(client, "Server sv_maxvelocity:", offset, timeout=30)
            time.sleep(0.8)
            go(*start)
            state("armed")
            go(*gates[0])
            state("running")
            go(*end)
            assert state() != "finished", f"{name}: shortcut finished"
            # A finish inside START may re-arm the incomplete run, so start fresh.
            send(client, "cmd zone_reset")
            time.sleep(0.7)
            state("armed")
            for gate in gates:
                go(*gate)
            go(*end)
            state("finished")
            print(f"PASS {name} BSP and curated zones: shortcut rejected, all {len(gates)} post-start gates finish")

        if "bhop_cooksassistant" in real:
            current = "bhop_cooksassistant"
            offset = len(text(client))
            send(server, f"map {current}")
            wait(client, "Server sv_maxvelocity:", offset, timeout=30)
            time.sleep(0.8)
            # Brush trigger centers in the shipped BSP's server coordinate system.
            start, stopper, end = (5496, 896, 150), (4576, 1228, 290), (4572, 1490, 280)
            eggs, milk, wheat, flour = (6082, 6336, 44), (7541, 4744, 160), (1468, 6396, 196), (1924, 6774, 600)

            def body():
                result = once(client, "cmd viewpos", r"setpos (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)[^\n]*\nvelocity ([^\n]+)")
                return tuple(map(float, result.groups()[:3])), tuple(map(float, result[4].split()[:3]))

            def barrel(vy):
                # Start inside the barrier; leave enough room to sample before the teleport.
                y = 1160 if vy > 0 else 1191
                once(client, f"cmd pe_state -1 4576 {y} 270 0 {vy} 0", r"pe_state: on command")
                time.sleep(0.045)
                point, vel = body()
                assert 1136 < point[1] < 1201, ("Cook: sample left the soft barrier", point, vel)
                return abs(vel[1])

            go(*start)
            state("armed")
            slow, retreat = barrel(110), barrel(-110)
            go(*start)
            go(*flour)  # can't collect it until wheat
            for pickup in (milk, wheat, eggs):
                go(*pickup)
            go(*stopper)
            point, _ = body()
            assert abs(point[0] - start[0]) < 110, ("Cook: missing Flour did not bounce back", point)
            assert state() != "finished"

            go(*start)
            for pickup in (wheat, flour, eggs, milk):
                go(*pickup)
            free = barrel(110)
            assert free > 90 and retreat > 90 and slow < free * 0.7, ("Cook: barrier speed", slow, retreat, free)
            print(f"PASS Cook's Assistant soft barrier: inbound {slow:.1f} u/s blocked vs {free:.1f} cleared; retreat {retreat:.1f}")
            go(*stopper)
            point, _ = body()
            assert abs(point[0] - stopper[0]) < 90, ("Cook: all four did not pass the stopper", point)
            go(*end)
            state("finished")
            print("PASS Cook's Assistant BSP: Flour requires Wheat, missing Flour bounces to START, four pickups unlock finish")
    finally:
        for proc, log, master in reversed(actors):
            os.close(master)
            if proc.poll() is None:
                proc.terminate()
                try:
                    proc.wait(4)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()


if __name__ == "__main__":
    main()
