"""Story editor: real menu proofs and writes, entirely inside temporary fixtures."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
HOME = tempfile.TemporaryDirectory(prefix="story-editor-test-")
PATH = Path(HOME.name) / "story.txt"
PATH.with_suffix(".env").write_text("SURFD_KEY=fixture-key\n", encoding="ascii")
env = patch.dict(os.environ, SURFD_HOME=HOME.name, SURFD_ENV=str(PATH.with_suffix(".env")),
                 SURFD_DB=str(PATH.with_suffix(".db")), SURFD_STORY=str(PATH),
                 SURFD_TOOLS=str(ROOT / "tools"), SURFD_KEY="fixture-key", SURFD_STORY_EDITOR="1")
with env:
    sys.path.insert(0, str(ROOT / "tools"))
    import ed25519
    import admin
    os.environ.update(SURFD_ADMIN_HASH=admin.hash_password('editor-fixture', n=2**10),
                      SURFD_ADMIN_SECRET='test-only-' * 6, SURFD_ADMIN_INSECURE_COOKIE='1')
    import surfd as S
    import social
    import story_editor as E
    import story_push

SOURCE = '''// Catalogue note
list story "Story"
chapter "Open"
level surf_one
  bronze finish
level soon // open slot
chapter "Later" unlock 1
level surf_two bonus 2
  silver time 1:10 "Silver time"
  platinum soon
level soon
list events "Events"
chapter "First week"
level surf_one
  dates 2026-12-01 2026-12-03
  mode maxfog
  gold nofail
level soon
'''
MAPS = {m: m for m in ("surf_one", "surf_two", "surf_three", "surf_four")}
NOW = 1796250000
SIDS = [str(76561198000000001 + i) for i in range(4)]
SEEDS = [bytes([i]) * 32 for i in range(1, 5)]
PUBS = [ed25519.publickey(s).hex() for s in SEEDS]


class StoryEditor(unittest.TestCase):
    def setUp(self):
        PATH.write_text(SOURCE, encoding="utf-8")
        PATH.chmod(0o640)
        self.client = S.app.test_client()
        self.db = S.connect()
        self.addCleanup(self.db.close)
        self.enterContext(patch.dict(os.environ, SURFD_STORY_EDITOR="1"))
        self.enterContext(patch.object(S, "map_index", lambda now=None: (MAPS, set(MAPS))))
        self.enterContext(patch.object(S.time, "time", lambda: NOW))
        S._rate.clear()
        for table in ("social_menu_messages", "account_cosmetics", "keylinks", "accounts", "runs"):
            self.db.execute("DELETE FROM " + table)
        for i, sid in enumerate(SIDS[:3]):
            self.db.execute("INSERT INTO accounts (steamid,name,created_at,banned_at) VALUES (?,?,?,?)",
                            (sid, f"fixture{i}", NOW, NOW if i == 2 else 0))
            self.db.execute("INSERT INTO keylinks(pub,steamid,player,linked_at) VALUES(?,?,?,?)",
                            (PUBS[i], sid, str(i) * 32, NOW))
            self.db.execute("INSERT INTO account_cosmetics(steamid,badges) VALUES(?,?)",
                            (sid, 2 if i == 1 else 4))
        self.db.commit()

    def form(self, payload=None, i=0):
        raw = json.dumps(payload, separators=(",", ":"), ensure_ascii=False) if payload is not None else ""
        op, who = ("storyedit", hashlib.sha256(raw.encode()).hexdigest()) if raw else ("list", "-")
        r = self.client.get("/api/social/menu/challenge", query_string={"op": op, "who": who})
        self.assertEqual(r.status_code, 200, r.get_json())
        data = r.get_json()
        self.assertEqual(data.get("ok"), 1, data)
        body = {k: data[k] for k in ("nonce", "expires", "ticket")}
        proof = (social.MENU_STATEMENT % (body["nonce"], op, who)).encode("ascii")
        body.update(op=op, who=who, pub=PUBS[i], sig=ed25519.sign(SEEDS[i], proof).hex())
        if raw:
            body["payload"] = raw
        else:
            body["story"] = "1"
        return body

    def post(self, form, code=200):
        r = self.client.post("/api/social/menu", data=form)
        body = r.get_json()
        self.assertEqual(body.get("status", r.status_code), code, body)
        self.assertEqual(body.get("ok"), int(code == 200), body)
        return body

    def action(self, action="read", lid="story", chapter=0, code=200, **kw):
        return self.post(self.form(dict(action=action, list=lid, chapter=chapter, **kw)), code)

    def test_developer_only_every_request_and_opt_in(self):
        self.assertEqual(self.post(self.form())["story_edit"], 1)
        p = dict(action="read", list="story", chapter=0)
        for i in (1, 2, 3):
            self.assertNotIn("story_edit", self.post(self.form(i=i)))
            self.post(self.form(p, i), 403)
        form = self.form(dict(action="group", list="story", chapter=1, rev=self.action()["rev"], unlock="3", medal=-1))
        self.db.execute("UPDATE account_cosmetics SET badges=0 WHERE steamid=?", (SIDS[0],))
        self.db.commit()
        self.post(form, 403)
        self.assertEqual(PATH.read_text(), SOURCE)
        with patch.dict(os.environ, SURFD_STORY_EDITOR="0"):
            response = self.client.get("/api/social/menu/challenge",
                                       query_string={"op": "storyedit", "who": "0" * 64})
            self.assertEqual(response.get_json()["status"], 403)
            self.post(form, 403)

    def test_fill_hide_relist_and_platinum_preserves_rules_order_other_mode(self):
        s = self.action(lid="events")
        original = s["slots"][0]
        self.assertEqual(original["rules"][2], "nofail")
        s = self.action("slot", lid="events", rev=s["rev"], slot=1, map="surf_three", track=2,
                        off=0, rules=["finish", "", 'time 1:10 "Bientôt!"', "time 0:30"])
        check = PATH.read_text()
        self.assertEqual(check.split('list events')[0], SOURCE.split('list events')[0])
        self.assertIn("level surf_three bonus 2", check)
        self.assertIn("dates 2026-12-01 2026-12-03\n  mode maxfog", check)
        self.assertEqual(s["slots"][0], original)
        course = s["slots"][1]
        for flag in (1, 0):
            s = self.action("slot", lid="events", rev=s["rev"], slot=1, map=course["map"],
                            track=course["track"], off=flag, rules=course["rules"])
            self.assertEqual(s["slots"][1], dict(course, off=flag))
            lists, errors = S.story_parse(PATH.read_text())
            self.assertEqual(errors, [])
            lv = lists[1]["chapters"][0]["levels"][1]
            self.assertEqual(lv["map"], "" if flag else "surf_three")
            if not flag:
                pts, _ = S._story_pts(lv, SIDS[0], {"ms": 20000, "sums": []})
                self.assertEqual(pts, 4)
        self.assertEqual(PATH.stat().st_mode & 0o777, 0o640)

    def test_bulk_unlock_overwrites_only_selected_medal_in_selected_chapter(self):
        s = self.action(chapter=1)
        s = self.action("group", chapter=1, rev=s["rev"], unlock="3", medal=0, rule="finish")
        self.assertEqual((s["unlock"], s["slots"][0]["rules"]), ("3", ["finish", 'time 1:10 "Silver time"', "", "soon"]))
        self.assertEqual(s["slots"][1]["map"], "")
        s = self.action("group", chapter=1, rev=s["rev"], unlock="", medal=0, rule="")
        self.assertEqual((s["unlock"], s["slots"][0]["rules"][0]), ("", ""))
        self.action("group", rev=s["rev"], unlock="1", medal=-1, code=400)

    def test_stale_concurrent_replay_and_tamper_do_not_touch_file(self):
        rev = self.action()["rev"]
        q = dict(action="slot", list="story", chapter=0, rev=rev, slot=2, map="surf_four", track=0,
                 off=0, rules=["finish", "", "", ""])
        a, b = self.form(q), self.form(q)
        tampered = dict(a, payload=a["payload"].replace("surf_four", "surf_three"))
        self.post(tampered, 400)
        with E._locked(PATH):
            self.post(a, 409)
        self.post(a)
        after = PATH.read_bytes()
        self.post(a, 409)  # exact proof replay
        self.post(b, 409)  # independently signed but built from stale revision
        self.assertEqual(PATH.read_bytes(), after)

    def test_counts_follow_named_tiers_and_no_default_medal_after_clear(self):
        PATH.write_text(SOURCE.replace('chapter "Later" unlock 1', 'chapter "Open" unlock 1'))
        s = self.action()
        self.assertEqual(s["counts"], dict(reserved=1, listed=1, hidden=0, missing=[0, 1, 1, 1]))
        self.assertEqual(s["tier_chapters"], 2)
        self.assertEqual(s["tier"], dict(reserved=2, listed=2, hidden=0, missing=[1, 1, 2, 2]))
        s = self.action("slot", rev=s["rev"], slot=0, map="surf_one", track=0, off=0, rules=["", "", "", ""])
        self.assertEqual(s["counts"]["missing"], [1, 1, 1, 1])
        self.assertIn("  no_medals\n", PATH.read_text())
        self.assertEqual(s["slots"][0]["rules"], ["", "", "", ""])

    def test_platinum_and_unlisted_public_wire(self):
        PATH.write_text('list story "Story"\nchapter "First"\nlevel surf_one\n  platinum finish\n'
                        'level surf_two\n  platinum finish\n  unlisted\n')
        self.db.execute(
            "INSERT INTO runs(map,track,leg,tier,style,player,name,ticks,tickrate,millis,flags,node,runid,submitted)"
            " VALUES ('surf_one',0,0,'ranked','clean',?,'fixture0',600,60,10000,0,'n','',?)", (SIDS[0], NOW))
        self.db.commit()
        ladder = self.client.get("/api/board?story=list").get_json()["lists"][0]
        self.assertEqual(ladder["levels"][0]["hold"], [1, 1, 1, 1])
        self.assertEqual(ladder["levels"][1]["map"], "")
        self.assertEqual(ladder["levels"][1]["unlisted"], 1)
        players = self.client.get("/api/board?story=players&list=story").get_json()["players"]
        self.assertEqual([(p["t"], p["p"]) for p in players], [(4, 1)])

    def test_bad_map_injection_and_parser_errors_are_atomic(self):
        s = self.action()
        base = dict(rev=s["rev"], slot=1, map="surf_three", track=0, off=0, rules=["finish", "", "", ""])
        for bad in ({"map": "surf_unknown"}, {"map": "../surf_three"}, {"track": True},
                    {"rules": ["finish\nlevel surf_four", "", "", ""]},
                    {"rules": ["not_a_rule", "", "", ""]}, {"rules": ['time 1:00 "', "", "", ""]}):
            self.action("slot", code=400, **dict(base, **bad))
            self.assertEqual(PATH.read_text(), SOURCE)

    def test_signed_group_preset_is_read_only_track_specific_and_includes_ties(self):
        before = PATH.read_bytes()
        cuts = [32000, 33500, 34751, 39475, 42407, 62406, 86326]
        legs = {(2, 0): dict(ms=cuts, x=801, src='ksf'),
                (0, 1): dict(ms=cuts, x=801, src='ksf')}
        with patch.object(S, 'map_groups', return_value=legs) as grp:
            b = self.action('preset', map='surf_two', track=2)
            self.assertEqual((b['map'], b['track'], b['source'], b['count']), ('surf_two', 2, 'ksf', 801))
            self.assertEqual((b['times'][5], b['times'][3]), ('1:26.327', '0:42.408'))
            self.assertEqual([S._story_ms(t) for t in b['times']], [t + 1 for t in cuts[1:]])
            self.assertEqual(grp.call_args.args[3], 'clean')
            self.action('preset', map='surf_two', track=0, code=422)
            self.action('preset', map='surf_two', track=True, code=400)
            self.action('preset', map='surf_missing', track=0, code=400)
            legs[(2, 0)]['ms'] = [59999] * 7
            self.assertEqual(self.action('preset', map='surf_two', track=2)['times'], ['1:00.000'] * 6)
            legs[(2, 0)]['ms'] = [59999] * 6
            self.action('preset', map='surf_two', track=2, code=422)
        self.assertEqual(PATH.read_bytes(), before)

    def test_preset_matches_imported_clean_board_for_selected_bonus(self):
        with S.app.app_context():
            db = S.get_db()
            for track, leg, tier, count, base in [(0, 0, 'ksf', 50, 80000), (2, 1, 'ksf', 80, 4000),
                                                   (2, 0, 'momentum', 24, 99900), (2, 0, 'ksf', 50, 30000)]:
                for i in range(count):
                    key = f'{track}{leg}{tier}{i}'
                    db.execute('INSERT INTO runs(map,track,leg,tier,style,player,name,ticks,tickrate,millis,'
                               'flags,node,runid,submitted,replay_id) VALUES '
                               "('surf_two',?,?,?,'clean',?,'fixture',100,100,?,0,'x',?,1,0)",
                               (track, leg, tier, key, base + i, 'preset-' + key))
            db.commit()
        with patch.object(S, '_groups', {}):
            answer = self.action('preset', map='surf_two', track=2)
            self.assertEqual((answer['source'], answer['count']), ('ksf', 50))
            self.assertEqual([S._story_ms(t) for t in answer['times']], [30000 + r for r in S.group_ranks(50)[1:]])
            self.assertEqual(self.action('preset', map='surf_two', track=0)['times'][-1], '1:20.050')

    def test_admin_editor_session_csrf_opt_in_and_shared_revision(self):
        admin_client = S.app.test_client()
        route = '/admin/api/story'
        read = dict(action='read', list='story', chapter=1)
        self.assertEqual(admin_client.get('/admin/story').status_code, 302)
        self.assertEqual(admin_client.get(route + '/shot/surf_one').status_code, 401)
        self.assertEqual(admin_client.post(route, data={'payload': json.dumps(read)}).status_code, 401)
        def token(r):
            self.assertEqual(r.status_code, 200)
            return r.get_data(as_text=True).split('name="csrf" value="')[1].split('"')[0]
        login = dict(csrf=token(admin_client.get('/admin/login')), password='editor-fixture')
        self.assertEqual(admin_client.post('/admin/login', data=login).status_code, 302)
        page = admin_client.get('/admin/story')
        self.assertEqual(page.headers['Cache-Control'], 'no-store')
        self.assertIn(b'Fill from groups', page.data)
        csrf = token(page)
        def send(obj, code=200, headers=None, auth=csrf):
            r = admin_client.post(route, data=dict(csrf=auth, payload=json.dumps(obj)), headers=headers or {})
            self.assertEqual(r.status_code, code, r.get_data(as_text=True))
            return r.get_json()['message'] if code == 200 else r.get_json()
        send(read, 400, auth='bad')
        send(read, 403, headers={'Sec-Fetch-Site':'same-site'})
        send(dict(read, list='other'), 400)
        send(dict(read, padding='x' * 5000), 413)
        with patch.dict(os.environ, SURFD_STORY_EDITOR='0'):
            send(read, 403)
            self.assertEqual(admin_client.get('/admin/story').status_code, 403)
        response = send(read)
        self.assertEqual(response['chapters'], ['Open', 'Later'])
        self.assertEqual(response['rev'], self.action()['rev'])
        with patch.object(S, 'map_groups', return_value={(2, 0):dict(ms=[12000] * 7, x=15, src='ksf')}):
            times = send(dict(action='preset', map='surf_two', track=2))['times']
        self.assertEqual(PATH.read_text(), SOURCE)
        rules = ['nofail', 'time ' + times[5], 'time ' + times[3], 'soon']
        change = dict(read, action='slot', rev=response['rev'], slot=0, map='surf_two', track=2, off=0, rules=rules)
        saved = send(change)
        self.assertEqual(saved['slots'][0]['rules'], rules)
        self.assertEqual(self.action(chapter=1)['rev'], saved['rev'])
        send(change, 409)
        self.action('group', chapter=1, unlock='4', medal=-1, rule='', rev=saved['rev'])
        send(dict(change, rev=saved['rev']), 409)
        self.assertEqual(send(read)['unlock'], '4')
        self.assertIn('mode maxfog', PATH.read_text())

    def test_shell_publication_shares_lock_and_honours_revision(self):
        stage = PATH.with_suffix(".stage")
        stage.write_text(SOURCE + "// external edit\n")
        want = hashlib.sha256(stage.read_bytes()).hexdigest()
        stale = "a" * 64
        with patch.object(story_push, "REMOTE", str(PATH)):
            cmd = story_push.promotion_command(str(stage), want, stale)
        proc = subprocess.run(["bash", "-c", cmd], capture_output=True)
        self.assertEqual(proc.returncode, 23, proc.stderr)
        self.assertEqual(PATH.read_text(), SOURCE)
        self.assertFalse(stage.exists())


if __name__ == "__main__":
    unittest.main()
