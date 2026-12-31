"""Build same-origin metadata from WOS release tables and Steam directory names only.

python tools/viewer_index.py /path/to/released/ftesurf /path/to/steamapps/common
"""
import argparse
import base64
import json
import struct
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[3]
PACKS = {'csgo': 'CS:GO', 'tf': 'TF2', 'portal': 'Portal', 'portal2': 'Portal 2'}


# mapdeps assumes these boot packs are always available. A browser starts
# with none. Only publish fingerprints of names, not a list of game contents.
BOOT = {
    'HL2': 'Momentum Mod Playtest/mount/hl2',
    'HL2:EP1': 'Momentum Mod Playtest/mount/ep1',
    'HL2:EP2': 'Momentum Mod Playtest/mount/ep2',
    'CS:S': 'Counter-Strike Source/cstrike/cstrike_pak',
}


def boot_hints(steam):
    sys.path.insert(0, str(ROOT / 'tools'))
    from sourceassets import VpkSource
    hints = {}
    for label, stem in BOOT.items():
        ids = set()
        for path in VpkSource(steam / (stem + '_dir.vpk')).entries:
            if not path.isascii() or not path.endswith(('.vmt', '.vtf', '.mdl')):
                continue
            value = 2166136261
            for c in path.encode('ascii'):
                value = (value ^ c) * 16777619 & 0xffffffff
            ids.add(value)
        if not ids:
            raise ValueError('missing VPK index: ' + label)
        hints[label] = base64.b64encode(struct.pack(f'<{len(ids)}I', *sorted(ids))).decode('ascii')
    return hints


def build(game, steam):
    colours, deps, absent, folders, patterns = {}, {}, {}, {}, {}
    for line in (game / 'scripts/matcolours.txt').read_text(encoding='utf-8').splitlines():
        if not line or line.startswith('//'):
            continue
        path, rgb, flags, *tint = line.split()
        # Keep untinted base colours: a packed VMT applies its own tint. Preserve
        # the material's separate tint and translucency for missing VMTs only.
        colours[path] = rgb + ('t' if set(flags) & set('twrd') else '-') + (tint[0] if tint else '')
    for line in (game / 'data/mapdeps.txt').read_text(encoding='utf-8').splitlines():
        if line.startswith('dep '):
            pack = PACKS.get(line.rsplit('/', 1)[-1])
            if pack:
                deps.setdefault(line.split()[1], []).append(pack)
    for line in (game / 'scripts/unshipped.txt').read_text(encoding='latin-1').split('\n'):
        if '\t' in line and not line.startswith('#'):
            name, path = line.split('\t', 1)
            absent.setdefault(name, []).append(path)
    for line in (ROOT / 'ftesurf/scripts/assetgames.txt').read_text(encoding='utf-8').splitlines():
        if line and not line.startswith('//'):
            path, packs = line.replace('Portal 2', 'Portal_2').rsplit(' ', 1)
            packs = packs.replace('Portal_2', 'Portal 2')
            folders[path] = packs.split(',')
    for name in ('glass', 'brick', 'wood', 'metal', 'grass', 'concrete', 'cracks'):
        with Image.open(ROOT / f'ftesurf/gfx/misspattern/{name}_d.png') as image:
            tile = image.convert('L').resize((32, 32), Image.Resampling.BOX)
            patterns[name] = base64.b64encode(tile.tobytes()).decode('ascii')
    if not all((colours, deps, absent, folders)):
        raise ValueError('incomplete WOS tables')
    return dict(version=1, colours=colours, deps=deps, absent=absent, folders=folders, patterns=patterns,
                boot=boot_hints(steam))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('game', type=Path)
    parser.add_argument('steam', type=Path)
    parser.add_argument('--out', type=Path, default=ROOT / 'src/release/site/viewer-index.json')
    args = parser.parse_args()
    data = build(args.game, args.steam)
    args.out.write_text(json.dumps(data, separators=(',', ':'), sort_keys=True) + '\n', encoding='ascii')
    print(args.out, args.out.stat().st_size, 'bytes;', len(data['colours']), 'colours')
