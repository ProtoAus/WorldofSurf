"""Grade two independent network clients on the same private preview server.

Run a dedicated server (developer 1, sv_cheats 1) and two fresh local clients
named RoomA and RoomB, in that order. Not split screen. Each observation is
`echo OBS_<tag>`, `cmd ent_named <name>` for each item, `r_lightstyles`, then
`cmd viewpos` on both clients. Pass server log, client A log, client B log.

lift: observe spawn_elevator at spawn, after A uses it (single), after B
uses it (both), on the lower portal before A's panel flash (early), during
(pulse), after A goes through (gate), and after A restarts (restart).
watch: observe the same entity at spawn, while B watches A's ride (watch),
flash, back after leaving spectate, reconnect when A rejoins during B's ride.
boiler: observe saw2boilerdoor and saw2boilerglassbreak on entry by A, fire
with both standing in the hazard, A's respawn, and on entry by B (reverse).
doors: observe saw2door3 at spawn and held open by A, walk both against the
hinged door only A unlocked (walk), then restart 2s apart and stand on the
same train path (phases, use t1tt), until the first player is caught.
"""
import argparse
from pathlib import Path
import re


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sample(text, tag):
    part = re.split(rf'OBS_{tag}\s*\n', text)
    require(len(part) == 2, f'missing or repeated observation {tag}')
    return part[1].split('OBS_', 1)[0]


def position(text, tag):
    hit = re.search(r'setpos (-?\d+\.\d+) (-?\d+\.\d+) (-?\d+\.\d+) ', sample(text, tag))
    require(hit, f'no viewpos at {tag}')
    return tuple(map(float, hit.groups()))


def z(text, tag, name='spawn_elevator'):
    rows = re.findall(rf'ent_named {name}: #\d+ .*? at \S+ \S+ (-?[\d.]+)', sample(text, tag))
    require(len(rows) == 1, f'expected one {name} at {tag}, got {rows}')
    return float(rows[0])


def flash(text, tag):
    style = re.findall(r'style +33: value= *(\d+) .*?map="([^"]*)"', sample(text, tag))
    require(style in ([('0', 'a')], [('264', 'm')]), f'invalid light sample at {tag}: {style}')
    return style == [('264', 'm')]


def check(mode, server, a, b):
    require('preview: private puzzle rooms' in server, 'not a private puzzle server')
    for slot in (1, 2):
        events = re.findall(rf'puzzle: room {slot} (reset|retired)', server)
        require(events and events[0] == 'reset' and events[-1] == 'retired', f'room {slot} lifecycle')
        require(events.count('retired') == (2 if slot == 1 and mode == 'watch' else 1), 'unexpected drops')
    for log in (server, a, b):
        require(not re.search(r'Host_Error|runaway loop|queue overflow|QC error|World_AreaEdicts: MAXCOUNT', log, re.I),
                'runtime error')
    if mode == 'lift':
        require(z(a, 'spawn') == z(b, 'spawn') == z(b, 'single') == 8, 'lift changed before use')
        require(position(a, 'single')[2] < 0 < position(b, 'single')[2], 'foreign player carried')
        require(z(a, 'both') + 25 < z(b, 'both') < 0, 'lift clocks not independent')
        require(not flash(a, 'early') and flash(a, 'pulse') and not flash(b, 'pulse'), 'flash leaked')
        require(position(a, 'gate')[2] > 9000 and position(b, 'gate')[2] < 0, 'portal crossed rooms')
        require(z(a, 'restart') == 8 and z(b, 'restart') < z(b, 'gate'), 'restart crossed rooms')
    elif mode == 'watch':
        require(flash(a, 'flash') and flash(b, 'flash') and not flash(b, 'back'), 'spectator light switch')
        require(z(b, 'watch') == z(b, 'back') == 8 and z(a, 'watch') < 0, 'watch changed own room')
        require(z(a, 'reconnect') == 8 and z(b, 'reconnect') < 0, 'slot reuse leaked state')
    elif mode == 'boiler':
        door = 'saw2boilerdoor'
        glass = 'saw2boilerglassbreak'
        require(z(a, 'entry', door) < z(b, 'entry', door), 'entry shared')
        require(f'ent_named {glass}: 0' in sample(a, 'fire') and z(b, 'fire', glass) == -742, 'glass shared')
        require(z(a, 'respawn', glass) == -742 and position(a, 'respawn')[2] > 0 > position(b, 'respawn')[2],
                'boiler damage shared or reset failed')
        require(z(b, 'reverse', door) < z(a, 'reverse', door), 'reverse entry shared')
    elif mode == 'doors':
        require(z(a, 'held', 'saw2door3') > z(b, 'held', 'saw2door3') == -702, 'exit shared')
        require(position(a, 'walk')[1] > -6472 > position(b, 'walk')[1], 'hinge shared')
        victims = set(re.findall(r'teleport: (Room[AB]) to 8164 583 ', server))
        require(len(victims) == 1, f'train victims: {victims}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('mode', choices=['lift', 'watch', 'boiler', 'doors'])
    parser.add_argument('logs', type=Path, nargs=3)
    args = parser.parse_args()
    check(args.mode, *(p.read_text(errors='replace') for p in args.logs))
    print(args.mode + ': PASS')
