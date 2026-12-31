#!/usr/bin/env python3
"""Public-site copy/structure checks. --revision checks a Git predecessor control."""
import argparse
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
REVISION = None
HOME = "src/release/page.template.html"
ANTI = "src/release/site/anticheat.html"
ZONING = "src/release/site/zoning.html"


class Content(HTMLParser):
    def __init__(self, doc):
        super().__init__(convert_charrefs=True)
        self.in_main = False
        self.text = []
        self.in_pre = False
        self.commands = []
        self.sections = 0
        self.attrs = []
        self.feed(doc)

    def handle_starttag(self, tag, attrs):
        self.attrs.append((tag, dict(attrs)))
        if tag == "main":
            self.in_main = True
        if tag == "pre":
            self.in_pre = True
            self.commands.append("")
        if tag == "section" and self.in_main:
            self.sections += 1

    def handle_endtag(self, tag):
        if tag == "pre":
            self.in_pre = False
        if tag == "main":
            self.in_main = False

    def handle_data(self, data):
        if self.in_pre:
            self.commands[-1] += data   # a command to copy, not page copy
        elif self.in_main:
            self.text.append(data)

    @property
    def words(self):
        return " ".join(" ".join(self.text).split())


def source(path):
    if REVISION:
        return subprocess.check_output(["git", "show", f"{REVISION}:{path}"], cwd=ROOT).decode("utf-8")
    return (ROOT / path).read_text(encoding="utf-8")


class CopyTests(unittest.TestCase):
    def test_parser_control(self):
        page = Content("<header>ignore</header><main><section>Keep &amp; read</section></main><footer>ignore</footer>")
        self.assertEqual(page.words, "Keep & read")
        self.assertEqual(page.sections, 1)

    def test_home_is_compact(self):
        doc = source(HOME)
        page = Content(doc)
        self.assertEqual(page.sections, 1)
        # 114 since P2703's FSR 4 note; the Linux terminal lines add 23.
        self.assertLessEqual(len(page.words.split()), 140)
        self.assertIn(('body', {'class': 'landing'}), page.attrs)
        for old_layout in ('class="bento"', 'class="stats"', 'class="band"', '<details', 'class="split"'):
            self.assertNotIn(old_layout, doc)

    def test_anti_is_compact(self):
        page = Content(source(ANTI))
        self.assertLessEqual(page.sections, 4)
        self.assertLessEqual(len(page.words.split()), 290)

    def test_no_retired_slogans(self):
        for path in (HOME, ANTI):
            doc = source(path)
            for slogan in ("Surf, rebuilt", "Every run leaves a line", "Everything a run needs",
                           "Nothing it doesn", "Fair by design", "doesn&rsquo;t just trust",
                           "It checks the run that set it", "record a player can trust",
                           "A public record. A private playbook", "One tier. One level"):
                with self.subTest(path=path, slogan=slogan):
                    self.assertNotIn(slogan, doc)

    def test_zoning_page(self):
        doc = source(ZONING)
        self.assertIn('zoning.js', doc)
        self.assertIn('aria-current="page">Zoning', doc)
        for path in (HOME, ANTI):
            with self.subTest(path=path):
                self.assertIn('href="zoning.html"', source(path))

    def test_verification_facts_and_limits(self):
        words = Content(source(ANTI)).words
        for fact in ("movement inputs", "view angles", "position and velocity", "map build",
                     "timing zones", "physics settings", "re-simulates", "finish time",
                     "Verified badge", "developer approval", "before they have this badge",
                     "signs of automation", "input assistance", "Community", "Momentum Mod", "KSF"):
            with self.subTest(fact=fact):
                self.assertIn(fact, words)
        self.assertNotIn("checked before it counts", words)

    def test_anti_example_matches_public_recording(self):
        # A different homepage run must not silently retire the example or its claim.
        page = source(ANTI)
        self.assertNotIn('shot-rise.webp', page)
        self.assertIn('Path from above', page)
        self.assertIn('hero-run.json', page)
        run = json.loads(source('src/release/site/hero-run.json'))
        self.assertEqual((run['map'], run['name'], run['rid']), ('surf_utopia', 'Proto', 62))
        self.assertIn('board/#m=' + run['map'], page)
        a, b = run['t'].index(45.6), run['t'].index(48)
        start, end = run['t'].index(45), run['t'].index(51)
        self.assertLess(start, a)
        self.assertGreater(end, b)
        # Both views advance by one recorded sample per slider step.
        for key in ('x', 'y', 'z', 's'):
            self.assertEqual(len(run[key]), len(run['t']))
        for i in range(start, end + 1):
            self.assertAlmostEqual(run['t'][i], 45 + 6 * (i - start) / (end - start))
        gain = run['z'][b] - run['z'][a]
        loss = round(100 * (1 - run['s'][b] / run['s'][a]))
        self.assertIn(f'{gain:,} units', page)
        self.assertIn(f'{loss}%', page)

    def test_linux_terminal_command(self):
        # A browser saves the launcher without its execute bit and it needs a terminal, so the page gives the command.
        page = Content(source(HOME))
        run = 'chmod +x WOS-Launcher && ./WOS-Launcher'
        self.assertEqual(page.commands, ['mkdir -p ~/WorldofSurf && cd ~/WorldofSurf && '
                                         'curl -fLo WOS-Launcher @@LINUX_LAUNCHER_URL@@ && ' + run])
        self.assertIn(run, page.words)      # for the button's download
        outside = re.sub(r'<!--LINUX-BEGIN-->.*?<!--LINUX-END-->', '', source(HOME), flags=re.S)
        self.assertNotIn('chmod', outside)
        ids = [a.get('id') for tag, a in page.attrs if tag == 'pre']
        copies = [a['data-copy'] for tag, a in page.attrs if tag == 'button' and 'data-copy' in a]
        self.assertEqual(copies, ids)       # site.js copies the text of the element named here

    def test_direct_platform_downloads_and_receipt(self):
        doc = source(HOME)
        page = Content(doc)
        # P2686: the release's launcher is the one download button per platform again (P852). The launchers before
        # 0.1.11 stay linked under a name the game never replaces.
        self.assertIn('Old launcher:', page.words)
        old = {a['href']: a for tag, a in page.attrs if tag == 'a' and '/ftesurf/launcher/' in a.get('href', '')}
        self.assertEqual({href.rsplit('/', 1)[1]: a['download'] for href, a in old.items()},
                         {'WOS-Launcher-old-0.1.6.exe': 'WOS-Launcher-old.exe',
                          'WOS-Launcher-old-0.1.7-linux-x86_64': 'WOS-Launcher-old'})
        for a in old.values():
            self.assertRegex(a['title'], r'SHA-256: [0-9a-f]{64}$')
            self.assertNotIn('btn', a.get('class', '').split())
        for platform, ext in (('', '.exe'), ('LINUX_', '')):
            with self.subTest(platform=platform or 'WINDOWS'):
                buttons = [attrs for tag, attrs in page.attrs
                           if tag == 'a' and attrs.get('href') == f'@@{platform}LAUNCHER_URL@@']
                self.assertEqual(len(buttons), 1)
                self.assertEqual(buttons[0]['download'], 'WOS-Launcher' + ext)
                self.assertIn(f'@@{platform}LAUNCHER_SHA256@@', buttons[0]['title'])
                self.assertIn('btn', buttons[0].get('class', '').split())
                full = [attrs for tag, attrs in page.attrs
                        if tag == 'a' and attrs.get('href') == f'@@{platform}URL@@']
                self.assertEqual(len(full), 1)
                self.assertEqual(full[0]['download'], f'@@{platform}FILENAME@@')
                self.assertIn(f'@@{platform}SHA256@@', full[0]['title'])
                self.assertIn(f'@@{platform}SIZE_BYTES@@', full[0]['title'])
                self.assertNotIn('btn', full[0].get('class', '').split())
        for value in ('id="download"', 'Full package', 'beta, unranked', 'href="version.json"',
                      'href="LICENSE.txt"', 'QuakeC build @@QCBUILD@@', 'patch @@ENGINEPATCH@@', 'href="zoning.html"'):
            with self.subTest(value=value):
                self.assertIn(value, doc)
        for value in ('ftesurf.bat', 'ftesurf.sh', 'Existing alpha installs', 'save as'):
            with self.subTest(gone=value):
                self.assertNotIn(value, doc)
        # P1176 (Lex, 2 Nov): no version line, tagline or install/requirements notes on the page;
        # the build details moved to the BETA badge's title. chmod is back since 27 Dec (Lex: a player could not
        # start the Linux launcher), in the LINUX block only: test_linux_terminal_command.
        for value in ('Free and open source', 'Surf and bhop with', 'Put it in its own folder',
                      'Requires Momentum Mod Playtest'):
            with self.subTest(removed=value):
                self.assertNotIn(value, page.words)
                self.assertNotIn(value, doc.split('</head>', 1)[1])
        beta = [attrs for tag, attrs in page.attrs if tag == 'span' and attrs.get('class') == 'beta']
        self.assertEqual(len(beta), 1)
        self.assertIn('@@VERSION@@', beta[0]['title'])
        self.assertIn('BETA', page.words.replace(' ', ''))
        outside = re.sub(r"<!--LINUX-BEGIN-->.*?<!--LINUX-END-->", "", doc, flags=re.S)
        self.assertEqual(set(re.findall(r"@@([A-Z0-9_]+)@@", outside)),
                         {"VERSION", "FILENAME", "URL", "SIZE_HUMAN", "SIZE_BYTES", "SHA256", "DATE", "QCBUILD",
                          "ENGINEPATCH", "LAUNCHER_URL", "LAUNCHER_SHA256"})
        self.assertEqual(set(re.findall(r"@@(LINUX_[A-Z0-9_]+)@@", doc)),
                         {"LINUX_URL", "LINUX_FILENAME", "LINUX_SIZE_HUMAN", "LINUX_SIZE_BYTES",
                          "LINUX_SHA256", "LINUX_GLIBC", "LINUX_ENGINE", "LINUX_LAUNCHER_URL",
                          "LINUX_LAUNCHER_SHA256"})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--revision")
    args, remaining = parser.parse_known_args()
    REVISION = args.revision
    unittest.main(argv=[__file__, *remaining])
