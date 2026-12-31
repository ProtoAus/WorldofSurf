#!/usr/bin/env python3
"""The optional Quake payload must ship under the existing signed update policy."""

import hashlib
from pathlib import Path
import unittest

import shipguard
import updatefeed


ROOT = Path(__file__).resolve().parents[1]
GAME = {
    *(f"ftesurf/models/wos_quake/{name}.md5" for name in ("avatar", "crash", "gun", "axe", "rl_v_rock2", "rl_missile")),
    *(f"ftesurf/scripts/wos_quake/{name}.doll" for name in ("player", "gun", "axe")),
}
# Libraries built into the engine or the game code whose licence must ship beside it, by the text's SHA-256
NOTICES = {
    "notices/box3d.txt": "da5e31a26bf3cfd5ba5c96d6823e480128c81e76c107ef9d3ee5d94789184b90",
    "notices/engine.txt": "3e408dd7b6bdd66713c43e928422ceca400668454dc4140558e02cf1d75d2584",
    "notices/fsr3.txt": "82cf74fc23885107c7f69249ac3f1dac55898ff68320eb2c753984cae6b2d78a",
    "notices/sui.txt": "1ebef1702b4d01c7ef93aa2e2e443c16502ff5d495c5eaed38f0ac6e48e4218a",
}
RELEASE = (ROOT / "src/release/release.ps1").read_text(encoding="utf-8-sig")


class QuakePayloadTest(unittest.TestCase):
    def test_existing_paths_only(self):
        required = set(shipguard.ps_strings(shipguard.ps_array(RELEASE, "QuakePayload")))
        self.assertEqual(required, GAME | set(NOTICES))
        for path in required:
            self.assertTrue(updatefeed.managed(path), path)
        for path in ("fteplug_box3d_amd64.so", "fteplug_box3d_x64.dll", "ftesurf/progs/wos_quake/player.md5mesh"):
            self.assertFalse(updatefeed.managed(path), path)

    def test_authored_files_are_staged(self):
        explicit = set(shipguard.ps_strings(shipguard.ps_array(RELEASE, "ShipGameFiles")))
        self.assertEqual({p for p in explicit if "/wos_quake/" in p}, GAME)
        for name in ("quake_player.cfg", "ksfplayback.cfg"):
            self.assertNotIn("ftesurf/cfg/" + name, explicit)
            self.assertFalse(any(
                g["path"] == "ftesurf/cfg" and shipguard.win_filter(name, g.get("filter"))
                and not any(shipguard.win_filter(name, deny) for deny in g["deny"])
                for g in shipguard.ps_globs(shipguard.ps_array(RELEASE, "ShipGlobs"))
            ))
        for path in GAME:
            self.assertTrue((ROOT / path).is_file(), path)
        for notice, digest in NOTICES.items():
            self.assertEqual(hashlib.sha256((ROOT / "src/release" / notice).read_bytes()).hexdigest(), digest, notice)


if __name__ == "__main__":
    unittest.main()
