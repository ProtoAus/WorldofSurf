#!/usr/bin/env python3
"""Import local GoldSrc map folders and zipfiles/*.zip or *.rar into imported/.

Linux only; optional stock directory arguments point directly at the respective
gamedirs. The local catalog and packages are separate from official downloads.
"""
import argparse
import contextlib
import ctypes
import ctypes.util
import errno
import fcntl
import hashlib
import io
import os
from pathlib import Path
import re
import select
import stat
import subprocess
import struct
import sys
import tempfile
from typing import NamedTuple
import zipfile
import zlib

# -I excludes the script's directory; import only from the trusted install.
sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gsrcpack as pack
sys.path.pop(0)

HEADER = 'FTESURF-GOLDSRC-LOCAL 1'
MAX_QPATH = 128  # engine/common/bothdefs.h (includes NUL)
MAX_ENTRIES = 16384
MAX_DEPTH = 24
MAX_FILE = 64 << 20
MAX_SOURCE = 512 << 20
MAX_DIRECTORY = 8 << 20
# Engine and menu stop reading after 4096 rows; the engine also caps catalog bytes.
MAX_CATALOG = 1 << 20
MAX_ROWS = 4096
CHUNK = 1 << 20
RESERVED = {'imported', 'zipfiles', 'maps', 'models', 'sprites', 'sound', 'media', 'gfx',
            'cfg', 'scripts', 'addons', 'dlls', 'cl_dlls', '__macosx'}
ASSETS = {
    'models/': ('.mdl',), 'sprites/': ('.spr',),
    'sound/': pack.SND_EXT, 'media/': pack.SND_EXT,
    'gfx/env/': ('.tga', '.bmp'),
    'gfx/detail/': ('.tga',),
}
MAX_DETAIL = 256       # P2231: rows kept from a map's detail list
MAX_DETAIL_LIST = 1 << 16
DETAIL_IMAGE = re.compile(r'[a-z0-9_./-]{1,100}')  # the engine's (gl_model.c) charset; it drops rows outside it
STOCK_BITS = dict(pack.GAMES)
STOCK_WADS = {
    'halflife.wad': 1, 'liquids.wad': 1, 'xeno.wad': 1, 'decals.wad': 1,
    'cstrike.wad': 2, 'cs_assault.wad': 2, 'cs_cbble.wad': 2, 'cs_dust.wad': 2,
    'cs_havana.wad': 2, 'cs_office.wad': 2, 'cs_snowbase.wad': 2,
    'cs_thunder.wad': 2, 'czero.wad': 4,
}
LOCAL_ID = re.compile(r'localgs_[a-z0-9_-]+_([0-9a-f]{12,48})_gs')
SHA256 = re.compile(r'[0-9a-f]{64}')
READ_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
DIR_FLAGS = READ_FLAGS | os.O_DIRECTORY


class SourceError(ValueError):
    pass


class Row(NamedTuple):
    id: str
    name: str
    kind: str
    size: int
    sha: str
    needs: int
    flags: int

    def line(self):
        return 'local ' + ' '.join(map(str, self)) + '\n'


class Package(NamedTuple):
    row: Row
    path: Path
    assets: int


def log(message):
    print(''.join(c if c.isprintable() else ascii(c)[1:-1] for c in message), flush=True)


def open_regular(name, parent=None):
    fd = os.open(name, READ_FLAGS, dir_fd=parent)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise SourceError('not a regular file')
        return os.fdopen(fd, 'rb')
    except BaseException:
        os.close(fd)
        raise


def entries(fd):
    with os.scandir(fd) as it:
        out = []
        for entry in it:
            out.append(entry)
            if len(out) > MAX_ENTRIES:
                raise SourceError('too many directory entries')
    return sorted(out, key=lambda entry: (entry.name.lower(), entry.name))


def folder_files(fd, prefix='', depth=0, count=None):
    if depth > MAX_DEPTH:
        raise SourceError('directory nesting limit')
    if count is None:
        count = [0]
    for entry in entries(fd):
        count[0] += 1
        if count[0] > MAX_ENTRIES:
            raise SourceError('too many folder entries')
        name = prefix + entry.name
        if entry.is_dir(follow_symlinks=False):
            child = os.open(entry.name, DIR_FLAGS, dir_fd=fd)
            try:
                yield from folder_files(child, name + '/', depth + 1, count)
            finally:
                os.close(child)
        elif entry.is_file(follow_symlinks=False):
            size = entry.stat(follow_symlinks=False).st_size
            yield name, size, lambda: open_regular(entry.name, fd)
        else:
            yield name, 0, None


def clean_path(name):
    if (not name or len(name) > 1024 or name.count('/') + name.count('\\') > MAX_DEPTH
            or any(ord(c) < 32 or ord(c) == 127 for c in name) or ':' in name):
        return None
    parts = name.replace('\\', '/').split('/')
    if any(not p or p in ('.', '..') or p.endswith(('.', ' ')) for p in parts):
        return None
    return '/'.join(parts).lower()


def qpath(name):
    return (name.isascii() and len(name) < MAX_QPATH and pack.FILE_OK.fullmatch(name)
            and clean_path(name) == name)


def asset_path(name):
    if not qpath(name):
        return False
    return (('/' not in name and name.endswith('.wad')) or
            any(name.startswith(prefix) and name.endswith(exts) for prefix, exts in ASSETS.items()))


def detail_list(name):
    # P2231: maps/<stem>_detail.txt, a map's detail texture list (CS 1.6 / Xash3D).
    return qpath(name) and name.startswith('maps/') and name.count('/') == 1 and name.endswith('_detail.txt')


def map_path(name):
    return name.endswith('.bsp') and not any(p in RESERVED - {'maps'} for p in name.split('/')[:-1])


def zip_directory(file):
    # Bound the central directory before ZipFile reads it into memory, including ZIP64.
    end = zipfile._EndRecData(file)
    if not end:
        raise SourceError('invalid ZIP central directory')
    if end[zipfile._ECD_SIZE] > MAX_DIRECTORY or end[zipfile._ECD_ENTRIES_TOTAL] > MAX_ENTRIES:
        raise SourceError('ZIP directory limit')
    archive = zipfile.ZipFile(file)
    if len(archive.infolist()) > MAX_ENTRIES:
        archive.close()
        raise SourceError('too many ZIP members')
    return archive


def zip_files(file):
    with zip_directory(file) as archive:
        for member in archive.infolist():
            if member.is_dir():
                if member.file_size:
                    raise SourceError('ZIP directory has file data')
                continue
            mode = stat.S_IFMT(member.external_attr >> 16)
            opener = None
            if mode in (0, stat.S_IFREG):
                def opener():
                    if member.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED, zipfile.ZIP_BZIP2):
                        raise SourceError('unsupported ZIP compression method')
                    return archive.open(member)
            yield member.orig_filename, member.file_size, opener


@contextlib.contextmanager
def rar_files(file, external=False):
    """libarchive supplies paths/types even when unrar must decode a legacy filter."""
    try:
        lib = ctypes.CDLL(ctypes.util.find_library('archive') or 'libarchive.so.13')
        ptr, integer, text = ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p

        def bind(name, result, *args):
            func = getattr(lib, name)
            func.restype, func.argtypes = result, args
            return func

        new = bind('archive_read_new', ptr)
        free = bind('archive_read_free', integer, ptr)
        formats = [bind('archive_read_support_format_' + name, integer, ptr) for name in ('rar', 'rar5')]
        open_fd = bind('archive_read_open_fd', integer, ptr, integer, ctypes.c_size_t)
        next_entry = bind('archive_read_next_header', integer, ptr, ctypes.POINTER(ptr))
        read = bind('archive_read_data', ctypes.c_ssize_t, ptr, ptr, ctypes.c_size_t)
        skip = bind('archive_read_data_skip', integer, ptr)
        errors = bind('archive_error_string', text, ptr)
        pathname = bind('archive_entry_pathname', text, ptr)
        size = bind('archive_entry_size', ctypes.c_int64, ptr)
        mode = bind('archive_entry_filetype', ctypes.c_uint, ptr)
        hardlink = bind('archive_entry_hardlink', text, ptr)
        symlink = bind('archive_entry_symlink', text, ptr)
        encrypted = bind('archive_entry_is_encrypted', integer, ptr)
    except (OSError, AttributeError) as exc:
        raise SourceError('RAR requires libarchive with RAR and RAR5 support') from exc

    archive = new()
    if not archive:
        raise MemoryError('could not allocate libarchive reader')

    def check(result):
        if result < 0:
            raise SourceError((errors(archive) or b'RAR read error').decode('utf-8', 'replace'))
        return result

    class Member(io.RawIOBase):
        def read(self, amount):
            buf = ctypes.create_string_buffer(amount)
            n = check(read(archive, buf, amount))
            return buf.raw[:n]

    def members():
        entry = ptr()
        while check(next_entry(archive, ctypes.byref(entry))) == 0:
            name = os.fsdecode(pathname(entry) or b'')
            regular = mode(entry) == stat.S_IFREG and not (hardlink(entry) or symlink(entry))
            if regular and encrypted(entry):
                raise SourceError('encrypted RAR member')
            if external:
                check(skip(archive))
                # No unrar masks, option or listfile syntax. The child only emits bytes;
                # it cannot write archive paths to disk. Invalid names remain skipped.
                exact = regular and bool(re.fullmatch(r'[a-zA-Z0-9_ .()/\\-]+', name)) and not name.startswith(('-', '@', '/'))
                yield name, size(entry), (lambda: unrar_member(file, name)) if exact else None
            else:
                yield name, size(entry), Member if regular else None

    try:
        for enable in formats:
            check(enable(archive))
        check(open_fd(archive, file.fileno(), 65536))
        yield members()
    finally:
        free(archive)


@contextlib.contextmanager
def unrar_member(file, name):
    fd = file.fileno()
    args = ['/usr/bin/unrar', 'p', '-cfg-', '-p-', '-c-', '-inul', '-@', '-ol-', '--', f'/proc/self/fd/{fd}', name]
    try:
        child = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, pass_fds=(fd,))
    except FileNotFoundError as exc:
        raise SourceError('legacy RAR compression requires /usr/bin/unrar') from exc

    class Member:
        def read(self, amount):
            if not select.select([child.stdout], [], [], 20)[0]:
                raise SourceError('unrar read timed out')
            return os.read(child.stdout.fileno(), amount)

    try:
        yield Member()
        if child.wait(timeout=5):
            raise SourceError('unrar could not decode selected member')
    except subprocess.TimeoutExpired as exc:
        raise SourceError('unrar did not exit') from exc
    finally:
        if child.poll() is None:
            child.kill()
            child.wait()
        child.stdout.close()


def copy_member(opener, dest, size):
    with opener() as src, dest.open('wb') as out:
        left = size
        while left:
            data = src.read(min(left, CHUNK))
            if not data:
                raise SourceError('truncated member')
            out.write(data)
            left -= len(data)
        if src.read(1):
            raise SourceError('member exceeded declared size')


def stage_source(members, scratch, label, archive):
    files = {}
    skipped = total = 0
    for i, (original, size, opener) in enumerate(members):
        if i >= MAX_ENTRIES:
            raise SourceError('too many source members')
        if size < 0:
            raise SourceError('unknown member size')
        if archive:
            # A solid RAR may decode even the members we do not package.
            total += size
            if total > MAX_SOURCE:
                raise SourceError('source expansion limit')
        name = clean_path(original)
        if name is None or opener is None:
            skipped += 1
            continue
        if not (map_path(name) or any(asset_path(name[pos:]) or detail_list(name[pos:])
                                      for pos in suffix_positions(name))):
            continue
        if not archive:
            total += size
        if size > MAX_FILE or total > MAX_SOURCE:
            raise SourceError('source size limit')
        if name in files:
            raise SourceError(f'ambiguous duplicate path {name!r}')
        dest = scratch / str(i)  # Never use a supplied member path on disk.
        copy_member(opener, dest, size)
        files[name] = (dest, size)
    if skipped:
        log(f'{label}: ignored {skipped} unsafe or non-file entries')
    return files


def suffix_positions(name):
    yield 0
    for match in re.finditer('/', name):
        yield match.end()


def bsp_lumps(head, size):
    if len(head) != 124 or head[:4] != b'\x1e\x00\x00\x00':
        raise SourceError('not a BSP30 map')
    lumps = list(struct.iter_unpack('<ii', head[4:]))
    if any(off < 0 or length < 0 or off + length > size or (length and off < 124)
           for off, length in lumps):
        raise SourceError('BSP lump out of bounds')
    return lumps


def bsp_info(path):
    with path.open('rb') as file:
        lumps = bsp_lumps(file.read(124), os.fstat(file.fileno()).st_size)
        eoff, elen = lumps[0]
        toff, tlen = lumps[2]
        if elen > 4 << 20 or tlen in (1, 2, 3):
            raise SourceError('invalid BSP entity or texture lump size')
        if tlen:
            file.seek(toff)
            n, = struct.unpack('<i', file.read(4))
            table = 4 + 4 * n
            if not 0 <= n <= 16384 or table > tlen:
                raise SourceError('invalid BSP texture table')
            if any(o != -1 and (o < table or o + 40 > tlen)
                   for o, in struct.iter_unpack('<i', file.read(4 * n))):
                raise SourceError('BSP texture header out of bounds')
        file.seek(eoff)
        entities = file.read(elen)
    info = pack.parse_bsp(path)
    if len(info['wads']) > 128 or len(info['refs']) > 16384:
        raise SourceError('too many BSP dependencies')
    return info, entities


def wad_entries(path, size):
    # The shared cutter trusts the WAD table; validate the read spans first.
    with open(path, 'rb') as file:
        head = file.read(12)
    if len(head) != 12 or head[:4] not in (b'WAD2', b'WAD3'):
        return None
    n, offset = struct.unpack('<ii', head[4:])
    if not 0 <= n <= 16384 or offset < 12 or offset + n * 32 > size:
        return None
    result = pack.wad_dir(path)
    if not result or len(result) != n or any(p < 12 or s < 0 or p + s > size for _, p, s, _ in result):
        return None
    return result


def stock_assets(stock_dirs):
    stock, wadcache = {}, {}
    for game, bit in pack.GAMES:
        if stock_dirs[game] is None:
            continue
        fd = os.open(stock_dirs[game], DIR_FLAGS)
        try:
            for original, size, opener in folder_files(fd):
                name = clean_path(original)
                if not opener or not name or not asset_path(name) or name in stock:
                    continue
                if name.endswith('.wad'):
                    with opener() as file:
                        entries = wad_entries(f'/proc/self/fd/{file.fileno()}', size)
                    wadcache['#' + name] = {n for n, _, _, _ in entries or ()}
                stock[name] = bit
        finally:
            os.close(fd)
    return stock, wadcache


def assets_by_root(files):
    roots = {}
    for name, value in files.items():
        if map_path(name):
            continue
        for pos in suffix_positions(name):
            relative = name[pos:]
            if asset_path(relative) or detail_list(relative):
                roots.setdefault(name[:pos], {})[relative] = value
            elif relative.startswith('sprites/sound/') and asset_path(relative[8:]):
                roots.setdefault(name[:pos], {}).setdefault(relative[8:], value)
    return roots


def map_assets(bsp_name, roots):
    prefix = bsp_name.rpartition('/')[0]
    if prefix == 'maps' or prefix.endswith('/maps'):
        prefix = prefix.rpartition('/')[0]
    prefix = prefix + '/' if prefix else ''
    arch = {}
    for pos in reversed(list(suffix_positions(prefix))):
        for name, value in roots.get(prefix[:pos], {}).items():
            arch.setdefault(name, value)
    return arch


def plan_detail(row, stem, arch):
    """P2231: the map's own detail list, cleaned to "<texture> <detail/image> <xscale> <yscale>" rows whose image the
    source supplies (packed as gfx/<image>.tga). Written beside the BSP as maps/<id>_detail.txt."""
    src = arch.get(f'maps/{stem}_detail.txt')
    if not src or src[1] > MAX_DETAIL_LIST:
        return
    rows = []
    for raw in Path(src[0]).read_bytes().decode('latin-1').splitlines():
        parts = raw.split('//', 1)[0].split()
        if len(parts) < 4 or len(rows) >= MAX_DETAIL:
            continue
        tex, image = parts[0], parts[1].replace('\\', '/').lower()
        image = image[:-4] if image.endswith('.tga') else image
        member = f'gfx/{image}.tga'
        try:
            scale = [float(v) for v in parts[2:4]]
        except ValueError:
            continue
        if (not image.startswith('detail/') or not DETAIL_IMAGE.fullmatch(image) or not asset_path(member)
                or member not in arch or len(tex) > 31
                or not (tex.isascii() and tex.isprintable()) or not all(0 < v <= 1000 for v in scale)):
            continue
        row['files'][member] = arch[member][0]
        rows.append(f'{tex} {image} {scale[0]:g} {scale[1]:g}')
    if rows:
        row['detail'] = ('\n'.join(rows) + '\n').encode('ascii')


def plan(name, bsp, arch, stock, stock_wads):
    info, entities = bsp_info(bsp)
    wadcache = {}
    for wad in info['wads']:
        if '#' + wad in stock_wads:
            wadcache['#' + wad] = stock_wads['#' + wad]
        elif wad in arch:
            lumps = wad_entries(*arch[wad])
            # Bound repeated/overlapping entries as well as the file size.
            if lumps and sum(s for _, _, s, _ in lumps) <= arch[wad][1]:
                wadcache[wad] = ('arch', arch[wad][0], {n for n, _, _, _ in lumps})
            else:
                wadcache[wad] = (None, None, None)
    row = pack.plan_map(name, bsp, arch, stock, wadcache)
    for _, game in info['refs']:
        if game:
            row['needs'] |= STOCK_BITS[game]
    if row['missing'].get('tex'):
        # A normal GoldSrc compiler leaves absolute WAD paths in worldspawn.
        for field in re.findall(rb'"wad"\s+"([^"\n]*)"', entities, re.IGNORECASE):
            for raw in field.decode('latin-1').lower().replace('\\', '/').split(';'):
                parts = raw.strip().split('/')
                if parts[-1] in stock or parts[-1] in arch:
                    continue
                bit = next((STOCK_BITS[p] for p in reversed(parts[:-1]) if p in STOCK_BITS),
                           STOCK_WADS.get(parts[-1], 0))
                row['needs'] |= bit
    return row


def digest(file):
    h = hashlib.sha256()
    for data in iter(lambda: file.read(CHUNK), b''):
        h.update(data)
    return h.hexdigest()


def map_id(name, bsp_sha):
    return f'localgs_{name[:28]}_{bsp_sha[:20]}_gs'


def write_package(dest, mid, name, row, arch):
    members = {f'maps/{mid}.bsp': row['bsp'], **row['files']}
    cuts = row['cut']
    generated = {f'maps/{mid}_detail.txt': row['detail']} if row.get('detail') else {}
    with zipfile.ZipFile(dest, 'w', zipfile.ZIP_STORED, allowZip64=False) as archive:
        for member in sorted(members.keys() | cuts.keys() | generated.keys()):
            if not qpath(member) or (member not in (f'maps/{mid}.bsp', f'maps/{mid}_detail.txt') and not asset_path(member)):
                raise SourceError(f'package refused unsafe member {member!r}')
            zi = zipfile.ZipInfo(member, pack.ZIP_TIME)
            zi.create_system = 3
            zi.external_attr = 0o644 << 16
            if member in generated:
                archive.writestr(zi, generated[member])
            elif member in cuts:
                archive.writestr(zi, pack.cut_wad(arch[member][0], cuts[member]))
            else:
                with open(members[member], 'rb') as src, archive.open(zi, 'w') as out:
                    for data in iter(lambda: src.read(CHUNK), b''):
                        out.write(data)
    with dest.open('rb') as file:
        result = Row(mid, name, row['kind'], dest.stat().st_size, digest(file), row['needs'], row['flags'])
    return Package(result, dest, len(row['files']) + sum(map(len, cuts.values())) + len(generated))


def prior_package(out, row):
    path = out / (row.id + '.pk3')
    bsp = f'maps/{row.id}.bsp'
    detail = f'maps/{row.id}_detail.txt'
    with open_regular(path) as file:
        if os.fstat(file.fileno()).st_size != row.size or digest(file) != row.sha:
            raise SourceError('previous package size or hash differs')
        with zip_directory(file) as archive:
            seen = set()
            assets = 0
            total = 0
            for member in archive.infolist():
                name = member.orig_filename
                total += member.file_size
                if (name in seen or not qpath(name) or (name not in (bsp, detail) and not asset_path(name))
                        or member.flag_bits & 1 or member.compress_type != zipfile.ZIP_STORED
                        or member.file_size > MAX_FILE
                        or total > MAX_SOURCE or stat.S_IFMT(member.external_attr >> 16) not in (0, stat.S_IFREG)):
                    raise SourceError('previous package has invalid members')
                seen.add(name)
                if name.endswith('.wad'):
                    with archive.open(member) as data:
                        head = data.read(12)
                    if len(head) != 12 or head[:4] not in (b'WAD2', b'WAD3'):
                        raise SourceError('invalid previous WAD')
                    n, offset = struct.unpack('<ii', head[4:])
                    if not 0 <= n <= 16384 or offset < 12 or offset + n * 32 > member.file_size:
                        raise SourceError('invalid previous WAD directory')
                    assets += n
                elif name != bsp:
                    assets += 1
            if bsp not in seen:
                raise SourceError('previous map member absent')
            with archive.open(bsp) as data:
                bsp_lumps(data.read(124), archive.getinfo(bsp).file_size)
                data.seek(0)
                bsp_sha = digest(data)
    if not bsp_sha.startswith(LOCAL_ID.fullmatch(row.id)[1]):
        raise SourceError('previous BSP digest does not match ID')
    return bsp_sha, Package(row, path, assets)


def read_catalog(out):
    try:
        with open_regular(out / 'catalog.txt') as file:
            data = file.read(MAX_CATALOG + 1)
    except FileNotFoundError:
        return {}, None
    if len(data) > MAX_CATALOG:
        raise SourceError('local catalog too large')
    lines = data.split(b'\n')
    if lines[0] != HEADER.encode('ascii'):
        raise SourceError('refusing to overwrite a catalog without the local header')
    previous = {}
    if len(lines) > MAX_ROWS + 2:
        raise SourceError('local catalog has too many rows')
    for i, line in enumerate(lines[1:], 2):
        if not line:
            continue
        try:
            tag, mid, name, kind, size, sha, needs, flags = line.decode('ascii').split(' ')
            row = Row(mid, name, kind, int(size), sha, int(needs), int(flags))
            if (tag != 'local' or len(mid) > 60 or not LOCAL_ID.fullmatch(mid) or not pack.NAME_OK.fullmatch(name)
                    or kind not in ('bhop', 'kz', 'other') or not 0 < row.size <= MAX_SOURCE + MAX_DIRECTORY
                    or not SHA256.fullmatch(sha) or not 0 <= row.needs <= 7 or not 0 <= row.flags <= 127):
                raise SourceError('invalid catalog row')
            key, package = prior_package(out, row)
            if mid not in previous.get(key, {}):
                previous.setdefault(key, {})[mid] = package
        except (OSError, ValueError, zipfile.BadZipFile, RuntimeError, EOFError) as exc:
            log(f'catalog line {i}: not retained ({exc})')
    return previous, data


def source_errors(exc):
    if isinstance(exc, OSError) and exc.errno in (errno.ENOSPC, errno.EDQUOT, errno.EROFS):
        raise exc


SOURCE_ERRORS = (ValueError, OSError, zipfile.BadZipFile, RuntimeError, EOFError,
                 struct.error, zlib.error)


class Scan:
    def __init__(self, out, scratch, prev, stock, stock_wads):
        self.out = out
        self.scratch = scratch
        self.prev = prev
        self.stock = stock
        self.stock_wads = stock_wads
        self.best = {}
        self.sources = self.maps = self.skipped = 0

    def source(self, parent, entry, label, extracted):
        self.sources += 1
        try:
            with tempfile.TemporaryDirectory(dir=self.scratch) as tmp:
                if extracted:
                    fd = os.open(entry.name, DIR_FLAGS, dir_fd=parent)
                    try:
                        files = stage_source(folder_files(fd), Path(tmp), label, False)
                    finally:
                        os.close(fd)
                else:
                    with open_regular(entry.name, parent) as file:
                        if os.fstat(file.fileno()).st_size > MAX_SOURCE:
                            raise SourceError('archive size limit')
                        if entry.name.lower().endswith('.zip'):
                            files = stage_source(zip_files(file), Path(tmp), label, True)
                        else:
                            try:
                                with rar_files(file) as members:
                                    files = stage_source(members, Path(tmp), label, True)
                            except SourceError as exc:
                                if 'Parsing filters is unsupported' not in str(exc):
                                    raise
                                file.seek(0)
                                log(f'{label}: trying unrar for legacy compression')
                                with rar_files(file, external=True) as members:
                                    files = stage_source(members, Path(tmp), label, True)
                roots = assets_by_root(files)
                found = False
                for rel, (bsp, _) in sorted(files.items()):
                    if map_path(rel):
                        found = True
                        self.map(rel, bsp, roots, label, extracted)
                if not found:
                    self.skipped += 1
                    log(f'{label}: skipped (no BSP30 candidates)')
        except SOURCE_ERRORS as exc:
            source_errors(exc)
            self.skipped += 1
            log(f'{label}: skipped ({exc})')

    def map(self, rel, bsp, roots, label, extracted):
        self.maps += 1
        try:
            stem = rel.rsplit('/', 1)[-1][:-4]
            name = re.sub(r'[^a-z0-9_-]+', '_', stem)[:60]
            if not name:
                raise SourceError('empty canonical map name')
            with bsp.open('rb') as file:
                bsp_sha = digest(file)
            known = self.prev.get(bsp_sha, {})
            former = min(known.values(), key=lambda p: (-p.assets, p.row.id), default=None)
            if former:
                name, mid = former.row.name, former.row.id
            else:
                mid = map_id(name, bsp_sha)
            arch = map_assets(rel, roots)
            row = plan(name, bsp, arch, self.stock, self.stock_wads)
            plan_detail(row, stem, arch)
            assets = len(row['files']) + sum(map(len, row['cut'].values())) + bool(row.get('detail'))
            rank = (assets, extracted)
            best = self.best.get(bsp_sha)
            if ((former and assets < former.assets) or (best and rank <= best[0])):
                log(f'{label}: {rel!r}: duplicate, keeping more complete/preferred package')
                return
            with tempfile.NamedTemporaryFile(dir=self.scratch, delete=False) as file:
                temp = Path(file.name)
            try:
                package = write_package(temp, mid, name, row, arch)
            except BaseException:
                temp.unlink()
                raise
            if former and former.row.sha == package.row.sha:
                temp.unlink()
                package = package._replace(path=former.path)
            if best and best[1].path.parent == self.scratch:
                best[1].path.unlink()
            self.best[bsp_sha] = (rank, package, label)
            log(f'{label}: {rel!r}: {mid}, {assets} assets, needs {row["needs"]}, flags {row["flags"]}')
        except SOURCE_ERRORS as exc:
            source_errors(exc)
            self.skipped += 1
            log(f'{label}: {rel!r}: skipped ({exc})')

    def publish(self, old_bytes):
        rows = {mid: p.row for aliases in self.prev.values() for mid, p in aliases.items()}
        updated = 0
        for bsp_sha, (_, package, label) in sorted(self.best.items(), key=lambda item: item[1][1].row.id):
            row = package.row
            if row.id not in rows and len(rows) >= MAX_ROWS:
                self.skipped += 1
                log(f'{label}: {row.id}: catalog has reached {MAX_ROWS} entries')
                continue
            dest = self.out / (row.id + '.pk3')
            previous = self.prev.get(bsp_sha, {}).get(row.id)
            if os.path.lexists(dest):
                if previous is None:
                    try:
                        # Recover an interrupted publish of these exact bytes, never overwrite an orphan.
                        with open_regular(dest) as file:
                            same = os.fstat(file.fileno()).st_size == row.size and digest(file) == row.sha
                    except (OSError, SourceError):
                        same = False
                    if not same:
                        self.skipped += 1
                        log(f'{label}: {row.id}: destination occupied; left untouched')
                        continue
                elif previous.row.sha != row.sha:
                    with open_regular(dest) as file:
                        if digest(file) != previous.row.sha:
                            raise SourceError(f'{row.id}: destination changed during scan')
                    os.replace(package.path, dest)
            elif package.path == dest:
                raise SourceError(f'{row.id}: destination disappeared during scan')
            else:
                # Hard-link into an empty name so a competing creation cannot be overwritten.
                os.link(package.path, dest)
            updated += rows.get(row.id) != row
            rows[row.id] = row
        data = (HEADER + '\n' + ''.join(rows[mid].line() for mid in sorted(rows))).encode('ascii')
        if len(data) > MAX_CATALOG:
            raise SourceError('new catalog exceeds size limit')
        if data != old_bytes:
            catalog = self.scratch / 'catalog.txt'
            catalog.write_bytes(data)
            os.replace(catalog, self.out / catalog.name)
        log(f'GoldSrc local scan: {self.sources} sources, {self.maps} BSP candidates, '
            f'{len(rows)} listed ({updated} new/updated), {self.skipped} skipped')


def scan(root, stock_dirs, inputs=None):
    root_fd = os.open(root, DIR_FLAGS)
    input_fd = root_fd
    try:
        if inputs is not None:
            input_fd = os.open(inputs, DIR_FLAGS)
        try:
            os.mkdir('imported', dir_fd=root_fd)
        except FileExistsError:
            pass
        out_fd = os.open('imported', DIR_FLAGS, dir_fd=root_fd)
        try:
            try:
                fcntl.flock(out_fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError as exc:
                raise SourceError('another import is already running') from exc
            # Anchor all writes to the opened directory, not a re-resolved user path.
            out = Path(f'/proc/self/fd/{out_fd}')
            previous, old_bytes = read_catalog(out)
            stock, wadcache = stock_assets(stock_dirs)
            with tempfile.TemporaryDirectory(prefix='.gsrcimport-', dir=out) as tmp:
                subject = Scan(out, Path(tmp), previous, stock, wadcache)
                for entry in entries(input_fd):
                    if entry.name.lower() not in RESERVED and not entry.name.startswith('.') and clean_path(entry.name):
                        if entry.is_symlink():
                            subject.skipped += 1
                            log(f'{entry.name!r}: skipped (symlink)')
                        elif entry.is_dir(follow_symlinks=False):
                            subject.source(input_fd, entry, repr(entry.name), True)
                try:
                    zip_fd = os.open('zipfiles', DIR_FLAGS, dir_fd=input_fd)
                except FileNotFoundError:
                    zip_fd = None
                except OSError as exc:
                    zip_fd = None
                    log(f'zipfiles: skipped ({exc})')
                if zip_fd is not None:
                    try:
                        for entry in entries(zip_fd):
                            if entry.name.lower().endswith(('.zip', '.rar')):
                                subject.source(zip_fd, entry, repr('zipfiles/' + entry.name), False)
                    finally:
                        os.close(zip_fd)
                subject.publish(old_bytes)
        finally:
            os.close(out_fd)
    finally:
        if input_fd != root_fd:
            os.close(input_fd)
        os.close(root_fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path, help='absolute GoldSrc input and output directory')
    parser.add_argument('--inputs', type=Path, help='optional separate read-only GoldSrc source directory')
    parser.add_argument('--status-fd', type=int, help=argparse.SUPPRESS)
    for game, _ in pack.GAMES:
        parser.add_argument('--stock-' + game, type=Path, help='resolved ' + game + ' gamedir')
    args = parser.parse_args()
    stock_dirs = {game: getattr(args, 'stock_' + game) for game, _ in pack.GAMES}
    if any(not p.is_absolute() for p in (args.directory, args.inputs, *stock_dirs.values()) if p is not None):
        parser.error('absolute directory paths required')
    if args.status_fd is not None:
        os.set_inheritable(args.status_fd, False)
    try:
        args.directory.mkdir(parents=True, exist_ok=True)
        scan(args.directory, stock_dirs, args.inputs)
    except (OSError, SourceError) as exc:
        log(f'GoldSrc local scan failed: {exc}')
        return 1
    else:
        if args.status_fd is not None:
            # The game may have quit while the import was running.
            with contextlib.suppress(BrokenPipeError):
                os.write(args.status_fd, b'1')
        return 0


if __name__ == '__main__':
    sys.exit(main())
