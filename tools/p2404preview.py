"""Grade local developer 1, sv_cheats 1 preview runs. No BSP or game files needed.

visual: use the lift, then the portal panel, sampling r_lightstyles before,
        4.4s and 6.6s after. Cross one beam. Use cmd ent_named spawn_elevator
        at rest and during descent. Include cmd ent_io and cmd run_eyeinfo
        aimed at both panels. Use a rendering client, not r_norefresh.
control: repeat visual on a disposable same-name copy with one byte appended.
duo: cross one beam with each of two local players in turn. The other player
     stays in the volume but clear of beams; sample cmd viewpos for both
     at each crossing. Check the victim names and bystander positions too.
cycle: log cmd ent_named for each lift stop, both slides and boiler glass.
       Let the boiler run through a cycle, then enter it again.
"""
import argparse
from pathlib import Path
import re


def check(log, mode):
    def require(ok, what):
        if not ok:
            raise ValueError(what)

    def heights(name):
        return [float(z) for z in re.findall(
            rf'ent_named {name}: #\d+ [^\r\n]+? at \S+ \S+ (-?[\d.]+)', log)]

    def styles(slot):
        return [(int(n), pattern) for n, pattern in re.findall(
            rf'style +{slot}: value= *(\d+) .*?map="([^"]*)"', log)]

    require('surf_lodypreview' in log and 'entity I/O:' in log, 'missing map or I/O probe')
    require(not re.search(r'Host_Error|runaway loop|queue overflow|QC error', log, re.I), 'runtime error')
    lift = heights('spawn_elevator')
    if mode in ('control', 'visual'):
        require(log.count("away, 'func_button'") >= 2, 'did not aim at both buttons')
        require('teleport: Player to 6796 9282 ' in log, 'portal window missed')
        require(len(lift) > 1 and lift[0] == 8, 'lift control missing')
    if mode == 'control':
        require('preview: mapcrc ' in log and ', puzzle support 0' in log, 'wrong negative control')
        require('10 passable tracktrains kept frozen' in log, 'train scope leak')
        require(set(lift) == {8} and 'moving resets' not in log, 'mover scope leak')
        require(styles(33)[-3:] == [(264, '')] * 3, 'style scope leak')
        return
    require('preview: mapcrc 08de57b2, puzzle support 1' in log, 'wrong revision')
    require('preview: 10 moving resets, 6 trip beams, light mask 3' in log, 'missing puzzle entities')
    require('46 teleports, 23 pushes' in log, 'stale client trigger prediction')
    hits = re.findall(r'teleport: (\S+) to -3454 -70 9757 ', log)
    if mode == 'visual':
        require(styles(32)[-3:] == [(264, 'm')] * 3, 'steady lights changed')
        require(styles(33)[-3:] == [(0, 'a'), (264, 'm'), (0, 'a')], 'flash not timed')
        require(min(lift) < 0 and hits == ['Player'], 'lift or beam did not act once')
    elif mode == 'duo':
        require(hits == ['Player', 'Player-2'], 'missing, repeated or shared trip')
        require(log.count('setpos -3450.0 60.0 ') >= 4, 'bystander not observed')
    elif mode == 'cycle':
        require(-504 in lift and lift[-1] == 8, 'lift did not return')
        require('teleport: Player to 8164 583 ' in log, 'moving reset not observed')
        require(heights('saw2boilerdoor')[-3:] == [-742, -680, -742], 'boiler did not rearm')
        require('ent_named saw2boilerglassbreak: #' in log and 'ent_named saw2boilerglassbreak: 0' in log,
                'boiler glass did not break')
        exit_z = heights('saw2door3')
        require(exit_z and max(exit_z) > -650 and exit_z[-1] == -702, 'exit did not move and close')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['control', 'visual', 'duo', 'cycle'])
    parser.add_argument('log', type=Path)
    args = parser.parse_args()
    check(args.log.read_text(errors='replace'), args.mode)
    print(f'{args.mode}: PASS')
