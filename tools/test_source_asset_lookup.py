#!/usr/bin/env python3
"""Offline regressions for the Source base mounts and explicit MDL material names."""
import struct
import tempfile
import unittest
from pathlib import Path

import mapdeps


def fixture_vpk(path, assets):
    """Make a VPK v1 with each named file in its directory index as preload data."""
    tree = bytearray(b"vmt\0materials/tile\0")
    for name, data in assets.items():
        tree.extend(name.encode("ascii") + b"\0")
        tree.extend(struct.pack("<IHHIIH", 0, len(data), 0x7fff, 0, 0, 0xffff))
        tree.extend(data)
    tree.extend(b"\0\0\0")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(struct.pack("<III", 0x55aa1234, 1, len(tree)) + tree)


def material_candidates(path_list, names):
    tex_offset = 224
    path_offset = tex_offset + 64 * len(names)
    blob = bytearray(path_offset + 4 * len(path_list))
    blob[:4] = b"IDST"
    struct.pack_into("<4I", blob, 204, len(names), tex_offset, len(path_list), path_offset)
    for i, name in enumerate(names):
        entry = tex_offset + i * 64
        struct.pack_into("<I", blob, entry, len(blob) - entry)
        blob.extend(name.encode("ascii") + b"\0")
    for i, path in enumerate(path_list):
        struct.pack_into("<I", blob, path_offset + 4 * i, len(blob))
        blob.extend(path.encode("ascii") + b"\0")
    return mapdeps.mdl_materials(blob, "models/fixture.mdl")


class SourceAssetLookup(unittest.TestCase):
    def test_rooted_model_name_is_last_not_first(self):
        self.assertEqual(material_candidates([r"models/butterfly//nature/", "models/fallback/"],
                                             [r"Materials\BUTTERFLY\bluegrass.VMT", "Alpha"]),
                         [["models/butterfly/nature/Materials/BUTTERFLY/bluegrass.VMT",
                           "models/fallback/Materials/BUTTERFLY/bluegrass.VMT", "BUTTERFLY/bluegrass.VMT"],
                          ["models/butterfly/nature/Alpha", "models/fallback/Alpha"]])

    def test_rooted_model_name_without_cdmaterials(self):
        self.assertEqual(material_candidates([], ["/materials//butterfly/smooth_l_25"]),
                         [["models/fixture/materials/butterfly/smooth_l_25", "butterfly/smooth_l_25"]])

    def test_source_base_order_and_standalone_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            common = Path(tmp)
            mount = common / "Momentum Mod Playtest/mount"
            fixture_vpk(mount / "hl2_dir.vpk", {"priority": b"hl2"})
            fixture_vpk(mount / "ep2_dir.vpk", {"priority": b"ep2", "episode": b"ep2"})
            fixture_vpk(mount / "ep1_dir.vpk", {"episode": b"ep1", "tilefloor010c": b"bundled"})
            fixture_vpk(mount / "cstrike_dir.vpk", {"placeholder": b"should never be indexed"})
            fixture_vpk(common / "Half-Life 2/episodic/ep1_pak_dir.vpk", {"tilefloor010c": b"installed"})
            (mount / "materials/tile").mkdir(parents=True)
            (mount / "materials/tile/loose.vmt").write_bytes(b"should never be indexed")

            pack = mapdeps.source_base_pack(mount, common)
            self.assertEqual(pack.read("materials/tile/priority.vmt"), b"hl2")
            self.assertEqual(pack.read("materials/tile/episode.vmt"), b"ep2")
            self.assertEqual(pack.read("materials/tile/tilefloor010c.vmt"), b"bundled")
            self.assertFalse(pack.has("materials/tile/placeholder.vmt"))
            self.assertFalse(pack.has("materials/tile/loose.vmt"))

            (mount / "ep1_dir.vpk").unlink()
            pack = mapdeps.source_base_pack(mount, common)
            self.assertEqual(pack.read("materials/tile/tilefloor010c.vmt"), b"installed")
            pack = mapdeps.source_base_pack(common / "does-not-exist", common)
            self.assertEqual(pack.read("materials/tile/tilefloor010c.vmt"), b"installed")


if __name__ == "__main__":
    unittest.main()
