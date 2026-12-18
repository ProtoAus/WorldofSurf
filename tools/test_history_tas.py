"""Source seam checks for watch-only owner history; no game or player data."""
from fnmatch import fnmatchcase
from pathlib import Path
import re
import unittest

SRC = Path(__file__).resolve().parents[1] / 'src'


def qc(path):
    return (SRC / (path + '.qc')).read_text(encoding='utf-8')


def body(source, name):
    return source.split(' ' + name + ' =\n{', 1)[1].split('\n};', 1)[0]


class HistoryTas(unittest.TestCase):
    def test_upload_and_rank_exclusion(self):
        scores = qc('client/cl_scores')
        tag, = re.findall(r'#define SB_LOBBY_TAS "([a-z]+)"', scores)
        path = body(scores, 'Archive_ClientPath')
        self.assertIn('!strcmp(substring(leaf, strlen(leaf) - 8, 8), "_tas.rec")', path)
        self.assertIn('strcat(substring(leaf, 0, strlen(leaf) - 7), SB_LOBBY_TAS, ".rec")', path)
        self.assertIn('strcmp(FS_NameTag(leaf), SB_LOBBY_TAS)', body(scores, 'Archive_ClientLeaf'))
        shared = body(qc('shared/sh_defs'), 'FS_TagFromName')
        self.assertNotIn('"' + tag + '"', shared)  # no shared upload, guide or rank tag
        self.assertIn('!= RT_TAS', body(qc('client/cl_tasupload'), 'TASUp_Add'))
        scan = body(qc('server/sv_tasautosurf'), 'SV_TASUpScan')
        best = body(qc('server/sv_timer'), 'SV_TASUpBest')
        self.assertIn('"*/*_tas.rec"', scan)
        self.assertIn('"data/runs/*/*/*_tas.rec"', scan)
        self.assertIn('"*_tas.rec"', best)
        for leaf in ('0000010_tas.rec', '0000010_peer_tas_tas.rec', '0000010_' + 'x'*164 + '_tas.rec'):
            local = leaf[:-7] + tag + '.rec'
            self.assertEqual(len(local), len(leaf))
            self.assertTrue(fnmatchcase(leaf, '*_tas.rec'))
            self.assertFalse(fnmatchcase(local, '*_tas.rec'))
            self.assertNotEqual(local[:-4] + '.view', leaf[:-4] + '.view')

    def test_auto_manual_and_duplicate_probe_agree(self):
        scores = qc('client/cl_scores')
        auto = body(qc('client/cl_history'), 'History_AutoFrame')
        self.assertNotIn('RT_TAS', auto)
        self.assertIn('if (!FS_HistoryLeaf(leaf)) continue;', auto)
        for probe in (auto, body(scores, 'Archive_ClientRows')):
            self.assertLess(probe.index('path = Archive_ClientPath(leaf);'), probe.index('fopen(path, FILE_READ)'))
        get = body(scores, 'Archive_ClientGetIn')
        self.assertLess(get.index('Archive_ClientLeaf('), get.index('path = strzone(Archive_ClientPath('))
        self.assertLess(get.index('FS_WritePathStatus(strcat(path, ".part"))'), get.index('ar_path = path;'))

    def test_local_classification_precedes_header_and_clean_best(self):
        scores = qc('client/cl_scores')
        for name in ('Archive_ClientRows', 'Scores_IndexFrame'):
            row = body(scores, name)
            self.assertLess(row.index('SB_TAG_LOBBY_TAS'), row.index('Scores_IndexAppend('))
        classify = body(scores, 'Scores_Clean')
        self.assertLess(classify.index('== SB_TAG_LOBBY_TAS) return RC_TAS;'), classify.index('FS_RunClass('))
        index = body(scores, 'Scores_IndexAppend')
        self.assertIn('if (c == RC_TAS) filter = SB_F_TAS;', index)
        self.assertIn('i == SB_F_ALL || i == filter', index)
        self.assertIn('if (c == RC_CLEAN &&', index)


if __name__ == '__main__':
    unittest.main()
