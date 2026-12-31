"""Embedded material names are byte references, not case-folded Unicode (P2557)."""
from io import BytesIO
import unittest
import zipfile

import mapdeps as m


class Archive:
    def __init__(self, entries):
        buf = BytesIO()
        with zipfile.ZipFile(buf, 'w') as z:
            for key, data in entries:
                z.writestr(key, data)
        # Python would mark these names UTF-8. Replace only test filename
        # bytes in both headers; the ASCII placeholders keep bit 11 clear.
        self.data = buf.getvalue().replace(b'/U!/', b'/U\xdc/').replace(b'/u?/', b'/u\xfc/')

    def lump(self, index):
        assert index == m.LUMP_PAKFILE
        return self.data


class PackedMaterial(unittest.TestCase):
    def test_legacy_material_and_distinct_texture_spelling(self):
        vmt = b'LightmappedGeneric { "$basetexture" "u\xfc/grid" }'
        pak = m.BspPak(Archive([('materials/U!/GRID.vmt', vmt), ('materials/u?/grid.vtf', b'paint')]))
        need, seen = {}, set()
        self.assertTrue(m.resolve_material(m.Resolver([pak], []), 'U\xdc/GRID', need, seen))
        self.assertEqual(need, {})
        self.assertEqual(seen, {'materials/u\xdc/grid.vmt', 'materials/u\xfc/grid.vtf'})
        self.assertEqual(pak.read('materials/u\xfc/grid.vtf'), b'paint')
        self.assertIsNone(pak.read('materials/u\xdc/grid.vtf'))  # no folding non-ASCII bytes
        self.assertIsNone(pak.read('materials/u\xfc/grid.vmt'))
        self.assertEqual(pak.read('materials/u\xe2\x96\x84/grid.vmt'), vmt)  # CP437 spelling still works

    def test_flagged_utf8_and_ascii_stay_exact(self):
        pak = m.BspPak(Archive([('materials/uÜ/grid.vmt', b'utf8'), ('materials/Test.vmt', b'ascii'),
                               ('models/U!/mesh.mdl', b'model'), ('materials/U!/notes.txt', b'notes')]))
        self.assertEqual(pak.read('materials/u\xc3\x9c/grid.vmt'), b'utf8')
        self.assertIsNone(pak.read('materials/u\xdc/grid.vmt'))
        self.assertEqual(pak.read('materials/test.vmt'), b'ascii')
        self.assertIsNone(pak.read('models/u\xdc/mesh.mdl'))
        self.assertIsNone(pak.read('materials/u\xdc/notes.txt'))

    def test_missing_texture_is_still_actionable(self):
        pak = m.BspPak(Archive([('materials/U!/grid.vmt', b'UnlitGeneric { "$basetexture" "u\xfc/grid" }')]))
        need = {}
        m.resolve_material(m.Resolver([pak], []), 'U\xdc/grid', need, set())
        self.assertEqual(need['-'], {'materials/u\xfc/grid.vtf'})


if __name__ == '__main__':
    unittest.main()
