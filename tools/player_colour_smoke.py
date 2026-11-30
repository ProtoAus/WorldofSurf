#!/usr/bin/env python3
"""Loopback-only saved player colours regression. Run under an isolated net namespace.

Reuse P1616's synthetic linked-account fixture, not real logins or saves. The
headless-only look_tick hook calls the real account publisher (normally a view
callback). Hooks are built in a throwaway src copy and never enter release VMs.
"""
import argparse
import binascii
from contextlib import ExitStack
from pathlib import Path
import re
import shutil
import socket
import subprocess
import time

from p1616look import ROOT, WHO, build, fixture_src, make_map


class Game:
    def __init__(self, stack, exe, base, label, settings, server=False):
        self.log = base / 'ftesurf/logs' / f'{label}.log'
        out = stack.enter_context((base / f'{label}.stdout').open('wb'))
        launch = [str(exe), '-plugin', '-nohome', '-nosound', '-nobrowse', '-basedir', str(base),
                  '-manifest', str(base / 'default.fmf'), '+set', 'log_enable', '1',
                  '+set', 'log_dir', 'logs', '+set', 'log_name', label, '+set', 'log_readable', '1',
                  '+set', 'cfg_save_auto', '0', '+set', 'lobby_dir', '', '+set', 'cl_board_url', '',
                  '+set', 'lobby_master', '', '+set', 'sv_public', '0', '+set', 'run_resume', '0',
                  '+set', 'cl_downloads', '0', '+set', 'cl_discord', '0']
        if not server:
            launch += ['+set', 'vid_renderer', 'headless', '+set', 'cl_idlefps', '0', '+set', 'cl_maxfps', '60']
        self.proc = subprocess.Popen(launch + settings, cwd=base, stdin=subprocess.PIPE, stdout=out,
                                     stderr=subprocess.STDOUT)
        stack.callback(self.stop)

    def stop(self):
        if self.proc.poll() is None:
            self.send('quit')
            try:
                self.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=5)

    def text(self):
        return self.log.read_text(errors='replace') if self.log.exists() else ''

    def wait(self, needle, start=0, timeout=20):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            m = re.search(needle, self.text()[start:])
            if m:
                return m
            if self.proc.poll() is not None:
                break
            time.sleep(.1)
        raise AssertionError(f'{needle!r} not found in {self.log} (returncode {self.proc.poll()})')

    def send(self, *lines):
        self.proc.stdin.write(('\n'.join(lines) + '\n').encode())
        self.proc.stdin.flush()

    def worn(self, expected=None, timeout=12):
        pattern = r'wear lc=(\d+) rgb=(\d+ \d+ \d+) belt=(0x[\da-f]{6}) body=(0x[\da-f]{6})'
        end = time.monotonic() + timeout
        got = None
        while time.monotonic() < end and self.proc.poll() is None:
            start = len(self.text())
            self.send('cmd colour_fixture')
            try:
                got = self.wait(pattern, start, timeout=2).groups()
            except AssertionError:
                continue
            if expected is None or got == expected:
                return got
            time.sleep(.25)
        raise AssertionError(f'expected {expected}, got {got} ({self.log})')


def inject(path, marker, code):
    original = path.read_text()
    assert original.count(marker) == 1
    path.write_text(original.replace(marker, code + marker))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for var in ('out', 'qcc', 'client', 'server'):
        parser.add_argument('--' + var, type=Path, required=True)
    parser.add_argument('--control', help='Before ref; must reproduce swatch conflict')
    a = parser.parse_args()
    out = a.out.resolve()
    if not any((p / 'OWNER.md').exists() for p in out.parents):
        parser.error('use a fresh path beneath an owned task root')
    # No routes beyond loopback: turn off all real service access by construction.
    if [name for _, name in socket.if_nameindex()] != ['lo']:
        parser.error('use an isolated loopback-only namespace')
    out.mkdir()
    src = fixture_src(out / 'build', a.control)
    inject(src / 'server/sv_player.qc', '\tif (!strcmp(c, "inventory_equip"))',
           '\tif (!strcmp(c, "colour_fixture"))\n\t{\n'
           '\t\tsprint(self, PRINT_HIGH, sprintf("wear lc=%s rgb=%s belt=%s body=%s\\n", infokey(self, "lc"),\n'
           '\t\t\tinfokey(self, "lrgb"), infokey(self, "topcolor"), infokey(self, "bottomcolor")));\n'
           '\t\treturn;\n\t}\n')
    if not a.control:
        avatar = src / 'client/cl_avatar.qc'
        inject(avatar, 'void() Av_PrintLook;', 'void() Look_Poll;\n')
        inject(avatar, '\telse if (argv(1) == "look")',
               '\telse if (argv(1) == "look_tick")\n\t\tLook_Poll();\n')
    (out / 'vms').mkdir()
    build(src, out / 'vms', a.qcc)

    def runtime(name):
        base = out / name
        mod = base / 'ftesurf'
        for folder in ('cfg', 'logs', 'maps', 'models'):
            (mod / folder).mkdir(parents=True)
        for p in (out / 'vms').glob('*.dat'):
            shutil.copy2(p, mod / p.name)
        for p in (ROOT / 'ftesurf/models').glob('player*'):
            shutil.copy2(p, mod / 'models' / p.name)
        (mod / 'cfg/default.cfg').write_text('cfg_save_auto 0\ncfg_save_infos 0\n')
        (mod / 'maps/colour_fixture.map').write_text(make_map())
        (base / 'default.fmf').write_text('FTEMANIFEST 1\nGAME ColourRig\nBASEGAME ftesurf\n'
                                          'DISABLEHOMEDIR 1\nMAINCONFIG fixture\n')
        return base

    server = runtime('dedicated')
    pc1, pc2 = runtime('pc1'), runtime('pc2')
    with ExitStack() as stack:
        for port in (27617, 27618):
            sv = Game(stack, a.server, server, f'server-{port}', [
                '-port', str(port), '+set', 'lobby_enable', '1', '+set', 'lobby_avatars', '1',
                '+set', 'sv_listen', '1', '+map', 'colour_fixture.map'], True)
            sv.wait(r'Server spawned\.')

        def client(pc, label, name, port, values):
            cl = Game(stack, a.client, pc, label, [
                '+set', 'cl_threadedphysics', '0', '+name', name,
                *[arg for k, v in values.items() for arg in ('+seta', 'cl_' + k, v)],
                '+connect', f'127.0.0.1:{port}'])
            cl.wait('FTESurf CSQC loaded')
            cl.wait(r'welcome to .* -- on colour_fixture\.map')
            # Wait for the engine to publish the actual resolved server keys.
            cl.worn()
            return cl

        green = ('5', '0 255 0', '0xff00ff', '0x00ff00')
        owner = client(pc1, 'owner', 'Saved', 27617, {'lobbymark': '255 0 255', 'lobbycolor': '5'})
        owner.worn(green)
        peer = client(pc2, 'peer', 'Other', 27617, {'lobbycolor': '5'})
        own, other = owner.worn(), peer.worn()
        if a.control:
            assert own == green and other[0] != green[0], (own, other)
            print('PASS before: a player already wearing green blocks the newcomer', own, other)
            return
        assert own == green
        assert other == ('5', '0 255 0', '0x00ff00', '0x00ff00'), other
        print('PASS both players retain their selected green, with independent belts', flush=True)
        peer.stop()

        path = server / 'ftesurf/data/looks' / f'{WHO}.txt'

        def saved(cl, colours):
            for _ in range(24):
                if path.exists() and path.read_text().strip().split(',')[1:5] == colours:
                    return
                cl.send('hud_player look_tick')
                time.sleep(.5)
            raise AssertionError(f'{colours!r} were not written under the account')

        yellow = ('3', '255 255 0', '0xff00ff', '0xffff00')
        owner.send('hud_player swatch 3')
        owner.worn(yellow)
        owner.send('cmd look_fixture ' + WHO)
        saved(owner, ['3', '', '255 0 255', ''])
        owner.stop()

        def load_account(cl):
            before = len(cl.text())
            cl.send('cmd look_fixture ' + WHO)
            cl.wait('hud_player: your look from your Steam account', before)

        remote = client(pc2, 'remote', 'ChangedName', 27618, {'lobbycolor': '9', 'lobbymark': '255 255 255'})
        load_account(remote)
        remote.worn(yellow)
        print('PASS picked body swatch and exact belt follow the linked account to another lobby and install', flush=True)

        remote.send('hud_player auto')
        saved(remote, ['0', '', '255 0 255', ''])
        before = len(remote.text())
        remote.send('hud_player look')
        remote.wait(r'lobbycolor "0"/"0"[^\n]*lobbymark "255 0 255"/"255 0 255"[^\n]*lobbybody ""/""', before)
        auto = remote.worn()
        expected_index = str(1 + binascii.crc_hqx(WHO.encode(), 0xffff) % 12)
        assert auto[0] == expected_index and auto[2] == '0xff00ff', auto
        remote.stop()

        owner = client(pc1, 'owner-auto', 'Saved', 27617, {'lobbycolor': '9', 'lobbymark': '50 50 50'})
        load_account(owner)
        owner.worn(auto)
        owner.stop()
        print('PASS Auto only clears body, and its deterministic colour survives a lobby hop', flush=True)

        # Third clean install with a custom independent body and belt, no linked
        # account: both come back via the real config after a process restart.
        custom = runtime('custom')
        expect = ('1', '201 18 33', '0x14283c', '0xc91221')
        cl = client(custom, 'custom-first', 'Custom', 27617, {'lobbybody': '201 18 33', 'lobbymark': '20 40 60',
                                                          'lobbyrgb': '0 0 255'})
        cl.worn(expect)
        cl.send('cfg_save')
        cl.wait(r'Wrote .*fixture\.cfg')
        cl.stop()
        cfg = (custom / 'ftesurf/fixture.cfg').read_text()
        assert 'seta cl_lobbybody "201 18 33"' in cfg and 'seta cl_lobbymark "20 40 60"' in cfg
        cl = client(custom, 'custom-restarted', 'Custom', 27618, {})
        cl.worn(expect)
        print('PASS exact RGB body and belt survive restart and joining the second lobby', flush=True)


if __name__ == '__main__':
    main()
