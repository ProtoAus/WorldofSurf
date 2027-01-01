"""surfd/tasupd.py: Steam sign-in, the upload refusals, the physics verdicts, the board and the owner CLI.

Needs Flask (2.2.2 on the Pi). Steam is a fake `http`; the run is tools/test_tasplaus.py's simulator.
"""
import contextlib
import inspect
import io
import json
import math
import os
from pathlib import Path
import re
import sqlite3
import sys
import tempfile
import time
import unittest
import urllib.parse
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import test_tasplaus as fx
sys.path.insert(0, str(Path(__file__).resolve().parent))
import steam
import tasupd as svc
svc.REVIEW_DEFAULT = True   # these tests pin the review flow; P1716's publish-at-once ones pass review=False

ALICE, BOB, BANNED, STRANGER = '76561198000000001', '76561198000000002', '76561198000000003', '76561198000000004'
BASE = 'http://localhost/tasup'


class Clock:
    def __init__(self): self.t = float(int(time.time()))
    def __call__(self): return self.t


def rec(rows=None, fin=None, extra='', mapname='synth'):
    if rows is None: rows, fin = fx.simulate()
    return fx.text(rows, fin, extra=extra).replace('map synth', 'map ' + mapname).encode()


def edited_speed():
    rows, fin = fx.simulate()
    rows = [(t, list(o), list(v)) for t, o, v in rows]
    i0 = next(i for i, r in enumerate(rows) if r[0] >= 0.3)
    for j in range(i0, len(rows)):
        rows[j][2][0] *= 1.05; rows[j][2][1] *= 1.05
    for j in range(i0 + 1, len(rows)):
        dt = rows[j][0] - rows[j - 1][0]
        for c in range(3): rows[j][1][c] = rows[j - 1][1][c] + (rows[j - 1][2][c] + rows[j][2][c]) * 0.5 * dt
    return rec(rows, fin)


XE = fx.ZONES['tracks']['main']['zones']['end']['regions'][0]['points'][0][0]


def variant(vw=2.0, cap=250.0):
    """fx.simulate with another strafe (v.w = vw: less gain a tick as vw grows) and prestrafe cap;
    finishes where it enters the end box. Each (vw, cap) is a different motion."""
    R = fx.RATE
    o, v, rows, t, tick, jumped, fin = [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [], -0.6, 0, False, None
    while fin is None or tick < fin + 40 + 60:
        rows.append((t, list(o), list(v)))
        if fin is None and t >= 0 and o[0] >= XE:
            fin = round(t / R)
        vo, h = list(v), math.hypot(v[0], v[1])
        if not jumped and t >= -0.105:
            v[2], jumped = 289.99, True
        elif not jumped:
            v[0], v[1] = min(cap, max(0.0, h - max(h, 100.0) * 4.0 * R) + 18.0), 0.0
        else:
            side = 1 if tick % 40 < 20 else -1
            ang = math.atan2(v[1], v[0]) + side * math.acos(vw / max(h, vw))
            wx, wy = math.cos(ang), math.sin(ang)
            add = 30.0 - (v[0] * wx + v[1] * wy)
            v[0] += add * wx; v[1] += add * wy; v[2] -= 800.0 * R
        for i in range(3):
            o[i] += (vo[i] + v[i]) * 0.5 * R if jumped else v[i] * R
        t = round(t + R, 6); tick += 1
    return rows, fin


SURFD_RUNS = ('CREATE TABLE runs (map TEXT NOT NULL, track INTEGER NOT NULL, leg INTEGER NOT NULL, tier TEXT NOT NULL,'
              ' style TEXT NOT NULL, player TEXT NOT NULL, name TEXT NOT NULL, ticks INTEGER NOT NULL, tickrate REAL NOT NULL,'
              ' millis INTEGER NOT NULL, flags INTEGER NOT NULL, node TEXT NOT NULL, runid TEXT NOT NULL,'
              ' submitted INTEGER NOT NULL, PRIMARY KEY (map, track, leg, tier, style, player))')


class Service(unittest.TestCase):
    def record(self, db, mapname, track, millis, leg=0, style='clean', player='p'):
        db.execute("INSERT INTO runs VALUES (?, ?, ?, 'ranked', ?, ?, 'n', ?, 0.015, ?, 0, 'node', 'r', 1)",
                   (mapname, track, leg, style, player, round(millis / 15), millis))

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(); d = Path(self.tmp.name)
        self.store = d / 'state' / 'tasup.sqlite3'
        svc.initialize(self.store)
        self.accounts = d / 'surfd.db'
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute("CREATE TABLE accounts (steamid TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', avatar TEXT NOT NULL"
                       " DEFAULT '', seen_at INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, banned_at INTEGER NOT NULL"
                       " DEFAULT 0, ban_note TEXT NOT NULL DEFAULT '')")
            db.executemany('INSERT INTO accounts (steamid, name, created_at, banned_at) VALUES (?, ?, 1, ?)',
                           [(ALICE, 'Alice <b>', 0), (BOB, 'Bob', 0), (BANNED, 'Mallory', 5)])
            db.execute(SURFD_RUNS)
            # synth's record: 0.5 s, under every simulated run (fin ~1.2 s), so they are not new records.
            self.record(db, 'synth', 0, 500)
        zdir = d / 'zones'; zdir.mkdir()
        (zdir / 'synth.json').write_text(json.dumps(fx.ZONES))
        self.zdirs = [str(d / 'nozones'), str(zdir)]
        self.steam_says = b'ns:http://specs.openid.net/auth/2.0\nis_valid:true\n'
        self.steam_calls = []
        self.clock = Clock()
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock)
        self.nonce = 0

    def tearDown(self): self.tmp.cleanup()

    def fake_http(self, url, data=None, timeout=None):
        self.steam_calls.append((url, data))
        if isinstance(self.steam_says, Exception): raise self.steam_says
        return self.steam_says

    def assertion(self, sid, return_to, **over):
        self.nonce += 1
        a = {'openid.ns': steam.NS, 'openid.mode': 'id_res', 'openid.op_endpoint': steam.OPENID,
             'openid.claimed_id': 'https://steamcommunity.com/openid/id/' + sid,
             'openid.identity': 'https://steamcommunity.com/openid/id/' + sid, 'openid.return_to': return_to,
             'openid.response_nonce': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(self.clock.t)) + 'n%d' % self.nonce,
             'openid.assoc_handle': '1234567890', 'openid.sig': 'c2lnbmF0dXJl',
             'openid.signed': 'signed,op_endpoint,claimed_id,identity,return_to,response_nonce,assoc_handle'}
        a.update(over)
        return a

    def sign_in(self, sid, client=None, **over):
        """The whole Steam round trip; returns (client, the return reply)."""
        c = client or self.app.test_client()
        r = c.get('/tasup/steam')
        self.assertEqual(r.status_code, 302)
        q = urllib.parse.parse_qs(urllib.parse.urlsplit(r.headers['Location']).query)
        return_to = q['openid.return_to'][0]
        self.assertEqual(q['openid.realm'][0], 'http://localhost')
        args = self.assertion(sid, return_to, **over)
        self.last_args = args
        back = c.get(urllib.parse.urlsplit(return_to).path + '?' + urllib.parse.urlsplit(return_to).query + '&'
                     + urllib.parse.urlencode(args))
        return c, back

    def csrf(self, c):
        page = c.get('/tasup/').get_data(as_text=True)
        m = re.search(r'name="csrf" value="([0-9a-f]{32})"', page)
        return m.group(1) if m else ''

    def upload(self, c, body, tool='bot v1', csrf=None, headers=None, json_reply=True):
        data = {'rec': (io.BytesIO(body), 'run.rec'), 'tool': tool, 'csrf': self.csrf(c) if csrf is None else csrf}
        h = dict(headers or {})
        if json_reply: h['Accept'] = 'application/json'
        return c.post('/tasup/upload', data=data, content_type='multipart/form-data', headers=h)

    def assertCopyHeld(self, r, rid):
        """Another player's motion is kept for the owner, never shown (review 4: held, not refused)."""
        j = r.get_json()
        self.assertEqual((r.status_code, j.get('state')), (200, 'held'), j)
        self.assertIn("the motion of run %d (another player's)" % rid, json.dumps(j['reasons']))

    def cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out): code = svc.main(['--store', str(self.store)] + list(args))
        return code, out.getvalue()

    # sign-in

    def test_sign_in_sets_a_session(self):
        c, back = self.sign_in(ALICE)
        self.assertEqual(back.status_code, 303, back.get_data(as_text=True))
        self.assertEqual(len(self.steam_calls), 1)
        self.assertIn(b'openid.mode=check_authentication', self.steam_calls[0][1])
        page = c.get('/tasup/').get_data(as_text=True)
        self.assertIn('Signed in as <b>Alice &lt;b&gt;</b>', page)
        self.assertIn('name="rec"', page)

    def test_unknown_account_must_link_first(self):
        c, back = self.sign_in(STRANGER)
        self.assertEqual(back.status_code, 403)
        self.assertIn('Link your Steam account first', back.get_data(as_text=True))
        self.assertNotIn('name="rec"', c.get('/tasup/').get_data(as_text=True))

    def test_banned_account_refused(self):
        c, back = self.sign_in(BANNED)
        self.assertEqual(back.status_code, 403)
        self.assertNotIn('name="rec"', c.get('/tasup/').get_data(as_text=True))

    def test_steam_says_no(self):
        self.steam_says = b'ns:http://specs.openid.net/auth/2.0\nis_valid:false\n'
        c, back = self.sign_in(ALICE)
        self.assertEqual(back.status_code, 400)
        self.assertNotIn('name="rec"', c.get('/tasup/').get_data(as_text=True))

    def test_steam_unreachable_is_not_a_refusal(self):
        self.steam_says = steam.Unavailable('down')
        _, back = self.sign_in(ALICE)
        self.assertEqual(back.status_code, 503)

    def test_replayed_assertion_refused(self):
        c, back = self.sign_in(ALICE)
        self.assertEqual(back.status_code, 303)
        nonce = self.last_args['openid.response_nonce']
        c2, back2 = self.sign_in(ALICE, **{'openid.response_nonce': nonce})
        self.assertEqual(back2.status_code, 400)
        self.assertEqual(len(self.steam_calls), 1)   # refused before asking Steam

    def test_sign_in_from_another_browser_refused(self):
        c = self.app.test_client()
        r = c.get('/tasup/steam')
        return_to = urllib.parse.parse_qs(urllib.parse.urlsplit(r.headers['Location']).query)['openid.return_to'][0]
        other = self.app.test_client()   # no state cookie
        back = other.get(urllib.parse.urlsplit(return_to).path + '?' + urllib.parse.urlsplit(return_to).query + '&'
                         + urllib.parse.urlencode(self.assertion(ALICE, return_to)))
        self.assertEqual(back.status_code, 400)
        self.assertEqual(self.steam_calls, [])

    def test_repeated_openid_field_refused(self):
        c = self.app.test_client()
        r = c.get('/tasup/steam')
        return_to = urllib.parse.parse_qs(urllib.parse.urlsplit(r.headers['Location']).query)['openid.return_to'][0]
        q = urllib.parse.urlencode(self.assertion(ALICE, return_to)) + '&openid.claimed_id=' + urllib.parse.quote(
            'https://steamcommunity.com/openid/id/' + BOB)
        back = c.get(urllib.parse.urlsplit(return_to).path + '?' + urllib.parse.urlsplit(return_to).query + '&' + q)
        self.assertEqual(back.status_code, 400)
        self.assertEqual(self.steam_calls, [])

    def test_assertion_for_another_return_to_refused(self):
        _, back = self.sign_in(ALICE, **{'openid.return_to': BASE + '/steam/return?s=' + 'a' * 32})
        self.assertEqual(back.status_code, 400)

    def test_forged_session_cookie_ignored(self):
        c = self.app.test_client()
        t = int(self.clock.t)
        self.set_cookie(c, 'ftup', '%s.0.%d.%d.%s.%s' % (ALICE, t, t, 'a' * 32, '0' * 32))   # P1806's format, a made-up MAC
        self.assertNotIn('name="rec"', c.get('/tasup/').get_data(as_text=True))
        self.assertEqual(self.upload(c, rec(), csrf='0' * 32).status_code, 401)

    def test_session_expires(self):
        c, _ = self.sign_in(ALICE)
        self.clock.t += svc.SESSION_TTL + 1
        self.assertEqual(self.upload(c, rec(), csrf='x').status_code, 401)

    def signed_in(self, c):
        return 'Signed in as' in c.get('/tasup/').get_data(as_text=True)

    def test_session_lasts_thirty_days(self):   # P1806
        c, back = self.sign_in(ALICE)
        self.assertIn('Max-Age=%d' % (30 * 86400), back.headers['Set-Cookie'])
        self.clock.t += svc.SESSION_TTL - 60
        self.assertEqual(self.upload(c, rec(), csrf='x').status_code, 403)   # still signed in: only the form is wrong

    def page_csrf(self, page):
        m = re.search(r'name="csrf" value="([0-9a-f]{32})"', page.get_data(as_text=True))
        return m.group(1) if m else ''

    def test_a_page_renews_the_session(self):
        c, _ = self.sign_in(ALICE)
        first = c.get('/tasup/')
        self.assertNotIn('Set-Cookie', first.headers)                       # a fresh cookie is not re-sent
        token = self.page_csrf(first)
        self.clock.t += 2 * 86400
        r = self.upload(c, rec(), csrf=token)                               # a 2-day-old cookie posts; a POST never renews
        self.assertEqual((r.status_code, r.get_json().get('ok')), (200, 1), r.get_json())
        self.assertNotIn('Set-Cookie', r.headers)
        self.assertNotIn('Set-Cookie', c.get('/tasup/api/recent').headers)  # nor JSON
        self.assertNotIn('Set-Cookie', c.get('/tasup/run/999999').headers)  # nor an error page
        page = c.get('/tasup/')
        self.assertIn('ftup=', page.headers.get('Set-Cookie', ''))
        self.assertEqual(self.page_csrf(page), token)                       # an open tab's forms keep working
        self.clock.t += svc.SESSION_TTL - 86400                             # 31 days after signing in
        self.assertTrue(self.signed_in(c))
        self.clock.t += svc.SESSION_TTL + 1
        self.assertFalse(self.signed_in(c))

    def test_renewal_only_on_a_page(self):
        a, _ = self.sign_in(ALICE)
        b, _ = self.sign_in(BOB)
        held = self.upload(a, edited_speed()).get_json()['id']
        self.clock.t += 18 * 3600
        self.assertNotIn('Set-Cookie', a.get('/tasup/').headers)            # under a day old: kept as it is
        self.clock.t += 2 * 86400
        j = a.get('/tasup/api/run/%d' % held)                              # JSON that reads the session (a held run)
        self.assertEqual(j.status_code, 200)
        self.assertNotIn('Set-Cookie', j.headers)
        e = b.get('/tasup/run/%d' % held)                                  # an error page that reads it
        self.assertEqual(e.status_code, 404)
        self.assertNotIn('Set-Cookie', e.headers)
        r = self.upload(a, rec(), json_reply=False)                         # a POST page
        self.assertEqual(r.status_code, 303)
        self.assertNotIn('Set-Cookie', r.headers)

    def test_sign_in_again_after_ninety_days(self):
        c, _ = self.sign_in(ALICE)
        for _ in range(4):
            self.clock.t += 20 * 86400
            self.assertTrue(self.signed_in(c))                              # renewed at 20, 40, 60, 80 days
        self.clock.t += 10 * 86400
        self.assertFalse(self.signed_in(c))                                 # 90 days after the Steam sign-in

    def test_no_renewal_once_banned(self):
        c, _ = self.sign_in(ALICE)
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ALICE,))
        self.clock.t += 2 * 86400
        self.assertNotIn('Set-Cookie', c.get('/tasup/').headers)

    def set_cookie(self, c, name, value):
        if 'server_name' in inspect.signature(c.set_cookie).parameters:
            c.set_cookie('localhost', name, value)               # Werkzeug 2.2 (the Pi)
        else:
            c.set_cookie(name, value)                            # 2.3+

    def test_a_malformed_cookie_is_signed_out_not_an_error(self):
        c, back = self.sign_in(ALICE)
        good = re.search(r'ftup=([^;]+)', back.headers['Set-Cookie']).group(1)
        for bad in (good[:-1] + '\u00e9', '\u00b9' * 17 + good[17:], good.replace('.', '..', 1), good + '.0', 'x'):
            self.set_cookie(c, 'ftup', bad)
            r = c.get('/tasup/')
            self.assertEqual(r.status_code, 200, repr(bad))
            self.assertNotIn('Signed in as', r.get_data(as_text=True))

    def test_each_sign_in_has_its_own_form_token(self):
        c1, _ = self.sign_in(ALICE)
        old = self.page_csrf(c1.get('/tasup/'))
        self.assertEqual(c1.post('/tasup/signout', data={'csrf': old}).status_code, 303)
        self.clock.t += 61
        c2, _ = self.sign_in(ALICE)
        new = self.page_csrf(c2.get('/tasup/'))
        self.assertNotEqual(old, new)
        self.assertEqual(self.upload(c2, rec(), csrf=old).status_code, 403)   # a page from before Sign out is refused
        self.assertEqual(self.upload(c2, rec(), csrf=new).status_code, 200)

    def test_no_renewal_once_unlinked(self):
        c, _ = self.sign_in(ALICE)
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute('DELETE FROM accounts WHERE steamid = ?', (ALICE,))
        self.clock.t += 2 * 86400
        self.assertNotIn('Set-Cookie', c.get('/tasup/').headers)

    def test_the_cookie_lasts_no_longer_than_the_cap(self):
        c, _ = self.sign_in(ALICE)
        for _ in range(4):
            self.clock.t += 20 * 86400
            r = c.get('/tasup/')
        self.assertIn('Max-Age=%d' % (10 * 86400), r.headers.get('Set-Cookie', ''))   # 90 - 80 days left

    def test_sign_out_from_a_stale_tab(self):
        c, _ = self.sign_in(ALICE)
        token = self.page_csrf(c.get('/tasup/'))
        self.clock.t += 2 * 86400
        self.assertIn('ftup=', c.get('/tasup/').headers.get('Set-Cookie', ''))   # another tab renewed
        self.assertEqual(c.post('/tasup/signout', data={'csrf': token}).status_code, 303)
        self.assertFalse(self.signed_in(c))

    def test_sign_out_ends_every_browser(self):
        c1, _ = self.sign_in(ALICE)
        c2, _ = self.sign_in(ALICE)
        c3, _ = self.sign_in(BOB)
        r = c1.post('/tasup/signout', data={'csrf': self.csrf(c1)})         # the same second as c2's cookie
        self.assertEqual(r.status_code, 303)
        self.assertFalse(self.signed_in(c1))
        self.assertFalse(self.signed_in(c2))
        self.assertEqual(self.upload(c2, rec(), csrf='x').status_code, 401)
        self.assertTrue(self.signed_in(c3))
        self.clock.t += 61                                                  # PEER_STEAM: 3 confirmations a minute
        c4, _ = self.sign_in(ALICE)                                         # signing in again works
        self.assertTrue(self.signed_in(c4))

    # uploads

    def test_download_leaves_run_tags_out(self):
        """Lex, 7 Dec: run tags are admin-only. The download is recpublic's copy; the stored file stays as uploaded."""
        c, _ = self.sign_in(ALICE)
        tags = ('clock sampled\nflags 4195072\ninprof platform 14 0 0 0 -1\ninguard 1 8 1 1 2\nplat 1')
        body = rec(extra=tags).replace(b'begin\n', b'begin\nseed private\nin 1 2 3 4 5 6 7 8 9 10\n')
        body = body.replace(b'\nend ', b'\nprof platform\nplat 1\npad 1\noldgame 1\nclockend sampled\nend ')
        j = self.upload(c, body).get_json()
        self.assertEqual((j['ok'], j['state']), (1, 'shown'), j)
        anon = self.app.test_client()
        url = '/tasup/run/%d.rec' % j['id']
        with anon.get(url) as resp:
            got = resp.get_data()
            self.assertEqual(resp.content_length, len(got))
            tag = resp.headers['ETag']
        with anon.get(url, headers={'If-None-Match': tag}) as again:
            self.assertEqual((again.status_code, again.get_data()), (304, b''))
        words = {ln.split()[0] for ln in got.decode().splitlines() if ln.split()}
        self.assertEqual(words & {'plat', 'pad', 'oldgame', 'inprof', 'inguard', 'prof', 'clockend', 'seed', 'in'}, set())
        self.assertIn(b'\nclock counted\nflags 4194560\n', got)        # TAS|CHEAT kept, NOJOURNAL left out
        self.assertEqual(got, svc.recpublic.public_bytes(body, True))
        stored = list((self.store.parent / 'recs').rglob('*.rec'))
        self.assertEqual([p.read_bytes() for p in stored], [body])

    def test_download_keeps_bot_poses_with_placeholder_moves(self):
        c, _ = self.sign_in(ALICE)
        raw = b''.join(b' '.join(line.split()[:13]) + b' -\n'
                       if line[:1].isdigit() or line.startswith(b'-') else line
                       for line in rec().splitlines(True))
        uploaded = self.upload(c, raw).get_json()
        self.assertEqual(uploaded['state'], 'shown', uploaded)
        with self.app.test_client().get('/tasup/run/%d.rec' % uploaded['id']) as resp:
            self.assertEqual(resp.status_code, 200)
            display = resp.get_data()
        def poses(data):
            return [s.split() for s in data.splitlines() if s[:1].isdigit() or s.startswith(b'-')]
        self.assertEqual(len(poses(display)), len(fx.simulate()[0]))
        self.assertEqual([p[:7] for p in poses(display)], [p[:7] for p in poses(raw)])
        self.assertTrue(all(p[13] == b'0' for p in poses(display)))

    def test_download_accepts_extra_columns_without_publishing_them(self):
        c, _ = self.sign_in(ALICE)
        original = rec()
        raw = b''.join((b'begin ignored\n' if line == b'begin\n' else
                        b' '.join(line.split()[:14]) + b' 987\n' if line[:1].isdigit() or line.startswith(b'-') else line)
                       for line in original.splitlines(True))
        uploaded = self.upload(c, raw).get_json()
        self.assertEqual(uploaded['state'], 'shown', uploaded)
        with self.app.test_client().get('/tasup/run/%d.rec' % uploaded['id']) as resp:
            display = resp.get_data()
        poses = [line for line in display.splitlines() if line[:1].isdigit() or line.startswith(b'-')]
        self.assertEqual(len(poses), len(fx.simulate()[0]))
        self.assertTrue(all(len(row.split()) == 14 for row in poses))
        self.assertIn(b'moves keys\nbegin\n', display)

    def test_clean_run_is_shown(self):
        c, _ = self.sign_in(ALICE)
        body = rec()
        r = self.upload(c, body)
        j = r.get_json()
        self.assertEqual((r.status_code, j['ok'], j['verdict'], j['state']), (200, 1, 'PASS', 'shown'), j)
        board = self.app.test_client().get('/tasup/api/board?map=synth&track=0').get_json()
        self.assertEqual([x['id'] for x in board['runs']], [j['id']])
        self.assertEqual(board['runs'][0]['name'], 'Alice <b>')
        self.assertEqual(board['runs'][0]['tool'], 'bot v1')
        self.assertAlmostEqual(board['runs'][0]['time'], round(fx.simulate()[1] * 0.015, 3))
        anon = self.app.test_client()
        self.assertEqual(anon.get('/tasup/run/%d.rec' % j['id']).get_data(),
                         body.replace(b'begin\n', b'moves keys\nbegin\n'))
        page = anon.get('/tasup/board?map=synth&track=0').get_data(as_text=True)
        self.assertIn('Alice &lt;b&gt;', page)
        self.assertNotIn('Alice <b>', page)
        self.assertIn('physics checked', anon.get('/tasup/run/%d' % j['id']).get_data(as_text=True))
        self.assertEqual([x['id'] for x in anon.get('/tasup/api/recent').get_json()['runs']], [j['id']])

    def test_new_and_old_ahop_runs_are_two_lists(self):
        """P3045: a run of the new movement (number 27) and one of an older game are never ranked against each other."""
        c, _ = self.sign_in(ALICE)
        new = self.upload(c, rec(extra='pmpin pmsrcver=27 physmode=1 fixslopes=3\n')).get_json()['id']
        url, anon = '/tasup/api/board?map=synth&track=0', self.app.test_client()
        ids = lambda u: [x['id'] for x in anon.get(u).get_json()['runs']]
        self.assertEqual((ids(url), ids(url + '&old=1')), ([new], [new]))      # one kind: one list, as ever
        self.assertNotIn('Before the new movement', anon.get('/tasup/board?map=synth').get_data(as_text=True))
        with sqlite3.connect(self.store) as db:
            self.assertEqual(db.execute('SELECT mover FROM runs').fetchall(), [(27,)])
            old = db.execute("INSERT INTO runs(sha, samples_sha, steamid, map, track, ticks, verdict, state, reasons, stats,"
                             " tool, size, uploaded_at, sig, mover) SELECT 'x', 'x', steamid, map, track, ticks - 5, verdict,"
                             " state, reasons, stats, tool, size, uploaded_at, x'01', 23 FROM runs").lastrowid
        self.assertEqual((ids(url), ids(url + '&old=1')), ([new], [old]))
        page = anon.get('/tasup/board?map=synth&old=1').get_data(as_text=True)
        self.assertIn('Before the new movement', page)
        self.assertIn('/tasup/run/%d' % old, page)
        self.assertNotIn('/tasup/run/%d"' % new, page)
        # a store from before keeps no number: it is read from the files
        with sqlite3.connect(self.store) as db: db.execute('ALTER TABLE runs DROP COLUMN mover')
        svc.initialize(self.store)
        with sqlite3.connect(self.store) as db:
            self.assertEqual(db.execute('SELECT id, mover FROM runs ORDER BY id').fetchall(), [(new, 27), (old, 0)])

    def test_html_upload_redirects_to_the_run(self):
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec(), json_reply=False)
        self.assertEqual(r.status_code, 303)
        self.assertRegex(r.headers['Location'], r'/tasup/run/\d+$')

    def test_edited_run_is_held_for_review(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, edited_speed()).get_json()
        self.assertEqual((j['verdict'], j['state']), ('HOLD', 'held'), j)
        anon = self.app.test_client()
        self.assertEqual(anon.get('/tasup/api/board?map=synth&track=0').get_json()['runs'], [])
        self.assertEqual(anon.get('/tasup/run/%d' % j['id']).status_code, 404)
        self.assertEqual(anon.get('/tasup/run/%d.rec' % j['id']).status_code, 404)
        mine = c.get('/tasup/run/%d' % j['id']).get_data(as_text=True)
        self.assertIn('waiting for review', mine)
        self.assertIn('energy', mine)
        self.assertEqual(len(j['reasons']), svc.REASONS_MAX + 1)   # one a tick, cut to the first few
        self.assertRegex(j['reasons'][-1]['what'], r'^\d+ more not listed$')
        self.assertIn('more not listed', mine)
        # the owner approves it
        self.assertEqual(self.cli('approve', str(j['id']), '--note', 'booster at 0.3s')[0], 0)
        self.assertEqual([x['id'] for x in anon.get('/tasup/api/board?map=synth&track=0').get_json()['runs']], [j['id']])
        self.assertIn('booster at 0.3s', anon.get('/tasup/run/%d' % j['id']).get_data(as_text=True))

    def test_impossible_run_refused_and_not_kept(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        r = self.upload(c, rec(rows[:len(rows) // 2], fin))   # samples stop before the finish
        self.assertEqual(r.status_code, 422)
        self.assertIn('samples stop', json.dumps(r.get_json()['reasons']))
        self.assertEqual(self.cli('list', '--state', 'all')[1], '')

    def test_duplicates_refused(self):
        c, _ = self.sign_in(ALICE)
        body = rec()
        self.assertEqual(self.upload(c, body).status_code, 200)
        r = self.upload(c, body)
        self.assertEqual(r.status_code, 409)
        self.assertIn('You uploaded this file already', r.get_json()['error'])   # refused before the checker runs
        c2, _ = self.sign_in(BOB)   # the same motion under another header, by somebody else
        self.assertCopyHeld(self.upload(c2, body.replace(b'track 0\n', b'track 0\nowner bob\n')), 1)

    def test_header_refusals(self):
        c, _ = self.sign_in(ALICE)
        cases = [(rec().replace(b'tickrate 0.015', b'tickrate 0.01'), '66.67 tick'),
                 (rec().replace(b'tickrate 0.015', b'tickrate nan'), 'not a number'),
                 (rec().replace(b'track 0\n', b'track 0\ntrack 1\n'), 'twice'),
                 (rec().replace(b'track 0\n', b'track 0\x0bmovetickrate 0.02\n'), 'other than newline, space and tab'),
                 (rec().replace(b'track 0\n', b'track 0\nleg\xc2\xa04\n'), 'other than newline, space and tab'),
                 (rec(mapname='../etc'), 'no usable map'),
                 (rec().replace(b'track 0', b'track -1'), 'no usable track'),
                 (b'MZ\x00' + rec(), 'not a FTESURF-REC'),
                 (rec().replace(b'begin\n', b''), 'no header'),
                 (b'\xff\xfe' + rec(), 'not a FTESURF-REC'),
                 (rec().replace(b'map synth', b'map synth\nplayer \xff\xfe'), 'not a text'),
                 (rec().replace(b'\nend ', '\n0.5 1 2 3 4 5 6 7 8 9 10 11 12 13 \u00e9\nend '.encode(), 1), 'plain ASCII'),
                 (b'FTESURF-REC 9\n' + b'x' * 70000 + b'\nbegin\n', 'no begin line in its first')]
        for body, why in cases:
            r = self.upload(c, body)
            self.assertEqual(r.status_code, 400, why)
            self.assertIn(why, r.get_json()['error'])

    def test_movetickrate_zero_means_absent(self):
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec().replace(b'movetickrate 0.015', b'movetickrate 0'))
        self.assertEqual(r.get_json().get('state'), 'shown', r.get_json())

    def test_copies_refused(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        a = self.upload(c, rec(rows, fin)).get_json()
        self.assertEqual(a['state'], 'shown')
        b, _ = self.sign_in(BOB)
        extra = rec(rows, fin).replace(b'\nend ', b'\n9.0000 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0\nend ', 1)
        moved = rec([(t, [o[0], o[1] + 3.0, o[2]], v) for t, o, v in rows], fin)
        late = rec([(round(t + fx.RATE, 6), o, v) for t, o, v in rows], fin + 1)
        noisy = rec([(t, [x + 0.3 for x in o], [x + 0.4 for x in v]) for t, o, v in rows], fin)
        for body in (extra, moved, late, noisy):
            self.assertCopyHeld(self.upload(b, body), a['id'])
        board = self.app.test_client().get('/tasup/api/board?map=synth&track=0').get_json()
        self.assertEqual([x['id'] for x in board['runs']], [a['id']])   # none of them shown
        other, ofin = variant(14.0)
        self.assertEqual(self.upload(b, rec(other, ofin)).get_json()['state'], 'shown')

    def test_failed_commit_leaves_no_file(self):
        c, _ = self.sign_in(ALICE)
        real, calls = svc.writing, []

        @contextlib.contextmanager
        def failing(db):
            calls.append(1)
            with real(db):
                yield db
                if len(calls) == 2:   # the upload's insert, after its file is written
                    raise sqlite3.OperationalError('disk I/O error')
        svc.writing = failing
        try:
            r = self.upload(c, rec())
        finally:
            svc.writing = real
        self.assertEqual(r.status_code, 503)
        self.assertEqual(list((self.store.parent / 'recs').rglob('*.rec')), [])
        self.assertEqual(self.upload(c, rec()).get_json()['state'], 'shown')   # and the run can come again

    def test_checker_error_is_held_not_500(self):
        z = json.loads(json.dumps(fx.ZONES))
        z['tracks']['main']['zones']['end']['regions'][0]['bottom'] = None
        Path(self.zdirs[1], 'synth.json').write_text(json.dumps(z))
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.get_json()['state'], 'held')
        self.assertIn('could not finish', json.dumps(r.get_json()['reasons']))

    def test_too_many_form_parts(self):
        c, _ = self.sign_in(ALICE)
        data = {'rec': (io.BytesIO(rec()), 'run.rec'), 'tool': 'x', 'csrf': self.csrf(c)}
        for i in range(10): data['f%d' % i] = 'x'
        r = c.post('/tasup/upload', data=data, content_type='multipart/form-data', headers={'Accept': 'application/json'})
        self.assertEqual(r.status_code, 400)
        self.assertIn('too many parts', r.get_json()['error'])

    def test_steam_confirmations_capped(self):
        old = svc.STEAM_MINUTE
        svc.STEAM_MINUTE = 2
        try:
            codes = [self.sign_in(ALICE)[1].status_code for _ in range(3)]
        finally:
            svc.STEAM_MINUTE = old
        self.assertEqual(codes, [303, 303, 429])
        self.assertEqual(len(self.steam_calls), 2)

    def test_head_counts_as_a_read(self):
        anon = self.app.test_client()
        codes = [anon.head('/tasup/api/recent').status_code for _ in range(svc.PEER_READS + 1)]
        self.assertEqual(codes[-1], 429)

    def test_tool_name_loses_markup(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec(), tool='^1red&link\\"bot";$x  v2').get_json()
        run = self.app.test_client().get('/tasup/api/run/%d' % j['id']).get_json()['run']
        self.assertEqual(run['tool'], '1redlinkbotx v2')   # ^ & \\ " ; $ dropped, spaces collapsed

    def test_remove_frees_the_file(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        self.assertEqual(len(list((self.store.parent / 'recs').rglob('*.rec'))), 1)
        self.assertEqual(self.cli('remove', str(j['id']))[0], 0)
        self.assertEqual(list((self.store.parent / 'recs').rglob('*.rec')), [])
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT size, state FROM runs').fetchone(), (0, 'removed'))
        self.assertEqual(self.upload(c, rec()).status_code, 409)   # still refused as the same motion

    def test_refused_bytes_do_not_spend_the_day(self):
        c, _ = self.sign_in(ALICE)
        for _ in range(3): self.upload(c, b'FTESURF-REC 5\n' + b'x' * 1000)
        self.upload(c, rec())
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            n, size = db.execute('SELECT n, bytes FROM spend').fetchone()
            kept = db.execute('SELECT size + LENGTH(sig) FROM runs').fetchone()[0]
        self.assertEqual((n, size), (4, kept))   # the file and its motion blob, nothing for the refused
        self.assertGreater(kept, len(rec()))

    def test_owner_approved_label(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, edited_speed()).get_json()
        self.cli('approve', str(j['id']))
        page = self.app.test_client().get('/tasup/board?map=synth&track=0').get_data(as_text=True)
        self.assertIn('owner approved', page)
        self.assertNotIn('physics checked', page)

    def test_no_zones_is_held(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec(mapname='surf_nozones')).get_json()
        self.assertEqual(j['state'], 'held')
        self.assertIn('no zones', json.dumps(j['reasons']))

    def test_post_guards(self):
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec(), csrf='').status_code, 403)
        self.assertEqual(self.upload(c, rec(), headers={'Origin': 'https://evil.example'}).status_code, 403)
        self.assertEqual(self.upload(self.app.test_client(), rec(), csrf='').status_code, 401)
        self.assertEqual(self.upload(c, rec(), headers={'Origin': 'http://localhost'}).status_code, 200)

    def test_csrf_is_per_session(self):
        c, _ = self.sign_in(ALICE)
        token = self.csrf(c)
        c2, _ = self.sign_in(BOB)
        self.assertEqual(self.upload(c2, rec(), csrf=token).status_code, 403)

    def test_banned_after_sign_in(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        token = self.csrf(c)   # the page drops the form once banned; a held token must not work either
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute('UPDATE accounts SET banned_at = 9 WHERE steamid = ?', (ALICE,))
        self.clock.t += svc.NAME_TTL + 1   # the name cache lapses
        anon = self.app.test_client()
        self.assertEqual(anon.get('/tasup/api/board?map=synth&track=0').get_json()['runs'], [])
        self.assertEqual(anon.get('/tasup/run/%d' % j['id']).status_code, 404)
        r = self.upload(c, edited_speed(), csrf=token)
        self.assertEqual(r.status_code, 403)
        self.assertIn('cannot upload', r.get_json()['error'])

    def test_best_per_player(self):
        c, _ = self.sign_in(ALICE)
        (fast, ff), (slow, sf) = sorted([variant(2.0), variant(17.0)], key=lambda x: x[1])
        self.assertGreater(sf, ff)
        a = self.upload(c, rec(slow, sf)).get_json()
        b = self.upload(c, rec(fast, ff)).get_json()
        self.assertEqual((a['state'], b['state']), ('shown', 'shown'), (a, b))
        runs = self.app.test_client().get('/tasup/api/board?map=synth&track=0').get_json()['runs']
        self.assertEqual([(x['id'], x['ticks']) for x in runs], [(b['id'], ff)])

    def test_daily_and_held_caps(self):
        c, _ = self.sign_in(ALICE)
        held = 0
        for vw in (2, 9, 12.5, 15, 17.5, 19.5, 21.5, 23, 24.5, 26):   # ten motions (v.w), each with a speed edit
            rows, fin = variant(vw)
            rows = [(t, list(o), [v[0] * 1.05, v[1] * 1.05, v[2]] if t >= 0.3 else list(v)) for t, o, v in rows]
            r = self.upload(c, rec(rows, fin)).get_json()
            held += r.get('state') == 'held'
        self.assertEqual(held, svc.HELD_CAP)
        self.assertEqual(self.upload(c, rec()).get_json()['state'], 'shown')   # the cap is on the owner's queue only
        spent = lambda: sqlite3.connect(self.store).execute('SELECT n FROM spend WHERE who = ?', (ALICE,)).fetchone()[0]
        before = spent()
        r = self.upload(c, edited_speed())
        self.assertEqual(r.status_code, 429)
        self.assertIn('waiting for review', r.get_json()['error'])
        self.assertEqual(spent(), before + 1)   # refused at the held cap after a full check: the attempt counts (review 7)
        for _ in range(svc.USER_DAY):
            last = self.upload(c, b'not a rec')
        self.assertEqual(last.status_code, 429)
        self.assertIn('today', last.get_json()['error'])
        self.clock.t += 86400
        c, _ = self.sign_in(ALICE)   # the session outlives no day
        self.assertEqual(self.upload(c, b'not a rec').status_code, 400)

    def test_oversize_refused(self):
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, b'FTESURF-REC 5\n' + b'x' * (svc.MAX_REC + 10))
        self.assertEqual(r.status_code, 413)

    def test_owner_cli(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        code, out = self.cli('list', '--state', 'shown')
        self.assertIn('synth', out)
        self.assertEqual(self.cli('approve', str(j['id']))[0], 1)   # only a held run
        self.assertEqual(self.cli('reject', str(j['id']), '--note', 'stolen')[0], 0)
        self.assertEqual(self.app.test_client().get('/tasup/api/board?map=synth&track=0').get_json()['runs'], [])
        self.assertIn('stolen', c.get('/tasup/run/%d' % j['id']).get_data(as_text=True))
        self.assertEqual(self.cli('remove', str(j['id']))[0], 0)
        self.assertEqual(c.get('/tasup/run/%d' % j['id']).status_code, 404)
        self.assertIn('file', self.cli('show', str(j['id']))[1])

    def test_probe_and_bad_course(self):
        anon = self.app.test_client()
        self.assertEqual(anon.get('/tasup/api/board?map=tasupd_install_probe&track=0').get_json(),
                         {'ok': 1, 'map': 'tasupd_install_probe', 'track': 0, 'runs': []})
        self.assertEqual(anon.get('/tasup/api/board?map=../x&track=0').status_code, 400)
        self.assertEqual(anon.get('/tasup/board?map=synth&track=999').status_code, 400)
        self.assertEqual(anon.get('/tasup').status_code, 301)
        self.assertIn("default-src 'none'", anon.get('/tasup/').headers['Content-Security-Policy'])

    def test_health_reads_both_stores(self):
        anon = self.app.test_client()
        self.assertEqual(anon.get('/tasup/api/health').get_json(), {'ok': 1, 'store': 1, 'accounts': 1})
        self.accounts.rename(self.accounts.with_suffix('.gone'))
        r = anon.get('/tasup/api/health')
        self.assertEqual((r.status_code, r.get_json()['ok']), (503, 0))

    def test_closed_wal_accounts_read_without_side_files(self):
        # P1618: surfd's last close deleted -wal/-shm and this sandbox cannot write beside surfd.db.
        d = Path(self.tmp.name) / 'ro'; d.mkdir()
        acc = d / 'surfd.db'
        with contextlib.closing(sqlite3.connect(acc)) as db:
            db.execute('PRAGMA journal_mode=WAL')
            with db: db.execute("CREATE TABLE accounts (steamid TEXT PRIMARY KEY, name TEXT, banned_at INTEGER)")
            with db: db.execute("INSERT INTO accounts VALUES (?, 'Alice', 0)", (ALICE,))
            with db: db.execute(SURFD_RUNS)
        self.assertEqual(sorted(x.name for x in d.iterdir()), ['surfd.db'])
        d.chmod(0o555)
        try:
            try:
                with svc.connect(acc, readonly=True) as db: db.execute('SELECT 1 FROM accounts').fetchall()
                self.skipTest('this SQLite reads a closed WAL file read-only without side files: condition not made')
            except sqlite3.OperationalError:
                pass
            app = svc.create_app(self.store, acc, self.zdirs, BASE, http=self.fake_http, clock=self.clock)
            self.assertEqual(app.test_client().get('/tasup/api/health').get_json()['ok'], 1)
            self.app = app
            _, back = self.sign_in(ALICE)
            self.assertEqual(back.status_code, 303)
            self.assertEqual(sorted(x.name for x in d.iterdir()), ['surfd.db'])
        finally:
            d.chmod(0o755)

    def test_downloads_are_budgeted_in_bytes(self):
        c, _ = self.sign_in(ALICE)
        body = rec()
        rid = self.upload(c, body).get_json()['id']
        saved = svc.REC_PEER_BYTES, svc.REC_ALL_BYTES
        svc.REC_PEER_BYTES, svc.REC_ALL_BYTES = int(len(body) * 2.5), int(len(body) * 3.5)
        try:
            a = self.app.test_client()
            self.assertEqual([a.get('/tasup/run/%d.rec' % rid).status_code for _ in range(3)], [200, 200, 429])
            b = self.app.test_client()
            got = [b.get('/tasup/run/%d.rec' % rid, environ_base={'REMOTE_ADDR': '10.0.0.2'}).status_code for _ in range(2)]
            self.assertEqual(got, [200, 429])   # everyone's budget: 3 files a minute here
        finally:
            svc.REC_PEER_BYTES, svc.REC_ALL_BYTES = saved

    def test_unlisted_reasons_are_counted(self):
        tp = svc.load_tasplaus()
        body = edited_speed()
        n = len(tp.check(tp.read(text=body.decode()), fx.ZONES)['reasons'])
        keep, tp.REASON_KEEP = tp.REASON_KEEP, 3   # the checker lists 3, the service shows 2 of them
        saved, svc.REASONS_MAX = svc.REASONS_MAX, 2
        try:
            c, _ = self.sign_in(ALICE)
            j = self.upload(c, body).get_json()
        finally:
            tp.REASON_KEEP, svc.REASONS_MAX = keep, saved
        self.assertEqual(j['state'], 'held')
        self.assertEqual(len(j['reasons']), 3, j['reasons'])
        self.assertEqual(j['reasons'][-1]['what'], '%d more not listed' % (n - 2))

    def test_an_older_store_is_refused(self):
        with contextlib.closing(sqlite3.connect(self.store)) as db: db.execute('PRAGMA user_version = 0')
        with self.assertRaisesRegex(RuntimeError, 'older than this release'):
            svc.create_app(self.store, self.accounts, self.zdirs, BASE)
        svc.initialize(self.store)   # init is the schema step and keeps the secret
        svc.create_app(self.store, self.accounts, self.zdirs, BASE)

    def surfd(self, sql, *args):
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute(sql, args)

    def test_new_records_wait_for_the_owner(self):
        c, _ = self.sign_in(ALICE)
        self.surfd('UPDATE runs SET millis = 5000')                     # synth's record: 5 s
        self.surfd("INSERT INTO runs VALUES ('synth', 0, 1, 'ranked', 'clean', 'q', 'n', 1, 0.015, 100, 0, 'n', 'r', 1)")
        self.surfd("INSERT INTO runs VALUES ('synth', 0, 0, 'ksf', 'sw', 'q', 'n', 1, 0.015, 100, 0, 'n', 'r', 1)")
        for tier, style in (('banned:ranked', 'clean'), ('community', 'clean'), ('ranked', 'tas'), ('ranked', 'segmented')):
            self.surfd("INSERT INTO runs VALUES ('synth', 0, 0, ?, ?, 'z', 'n', 1, 0.015, 300, 0, 'n', 'r', 1)", tier, style)
        j = self.upload(c, rec()).get_json()   # 1.2 s: legs, sideways, banned, community, tas, segmented do not count
        self.assertEqual((j['verdict'], j['state']), ('PASS', 'held'), j)
        self.assertIn('faster than the best known time on this course (5.000)', j['reasons'][-1]['what'])
        self.assertEqual(self.cli('approve', str(j['id']))[0], 0)
        b, _ = self.sign_in(BOB)
        slower, sfin = variant(2.0, cap=230.0)                            # 1.29 s, behind the approved 1.2
        self.assertEqual(self.upload(b, rec(slower, sfin)).get_json()['state'], 'shown')
        faster, ffin = variant(17.0)                                     # 1.11 s
        j = self.upload(b, rec(faster, ffin)).get_json()
        self.assertEqual(j['state'], 'held')
        self.assertIn('faster than the best known time on this course (1.200)', j['reasons'][-1]['what'])
        tie = self.upload(b, rec(*variant(6.0, cap=240.0))).get_json()   # another 1.2 s, Bob's own
        self.assertEqual(tie['state'], 'held', tie)                      # a tie with the best waits too
        self.assertIn('matches the best known time', tie['reasons'][-1]['what'])
        again = self.upload(c, rec() + b'\n').get_json()               # Alice's own 1.2 s, re-exported
        self.assertEqual(again['state'], 'shown', again)                 # her own shown run again: no new time

    def test_the_first_upload_on_a_course_waits(self):
        self.surfd('DELETE FROM runs')
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        self.assertEqual(j['state'], 'held')
        self.assertIn('the first upload waits for the owner', j['reasons'][-1]['what'])

    def auto(self):   # P1716: the service as it runs by default
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock, review=False)

    def test_published_at_once_when_the_checker_could_not_see(self):
        self.auto()
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec(mapname='surf_nozones')).get_json()     # "no zones": unseen, not suspect
        self.assertEqual((j['verdict'], j['state'], j['unchecked']), ('HOLD', 'shown', 1), j)
        anon = self.app.test_client()
        self.assertEqual([x['id'] for x in anon.get('/tasup/api/board?map=surf_nozones&track=0').get_json()['runs']], [j['id']])
        page = anon.get('/tasup/run/%d' % j['id']).get_data(as_text=True)
        self.assertIn('not fully checked', page)
        self.assertIn('no zones', page)                                 # the reasons are on the public page
        self.assertIn('not fully checked', anon.get('/tasup/board?map=surf_nozones&track=0').get_data(as_text=True))
        code, out = self.cli('list', '--state', 'unreviewed')
        self.assertIn('unchckd', out)
        self.assertEqual(self.cli('approve', str(j['id']), '--note', 'looked at it')[0], 0)
        page = anon.get('/tasup/run/%d' % j['id']).get_data(as_text=True)
        self.assertIn('owner approved', page)
        self.assertNotIn('unchckd', self.cli('list', '--state', 'unreviewed')[1])

    def test_published_at_once_physics_that_looks_wrong_is_shown_labelled(self):
        # P1871 (Lex 28 Nov: "just put them up"): a suspect HOLD is shown at once, "not fully checked", reasons on the run
        self.auto()
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, edited_speed()).get_json()                   # energy past the air cap: suspect
        self.assertEqual((j['verdict'], j['state'], j['unchecked']), ('HOLD', 'shown', 1), j)
        self.assertTrue(any(r['level'] == 'HOLD' for r in j['reasons']), j)
        runs = self.app.test_client().get('/tasup/api/board?map=synth&track=0').get_json()['runs']
        self.assertEqual([r['id'] for r in runs], [j['id']])
        self.assertIn('not fully checked', self.app.test_client().get('/tasup/run/%d' % j['id']).get_data(as_text=True))

    def test_published_at_once_a_new_record_says_so(self):
        self.auto()
        self.surfd('UPDATE runs SET millis = 5000')
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        self.assertEqual((j['verdict'], j['state'], j['unchecked']), ('PASS', 'shown', 1), j)
        self.assertIn('a new record, published without review', j['reasons'][-1]['what'])
        self.assertIn('not fully checked', self.app.test_client().get('/tasup/run/%d' % j['id']).get_data(as_text=True))
        self.surfd('DELETE FROM runs')
        b, _ = self.sign_in(BOB)
        j = self.upload(b, rec(*variant(17.0))).get_json()
        self.assertEqual(j['state'], 'shown', j)
        self.assertIn('a new record, published without review', j['reasons'][-1]['what'])

    def test_published_at_once_still_holds_copies_and_shows_a_checker_that_could_not_run(self):
        self.auto()
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        a = self.upload(c, rec(rows, fin)).get_json()
        self.assertEqual(a['state'], 'shown')
        b, _ = self.sign_in(BOB)
        self.assertCopyHeld(self.upload(b, rec([(t, [o[0], o[1] + 3.0, o[2]], v) for t, o, v in rows], fin)), a['id'])
        z = json.loads(json.dumps(fx.ZONES))
        z['tracks']['main']['zones']['end']['regions'][0]['bottom'] = None
        Path(self.zdirs[1], 'synth.json').write_text(json.dumps(z))
        j = self.upload(c, rec(*variant(9.0))).get_json()
        self.assertEqual((j['state'], j['unchecked']), ('shown', 1), j)      # P1871: shown, labelled
        self.assertIn('could not finish', json.dumps(j['reasons']))

    def test_an_unreadable_record_holds(self):
        self.surfd('DROP TABLE runs')
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        self.assertEqual(j['state'], 'held')
        self.assertIn('the course record could not be read', j['reasons'][-1]['what'])
        self.assertEqual(self.app.test_client().get('/tasup/api/health').status_code, 503)

    def test_own_runs_can_be_uploaded_again(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        first = self.upload(c, rec(rows, fin)).get_json()
        sharper = fx.text(rows, fin).replace('map synth', 'map synth').replace('\nend ', '\n\nend ', 1).encode()
        again = self.upload(c, sharper)                                  # a re-export: same motion, new bytes
        self.assertEqual(again.status_code, 200, again.get_json())
        b, _ = self.sign_in(BOB)
        self.assertCopyHeld(self.upload(b, sharper + b'\n'), first['id'])   # someone else's motion
        self.cli('remove', str(first['id'])); self.cli('remove', str(again.get_json()['id']))
        r = self.upload(c, sharper + b'\n\n')
        self.assertEqual(r.status_code, 409)                             # removed by the owner: not even its uploader
        self.assertIn('which the owner removed', r.get_json()['error'])

    def test_thinned_and_gapped_copies_refused(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = variant(9.0)
        a = self.upload(c, rec(rows, fin)).get_json()
        self.assertEqual(a['state'], 'shown', a)
        b, _ = self.sign_in(BOB)
        thin = [r for i, r in enumerate(rows) if i % 2 == 0 or r[0] >= fin * fx.RATE]
        i0 = next(i for i, r in enumerate(rows) if r[0] >= 0.3)
        gaps = [r for i, r in enumerate(rows) if not i0 <= i < i0 + 3]   # 3 of 76 ticks (a5: 15 of ~520)
        for body in (rec(thin, fin), rec(gaps, fin)):
            self.assertCopyHeld(self.upload(b, body), a['id'])

    def test_kicked_copies_compare_on_their_own_samples(self):
        # Velocity kicks every 4 ticks (ramp hits): interpolating a thinned copy across them misses
        # a quarter of the ticks, so only the ticks it has samples on can be compared.
        rows, fin = variant(9.0)
        kicked = [(t, o, [v[0], v[1], v[2] + (150.0 if i % 4 == 1 and t > 0 else 0.0)]) for i, (t, o, v) in enumerate(rows)]
        c, _ = self.sign_in(ALICE)
        a = self.upload(c, rec(kicked, fin)).get_json()
        self.assertIn(a['state'], ('shown', 'held'), a)
        b, _ = self.sign_in(BOB)
        thin = [r for i, r in enumerate(kicked) if i % 2 == 0]
        self.assertCopyHeld(self.upload(b, rec(thin, fin)), a['id'])

    def test_a_copy_that_claims_a_later_finish_is_compared(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = variant(9.0)
        self.assertEqual(self.upload(c, rec(rows, fin)).get_json()['state'], 'shown')
        b, _ = self.sign_in(BOB)
        self.assertCopyHeld(self.upload(b, rec([(t, [o[0], o[1] + 3.0, o[2]], v) for t, o, v in rows], fin + 6)), 1)

    def test_a_sparse_file_has_a_bounded_series(self):
        tp = svc.load_tasplaus()
        run = tp.read(text=fx.text([(i * 2.0, [0.0, 0.0, 0.0], [1.0, 0.0, 0.0]) for i in range(50)], 10000))
        self.assertEqual(len(svc.motion_series(run)) // 3, 2 * 50 + 600 + 1)

    def test_a_copy_with_edited_velocities_is_seen_by_its_path(self):
        # Positions untouched, the recorded velocity turned 3 deg on every 4th sample (review 3).
        c, _ = self.sign_in(ALICE)
        rows, fin = variant(9.0)
        self.assertEqual(self.upload(c, rec(rows, fin)).get_json()['state'], 'shown')
        ca, sa = math.cos(math.radians(3)), math.sin(math.radians(3))
        bent = [(t, o, [v[0] * ca - v[1] * sa, v[0] * sa + v[1] * ca, v[2]] if i % 4 == 0 else v) for i, (t, o, v) in enumerate(rows)]
        tp = svc.load_tasplaus()
        mine, theirs = (svc.motion_series(tp.read(text=rec(x, fin).decode())) for x in (bent, rows))
        self.assertFalse(svc.same_motion(mine, theirs))                  # the velocities alone no longer match
        b, _ = self.sign_in(BOB)
        self.assertCopyHeld(self.upload(b, rec(bent, fin)), 1)

    def test_a_record_held_for_physics_says_so(self):
        self.surfd('UPDATE runs SET millis = 5000')
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, edited_speed()).get_json()
        self.assertEqual(j['verdict'], 'HOLD')
        self.assertIn('faster than the best known time', json.dumps(j['reasons']))

    def test_the_store_cap_counts_the_motion_blob(self):
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec()).status_code, 200)
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            size1, sig1 = db.execute('SELECT size, LENGTH(sig) FROM runs').fetchone()
        b, _ = self.sign_in(BOB)
        body = rec(*variant(14.0))
        # Room for the new file and a blob like the first, not for the first run's blob as well.
        saved, svc.STORE_CAP = svc.STORE_CAP, size1 + sig1 // 2 + len(body) + sig1
        try:
            r = self.upload(b, body)
        finally:
            svc.STORE_CAP = saved
        self.assertEqual(r.status_code, 507, r.get_json())

    def test_an_upload_without_a_session_is_refused_before_its_body(self):
        anon = self.app.test_client()
        parts = {'f%d' % i: 'x' for i in range(20)}                     # would be "too many parts" if read
        r = anon.post('/tasup/upload', data=parts, content_type='multipart/form-data')
        self.assertEqual(r.status_code, 401)

    def test_a_refused_upload_leaves_another_requests_file(self):
        # Another request has put these bytes in place and not committed yet; this one is refused in the
        # write transaction (store full) and must not delete that file.
        body = rec()
        path = svc.rec_path(self.store, svc.hashlib.sha256(body).hexdigest())
        path.parent.mkdir(parents=True, exist_ok=True); path.write_bytes(body)
        saved, svc.STORE_CAP = svc.STORE_CAP, 10
        try:
            c, _ = self.sign_in(ALICE)
            self.assertEqual(self.upload(c, body).status_code, 507)
        finally:
            svc.STORE_CAP = saved
        self.assertTrue(path.exists())

    def test_a_copy_moved_by_part_of_a_tick_is_seen(self):
        # Every sample's time moved by less than a tick (review 4): samples count at their nearest tick.
        c, _ = self.sign_in(ALICE)
        rows, fin = variant(9.0)
        self.assertEqual(self.upload(c, rec(rows, fin)).get_json()['state'], 'shown')
        b, _ = self.sign_in(BOB)
        for k, dt in enumerate((0.0006, -0.0075)):
            moved = [(round(t + dt, 6), [o[0], o[1] + k, o[2]], v) for t, o, v in rows]
            self.assertCopyHeld(self.upload(b, rec(moved, fin)), 1)

    def test_parked_runs_cannot_push_the_original_out(self):
        # The original is held (a new record), and another account parks four runs nearer in length to the
        # copy: at most 3 per account keeps the original among 4 candidates.
        self.surfd('UPDATE runs SET millis = 5000')
        c, _ = self.sign_in(ALICE)
        rows, fin = variant(9.0)
        self.assertEqual(self.upload(c, rec(rows, fin)).get_json()['state'], 'held')
        self.surfd("INSERT INTO accounts (steamid, name, created_at, banned_at) VALUES ('76561198000000009', 'Carol', 1, 0)")
        carol, _ = self.sign_in('76561198000000009')
        for vw in (12.0, 14.0, 17.0, 20.0):
            self.assertEqual(self.upload(carol, rec(variant(vw)[0], fin + 6)).status_code, 200)
        saved = svc.COPY_CANDIDATES, svc.COPY_PER_PLAYER
        svc.COPY_CANDIDATES, svc.COPY_PER_PLAYER = 4, 3
        try:
            b, _ = self.sign_in(BOB)
            self.assertCopyHeld(self.upload(b, rec([(t, [o[0], o[1] + 2.0, o[2]], v) for t, o, v in rows], fin + 6)), 1)
        finally:
            svc.COPY_CANDIDATES, svc.COPY_PER_PLAYER = saved

    def test_too_many_near_misses_hold_for_a_person(self):
        a = svc.array('f', [float(i % 7) * 40.0 for i in range(3 * 400)])
        rows = []
        for n in range(3):
            b = svc.array('f', a)
            for i in range(0, len(b), 30): b[i] += 50.0 + n   # a tenth of the ticks off: cheap pass yes, full no
            rows.append({'id': n + 1, 'steamid': BOB, 'state': 'held',
                         'sig': svc.zlib.compress(b.tobytes() + svc.array('f', [float(i) for i in range(len(b))]).tobytes())})
        saved, svc.COPY_FULL = svc.COPY_FULL, 1
        try:
            r, why = svc.copy_of(a, svc.array('f', [float(i) * 3.0 for i in range(len(a))]), bytearray([1]) * 400, rows)
        finally:
            svc.COPY_FULL = saved
        self.assertIsNone(r)
        self.assertIn('close to more than 1 runs', why)

    def test_one_address_cannot_spend_everyones_steam_minute(self):
        codes = [self.sign_in(sid)[1].status_code for sid in (ALICE, BOB, ALICE, BOB)]
        self.assertEqual(codes, [303, 303, 303, 429])

    def test_the_map_cfg_speed_cap_counts(self):
        cfgdir = Path(self.tmp.name) / 'cfgmaps'; cfgdir.mkdir()
        (cfgdir / 'map_synth.cfg').write_text('// set sv_maxvelocity 100\nset sv_maxvelocity 4000\nset sv_maxvelocity 5000\n')
        self.assertEqual(svc.mapcfg_maxvel([str(Path(self.tmp.name) / 'none'), str(cfgdir)], 'synth'), 5000.0)
        self.assertIsNone(svc.mapcfg_maxvel([str(cfgdir)], 'other'))
        rows, fin = fx.simulate()
        k = next(i for i, r in enumerate(rows) if r[0] >= 0.5)
        fast = [(t, o, [3600.0 if i == k else v[0], v[1], v[2]]) for i, (t, o, v) in enumerate(rows)]
        c, _ = self.sign_in(ALICE)
        why = json.dumps(self.upload(c, rec(fast, fin)).get_json()['reasons'])
        self.assertIn('past sv_maxvelocity 3500', why)
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock,
                                  map_cfg_dirs=[str(cfgdir)])
        c, _ = self.sign_in(ALICE)
        why = json.dumps(self.upload(c, rec(fast, fin) + b'\n').get_json()['reasons'])
        self.assertNotIn('sv_maxvelocity', why)

    def test_no_stage_upload_during_rollback_window(self):
        marker = Path(self.tmp.name) / 'stages.ready'
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock,
                                  stages_ready=marker.is_file)
        c, _ = self.sign_in(ALICE)
        url = '/tasup/api/board?map=synth'
        self.assertEqual(c.get(url).status_code, 200)
        self.assertEqual(c.get(url + '&leg=1').status_code, 503)
        self.assertEqual(self.upload(c, rec(extra='leg 1')).status_code, 503)
        marker.touch()
        self.assertEqual(c.get(url + '&leg=1').status_code, 200)

    def test_init_migrates_whole_courses_once(self):
        c, _ = self.sign_in(ALICE)
        rid = self.upload(c, rec()).get_json()['id']
        with contextlib.closing(sqlite3.connect(self.store)) as db, db:
            db.execute('DROP INDEX runs_leg')
            db.execute('ALTER TABLE runs DROP COLUMN leg')
            db.execute('PRAGMA user_version = 3')
        svc.initialize(self.store)
        svc.initialize(self.store)
        self.assertEqual([r['id'] for r in c.get('/tasup/api/board?map=synth').get_json()['runs']], [rid])
        self.assertFalse(c.get('/tasup/api/board?map=synth&leg=1').get_json()['runs'])

    def test_invalid_stages_are_never_filed_as_main(self):
        c, _ = self.sign_in(ALICE)
        for extra in ('leg 2', 'startseg 2', 'leg 64\nstartseg 63', 'leg -1', 'leg nan'):
            r = self.upload(c, rec(extra=extra))
            self.assertEqual(r.status_code, 400, r.get_json())
        self.assertEqual(self.upload(c, rec(extra='leg 1')).status_code, 422)  # linear
        self.assertEqual(self.upload(c, rec(extra='leg 1', mapname='unknown')).status_code, 422)
        self.assertEqual(self.upload(c, rec(extra='leg 1').replace(b'track 0', b'track 1')).status_code, 400)
        self.assertEqual(c.get('/tasup/api/board?map=synth&track=1&leg=1').status_code, 400)
        self.assertFalse(c.get('/tasup/api/board?map=synth').get_json()['runs'])

    def test_stages_end_at_next_start_or_finish(self):
        zones = fx.zones_for(fx.simulate()[0])
        z = zones['tracks']['main']['zones']
        first = z['segments'][0]
        far = {'regions': [fx.box(12000, 12100, 0, 100, 0, 100)]}
        z['segments'].append(dict(checkpoints=[z['end']]))
        z['end'] = far
        path = Path(self.zdirs[-1]) / 'synth.json'
        path.write_text(json.dumps(zones))
        self.surfd('UPDATE runs SET leg = 1')
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec(extra='leg 1\nstartseg 0'))
        j = r.get_json()
        self.assertEqual((r.status_code, j.get('state'), j.get('leg')), (200, 'shown', 1), j)
        url = '/tasup/api/board?map=synth&track=0'
        self.assertFalse(c.get(url).get_json()['runs'])
        doc = c.get(url + '&leg=1').get_json()
        self.assertEqual(doc['leg'], 1)
        self.assertEqual([(x['id'], x['leg'], x['course']) for x in doc['runs']], [(j['id'], 1, 'Stage 1')])
        self.assertIn('track=0&amp;leg=1', c.get('/tasup/run/%d' % j['id']).get_data(as_text=True))
        with c.get('/tasup/run/%d.rec' % j['id']) as reply:
            self.assertIn(b'leg 1\nstartseg 0', reply.data)
        second = rec(extra='leg 2\nstartseg 1')
        self.assertEqual(self.upload(c, second).status_code, 422)  # relabelled Stage 1
        self.assertFalse(c.get(url + '&leg=2').get_json()['runs'])
        # Reuse the same sample path as the last stage in a second layout.
        z['end'] = z['segments'][1]['checkpoints'][0]
        z['segments'] = [dict(checkpoints=[far]), first]
        path.write_text(json.dumps(zones))
        self.surfd('UPDATE runs SET leg = 2')
        j2 = self.upload(c, second).get_json()
        self.assertEqual((j2.get('leg'), j2.get('state')), (2, 'shown'), j2)
        self.assertEqual([x['id'] for x in c.get(url + '&leg=2').get_json()['runs']], [j2['id']])
        self.assertEqual([x['id'] for x in c.get(url + '&leg=1').get_json()['runs']], [j['id']])
        self.assertFalse(c.get(url).get_json()['runs'])

    def test_a_flood_of_addresses_does_not_refuse_everyone(self):
        saved, svc.HITS_MAX = svc.HITS_MAX, 5
        try:
            a = self.app.test_client()
            for i in range(10):
                a.get('/tasup/api/recent', environ_base={'REMOTE_ADDR': '10.1.0.%d' % i})
            r = a.get('/tasup/api/recent', environ_base={'REMOTE_ADDR': '192.0.2.7'})
            self.assertEqual(r.status_code, 200)
        finally:
            svc.HITS_MAX = saved

    def test_a_file_that_cannot_be_stored_is_503(self):
        recs = self.store.parent / 'recs'
        c, _ = self.sign_in(ALICE)
        body = rec()
        sub = svc.rec_path(self.store, svc.hashlib.sha256(body).hexdigest()).parent
        sub.mkdir(mode=0o500)
        try:
            r = self.upload(c, body)
        finally:
            sub.chmod(0o700)
        self.assertEqual(r.status_code, 503, r.get_json())
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM runs').fetchone()[0], 0)

    def test_a_busy_checker_does_not_spend_the_attempt(self):
        tp = svc.load_tasplaus()
        import threading
        inside, release = threading.Event(), threading.Event()
        real = tp.check
        def slow(*a, **k):
            inside.set(); release.wait(5); return real(*a, **k)
        tp.check, saved = slow, svc.HEAVY_WAIT
        svc.HEAVY_WAIT = 0.05
        try:
            c, _ = self.sign_in(ALICE)
            b, _ = self.sign_in(BOB)
            first_body, other_body = rec(), rec(*variant(14.0))
            ctoken, btoken = self.csrf(c), self.csrf(b)
            t = threading.Thread(target=lambda: self.upload(c, first_body, csrf=ctoken)); t.start()
            self.assertTrue(inside.wait(5))
            r = self.upload(b, other_body, csrf=btoken)
            self.assertEqual(r.status_code, 503)
            release.set(); t.join(5)
        finally:
            tp.check, svc.HEAVY_WAIT = real, saved
            release.set()
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT n FROM spend WHERE who = ?', (BOB,)).fetchone()[0], 0)

    def test_read_rate_limit(self):
        anon = self.app.test_client()
        codes = [anon.get('/tasup/api/recent').status_code for _ in range(svc.PEER_READS + 1)]
        self.assertEqual(codes[-1], 429)
        self.assertEqual(set(codes[:-1]), {200})


    # review 5
    def test_a_shown_decoy_does_not_make_a_record(self):
        # The same samples may end anywhere the end-zone slack allows: shown as a slower time, they must not
        # come back as a record through the own-run exemption.
        rows, fin = fx.simulate()
        self.surfd('UPDATE runs SET millis = ?', (fin + 5) * 15)
        c, _ = self.sign_in(ALICE)
        decoy = self.upload(c, rec(rows, fin + 12)).get_json()
        self.assertEqual(decoy['state'], 'shown', decoy)
        j = self.upload(c, rec(rows, fin)).get_json()
        self.assertEqual(j['state'], 'held', j)
        self.assertIn('faster than the best known time', j['reasons'][-1]['what'])
        again = self.upload(c, rec(rows, fin + 12) + b'\n').get_json()   # the same time again stays exempt
        self.assertEqual(again['state'], 'shown', again)

    def test_a_rejected_run_stays_rejected_for_its_uploader(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        j = self.upload(c, rec(rows, fin)).get_json()
        self.assertEqual(self.cli('reject', str(j['id']))[0], 0)
        back = self.upload(c, rec(rows, fin, extra='comment 1')).get_json()
        self.assertEqual(back['state'], 'held', back)
        self.assertIn('which the owner rejected', json.dumps(back['reasons']))
        self.assertEqual(self.cli('approve', str(j['id']))[0], 0)          # a reject can be undone

    def test_a_removed_copy_does_not_lock_out_its_author(self):
        c, _ = self.sign_in(ALICE)
        rows, fin = fx.simulate()
        a = self.upload(c, rec(rows, fin)).get_json()
        b, _ = self.sign_in(BOB)
        copy = self.upload(b, rec(rows, fin, extra='comment 2'))
        self.assertCopyHeld(copy, a['id'])
        code, out = self.cli('remove', str(copy.get_json()['id']))
        self.assertIn('check which is the original', out)
        again = self.upload(c, rec(rows, fin) + b'\n')
        self.assertEqual((again.status_code, again.get_json().get('state')), (200, 'shown'), again.get_json())
        noisy = self.upload(c, rec([(t, [x + 0.3 for x in o], [x + 0.4 for x in v]) for t, o, v in rows], fin))
        self.assertNotEqual(noisy.status_code, 409, noisy.get_json())
        stolen = self.upload(b, rec(rows, fin) + b'\n\n')                 # the copier still cannot have it
        self.assertEqual(stolen.status_code, 409, stolen.get_json())

    def test_begin_is_a_whole_word(self):
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec().replace(b'map synth', b'beginning 1\nmap synth', 1))
        self.assertEqual((r.status_code, r.get_json().get('state')), (200, 'shown'), r.get_json())
    # review 6
    def test_the_author_the_owner_approved_keeps_their_motion(self):
        rows, fin = fx.simulate()
        thief, _ = self.sign_in(BOB)
        stolen = self.upload(thief, rec(rows, fin)).get_json()                # uploaded first, by someone else
        alice, _ = self.sign_in(ALICE)
        mine = self.upload(alice, rec(rows, fin, extra='comment 3'))
        self.assertCopyHeld(mine, stolen['id'])
        self.cli('remove', str(stolen['id'])); self.cli('approve', str(mine.get_json()['id']))
        again = self.upload(alice, rec(rows, fin) + b'\n')
        self.assertEqual((again.status_code, again.get_json().get('state')), (200, 'shown'), again.get_json())

    def test_an_earlier_run_of_other_motion_does_not_unlock_removed_motion(self):
        rows, fin = fx.simulate()
        b, _ = self.sign_in(BOB)
        self.assertEqual(self.upload(b, rec(*variant(14.0))).get_json()['state'], 'shown')   # Bob's own, different
        c, _ = self.sign_in(ALICE)
        m = self.upload(c, rec(rows, fin)).get_json()
        self.cli('remove', str(m['id']))
        r = self.upload(b, rec(rows, fin, extra='comment 4'))
        self.assertEqual(r.status_code, 409, r.get_json())

    def test_rejected_motion_with_a_sample_past_the_finish_is_held(self):
        rows, fin = fx.simulate()
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec(rows, fin)).get_json()
        self.cli('reject', str(j['id']))
        t, o, v = rows[-1]
        back = self.upload(c, rec(rows + [(round(t + 1.0, 4), list(o), list(v))], fin)).get_json()
        self.assertEqual(back['state'], 'held', back)
        self.assertIn('which the owner rejected', json.dumps(back['reasons']))

    def test_unblock_lets_the_real_author_upload_for_review(self):
        rows, fin = fx.simulate()
        b, _ = self.sign_in(BOB)
        stolen = self.upload(b, rec(rows, fin)).get_json()
        self.cli('remove', str(stolen['id']))
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec(rows, fin, extra='comment 5')).status_code, 409)   # never uploaded it
        self.assertEqual(self.cli('unblock', str(stolen['id']))[0], 0)
        self.assertCopyHeld(self.upload(c, rec(rows, fin, extra='comment 6')), stolen['id'])
        code, out = self.cli('approve', str(stolen['id']))
        self.assertEqual(code, 1); self.assertIn('has no file', out)

    def test_two_uploads_at_once_at_most(self):
        saved = svc.UPLOADS_AT_ONCE
        svc.UPLOADS_AT_ONCE = 0   # the semaphore is made with the app
        try:
            self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock)
        finally: svc.UPLOADS_AT_ONCE = saved
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual(r.status_code, 503, r.get_json())
        self.assertEqual(self.app.test_client().get('/tasup/api/recent').status_code, 200)

    def test_a_track_in_other_digits_is_refused(self):
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec().replace(b'track 0', 'track ٤'.encode()))
        self.assertEqual(r.status_code, 400); self.assertIn('no usable track', r.get_json()['error'])

    # review 7
    def test_unblock_restores_the_author_with_the_same_bytes(self):
        rows, fin = fx.simulate()
        body = rec(rows, fin)
        b, _ = self.sign_in(BOB)
        stolen = self.upload(b, body).get_json()                         # Alice's file, unchanged
        self.cli('remove', str(stolen['id'])); code, out = self.cli('unblock', str(stolen['id']))
        self.assertIn('approve the real author', out)
        c, _ = self.sign_in(ALICE)
        same = self.upload(c, body)
        self.assertEqual(same.status_code, 409); self.assertIn('add any line to its header', same.get_json()['error'])
        mine = self.upload(c, rec(rows, fin, extra='comment mine'))
        self.assertCopyHeld(mine, stolen['id'])
        self.cli('approve', str(mine.get_json()['id']))
        later = self.upload(c, rec(rows, fin, extra='comment again')).get_json()   # no longer "another player's"
        self.assertEqual(later['state'], 'shown', later)

    def test_approve_drops_the_reject_note(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        self.cli('reject', str(j['id']), '--note', 'looks like a copy')
        self.cli('approve', str(j['id']))
        self.assertNotIn('looks like a copy', self.app.test_client().get('/tasup/run/%d' % j['id']).get_data(as_text=True))

    def test_the_copy_check_has_a_time_budget(self):
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec(*variant(14.0))).get_json()['state'], 'shown')
        b, _ = self.sign_in(BOB)
        keep, svc.COPY_BUDGET = svc.COPY_BUDGET, -1.0
        try: j = self.upload(b, rec()).get_json()
        finally: svc.COPY_BUDGET = keep
        self.assertEqual(j['state'], 'held', j)
        self.assertIn('ran out of time', json.dumps(j['reasons']))

    def test_a_held_copy_does_not_unlock_removed_motion(self):
        # Review 7: a held offset copy counted as owning the motion, and the exact removed samples came back shown.
        rows, fin = fx.simulate()
        c, _ = self.sign_in(ALICE)
        m = self.upload(c, rec(rows, fin)).get_json()
        self.cli('remove', str(m['id']))
        b, _ = self.sign_in(BOB)
        late = self.upload(b, rec([(round(t + 12 * fx.RATE, 6), o, v) for t, o, v in rows], fin + 12))
        self.assertIn((late.status_code, late.get_json().get('state')), ((409, None), (200, 'held')), late.get_json())
        r = self.upload(b, rec(rows, fin, extra='comment 7'))
        self.assertEqual(r.status_code, 409, r.get_json())

    # review 8
    def test_a_victims_own_nearer_runs_do_not_hide_the_copied_one(self):
        rows, fin = variant(9.0)
        c, _ = self.sign_in(ALICE)
        self.surfd('UPDATE runs SET millis = 500')
        orig = self.upload(c, rec(rows, fin)).get_json()
        for vw in (12.0, 14.0, 17.0, 20.0):     # four more of Alice's own, nearer the copy's claimed finish
            self.upload(c, rec(variant(vw)[0], fin + 4))
        b, _ = self.sign_in(BOB)
        self.assertCopyHeld(self.upload(b, rec(rows, fin + 4)), orig['id'])

    def test_an_own_duplicate_names_the_run(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec()).get_json()
        r = self.upload(c, rec())
        self.assertEqual(r.status_code, 409); self.assertIn('You uploaded this file already: run %d' % j['id'], r.get_json()['error'])


import hashlib
import threading
import ed25519 as ed

SEED_ALICE, SEED_BOB, SEED_BANNED, SEED_NOBODY = (bytes([i]) * 32 for i in (1, 2, 3, 4))
CODE_BYTES = b'csprogs of a lobby, P1696: ' + svc.CODE_MARK + b'...'


class GameUpload(Service):
    """P1696: the game's signed upload (cl_tasupload.qc): a challenge, then the proof and the file in one body."""

    def setUp(self):
        super().setUp()
        d = Path(self.tmp.name)
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute('CREATE TABLE keylinks (pub TEXT PRIMARY KEY, steamid TEXT NOT NULL)')
            db.executemany('INSERT INTO keylinks VALUES (?, ?)', [(ed.publickey(SEED_ALICE).hex(), ALICE),
                           (ed.publickey(SEED_BOB).hex(), BOB), (ed.publickey(SEED_BANNED).hex(), BANNED)])
        self.lobby = d / 'csprogs.dat'; self.lobby.write_bytes(CODE_BYTES)
        self.code = hashlib.sha256(CODE_BYTES).hexdigest()
        self.releases = d / 'releases'; self.releases.mkdir()
        self.fetched = []
        self.app = self.game_app()

    def game_app(self, **over):
        kw = dict(http=self.fake_http, clock=self.clock, game_files=[str(self.lobby)], releases=str(self.releases),
                  fetch=self.fake_fetch, verify=ed)
        kw.update(over)
        return svc.create_app(self.store, self.accounts, self.zdirs, BASE, **kw)

    def fake_fetch(self, url, cap):
        self.fetched.append(url)
        return self.objects[url]

    def challenge(self, c, body):
        r = c.post('/tasup/api/game/challenge', json={'sha': hashlib.sha256(body).hexdigest()})
        self.assertEqual(r.status_code, 200)
        return r.get_json()

    def game_body(self, body, nonce, seed=SEED_ALICE, code=None, signed=None, sha=None, head_sha=None, ver=1, kind=None, key=None):
        code = code or self.code
        sha = sha or hashlib.sha256(body).hexdigest()          # the file the proof names
        signed = signed or svc.game_nonce(nonce, sha)
        kind = kind if kind is not None else (svc.GAME_AUTO_KIND if ver == 2 else svc.GAME_KIND)
        key = key if key is not None else (0 if ver == 2 else 1)
        sig = ed.sign(seed, (svc.ACCT_STATEMENT % (svc.GAME_SITE, signed, kind, key, code)).encode())
        return b'FTESURF-TASUP %d\nnonce %s\nsha %s\npub %s\nsig %s\ngame %s\n' % (ver,
            nonce.encode(), (head_sha or sha).encode(), ed.publickey(seed).hex().encode(), sig.hex().encode(), code.encode()) + body

    def post(self, c, data):
        return c.post('/tasup/upload', data=data, content_type=svc.GAME_MIME)

    def send(self, body=None, **kw):
        c = self.app.test_client()
        body = rec() if body is None else body
        n = self.challenge(c, body)['nonce']
        return self.post(c, self.game_body(body, n, **kw))

    def refused(self, r, status, words):
        j = r.get_json()
        self.assertEqual((r.status_code, j['ok'], j['status']), (200, 0, status), j)   # the game reads 200 bodies only
        self.assertIn(words, j['error'])

    def test_statement_is_surfds(self):
        text = (Path(__file__).resolve().parent / 'accounts.py').read_text()
        self.assertIn('STATEMENT = %s' % json.dumps(svc.ACCT_STATEMENT), text)

    def test_a_signed_upload_is_checked_and_kept_as_the_linked_account(self):
        r = self.send()
        j = r.get_json()
        self.assertEqual((r.status_code, j['ok'], j['state'], j['verdict']), (200, 1, 'shown', 'PASS'), j)
        self.assertEqual(j['page'], BASE + '/run/%d' % j['id'])
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT steamid, tool FROM runs WHERE id = ?', (j['id'],)).fetchone(), (ALICE, svc.GAME_TOOL))
            self.assertEqual(db.execute("SELECT COUNT(*) FROM nonces WHERE nonce LIKE 'game %'").fetchone()[0], 1)   # spent

    def test_the_offers_own_send_is_taken_unkeyed(self):     # P1712: header 2, kind -7 key 0, its own label
        j = self.send(ver=2).get_json()
        self.assertEqual((j['ok'], j['state']), (1, 'shown'), j)
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT tool FROM runs WHERE id = ?', (j['id'],)).fetchone(), (svc.GAME_TOOL_AUTO,))

    def test_the_header_and_the_statement_agree(self):       # P1712: neither kind passes under the other's header
        self.refused(self.send(ver=2, kind=svc.GAME_KIND, key=1), 403, 'did not check out')
        self.refused(self.send(ver=1, kind=svc.GAME_AUTO_KIND, key=0), 403, 'did not check out')
        self.refused(self.send(ver=2, kind=svc.GAME_AUTO_KIND, key=1), 403, 'did not check out')

    def test_a_confirmation_is_used_once(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        self.assertEqual(self.post(c, self.game_body(body, n)).get_json()['ok'], 1)
        self.refused(self.post(c, self.game_body(body, n)), 409, 'was used')

    def test_a_confirmation_expires(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        self.clock.t += svc.CHALLENGE_TTL + 1
        self.refused(self.post(c, self.game_body(body, n)), 409, 'expired')

    def test_a_code_is_the_services_and_this_files(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        other = rec(extra='comment other\n')
        self.refused(self.post(c, self.game_body(other, n)), 409, 'not this file')                       # another file's proof
        forged = '%08x' % int(self.clock.t) + n[8:16] + '0' * 16
        self.refused(self.post(c, self.game_body(body, forged)), 409, 'not this file')                   # not the service's MAC
        self.assertEqual(self.post(c, self.game_body(body, n)).get_json()['ok'], 1)   # neither refusal spent it
        n = self.challenge(c, body := rec(extra='comment third\n'))['nonce']
        # a proof that checks out spends the code before the file is read: another file then is refused, and the code gone
        self.refused(self.post(c, self.game_body(other, n, sha=hashlib.sha256(body).hexdigest())), 409, 'not the one confirmed')
        self.refused(self.post(c, self.game_body(body, n)), 409, 'was used')

    def test_a_build_without_the_upload_flow_signs_nothing(self):
        """Only a csprogs carrying the upload code (CODE_MARK) is taken: a lobby file or a release without it is not."""
        self.lobby.write_bytes(b'an older lobby build')
        self.refused(self.send(code=hashlib.sha256(b'an older lobby build').hexdigest()), 403, 'Update your game')
        rel = b'csprogs of release 0.1.50, no upload flow'
        blake = hashlib.blake2b(rel, digest_size=32).hexdigest()
        (self.releases / '0.1.50').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'worldofsurf/csprogs.dat', 'hash': blake, 'size': len(rel), 'platform': 'all', 'exec': False}]}
        (self.releases / '0.1.50' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        self.objects = {'https://dl.example/u/objects/%s/%s' % (blake[:2], blake): rel}
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        for _ in range(300):
            with contextlib.closing(sqlite3.connect(self.store)) as db:
                if db.execute('SELECT 1 FROM codes WHERE blake = ?', (blake,)).fetchone(): break
            time.sleep(0.01)
        self.refused(self.post(c, self.game_body(body, n, code=hashlib.sha256(rel).hexdigest())), 403, 'Update your game')
        self.assertEqual(len(self.fetched), 1)                  # known now: not fetched again

    def test_the_tool_says_how_it_came_not_what_made_it(self):
        """Any linked key can sign any file with a public game code: a TAS flag in the header names nothing more."""
        j = self.send(body=rec(extra='flags %d\n' % (4194304 | 256 | 1))).get_json()
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT tool FROM runs WHERE id = ?', (j['id'],)).fetchone()[0], svc.GAME_TOOL)

    def test_the_web_form_cannot_type_the_games_label(self):
        c, _ = self.sign_in(ALICE)
        j = self.upload(c, rec(extra='comment typed\n'), tool=svc.GAME_TOOL.upper()).get_json()
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT tool FROM runs WHERE id = ?', (j['id'],)).fetchone()[0], svc.GAME_TOOL.upper() + ' (typed)')
        j = self.upload(c, rec(extra='comment typed 2\n'), tool=svc.GAME_TOOL_AUTO).get_json()     # P1712's label too
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT tool FROM runs WHERE id = ?', (j['id'],)).fetchone()[0], svc.GAME_TOOL_AUTO + ' (typed)')

    def test_the_owner_can_refuse_any_build(self):
        """deny-code stops a build the service would take (here the lobby's), until allow-code."""
        self.assertEqual(self.cli('deny-code', self.code)[0], 0)
        self.refused(self.send(), 403, 'Update your game')
        self.assertEqual(self.cli('allow-code', self.code)[0], 0)
        self.assertEqual(self.send(body=rec(extra='comment again\n')).get_json()['ok'], 1)

    def test_an_error_handlers_refusal_reads_the_body_too(self):
        """ops review 3: surfd.db unreadable (the keylinks read raises) went out through the error handler undrained."""
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute('DROP TABLE keylinks')
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        data = self.game_body(body, n)
        stream = io.BytesIO(data)
        r = c.post('/tasup/upload', content_type=svc.GAME_MIME,
                   environ_overrides={'wsgi.input': stream, 'CONTENT_LENGTH': str(len(data))})
        self.refused(r, 503, 'cannot tell right now')
        self.assertEqual(stream.tell(), len(data))

    def test_a_refusal_before_the_file_reads_the_rest_of_the_body(self):
        """nginx may still be writing the body: a reply then can reach the game as a 502 (ops review 2)."""
        c, body = self.app.test_client(), rec()
        forged = '%08x' % int(self.clock.t) + '0' * 24
        data = self.game_body(body, forged)
        stream = io.BytesIO(data)
        r = c.post('/tasup/upload', content_type=svc.GAME_MIME,
                   environ_overrides={'wsgi.input': stream, 'CONTENT_LENGTH': str(len(data))})
        self.refused(r, 409, 'not this file')
        self.assertEqual(stream.tell(), len(data))

    def test_codes_are_not_stored(self):
        c = self.app.test_client()
        for i in range(5): self.assertEqual(self.challenge(c, b'%d' % i)['ok'], 1)
        with contextlib.closing(sqlite3.connect(self.store)) as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM nonces').fetchone()[0], 0)

    def test_unknown_game_code_is_told_to_update(self):
        self.refused(self.send(code='ab' * 32), 403, 'Update your game')

    def test_a_wrong_signature_is_refused(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        good = self.game_body(body, n)
        bad = good.replace(b'sig ' + good.split(b'sig ')[1][:4], b'sig 0000', 1)
        self.refused(self.post(c, bad), 403, 'did not check out')

    def test_a_zone_publish_style_proof_is_not_an_upload_proof(self):
        """The raw nonce signed (as zone publishing signs its own) is no proof here: game_nonce names the purpose."""
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        self.refused(self.post(c, self.game_body(body, n, signed=n)), 403, 'did not check out')

    def test_the_proof_names_the_file(self):
        """A signature made for one file does not carry another (the header and code name the second)."""
        c, a, b = self.app.test_client(), rec(), rec(extra='comment b\n')
        n = self.challenge(c, b)['nonce']
        self.refused(self.post(c, self.game_body(b, n, sha=hashlib.sha256(a).hexdigest(), head_sha=hashlib.sha256(b).hexdigest())),
                     403, 'did not check out')

    def test_a_refused_proof_does_not_spend_the_code(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        for _ in range(3): self.refused(self.post(c, self.game_body(body, n, code='ab' * 32)), 403, 'Update')
        self.refused(self.post(c, self.game_body(body, n, seed=SEED_NOBODY)), 403, 'Link')
        self.assertEqual(self.post(c, self.game_body(body, n)).get_json()['ok'], 1)

    def test_unlinked_and_banned_keys(self):
        self.refused(self.send(seed=SEED_NOBODY), 403, 'Link your Steam account first')
        self.refused(self.send(seed=SEED_BANNED), 403, 'cannot upload')

    def test_no_proof_and_web_form_unchanged(self):
        c = self.app.test_client()
        self.refused(self.post(c, rec()), 400, 'no account proof')
        r = self.upload(c, rec())                    # the form still needs a Steam session
        self.assertEqual(r.status_code, 401)

    def test_refusals_from_the_checker_come_back_as_200(self):
        r = self.send(body=edited_speed())
        j = r.get_json()
        self.assertEqual((r.status_code, j['ok']), (200, 1), j)
        self.assertEqual(j['state'], 'held')
        self.refused(self.send(body=b'not a recording'), 400, 'not a FTESURF-REC')

    def test_a_released_csprogs_is_learned_from_its_manifest(self):
        rel = b'csprogs of release 0.1.60 ' + svc.CODE_MARK
        blake = hashlib.blake2b(rel, digest_size=32).hexdigest()
        (self.releases / '0.1.60').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'ftesurf/csprogs.dat', 'hash': blake, 'size': len(rel), 'platform': 'all', 'exec': False}]}
        (self.releases / '0.1.60' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        url = 'https://dl.example/u/objects/%s/%s' % (blake[:2], blake)
        self.objects = {url: rel}
        code = hashlib.sha256(rel).hexdigest()
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']        # starts learning it in the background
        for _ in range(200):
            with contextlib.closing(sqlite3.connect(self.store)) as db:
                if db.execute('SELECT sha FROM codes WHERE blake = ?', (blake,)).fetchone(): break
            time.sleep(0.01)
        self.assertEqual(self.fetched, [url])
        j = self.post(c, self.game_body(body, n, code=code)).get_json()
        self.assertEqual((j['ok'], j['state']), (1, 'shown'), j)

    def test_a_release_object_with_other_bytes_is_not_learned(self):
        rel = b'csprogs of release 0.1.61 ' + svc.CODE_MARK
        blake = hashlib.blake2b(rel, digest_size=32).hexdigest()
        (self.releases / '0.1.61').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'ftesurf/csprogs.dat', 'hash': blake, 'size': len(rel), 'platform': 'all', 'exec': False}]}
        (self.releases / '0.1.61' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        self.objects = {'https://dl.example/u/objects/%s/%s' % (blake[:2], blake): b'something else'}
        c, code = self.app.test_client(), hashlib.sha256(rel).hexdigest()
        def settle(k):
            for _ in range(300):
                if len(self.fetched) >= k and not any(t.name != 'MainThread' and t.is_alive() for t in threading.enumerate()): return
                time.sleep(0.01)
        for k in range(1, svc.CODE_TRIES + 1):
            body = rec(extra='comment try %d\n' % k)
            n = self.challenge(c, body)['nonce']; settle(k)
            # flow review: a release that could not be read yet is "try again", not "update your game"
            if k < svc.CODE_TRIES: self.refused(self.post(c, self.game_body(body, n, code=code)), 503, 'still reading')
            self.clock.t += svc.CODE_RETRY_MAX + 1     # past the doubled wait
        self.assertEqual(len(self.fetched), svc.CODE_TRIES)
        body = rec(extra='comment last\n')
        n = self.challenge(c, body)['nonce']
        self.refused(self.post(c, self.game_body(body, n, code=code)), 403, 'Update your game')   # given up on it

    def test_an_oversized_body_is_refused_before_it_is_read(self):
        c = self.app.test_client()
        r = c.post('/tasup/upload', data=b'x' * 16, content_type=svc.GAME_MIME,
                   environ_overrides={'CONTENT_LENGTH': str(svc.MAX_FORM + 1)})   # the client would send 16
        self.refused(r, 413, 'over 8 MB')

    def test_the_owner_allows_and_denies_a_build(self):
        dev = hashlib.sha256(b'an owner dev build').hexdigest()
        self.refused(self.send(code=dev), 403, 'Update your game')
        self.assertEqual(self.cli('allow-code', dev.upper(), '--note', 'lex dev')[0], 0)
        self.assertIn('manual: lex dev', self.cli('codes')[1])
        self.assertEqual(self.send(code=dev, body=rec(extra='comment dev\n')).get_json()['ok'], 1)
        self.assertEqual(self.cli('deny-code', dev)[0], 0)
        self.refused(self.send(code=dev, body=rec(extra='comment dev2\n')), 403, 'Update your game')
        self.assertEqual(self.cli('allow-code', 'nothex')[0], 1)

    def test_a_network_outage_never_gives_up_a_release(self):
        """ops review 2: three failed fetches said "update your game" until a restart. Network failures retry, doubling
        to an hour, and the answer stays "try again"; the release is learned once the mirror answers."""
        rel = b'csprogs of release 0.1.62 ' + svc.CODE_MARK
        blake = hashlib.blake2b(rel, digest_size=32).hexdigest()
        (self.releases / '0.1.62').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'ftesurf/csprogs.dat', 'hash': blake, 'size': len(rel), 'platform': 'all', 'exec': False}]}
        (self.releases / '0.1.62' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        self.objects = {}                                            # every fetch raises KeyError: the network is down
        c, code = self.app.test_client(), hashlib.sha256(rel).hexdigest()
        def settle(k):
            for _ in range(300):
                if len(self.fetched) >= k and not any(t.name != 'MainThread' and t.is_alive() for t in threading.enumerate()): return
                time.sleep(0.01)
        for k in range(1, 6):
            body = rec(extra='comment out %d\n' % k)
            n = self.challenge(c, body)['nonce']; settle(k)
            self.refused(self.post(c, self.game_body(body, n, code=code)), 503, 'still reading')
            self.clock.t += svc.CODE_RETRY_MAX + 1
        self.objects = {'https://dl.example/u/objects/%s/%s' % (blake[:2], blake): rel}   # back
        body = rec(extra='comment back\n')
        n = self.challenge(c, body)['nonce']; settle(6)
        self.assertEqual(self.post(c, self.game_body(body, n, code=code)).get_json()['ok'], 1)

    def test_a_release_with_a_csprogs_a_platform_learns_both(self):
        """A Windows-only release carries Linux's older csprogs beside the new one (updatefeed merge_shared)."""
        new, old = b'win csprogs ' + svc.CODE_MARK, b'linux csprogs ' + svc.CODE_MARK
        bn, bo = (hashlib.blake2b(x, digest_size=32).hexdigest() for x in (new, old))
        (self.releases / '0.1.63').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'ftesurf/csprogs.dat', 'hash': bn, 'size': len(new), 'platform': 'win64', 'exec': False},
                         {'path': 'ftesurf/csprogs.dat', 'hash': bo, 'size': len(old), 'platform': 'linux64', 'exec': False}]}
        (self.releases / '0.1.63' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        self.objects = {'https://dl.example/u/objects/%s/%s' % (b[:2], b): x for b, x in ((bn, new), (bo, old))}
        c = self.app.test_client()
        self.challenge(c, b'warm')
        for _ in range(300):
            with contextlib.closing(sqlite3.connect(self.store)) as db:
                if db.execute('SELECT COUNT(*) FROM codes WHERE blake IN (?, ?)', (bn, bo)).fetchone()[0] == 2: break
            time.sleep(0.01)
        for k, x in enumerate((new, old)):
            self.assertEqual(self.send(code=hashlib.sha256(x).hexdigest(), body=rec(extra='comment p%d\n' % k)).get_json()['ok'], 1)

    def test_an_object_the_mirror_says_is_gone_is_given_up(self):
        """flow review 3: a 404 counted as an outage, so an unknown code got "try again" forever."""
        import urllib.error
        rel = b'csprogs of release 0.1.64 ' + svc.CODE_MARK
        blake = hashlib.blake2b(rel, digest_size=32).hexdigest()
        (self.releases / '0.1.64').mkdir()
        pay = {'hash_algo': 'blake2b-256', 'object_layout': 'objects/{h0h1}/{hash}', 'mirrors': ['https://dl.example/u'],
               'files': [{'path': 'ftesurf/csprogs.dat', 'hash': blake, 'size': len(rel), 'platform': 'all', 'exec': False}]}
        (self.releases / '0.1.64' / 'update.json').write_text(json.dumps({'payload': json.dumps(pay), 'signature': 'x'}))
        def gone(url, cap):
            self.fetched.append(url)
            raise urllib.error.HTTPError(url, 404, 'Not Found', {}, None)
        self.app = self.game_app(fetch=gone)
        c, code = self.app.test_client(), 'cd' * 32
        def settle(k):
            for _ in range(300):
                if len(self.fetched) >= k and not any(t.name != 'MainThread' and t.is_alive() for t in threading.enumerate()): return
                time.sleep(0.01)
        for k in range(1, svc.CODE_TRIES + 1):
            self.challenge(c, b'%d' % k); settle(k)
            self.clock.t += svc.CODE_RETRY_MAX + 1
        self.refused(self.send(code=code), 403, 'Update your game')

    def test_lobby_backups_are_the_newest_two(self):
        """csprogs.dat.pre* (a lobby deploy's copy of the build it replaced): the newest LOBBY_BACKUPS of them sign."""
        import os
        d = self.lobby.parent
        olds = []
        for i, name in enumerate(('csprogs.dat.pre321-x', 'csprogs.dat.pre1685-y', 'csprogs.dat.pre1692-z')):
            (d / name).write_bytes(b'lobby build %d ' % i + svc.CODE_MARK); os.utime(d / name, (1000 + i, 1000 + i))
            olds.append(hashlib.sha256(b'lobby build %d ' % i + svc.CODE_MARK).hexdigest())
        (d / 'csprogs.dat.prev').write_bytes(b'stale prev ' + svc.CODE_MARK); os.utime(d / 'csprogs.dat.prev', (2000, 2000))
        self.app = self.game_app(game_files=[str(self.lobby), str(d / 'csprogs.dat.pre[0-9]*')])
        self.refused(self.send(code=olds[0]), 403, 'Update your game')                  # the oldest: not taken
        self.refused(self.send(code=hashlib.sha256(b'stale prev ' + svc.CODE_MARK).hexdigest(), body=rec(extra='comment p\n')),
                     403, 'Update your game')                                           # .prev is not a deploy's copy
        for k, code in enumerate(olds[1:]):
            self.assertEqual(self.send(code=code, body=rec(extra='comment %d\n' % k)).get_json()['ok'], 1)

    def test_the_fast_verifier_agrees_with_ed25519_py(self):
        """ed25519_verifier (the cryptography library where installed): the same answers, small-order keys refused."""
        v = svc.ed25519_verifier()
        msg = b'FTESURF-ACCT 1 test'
        sig = ed.sign(SEED_ALICE, msg)
        pub = ed.publickey(SEED_ALICE)
        self.assertTrue(v(pub, msg, sig))
        self.assertFalse(v(pub, msg + b'x', sig))
        self.assertFalse(v(ed.publickey(SEED_BOB), msg, sig))
        self.assertFalse(v(bytes(32), msg, bytes(64)))              # y = 0: the order-4 point
        # review 5: non-canonical encodings of small-order points, which OpenSSL reduces mod p and would verify a
        # textbook forgery under (R = [r]B, s = r); ed25519.py cannot decode them, so they are refused before
        p = 2 ** 255 - 19
        for y, sign in ((1, 1), (p + 1, 0), (p + 1, 1), (p, 0), (p, 1)):
            enc = bytearray((y & (2 ** 255 - 1)).to_bytes(32, 'little')); enc[31] |= sign << 7
            r = 12345
            R = ed._point_compress(ed._point_mul(r, ed.G))
            self.assertFalse(v(bytes(enc), msg, R + r.to_bytes(32, 'little')), (y, sign))
        app = self.game_app(verify=None)                            # the service's own verifier, end to end
        c, body = app.test_client(), rec()
        n = c.post('/tasup/api/game/challenge', json={'sha': hashlib.sha256(body).hexdigest()}).get_json()['nonce']
        self.assertEqual(self.post(c, self.game_body(body, n)).get_json()['ok'], 1)

    def test_one_account_cannot_fill_everyones_budget(self):
        """review 5: one linked account's verified proofs from many addresses filled the shared minute."""
        saved = svc.GAME_ACCOUNT, svc.GAME_ALL; svc.GAME_ACCOUNT, svc.GAME_ALL = 2, 4
        try:
            for k in range(2): self.assertEqual(self.send(seed=SEED_BOB, body=rec(extra='comment b%d\n' % k)).get_json()['ok'], 1)
            self.refused(self.send(seed=SEED_BOB, body=rec(extra='comment b9\n')), 429, 'busy')       # Bob's own minute
            self.assertEqual(self.send(body=rec(extra='comment a1\n')).get_json()['ok'], 1)           # Alice still goes
        finally:
            svc.GAME_ACCOUNT, svc.GAME_ALL = saved

    def test_a_ban_is_told_only_after_a_valid_proof(self):
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        good = self.game_body(body, n, seed=SEED_BANNED)
        bad = good.replace(b'sig ' + good.split(b'sig ')[1][:4], b'sig 0000', 1)
        self.refused(self.post(c, bad), 403, 'did not check out')
        self.refused(self.post(c, good), 403, 'cannot upload')

    def test_junk_does_not_spend_everyones_budget(self):
        """attack review 4: junk from many addresses emptied the shared minute; only proofs of an account count now."""
        saved = svc.GAME_ALL; svc.GAME_ALL = 2
        try:
            for k in range(4): self.refused(self.send(seed=SEED_NOBODY, body=rec(extra='comment j%d\n' % k)), 403, 'Link')
            self.assertEqual(self.send().get_json()['ok'], 1)
            self.assertEqual(self.send(body=rec(extra='comment second\n')).get_json()['ok'], 1)
            self.refused(self.send(body=rec(extra='comment third\n')), 429, 'busy')
        finally:
            svc.GAME_ALL = saved

    def test_game_requests_are_rate_limited_per_address(self):
        c = self.app.test_client()
        for i in range(svc.PEER_GAME): self.assertEqual(self.challenge(c, b'%d' % i)['ok'], 1)
        j = self.challenge(c, b'one more')
        self.assertEqual((j['ok'], j['status']), (0, 429))
        self.clock.t += 60
        self.assertEqual(self.challenge(c, b'next minute')['ok'], 1)

    def test_a_used_code_outlives_the_steam_nonce_prune(self):
        """The sign-in route prunes its nonces after 480 s; a game code is good for 600 s and stays spent."""
        c, body = self.app.test_client(), rec()
        n = self.challenge(c, body)['nonce']
        self.assertEqual(self.post(c, self.game_body(body, n)).get_json()['ok'], 1)
        self.clock.t += 500
        self.sign_in(BOB)
        self.refused(self.post(c, self.game_body(body, n)), 409, 'was used')


class CourseFinder(Service):
    """P1700: the site's navigation, the map picker and the map page (thumbnail, named courses)."""

    def setUp(self):
        super().setUp()
        self.meta = Path(self.tmp.name) / 'mapmeta.txt'
        self.meta.write_text('FTESURF-MAPMETA 1\n# meta <name> ...\n'
                             'meta surf_sandtrap2 2 1 0 4 5 208 f119c37b-216f-4588-b8c3-4e2d379aa661 1 rank 2 x 10 36\n'
                             'meta surf_staged 3 0 6 1 5 209 - 1 rank 3 x 10 37\n'
                             'variant surf_sandtrap2 surf_sandtrap2_css\n'
                             'meta bad<name> 1 1 0 0 5 1 - 1 rank 1 x 1 1\n')
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock,
                                  mapmeta=str(self.meta))

    def test_every_page_carries_the_site_nav(self):
        for path in ('/tasup/', '/tasup/board?map=surf_sandtrap2'):
            h = self.app.test_client().get(path).get_data(as_text=True)
            self.assertIn('href="https://proto.bar/worldofsurf/board/">Leaderboard</a>', h)
            self.assertIn('href="https://proto.bar/worldofsurf/zoning.html">Zoning</a>', h)
            self.assertIn('<a href="/tasup/" aria-current="page">TAS uploads</a>', h)
            self.assertIn('href="https://play.proto.bar/admin/">Log in</a>', h)     # P1820: the site's two pills
            self.assertIn('href="https://proto.bar/worldofsurf/#download">Download</a>', h)

    def test_the_finder_lists_the_known_maps(self):
        h = self.app.test_client().get('/tasup/').get_data(as_text=True)
        self.assertIn('list="tasup-maps"', h)
        self.assertIn('<option value="surf_sandtrap2">', h)
        self.assertIn('<option value="surf_staged">', h)
        self.assertNotIn('bad', h.split('<datalist')[1].split('</datalist>')[0])
        self.assertNotIn('type="number"', h)                                   # no bare course number any more

    def test_a_map_page_shows_its_picture_and_named_courses(self):
        r = self.app.test_client().get('/tasup/board?map=surf_sandtrap2')
        h = r.get_data(as_text=True)
        self.assertIn('<img src="/ftesurf/media/thumbs/f119c37b-216f-4588-b8c3-4e2d379aa661.jpg"', h)
        for t, name in enumerate(('Main', 'Bonus 1', 'Bonus 2', 'Bonus 3', 'Bonus 4')):
            self.assertIn('track=%d"%s>%s</a>' % (t, ' aria-current="page"' if t == 0 else '', name), h)
        self.assertNotIn('Bonus 5', h)
        self.assertIn("img-src 'self'", r.headers['Content-Security-Policy'])
        h = self.app.test_client().get('/tasup/board?map=surf_sandtrap2&track=4').get_data(as_text=True)
        self.assertIn('track=4" aria-current="page">Bonus 4</a>', h)

    def test_a_staged_map_says_its_main_course_is_whole(self):
        h = self.app.test_client().get('/tasup/board?map=surf_staged').get_data(as_text=True)
        self.assertIn('all 6 stages', h)
        self.assertIn('track=0&amp;leg=6">Stage 6</a>', h)
        self.assertIn('>Bonus 1</a>', h)
        self.assertNotIn('<img', h)                                             # no thumbnail id: no picture

    def test_a_map_outside_the_list_still_has_its_board(self):
        h = self.app.test_client().get('/tasup/board?map=surf_unknown&track=2').get_data(as_text=True)
        self.assertIn('not in the map list', h)
        self.assertIn('track=2" aria-current="page">Bonus 2</a>', h)
        self.assertIn('>Main</a>', h)

    def test_a_map_page_keeps_the_way_to_upload(self):
        """Lex, 21 Nov: picking a map lost the sign-in and the upload form."""
        h = self.app.test_client().get('/tasup/board?map=surf_sandtrap2&track=4').get_data(as_text=True)
        self.assertIn('Sign in with Steam to upload', h)
        c, _ = self.sign_in(ALICE)
        h = c.get('/tasup/board?map=surf_sandtrap2&track=4').get_data(as_text=True)
        self.assertIn('action="/tasup/upload" enctype="multipart/form-data"', h)
        self.assertIn('name="csrf"', h)
        r = self.upload(c, rec(), json_reply=False)          # the form posted from the map page uploads as from the front
        self.assertEqual(r.status_code, 303)

    def test_the_map_comes_first_then_the_upload(self):
        """Lex, 21 Nov: step 1 the map, step 2 the upload; the map page keeps the front page's text."""
        for path in ('/tasup/', '/tasup/board?map=surf_sandtrap2&track=4'):
            h = self.app.test_client().get(path).get_data(as_text=True)
            self.assertIn('<h1>Uploaded TAS records</h1>', h)
            self.assertLess(h.index('1. Pick a map'), h.index('list="tasup-maps"'))
            self.assertLess(h.index('list="tasup-maps"'), h.index('2. Upload your run'))
            self.assertLess(h.index('2. Upload your run'), h.index('Sign in with Steam to upload'))

    def test_no_mapmeta_still_works(self):
        app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock)
        self.assertEqual(app.test_client().get('/tasup/board?map=surf_sandtrap2').status_code, 200)
        self.assertIn('<datalist id="tasup-maps"></datalist>', app.test_client().get('/tasup/').get_data(as_text=True))


KSF_HEAD = ('runid ksf-bdb1525ceaed47b6c518\nforeign ksf bdb1525ceaed47b6c5187c714efc65bf7c5d30e6c2927508519c32d52004f23b\n'
            'mapbuild unknown\nksfdemo 2 93 615 FW\nksfground 0\nksfmoves 0\nksftime 1.200000000')


class PublicReplays(Service):
    """P1798: importer header lines are no refusal; an upload whose motion is a public replay's is (Rounin, 24 Nov).
    Every Service test runs here too, with the comparison on."""

    def setUp(self):
        super().setUp()
        d = Path(self.tmp.name)
        self.roots = {k: d / ('rep_' + k) for k in ('run', 'ksf', 'momentum')}
        for r in self.roots.values(): r.mkdir()
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute('CREATE TABLE replays (id INTEGER PRIMARY KEY, map TEXT, map_dir TEXT, track INTEGER, leg INTEGER, leaf TEXT,'
                       ' tier TEXT, style TEXT, player TEXT, name TEXT, ticks INTEGER, tickrate REAL, runid TEXT, kind TEXT,'
                       ' submitted INTEGER NOT NULL DEFAULT 10)')
            db.execute('CREATE TABLE reviews (id INTEGER PRIMARY KEY, replay_id INTEGER, decision TEXT, at INTEGER)')
        self.end = svc.load_tasplaus().read(text=rec().decode()).end
        self.app = svc.create_app(self.store, self.accounts, self.zdirs, BASE, http=self.fake_http, clock=self.clock,
                                  replay_dirs={k: str(v) for k, v in self.roots.items()})
        self.rid = 100

    def public(self, body, kind='ksf', player='76561198057416875', name='agent flwrs', ticks=None, runid='', leaf=None,
               track=0, tickrate=66.66666666666667, write=True, style='clean', tier='ksf'):
        """A surfd replays row and its file; ticks default to the file's own length."""
        self.rid += 1
        tp = svc.load_tasplaus()
        if ticks is None: ticks = tp.read(text=body.decode()).end
        leaf = leaf or '%07d_ksf%08x-d39734cf_run.rec' % (ticks, self.rid)
        if write:
            f = self.roots[kind] / 'synth' / ('main' if track == 0 else 'bonus_%d' % track) / leaf
            f.parent.mkdir(parents=True, exist_ok=True); f.write_bytes(body)
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
            db.execute("INSERT INTO replays VALUES (?, 'synth', 'synth', ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, 10)",
                       (self.rid, track, leaf, tier, style, player, name, ticks, tickrate, runid, kind))
        return self.rid

    def test_importer_lines_alone_are_no_refusal(self):
        """Rounin's case: a bot's run on a downloaded KSF replay's header, its own motion."""
        self.public(rec(*variant(vw=3.0)))   # another motion on the course
        c, _ = self.sign_in(ALICE)
        for i, extra in enumerate((KSF_HEAD, 'momdemo 4017998251465ca2\nmomquality 1', 'runid mom-4017998251465ca2')):
            r = self.upload(c, rec(extra=extra + '\ncomment %d' % i))
            self.assertEqual((r.status_code, r.get_json().get('state')), (200, 'shown'), r.get_json())

    def test_a_reheaded_public_replay_is_refused(self):
        """BACKLOG P1640's falsifier: a board replay re-headed (importer lines gone) is "the motion of <player>'s run"."""
        rid = self.public(rec(extra=KSF_HEAD))
        c, _ = self.sign_in(ALICE)
        for body in (rec(), rec(extra=KSF_HEAD), rec(extra='owner alice\ncomment mine')):
            r = self.upload(c, body)
            self.assertEqual(r.status_code, 409, r.get_json())
            self.assertIn("motion of agent flwrs's KSF run on this course (replay %d)" % rid, r.get_json()['error'])
        self.assertEqual(self.cli('list', '--state', 'all')[1], '')   # nothing kept

    def test_each_kind_and_a_shifted_copy(self):
        rows, fin = fx.simulate()
        moved = [(t, [o[0] + 500.0, o[1] - 20.0, o[2] + 3.0], v) for t, o, v in rows]   # the same motion elsewhere
        for kind, label in (('momentum', 'Momentum'), ('run', 'World of Surf')):
            with self.subTest(kind=kind):
                self.tearDown(); self.setUp()
                self.public(rec(), kind=kind, name='Bob')
                c, _ = self.sign_in(ALICE)
                r = self.upload(c, rec(moved, fin))
                self.assertEqual(r.status_code, 409, r.get_json())
                self.assertIn("Bob's %s run" % label, r.get_json()['error'])

    def test_the_named_replay_is_compared_whatever_its_length(self):
        """The runid's replay even when its row's length is outside the window (the nearest-in-length list)."""
        self.public(rec(extra=KSF_HEAD), ticks=5000, runid='ksf-bdb1525ceaed47b6c518')
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec(extra=KSF_HEAD)).status_code, 409)
        self.assertEqual(self.upload(c, rec(extra='comment no runid')).get_json().get('state'), 'shown')   # not named, not near

    def test_own_public_replay_and_other_courses_are_not_claims(self):
        self.public(rec(), player=ALICE, name='Alice')                       # the uploader's own run
        self.public(rec(), track=2)                                          # another course
        self.public(rec(), tickrate=100.0)                                   # another tick rate is another board
        self.public(rec(), write=False)                                      # a row whose file is gone
        self.public(rec(), leaf='../../../synth/main/escape_run.rec')        # outside the grammar
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual((r.status_code, r.get_json().get('state')), (200, 'shown'), r.get_json())

    def test_an_unreadable_replay_is_passed_over(self):
        self.public(b'FTESURF-REC 14\nmap synth\n' + b'\xff' * 64, ticks=80)   # no samples, not utf-8
        self.public(rec(*variant(vw=3.0)))
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec()).get_json().get('state'), 'shown')

    def test_one_players_many_rows_do_not_hide_the_copied_one(self):
        """Review 1: the per-player cap applies before the limit, and rows whose file is gone do not use up the reads."""
        for i in range(40):
            self.public(rec(), player='76561198000000099', ticks=self.end, write=False)   # a grinder's archive, files gone
        for i in range(20):
            self.public(rec(), player='7656119800000%04d' % (200 + i), ticks=self.end, write=False)
        rid = self.public(rec(), name='Carol', ticks=self.end + 5)
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual(r.status_code, 409, r.get_json())
        self.assertIn('(replay %d)' % rid, r.get_json()['error'])

    def test_files_read_stop_at_the_candidate_count(self):
        others = [self.public(rec(*variant(vw=2.5 + i * 0.25)), player='7656119800000%04d' % (300 + i)) for i in range(svc.PUB_CANDIDATES)]
        self.public(rec(), name='Dave', ticks=self.end + 25)   # farther than the 8 already read: not compared
        c, _ = self.sign_in(ALICE)
        self.assertEqual(self.upload(c, rec()).get_json().get('state'), 'shown')
        self.assertEqual(len(others), svc.PUB_CANDIDATES)

    def test_another_bots_lobby_run_is_held_not_refused(self):
        rid = self.public(rec(), kind='run', style='tas', name='Bot')
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual((r.status_code, r.get_json().get('state')), (200, 'held'), r.get_json())
        self.assertIn('public replay %d' % rid, json.dumps(r.get_json()['reasons']))
        self.assertNotIn('Bot', json.dumps(r.get_json()))

    def test_hidden_replays_are_compared_but_never_named(self):
        """Review 2/3: a lobby replay surfd does not serve (banned owner; a review reject at or after it was submitted) is
        held unnamed; an older reject, or an import, is public and refused by name."""
        c, _ = self.sign_in(ALICE)
        cases = [(dict(kind='run', player=BANNED, name='Mallory'), None, 'held'),
                 (dict(kind='run', name='Rejected'), 20, 'held'),
                 (dict(kind='run', name='Before'), 5, 409),     # the review is older than the replay's submission
                 (dict(kind='ksf', player=BANNED, name='Imported'), None, 409)]
        for i, (row, reject_at, want) in enumerate(cases):
            with self.subTest(row=row['name']):
                with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute('DELETE FROM replays')
                rid = self.public(rec(), **row)
                if reject_at is not None:
                    with contextlib.closing(sqlite3.connect(self.accounts)) as db, db:
                        db.execute("INSERT INTO reviews (replay_id, decision, at) VALUES (?, 'reject', ?)", (rid, reject_at))
                r = self.upload(c, rec(extra='comment %d' % i))
                got = r.get_json().get('state') if r.status_code == 200 else r.status_code
                self.assertEqual(got, want, r.get_json())
                if want == 'held':
                    self.assertNotIn(row['name'], json.dumps(r.get_json()))
                    self.assertIn('close to the motion of public replay %d' % rid, json.dumps(r.get_json()['reasons']))
                else:
                    self.assertIn(row['name'], r.get_json()['error'])

    def test_much_shorter_than_the_replay_it_follows_is_held_not_refused(self):
        """Review 2: a tool improving a seed run may stay within the match band; review 3: only past the matcher's shift
        window (a copy's end line can be moved within it)."""
        body, far = rec(), svc.COPY_SHIFTS + 8
        slower = body.replace(b'\nend %d ' % self.end, b'\nend %d ' % (self.end + far))
        self.assertNotEqual(slower, body)
        rid = self.public(slower, runid='ksf-bdb1525ceaed47b6c518')
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec(extra=KSF_HEAD))
        self.assertEqual((r.status_code, r.get_json().get('state')), (200, 'held'), r.get_json())
        self.assertIn("public replay %d (another player's, %d ticks long against %d)" % (rid, self.end + far, self.end),
                      json.dumps(r.get_json()['reasons']))
        self.assertEqual(self.upload(c, slower.replace(b'track 0\n', b'track 0\ncomment slower\n')).status_code, 409)   # its own length
        near = slower.replace(b'\nend %d ' % (self.end + far), b'\nend %d ' % (self.end + far - svc.COPY_SHIFTS))
        self.assertEqual(self.upload(c, near.replace(b'track 0\n', b'track 0\ncomment near\n')).status_code, 409)   # within the window

    def test_the_shorter_hold_needs_the_zones_to_vouch(self):
        """Review 4: the boundary is exactly COPY_SHIFTS + 1 ticks; a copy cut short (the checker: never reaches the end)
        and a course without zones get no exemption."""
        c, _ = self.sign_in(ALICE)
        base = rec()
        def longer(k): return base.replace(b'\nend %d ' % self.end, b'\nend %d ' % (self.end + k))
        for k, want in ((svc.COPY_SHIFTS + 1, 409), (svc.COPY_SHIFTS + 2, 'held')):
            with self.subTest(k=k):
                with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute('DELETE FROM replays')
                self.public(longer(k))
                r = self.upload(c, rec(extra='comment k%d' % k))
                self.assertEqual(r.get_json().get('state') if r.status_code == 200 else r.status_code, want, r.get_json())
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute('DELETE FROM replays')
        self.public(base)
        cut = base.replace(b'\nend %d ' % self.end, b'\nend %d ' % (self.end - svc.COPY_SHIFTS - 9))
        r = self.upload(c, cut)
        self.assertEqual(r.status_code, 409, r.get_json())   # held only if the zones vouched for its finish
        rows, fin = fx.simulate()
        other = rec(rows, fin).replace(b'track 0\n', b'track 3\n')   # a course with no zone file
        self.public(longer(svc.COPY_SHIFTS + 8).replace(b'track 0\n', b'track 3\n'), track=3)
        r = self.upload(c, other)
        self.assertEqual(r.status_code, 409, r.get_json())

    def test_dropped_or_suspect_notes_void_the_shorter_hold(self):
        """Review 5: 250 junk samples before t=0 push the checker's zone notes past its 200 kept (counted in unlisted);
        a position jump into the end zone is suspect. Either way a cut copy is refused, not held."""
        rows, fin = fx.simulate()
        R = fx.RATE
        self.public(rec())
        cut = self.end - svc.COPY_SHIFTS - 9
        t0, o0 = rows[0][0], rows[0][1]
        pad = [(round(t0 - (k + 1) * R, 6), [o0[0], o0[1], o0[2] - (4000.0 + rows[0][2][2]) * 0.5 * R],
                [0.0, 0.0, -4000.0 if k % 2 else 4000.0]) for k in range(250)][::-1]
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec(pad + list(rows), fin).replace(b'\nend %d ' % self.end, b'\nend %d ' % cut))
        self.assertEqual(r.status_code, 409, r.get_json())
        jump = [(t, [o[0] + (500.0 if t >= cut * R else 0.0), o[1], o[2]], v) for t, o, v in rows]
        r = self.upload(c, rec(jump, fin).replace(b'\nend %d ' % self.end, b'\nend %d ' % cut))
        self.assertIn(r.status_code, (409, 422), r.get_json())   # refused as the copy, or by the physics check

    def test_files_that_do_not_parse_leave_the_count(self):
        """Review 4: ten nearer files that read but have no end do not use up the 8 reads."""
        for i in range(10):
            self.public(rec().split(b'\nend ')[0] + b'\n', player='7656119800000%04d' % (400 + i), ticks=self.end)
        rid = self.public(rec(), name='Erin', ticks=self.end + 3)
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual(r.status_code, 409, r.get_json())
        self.assertIn('(replay %d)' % rid, r.get_json()['error'])

    def test_the_time_budget_and_size_cap_pass_files_over(self):
        self.public(rec())
        c, _ = self.sign_in(ALICE)
        for name, value in (('PUB_BUDGET', -1.0), ('PUB_BYTES', 64)):
            with self.subTest(name=name):
                keep = getattr(svc, name); setattr(svc, name, value)
                try:
                    with self.assertLogs(self.app.logger, 'WARNING') as logs:
                        r = self.upload(c, rec(extra='comment %s' % name))
                finally:
                    setattr(svc, name, keep)
                self.assertEqual(r.get_json().get('state'), 'shown', r.get_json())   # not compared: no claim
                self.assertIn('out of time' if name == 'PUB_BUDGET' else 'not read', '\n'.join(logs.output))

    def test_a_replay_that_fails_to_read_is_logged_and_passed_over(self):
        self.public(rec())
        real, calls = svc.motion_series, []
        def flaky(run, *a):
            calls.append(1)
            if len(calls) == 2: raise ValueError('bad replay')   # 1 the upload's own, 2 the replay's
            return real(run, *a)
        svc.motion_series = flaky
        try:
            with self.assertLogs(self.app.logger, 'WARNING') as logs:
                r = self.upload(self.sign_in(ALICE)[0], rec())
        finally:
            svc.motion_series = real
        self.assertEqual(r.get_json().get('state'), 'shown', r.get_json())
        self.assertIn('did not read (ValueError)', '\n'.join(logs.output))

    def test_health_reads_both_stores(self):   # and the replay folders (review 1)
        self.assertEqual(self.app.test_client().get('/tasup/api/health').get_json(), {'ok': 1, 'store': 1, 'accounts': 1, 'replays': 3})

    def test_health_says_when_a_replay_folder_cannot_be_read(self):
        self.roots['momentum'].rmdir()
        r = self.app.test_client().get('/tasup/api/health')
        self.assertEqual((r.status_code, r.get_json()['why']), (503, 'replay folders cannot be read: momentum'))

    def test_surfd_unreadable_holds(self):
        with contextlib.closing(sqlite3.connect(self.accounts)) as db, db: db.execute('DROP TABLE replays')
        c, _ = self.sign_in(ALICE)
        r = self.upload(c, rec())
        self.assertEqual(r.get_json().get('state'), 'held', r.get_json())
        self.assertIn('not compared with the public replays', json.dumps(r.get_json()['reasons']))

    def test_pub_file_stays_in_its_root(self):
        roots = {k: str(v) for k, v in self.roots.items()}
        row = dict(kind='ksf', map_dir='synth', track=3, leg=0, leaf='0000080_ksfabc-1_run.rec')
        f = self.roots['ksf'] / 'synth' / 'bonus_3' / row['leaf']; f.parent.mkdir(parents=True); f.write_bytes(b'x')
        self.assertEqual(svc.pub_file(roots, row), os.path.realpath(f))
        for bad in (dict(row, kind='evidence'), dict(row, leaf='../x.rec'), dict(row, map_dir='..'), dict(row, leaf='a/b.rec'),
                    dict(row, track=0)):
            self.assertIsNone(svc.pub_file(roots, bad), bad)
        (self.roots['ksf'] / 'synth' / 'main').mkdir()
        os.symlink('/etc/hostname', self.roots['ksf'] / 'synth' / 'main' / 'link_run.rec')
        self.assertIsNone(svc.pub_file(roots, dict(row, track=0, leaf='link_run.rec')))


if __name__ == '__main__':
    unittest.main()
