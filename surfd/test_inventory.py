#!/usr/bin/env python3
"""Real signed account/lobby routes plus persistent inventory controls."""
import calendar
import json
import hashlib
from pathlib import Path
import types
import os
import logging
import sqlite3
from flask import Flask
from unittest.mock import patch
import admin
import unittest
import test_social as fixture
import inventory as I

S, IDS = fixture.S, fixture.IDS


def utc(*fields):
    return calendar.timegm(fields + (0,) * (6 - len(fields)))


class InventoryTests(unittest.TestCase):
    hello = fixture.Friends.hello
    heartbeat = fixture.Friends.heartbeat
    post = fixture.Friends.post
    menu_form = fixture.Friends.menu_form
    menu_read = fixture.Friends.menu_read

    def setUp(self):
        event_env = patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "0"})
        event_env.start()
        self.addCleanup(event_env.stop)
        fixture.Friends.setUp(self)
        self.db.execute("DELETE FROM account_props")
        self.db.execute("DELETE FROM account_gear")
        self.db.execute("DELETE FROM account_arms")
        self.db.execute("DELETE FROM account_accessories")
        self.db.execute("DELETE FROM account_rewards")
        self.db.execute("DELETE FROM account_event_items")
        self.db.execute("DELETE FROM account_event_grants")
        self.db.execute("DELETE FROM account_items")
        self.db.execute("DELETE FROM account_cosmetics")
        self.db.execute("DELETE FROM account_badges")
        self.db.commit()

    def kit(self, index=0, op="get", **extra):
        return self.post("/api/social/inventory", token=self.tokens[index], op=op, inventory_version="2", **extra)

    def change(self, item, on, index=0, revision=None):
        if revision is None:
            revision = self.kit(index).get_json()["revision"]
        return self.kit(index, "equip", item=str(item), on=str(on), revision=str(revision))

    def test_starter_grant_control_persistent_colour_and_separate_equipment(self):
        a = self.kit().get_json()
        self.assertEqual((a["ok"], a["roles"], a["outline"], a["hat"], a["revision"]), (1, 1, 0, 0, 2))
        self.assertEqual([r["id"] for r in a["items"]], [1, 2])
        colour = a["items"][1]["colour"]
        self.assertIn(colour, range(12))
        self.assertEqual(self.change(1, 1).get_json()["outline"], 1)
        both = self.change(2, 1).get_json()
        self.assertEqual((both["outline"], both["hat"]), (1, colour + 1))
        off = self.change(1, 0).get_json()
        self.assertEqual((off["outline"], off["hat"]), (0, colour + 1))
        # Real second install proof, same Steam account, no recolour or regrant.
        self.assertEqual(self.kit(3).get_json(), self.kit().get_json())
        self.assertEqual(self.kit().get_json()["items"][1]["colour"], colour)
        self.assertEqual(self.kit(1).get_json()["outline"], 0)
        self.db.close()
        self.db = S.connect()
        self.addCleanup(self.db.close)
        self.assertEqual(I.public(self.db, IDS[0])["hat"], colour + 1)

    def test_public_inventory_includes_unequipped_owned_items_read_only(self):
        private = self.kit().get_json()
        before = list(map(tuple, self.db.execute("SELECT * FROM account_items ORDER BY steamid,item")))
        public = I.public(self.db, IDS[0])
        self.assertEqual(public["items"], private["items"])
        self.assertEqual([r["id"] for r in public["items"]], [1, 2])
        self.assertTrue(all(r["equipped"] == 0 for r in public["items"]))
        self.assertEqual((public["outline"], public["hat"]), (0, 0))
        self.assertEqual(set(public), {"roles", "outline", "hat", "santa", "items"})
        self.assertEqual(list(map(tuple, self.db.execute("SELECT * FROM account_items ORDER BY steamid,item"))), before)
        self.change(2, 1)
        self.assertEqual(I.public(self.db, IDS[0])["items"][1]["equipped"], 1)
        self.change(2, 0)
        self.assertEqual(len(I.public(self.db, IDS[0])["items"]), 2)

    def test_stale_revision_fails_no_optimistic_public_change(self):
        revision = self.kit().get_json()["revision"]
        self.assertEqual(self.change(1, 1, revision=revision).status_code, 200)
        self.assertEqual(self.change(2, 1, revision=revision).status_code, 409)
        self.assertEqual(self.kit().get_json()["hat"], 0)
        before = self.kit().get_json()["revision"]
        self.assertEqual(self.change(1, 1).get_json()["revision"], before)  # idempotent

    def test_no_client_role_grant_or_forged_items(self):
        before = self.kit().get_json()
        for item, on, revision in ((3, 1, 2), (1, 2, 2), (-1, 1, 2), ("1.0", 1, 2),
                                   (1, 1, "nan"), (1, 1, "2&steamid=other")):
            self.assertEqual(self.kit(op="equip", item=str(item), on=str(on), revision=str(revision)).status_code, 400)
        self.assertEqual(self.kit(op="grant", item="1", roles="7").status_code, 400)
        self.assertEqual(self.kit(roles="7", steamid=IDS[1]).get_json(), before)
        self.assertEqual(self.post("/api/social/inventory", token="0" * 64, op="get").status_code, 403)
        r = self.client.post("/api/social/inventory", data=dict(key="testkey", node="p27511", token=self.tokens[0], op="get"))
        self.assertEqual(r.status_code, 403)
        self.assertEqual(self.client.post("/api/social/inventory", data=dict(op="get")).status_code, 403)

    def test_operator_badges_revoke_and_no_refill(self):
        self.kit()
        with self.db:
            I.administer(self.db, IDS[0], "add-role", "developer")
            I.administer(self.db, IDS[1], "add-role", "zoner")
        self.assertEqual(self.kit().get_json()["roles"], 5)
        self.assertEqual(self.kit(1).get_json()["roles"], 3)
        self.change(2, 1)
        with self.db:
            I.administer(self.db, IDS[0], "revoke", 2)
        self.assertEqual(self.kit().get_json()["hat"], 0)
        self.assertEqual([r["id"] for r in self.kit().get_json()["items"]], [1])
        self.assertEqual(self.change(2, 1).status_code, 400)
        with self.db:
            I.administer(self.db, IDS[0], "grant", 2)
            I.administer(self.db, IDS[0], "remove-role", "developer")
        self.assertEqual(self.kit().get_json()["roles"], 1)
        self.assertEqual(len(self.kit().get_json()["items"]), 2)
        for op, value in (("add-role", "admin"), ("grant", "models/hat.iqm"), ("grant", True)):
            with self.assertRaises(ValueError), self.db:
                I.administer(self.db, IDS[0], op, value)

    def test_poll_publishes_kit_only_to_owner_and_legacy_safe(self):
        roster = [dict(token=self.tokens[0], hash="", inventory=1), dict(token=self.tokens[1], hash="")]
        r = self.post("/api/social/poll", roster=json.dumps(roster)).get_json()
        self.assertEqual(r["players"][0]["inventory"]["roles"], 1)
        self.assertNotIn("inventory", r["players"][1])
        self.assertEqual(I.public(self.db, IDS[1])["roles"], 1)  # all linked get Tester
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_cosmetics").fetchone()[0], 1)
        self.change(1, 1)
        self.assertEqual(I.public(self.db, IDS[0])["outline"], 1)

    def test_unlink_ban_revision_overflow_fail_closed(self):
        self.kit()
        self.change(1, 1)
        with self.db:
            self.db.execute("DELETE FROM keylinks WHERE steamid=?", (IDS[0],))
        self.assertEqual(I.public(self.db, IDS[0]), {"roles": 0, "outline": 0, "hat": 0, "santa": 0, "items": []})
        self.assertEqual(self.kit().status_code, 403)
        self.kit(1)
        with self.db:
            self.db.execute("UPDATE accounts SET banned_at=1 WHERE steamid=?", (IDS[1],))
        self.assertEqual(self.kit(1).status_code, 403)
        self.kit(2)
        with self.db:
            self.db.execute("UPDATE account_cosmetics SET revision=16777215 WHERE steamid=?", (IDS[2],))
        self.assertEqual(self.change(1, 1, index=2).status_code, 400)
        self.assertEqual(self.kit(2).get_json()["outline"], 0)

    def test_operator_route_requires_session_csrf_same_origin_and_exact_account(self):
        app = Flask("inventory-admin-fixture")
        config = dict(SURFD_ADMIN_HASH=admin.hash_password("inventory-fixture"),
                      SURFD_ADMIN_SECRET="s" * 48, SURFD_ADMIN_INSECURE_COOKIE="1")
        with patch.dict(os.environ, config):
            bp = admin.build_blueprint(app, logging.getLogger("fixture"), S.connect, 30,
                bans=dict(ban_list=fixture.A.ban_list, imported=S.TIERS_IMPORTED, ranked_linked=True))
        app.register_blueprint(bp)
        c = app.test_client()
        form = dict(steamid=IDS[0], action="add-role", value="developer")
        self.assertEqual(c.post("/admin/api/inventory", data=form).status_code, 401)
        c.get("/admin/login")
        with c.session_transaction(path="/admin") as sess:
            token = sess["csrf"]
        self.assertEqual(c.post("/admin/login", data=dict(password="inventory-fixture", csrf=token)).status_code, 302)
        self.assertEqual(c.post("/admin/api/inventory", data=form).status_code, 400)
        with c.session_transaction(path="/admin") as sess:
            form["csrf"] = sess["csrf"]
        self.assertEqual(c.post("/admin/api/inventory", data=form, headers={"Sec-Fetch-Site": "same-site"}).status_code, 403)
        self.assertEqual(c.post("/admin/api/inventory", data=form, headers={"Sec-Fetch-Site": "same-origin"}).get_json()["ok"], True)
        self.assertEqual(self.kit().get_json()["roles"], 5)
        self.assertEqual(self.kit(1).get_json()["roles"], 1)
        for value in ("zoner", "mapper-admin", "tournament-tester"):
            self.assertEqual(c.post("/admin/api/inventory", data=dict(form, value=value)).get_json()["ok"], True)
        self.assertEqual(c.post("/admin/api/inventory", data=dict(form, action="grant", value="3")).get_json()["ok"], True)
        self.assertEqual(self.kit().get_json()["badges"], 24)
        roster = json.dumps([dict(token=self.tokens[0], hash="", inventory=1, inventory_version=2)])
        kit = self.post("/api/social/poll", roster=roster).get_json()["players"][0]["inventory"]
        self.assertEqual((kit["roles"], kit["badges"]), (7, 24))
        # A newly badged mapper can open a title profile even without a finish.
        S._people_install(*S._people_build(self.db), at=self.now)
        response = self.client.get("/api/board", query_string={"player": S.web_handle(IDS[0])})
        self.assertEqual(response.status_code, 200, response.get_json())
        profile = response.get_json()
        self.assertEqual((profile["n"], profile["cosmetics"]["roles"], profile["cosmetics"]["badges"]), (0, 7, 24))
        self.assertEqual(c.post("/admin/api/inventory", data=dict(form, steamid="Alice")).status_code, 400)
        rows = c.get("/admin/api/accounts").get_json()
        self.assertTrue(rows["ok"])
        cosmetics = next(r["cosmetics"] for r in rows["accounts"] if r["steamid"] == IDS[0])
        self.assertEqual((cosmetics["roles"], cosmetics["badges"], [r["id"] for r in cosmetics["items"]]), (7, 24, [1, 2, 3]))
        page = c.get("/admin/accounts")
        self.assertEqual(page.status_code, 200)
        self.assertIn(b'id="kit-dialog"', page.data)
        self.assertIn(b'id="account-search"', page.data)
        self.assertIn(b'Developer', page.data)
        self.assertIn(b'Zoner', page.data)
        self.assertIn(b'to publish zones from the zone editor', page.data)
        self.assertIn(b'Mapper Admin', page.data)
        self.assertIn(b'Tournament Tester', page.data)
        for name in (b'Wooden stick', b'Baseball bat', b'Jousting lance'):
            self.assertIn(name, page.data)
        for item in I.PROPS:
            for op, owned in [('grant', True), ('revoke', False)]:
                gift = dict(form, action=op, value=str(item))
                self.assertTrue(c.post('/admin/api/inventory', data=gift).get_json()['ok'])
                kit = I.snapshot(self.db, IDS[0])
                self.assertEqual(any(row['id'] == item for row in kit['items']), owned)
                self.assertEqual((kit['roles'], kit['badges']), (7, 24))
        for value, roles, badges in (("zoner", 5, 24), ("developer", 1, 24),
                                      ("mapper-admin", 1, 16), ("tournament-tester", 1, 0)):
            self.assertTrue(c.post("/admin/api/inventory", data=dict(form, action="remove-role", value=value)).get_json()["ok"])
            kit = self.kit().get_json()
            self.assertEqual((kit["roles"], kit.get("badges", 0)), (roles, badges))
        self.assertNotIn("badges", self.kit(1).get_json())

    def test_schema24_migration_transaction_cuts_preserve_accounts(self):
        before = list(map(tuple, self.db.execute("SELECT * FROM accounts ORDER BY steamid")))
        original_connect = S.connect
        for cut in ("CREATE TABLE IF NOT EXISTS account_items", "COMMIT"):
            with self.db:
                self.db.execute("DROP TABLE account_items")
                self.db.execute("DROP TABLE account_cosmetics")
                self.db.execute("PRAGMA user_version=24")
            acted = []

            class CutConnection:
                def __init__(self):
                    self.conn = original_connect()

                def __getattr__(self, name):
                    return getattr(self.conn, name)

                def executescript(self, sql):
                    if "account_cosmetics" not in sql:
                        return self.conn.executescript(sql)
                    for statement in sql.split(";"):
                        if statement.strip().startswith(cut):
                            acted.append(cut)
                            raise sqlite3.OperationalError("fixture migration cut")
                        if statement.strip():
                            self.conn.execute(statement)

            with patch.object(S, "connect", CutConnection):
                with self.assertRaisesRegex(sqlite3.OperationalError, "fixture migration cut"):
                    S.migrate()
            self.assertEqual(acted, [cut])
            self.assertEqual(self.db.execute("PRAGMA user_version").fetchone()[0], 24)
            names = {r[0] for r in self.db.execute("SELECT name FROM sqlite_master WHERE type='table'")}
            self.assertNotIn("account_cosmetics", names)
            self.assertNotIn("account_items", names)
            self.assertEqual(list(map(tuple, self.db.execute("SELECT * FROM accounts ORDER BY steamid"))), before)
            S.migrate()
            self.assertEqual(self.db.execute("PRAGMA user_version").fetchone()[0], 26)
        self.assertEqual(self.kit().get_json()["roles"], 1)

    def test_schema_constraints_and_preservation(self):
        self.kit()
        self.assertEqual(self.db.execute("PRAGMA user_version").fetchone()[0], 26)
        for table in ("accounts", "keylinks", "runs", "lobbies"):
            before = list(map(tuple, self.db.execute("SELECT * FROM " + table)))
            with self.db:
                I.administer(self.db, IDS[0], "add-role", "zoner")
            self.assertEqual(list(map(tuple, self.db.execute("SELECT * FROM " + table))), before)
        for sql in ("UPDATE account_items SET colour=12", "UPDATE account_items SET equipped=2",
                    "UPDATE account_cosmetics SET badges=1", "UPDATE account_cosmetics SET revision=16777216"):
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.db.execute(sql)


    def event_poll(self, indices=(0,), inventory=True, modern=True):
        roster = [{"token": self.tokens[i], "inventory": int(inventory), "inventory_version": 2 if modern else 1} for i in indices]
        return self.post("/api/social/poll", roster=json.dumps(roster))

    def rewards(self, **data):
        return self.post('/api/social/inventory', token=self.tokens[0], inventory_version='3',
                         op='equip' if data else 'get', **data)

    def test_stick_old_menu_grants_without_unknown_card(self):
        sid = IDS[0]
        calc = dict(lists=[dict(id='story', mine={sid: dict(t=1, open=1, lv=[(0, 1, 9)])}, bars=[0], need=[[0]])])
        with patch.object(S, '_story_conf', return_value=([{}], 'legacy')), \
                patch.dict(S._story, calc_rev='legacy', at=self.now, seq=1, calc=dict(calc, seq=1, at=self.now)):
            reply = self.signin()
            self.assertTrue(reply['ok'])
            self.assertNotIn('granted', reply)
            self.assertIn(I.STICK, [row['id'] for row in I.snapshot(self.db, sid)['items']])
            self.assertNotIn(I.STICK, [row['id'] for row in self.rewards().get_json()['items']])
            self.assertEqual(self.kit(op='grant', item=str(I.STICK)).status_code, 400)

    def test_wooden_stick_earned_or_gifted_never_worn(self):
        sid, other = IDS[:2]
        def calc(points):
            return dict(lists=[dict(id='story', mine={sid: dict(t=points, open=1, lv=[(0, points, 9)])}, bars=[0], need=[[0]])])

        def owned(version):
            return [row['id'] for row in I.for_wire(I.snapshot(self.db, sid), version)['items']]

        with self.db:
            I.ensure(self.db, sid)
            self.assertEqual(I.grant_progress(self.db, sid, calc(0)), [])
            self.assertNotIn(I.STICK, owned(5))
            self.assertEqual(I.grant_progress(self.db, sid, calc(1)), [I.STICK, I.BAT])
            self.assertEqual(I.grant_progress(self.db, sid, calc(1)), [])
            for v in (1, 2, 3, 4, '4'):
                self.assertNotIn(I.STICK, owned(v))
            self.assertIn(I.STICK, owned('5'))
            rev = I.snapshot(self.db, sid)['revision']
            with self.assertRaises(ValueError):
                I.equip(self.db, sid, I.STICK, 1, rev)
            self.assertEqual(I.snapshot(self.db, sid)['revision'], rev)
            I.administer(self.db, sid, 'revoke', I.STICK)
            self.assertEqual(I.grant_progress(self.db, sid, calc(1)), [])
            self.assertNotIn(I.STICK, owned(5))
            I.administer(self.db, sid, 'grant', I.STICK)
            self.assertIn(I.STICK, owned(5))
            gift = I.administer(self.db, other, 'grant', I.STICK)
            self.assertEqual(gift['items'][-1], dict(id=I.STICK, colour=0, equipped=0))
            self.assertEqual(gift, I.administer(self.db, other, 'grant', I.STICK))
            self.assertEqual(gift['roles'], 1)
        roster = [dict(token=self.tokens[0], inventory=1, inventory_version=5)]
        got = self.post('/api/social/poll', roster=json.dumps(roster)).get_json()['players'][0]
        self.assertEqual(got['inventory']['items'][-1], dict(id=I.STICK, colour=0, equipped=0))

    def test_p2485_bat_and_lance_are_gifts_only_new_readers_see(self):
        sid, other = IDS[:2]
        def ids(value):
            return [r['id'] for r in value['items']]

        with self.db:
            I.ensure(self.db, sid)
            for item in (I.BAT, I.LANCE):
                gift = I.administer(self.db, sid, 'grant', item)
                self.assertEqual(gift['items'][-1], dict(id=item, colour=0, equipped=0))
            self.assertEqual(I.administer(self.db, sid, 'grant', I.LANCE), gift)
            snap = I.snapshot(self.db, sid)
            for v in (1, 2, 3, 4, 5, '5'):
                self.assertFalse({I.BAT, I.LANCE} & set(ids(I.for_wire(snap, v))))
                self.assertNotIn('gear', I.for_wire(snap, v))
            self.assertEqual(ids(I.for_wire(snap, 5, True))[-2:], [I.BAT, I.LANCE])
            self.assertEqual(I.for_wire(snap, '5', True)['gear'], 1)
            self.assertFalse({I.BAT, I.LANCE} & set(ids(I.for_wire(snap, 4, True))))
            for item in (I.BAT, I.LANCE):
                with self.assertRaises(ValueError):
                    I.equip(self.db, sid, item, 1, snap['revision'])
            self.assertEqual(I.snapshot(self.db, sid)['revision'], snap['revision'])
            I.administer(self.db, sid, 'revoke', I.LANCE)
            self.assertEqual(ids(I.for_wire(I.snapshot(self.db, sid), 5, True))[-1], I.BAT)
            # A revoke before the medal stops the automatic bat; the stick still comes.
            I.administer(self.db, other, 'revoke', I.BAT)
            calc = dict(lists=[dict(id='story', mine={other: dict(t=1, open=1, lv=[(0, 1, 9)])}, bars=[0], need=[[0]])])
            self.assertEqual(I.grant_progress(self.db, other, calc), [I.STICK])
            self.assertEqual(I.grant_progress(self.db, other, calc), [])
            self.assertNotIn(I.BAT, ids(I.snapshot(self.db, other)))
        row = json.dumps([dict(token=self.tokens[0], inventory=1, inventory_version=5)])
        old, new = [self.post('/api/social/poll', roster=row, **extra).get_json()['players'][0]
                    for extra in ({}, dict(gear='1'))]
        self.assertNotIn(I.BAT, ids(old['inventory']))
        self.assertNotIn('gear', old['inventory'])
        self.assertEqual((ids(new['inventory'])[-1], new['inventory']['gear']), (I.BAT, 1))
        got = self.post('/api/social/inventory', token=self.tokens[0], inventory_version='5', op='get', gear='1')
        self.assertEqual(ids(got.get_json())[-1], I.BAT)
        got = self.post('/api/social/inventory', token=self.tokens[0], inventory_version='5', op='get')
        self.assertNotIn(I.BAT, ids(got.get_json()))

    def test_p2485_menu_hears_of_the_bat_only_when_it_asks(self):
        calc = dict(lists=[dict(id='story', mine={IDS[0]: dict(t=1, open=1, lv=[(0, 1, 9)])}, bars=[0], need=[[0]])])
        with patch.object(S, '_story_conf', return_value=([{}], 'g')), \
                patch.dict(S._story, calc_rev='g', at=self.now, seq=1, calc=dict(calc, seq=1, at=self.now)):
            signed = self.menu_form(0, 'presence')
            signed.update(inventory_version='5', gear='1')
            self.assertEqual(self.menu_read(signed)['granted'], [I.STICK, I.BAT])
        calc = dict(lists=[dict(id='story', mine={IDS[1]: dict(t=1, open=1, lv=[(0, 1, 9)])}, bars=[0], need=[[0]])])
        with patch.object(S, '_story_conf', return_value=([{}], 'h')), \
                patch.dict(S._story, calc_rev='h', at=self.now, seq=1, calc=dict(calc, seq=1, at=self.now)):
            signed = self.menu_form(1, 'presence')
            signed['inventory_version'] = '5'
            self.assertEqual(self.menu_read(signed)['granted'], [I.STICK])
        self.assertIn(I.BAT, [r['id'] for r in I.snapshot(self.db, IDS[1])['items']])

    def test_p2485_gear_table_is_born_with_a_bat_for_each_stick(self):
        sid, other, third = IDS[:3]
        with self.db:
            for who in (sid, other, third):
                I.ensure(self.db, who)
            I.grant(self.db, sid, I.STICK)
            I.grant(self.db, other, I.STICK)
            I.administer(self.db, other, 'revoke', I.STICK)
            self.db.execute('DROP TABLE account_gear')
        revs = dict(self.db.execute('SELECT steamid,revision FROM account_cosmetics'))
        I.ensure_gear_schema(self.db)
        self.assertEqual(sorted(tuple(r) for r in self.db.execute('SELECT steamid,item,revoked FROM account_gear')),
                         sorted([(sid, I.BAT, 0), (other, I.BAT, 1)]))
        now = dict(self.db.execute('SELECT steamid,revision FROM account_cosmetics'))
        self.assertEqual({k: now[k] - revs[k] for k in revs}, {k: int(k == sid) for k in revs})
        I.ensure_gear_schema(self.db)
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM account_gear').fetchone()[0], 2)
        self.assertEqual(dict(self.db.execute('SELECT steamid,revision FROM account_cosmetics')), now)
        self.assertEqual([r['id'] for r in I.snapshot(self.db, sid)['items']][-2:], [I.STICK, I.BAT])
        self.assertNotIn(I.BAT, [r['id'] for r in I.snapshot(self.db, other)['items']])

    def test_rocket_launcher_is_a_gift_only_rl_readers_see(self):
        sid = IDS[0]
        def ids(value):
            return [r['id'] for r in value['items']]

        with self.db:
            I.ensure(self.db, sid)
            gift = I.administer(self.db, sid, 'grant', I.ROCKET)
            self.assertEqual(gift['items'][-1], dict(id=I.ROCKET, colour=0, equipped=0))
            self.assertEqual(I.administer(self.db, sid, 'grant', I.ROCKET), gift)
            snap = I.snapshot(self.db, sid)
            for v in (1, 2, 3, 4, 5, '5'):
                self.assertNotIn(I.ROCKET, ids(I.for_wire(snap, v)))
                self.assertNotIn(I.ROCKET, ids(I.for_wire(snap, v, True)))    # a lobby before it refuses id 21
                self.assertNotIn(I.ROCKET, ids(I.for_wire(snap, v, False, True)))
            self.assertEqual(ids(I.for_wire(snap, 5, True, True))[-1], I.ROCKET)
            self.assertNotIn(I.ROCKET, ids(I.for_wire(snap, 4, True, True)))
            with self.assertRaises(ValueError):
                I.equip(self.db, sid, I.ROCKET, 1, snap['revision'])
            I.administer(self.db, sid, 'revoke', I.ROCKET)
            self.assertNotIn(I.ROCKET, ids(I.snapshot(self.db, sid)))
            I.administer(self.db, sid, 'grant', I.ROCKET)
        row = json.dumps([dict(token=self.tokens[0], inventory=1, inventory_version=5)])
        old, gear, new = [self.post('/api/social/poll', roster=row, **extra).get_json()['players'][0]
                          for extra in ({}, dict(gear='1'), dict(gear='1', rl='1'))]
        self.assertNotIn(I.ROCKET, ids(old['inventory']))
        self.assertNotIn(I.ROCKET, ids(gear['inventory']))
        self.assertEqual(ids(new['inventory'])[-1], I.ROCKET)
        got = self.post('/api/social/inventory', token=self.tokens[0], inventory_version='5', op='get', gear='1', rl='1')
        self.assertEqual(ids(got.get_json())[-1], I.ROCKET)
        got = self.post('/api/social/inventory', token=self.tokens[0], inventory_version='5', op='get', gear='1')
        self.assertNotIn(I.ROCKET, ids(got.get_json()))

    def test_paged_inventory_and_starter_cap(self):
        def poll():
            roster = [dict(token=self.tokens[0], inventory=1, inventory_version=4)]
            return self.post('/api/social/poll', roster=json.dumps(roster)).get_json()['players'][0]['inventory']

        def equip(item, revision):
            return self.post('/api/social/inventory', token=self.tokens[0], inventory_version='4',
                             op='equip', item=str(item), on='1', revision=str(revision))

        sid = IDS[0]
        self.assertNotIn(17, [r['id'] for r in self.rewards().get_json()['items']])
        with self.db:
            for item in (3, *range(5, 17)):
                I.grant(self.db, sid, item)
        full = poll()
        self.assertEqual([r['id'] for r in full['items']], list(range(1, 18)))
        self.assertEqual(poll(), full)
        self.assertEqual(len(self.rewards().get_json()['items']), 16)
        revision = full['revision']
        for item in (10, 2, 17, 3, 17, 2, 17):
            changed = equip(item, revision).get_json()
            self.assertEqual([r['id'] for r in changed['items'] if r['equipped']], sorted({10, item}))
            self.assertEqual(changed['revision'], revision + 1)
            revision += 1
        self.assertEqual(equip(3, revision - 1).status_code, 409)
        self.assertEqual([r['id'] for r in self.rewards().get_json()['items'] if r['equipped']], [10])
        self.assertEqual(I.for_wire(I.public(self.db, sid), 4)['items'][-1]['equipped'], 1)
        with self.db:
            # A rollback service only knows the older hats. Respect its later choice.
            self.db.execute('UPDATE account_event_items SET equipped=1 WHERE steamid=?', (sid,))
        self.assertEqual(I.public(self.db, sid)['items'][-1]['equipped'], 0)
        repaired = poll()
        self.assertEqual(repaired['revision'], revision + 1)
        self.assertEqual([r['id'] for r in repaired['items'] if r['equipped']], [3, 10])
        self.assertEqual(poll(), repaired)
        with self.db:
            I.administer(self.db, sid, 'revoke', 17)
        revoked = poll()
        self.assertEqual(len(revoked['items']), 16)
        self.assertEqual(equip(17, revoked['revision']).status_code, 400)
        with self.db:
            I.administer(self.db, sid, 'grant', 17)
        self.assertEqual(poll()['items'][-1], dict(id=17, colour=0, equipped=0))

    def test_palette_and_house_roundtrip(self):
        def equipped(value):
            return [r['id'] for r in value['items'] if r['equipped']]

        start = self.rewards().get_json()
        self.assertEqual(equipped(start), [4])
        self.assertEqual(self.rewards(item='11', on='1', revision=str(start['revision'])).status_code, 400)
        sid = IDS[0]
        def ladder(name, chapter):
            return dict(id=name, mine={sid: {'open': chapter, 't': 12, 'lv': [(n, 1, 9) for n in range(chapter)]}},
                        bars=list(range(9)), need=[[n] for n in range(9)])

        with self.db:
            for chapter in range(1, 10):
                calc = dict(lists=[ladder('story', chapter)])
                self.assertEqual(I.grant_progress(self.db, sid, calc), [I.STICK, I.BAT] if chapter == 1 else [chapter + 3])
                self.assertEqual(I.grant_progress(self.db, sid, calc), [])
            calc = dict(lists=[ladder('story', 9), ladder('events', 4)])
            self.assertEqual(I.grant_progress(self.db, sid, calc), [13, 14, 15, 16])
            self.assertEqual(I.grant_progress(self.db, sid, calc), [])
            I.grant(self.db, sid, 3)
        full = self.rewards().get_json()
        self.assertEqual([r['id'] for r in full['items']], list(range(1, 17)))
        self.assertEqual(equipped(full), [4])
        self.assertEqual(self.rewards(item='10', on='1', revision=str(start['revision'])).status_code, 409)
        self.assertEqual([r['id'] for r in self.kit().get_json()['items']], [1, 2, 3])
        self.assertEqual(self.change(2, 1).status_code, 200)
        for item, selected in ((10, [2, 10]), (11, [2, 10, 11]), (12, [2, 11, 12]),
                               (4, [2, 4, 11]), (15, [2, 11, 15])):
            rev = self.rewards().get_json()['revision']
            changed = self.rewards(item=str(item), on='1', revision=str(rev)).get_json()
            self.assertEqual(equipped(changed), selected)
        with self.db:
            I.administer(self.db, sid, 'revoke', 15)
            self.assertEqual(I.grant_progress(self.db, sid, calc), [])
        self.assertEqual(equipped(self.rewards().get_json()), [2, 4, 11])
        self.assertEqual(equipped(I.for_wire(I.public(self.db, IDS[1]), 3)), [4])

    def test_signed_presence_backfills_once_and_poll_updates_old_owners(self):
        def story(chapter):
            return dict(lists=[dict(id='story', bars=list(range(9)), need=[[n] for n in range(9)],
                                    mine={IDS[0]: dict(t=12, open=chapter, lv=[(n, 1, 9) for n in range(chapter)])})])
        # Real signed routes consult the server's cached ladder. Even a legacy
        # lobby may claim on presence, but only v3 should see the new rows.
        with patch.object(S, '_story_conf', return_value=([{}], 'test')), \
                patch.dict(S._story, calc_rev='test', at=self.now, seq=1):
            S._story['calc'] = dict(story(7), seq=1, at=self.now)
            signed = self.menu_form(0, 'presence')
            signed['inventory_version'] = '5'
            self.assertEqual(self.menu_read(signed)['granted'], [*range(5, 11), I.STICK])
            rev = self.rewards().get_json()['revision']
            self.assertEqual(self.rewards(item='11', on='1', revision=str(rev)).status_code, 400)
            self.assertNotIn('granted', self.signin())
            self.assertNotIn('granted', self.signin(1))
            S._story['calc'] = dict(story(8), seq=1, at=self.now)
            row = self.event_poll().get_json()['players'][0]
            self.assertEqual([r['id'] for r in row['inventory']['items']], [1, 2])
            house = self.rewards().get_json()
            self.assertEqual([r['id'] for r in house['items']], [1, 2, *range(4, 12)])
            self.assertEqual(self.rewards(item='12', on='1', revision=str(house['revision'])).status_code, 400)
            S._story['calc'] = dict(story(9), seq=1, at=self.now)
            self.assertEqual(self.signin()['granted'], [12])
            self.assertNotIn('granted', self.signin())
            self.assertEqual(self.db.execute('SELECT COUNT(*) FROM account_rewards WHERE steamid=?',
                                             (IDS[1],)).fetchone()[0], 0)

    def test_progress_requires_medals_and_real_chapter_bars(self):
        for name, trophies, bars, expected in [('story', 0, [0, 1], []), ('story', 2, [0, 0], [I.STICK, I.BAT]),
                                               ('events', 0, [0], []), ('events', 1, [0], [13]),
                                               ('custom', 20, [0, 1], [])]:
            calc = {'lists': [dict(id=name, bars=bars, need=[[0]] + [[]] * (len(bars) - 1),
                                   mine={IDS[0]: {'open': len(bars), 't': trophies, 'lv': [(0, trophies, 9)]}})]}
            self.assertEqual(list(I.chapter_rewards(calc, IDS[0])), expected)
            self.assertEqual(list(I.chapter_rewards(calc, IDS[1])), [])

    def test_p2647_can_needs_a_medal_on_every_level_of_its_chapter(self):
        sid = IDS[0]
        def rewards(name, lv, opened, need, bars=None):
            points = sum(p for _, p, _ in lv)
            return list(I.chapter_rewards({'lists': [dict(id=name, need=need, bars=bars or list(range(len(need))),
                                                          mine={sid: dict(t=points, open=opened, lv=lv)})]}, sid))
        gear, need = [I.STICK, I.BAT], [[0], [1, 2, 3]]
        # Open and full of trophies, one level only finished without a medal (0) or not at all: no can.
        self.assertEqual(rewards('story', [(0, 3, 9), (1, 3, 9), (2, 3, 9)], 2, need), gear)
        self.assertEqual(rewards('story', [(0, 3, 9), (1, 3, 9), (2, 3, 9), (3, 0, 9)], 2, need), gear)
        # Bronze on each is enough, whatever the chapter's trophy gate says.
        for opened in (1, 2):
            self.assertEqual(rewards('story', [(1, 1, 9), (2, 1, 9), (3, 1, 9)], opened, need), gear + [5])
        # Nothing offered, or a ladder shorter than the rewards: nothing granted.
        self.assertEqual(rewards('story', [(0, 1, 9)], 2, [[0], []]), gear)
        self.assertEqual(rewards('events', [(0, 3, 9)], 1, [[0, 1]]), [])
        self.assertEqual(rewards('events', [(0, 3, 9), (1, 3, 9)], 1, [[0, 1]]), [13])
        # Beta House, a model, goes by the same rule: chapter 8 open is not enough, a medal on each level is.
        eight = [[n] for n in range(7)] + [[7, 8]]
        self.assertNotIn(I.HOUSE, rewards('story', [(0, 4, 9), (7, 1, 9)], 8, eight))
        self.assertIn(I.HOUSE, rewards('story', [(7, 1, 9), (8, 1, 9)], 1, eight))

    def test_p2647_a_can_already_held_is_kept(self):
        sid = IDS[0]
        def calc(lv):
            return dict(lists=[dict(id='story', bars=[0, 1], need=[[0], [1, 2]],
                                    mine={sid: dict(t=9, open=2, lv=lv)})])
        with self.db:
            I.ensure(self.db, sid)
            self.assertIn(5, I.grant_progress(self.db, sid, calc([(1, 1, 9), (2, 1, 9)])))
            self.assertEqual(I.grant_progress(self.db, sid, calc([(1, 1, 9)])), [])
            self.assertIn(5, [r['id'] for r in I.snapshot(self.db, sid)['items']])

    def test_christmas_needs_active_trusted_game_presence_not_inventory_reads(self):
        self.assertEqual([r["id"] for r in self.kit().get_json()["items"]], [1, 2])
        self.event_poll()
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_items").fetchone()[0], 0)
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}):
            self.kit(); I.public(self.db, IDS[0])
            self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_grants").fetchone()[0], 0)
            earned = self.event_poll().get_json()["players"][0]["inventory"]
        self.assertEqual([r["id"] for r in earned["items"]], [1, 2, 3])
        self.assertEqual(earned["items"][2], {"id": 3, "colour": 0, "equipped": 0})
        self.assertEqual(earned["santa"], 0, 'earning must not auto-equip')
        self.assertEqual(self.kit().get_json()["items"], earned["items"], 'event off must retain gift')

    def test_christmas_idempotent_across_tokens_reconnect_and_legacy_roster(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}):
            reply = self.event_poll((0, 3), inventory=False).get_json()["players"]
            self.assertTrue(all("inventory" not in r for r in reply), 'legacy capability stays opt-in')
            a = self.kit().get_json()
            for i in range(3): self.event_poll((0, 3))
            self.assertEqual(self.kit().get_json(), a)
        self.assertEqual(self.kit(3).get_json(), a)
        self.db.close(); self.db = S.connect(); self.addCleanup(self.db.close)
        self.assertEqual(I.snapshot(self.db, IDS[0])["items"], a["items"])
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_items").fetchone()[0], 1)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_grants").fetchone()[0], 1)

    def test_christmas_rejects_forged_crossnode_unlinked_and_banned_presence(self):
        roster = json.dumps([{"token": self.tokens[0], "inventory": 1}])
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}):
            bad = self.client.post('/api/social/poll', data=dict(key='not-testkey', node='p27510', roster=roster))
            self.assertEqual(bad.status_code, 403)
            cross = self.client.post('/api/social/poll', data=dict(key='testkey', node='p27511', roster=roster))
            self.assertTrue(cross.get_json()["players"][0].get("invalid"))
            with self.db:
                self.db.execute("UPDATE accounts SET banned_at=1 WHERE steamid=?", (IDS[1],))
                self.db.execute("DELETE FROM keylinks WHERE steamid=?", (IDS[2],))
            self.event_poll((1, 2))
            self.assertFalse(I.grant_christmas_presence(self.db, 'missing-account', 123))
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_items").fetchone()[0], 0)
        self.assertEqual(self.db.execute("SELECT COUNT(*) FROM account_event_grants").fetchone()[0], 0)

    def test_christmas_one_head_slot_aura_independent_stale_revision_preserved(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}): self.event_poll()
        self.change(1, 1); self.change(2, 1)
        old = self.kit().get_json()["revision"]
        santa = self.change(3, 1).get_json()
        self.assertEqual((santa["outline"], santa["hat"], santa["santa"]), (1, 0, 1))
        self.assertEqual([r["equipped"] for r in santa["items"]], [1, 0, 1])
        self.assertEqual(self.change(3, 1).get_json()["revision"], santa["revision"])
        self.assertEqual(self.change(2, 1, revision=old).status_code, 409)
        party = self.change(2, 1).get_json()
        self.assertEqual((party["outline"], party["santa"]), (1, 0))
        self.assertGreater(party["hat"], 0)
        self.assertEqual([r["equipped"] for r in party["items"]], [1, 1, 0])

    def test_christmas_legacy_ssqc_gets_only_supported_item_ids(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}): self.event_poll()
        self.change(3, 1)
        legacy = self.event_poll(modern=False).get_json()['players'][0]['inventory']
        self.assertEqual([r['id'] for r in legacy['items']], [1, 2])
        self.assertNotIn('santa', legacy)
        self.assertEqual(legacy['hat'], 0)
        oldget = self.post('/api/social/inventory', token=self.tokens[0], op='get').get_json()
        self.assertEqual(oldget['items'], legacy['items'])
        oldequip = self.post('/api/social/inventory', token=self.tokens[0], op='equip',
                             item='1', on='1', revision=str(oldget['revision'])).get_json()
        self.assertEqual(oldequip['outline'], 1)
        self.assertNotIn('santa', oldequip)
        self.assertEqual(I.public(self.db, IDS[0])['santa'], 1)

    def test_christmas_revoke_does_not_refill_and_keeps_earn_time(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}):
            self.event_poll()
            stamp = self.db.execute("SELECT recorded FROM account_event_grants").fetchone()[0]
            with self.db: I.administer(self.db, IDS[0], "revoke", 3)
            for i in range(3): self.event_poll()
            self.assertNotIn(3, [r["id"] for r in self.kit().get_json()["items"]])
            row = self.db.execute("SELECT recorded,revoked FROM account_event_grants").fetchone()
            self.assertEqual(tuple(row), (stamp, 1))
        with self.db: I.administer(self.db, IDS[0], "grant", 3)
        self.assertIn(3, [r["id"] for r in self.kit().get_json()["items"]], 'operator restore stays possible')

    def test_christmas_legacy_head_conflict_at_revision_limit_stays_read_only(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}): self.event_poll()
        self.change(3, 1)
        with self.db:
            self.db.execute('UPDATE account_items SET equipped=1 WHERE steamid=? AND item=2', (IDS[0],))
            self.db.execute('UPDATE account_cosmetics SET revision=16777215 WHERE steamid=?', (IDS[0],))
        before = list(map(tuple, self.db.execute('SELECT * FROM account_event_items')))
        response = self.event_poll()
        self.assertEqual(response.status_code, 200)
        value = response.get_json()['players'][0]['inventory']
        self.assertEqual((value['revision'], value['santa']), (16777215, 0))
        self.assertEqual([r['equipped'] for r in value['items']], [0, 1, 0])
        self.assertEqual(list(map(tuple, self.db.execute('SELECT * FROM account_event_items'))), before)
        self.assertEqual(self.change(3, 1).status_code, 400)

    @staticmethod
    def core_state(db):
        tables = [r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type='table'"
                  " AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'account_event_%' ORDER BY name")]
        schema = list(map(tuple, db.execute("SELECT type,name,tbl_name,sql FROM sqlite_master"
                    " WHERE tbl_name NOT LIKE 'account_event_%' AND name NOT LIKE 'sqlite_%' ORDER BY type,name")))
        data = {t: sorted(map(tuple, db.execute('SELECT * FROM "' + t.replace('"', '""') + '"')), key=repr) for t in tables}
        return db.execute("PRAGMA user_version").fetchone()[0], schema, data

    def test_event_component_atomic_cuts_leave_all_old_schema_rows_exact(self):
        self.kit()
        for cut in range(6):  # begin, two ownership tables, version table, stamp, commit
            probe = sqlite3.connect(':memory:'); probe.row_factory = sqlite3.Row
            self.db.backup(probe)
            for t in ('account_event_items', 'account_event_grants', 'account_event_schema'):
                probe.execute('DROP TABLE ' + t)
            probe.commit()
            before = self.core_state(probe)

            class Cut:
                def __getattr__(self, name): return getattr(probe, name)
                def executescript(self, sql):
                    for index, statement in enumerate(x.strip() for x in sql.split(';') if x.strip()):
                        if index == cut: raise sqlite3.OperationalError('event component cut')
                        probe.execute(statement)

            with self.assertRaisesRegex(sqlite3.OperationalError, 'event component cut'):
                I.ensure_event_schema(Cut())
            self.assertEqual(self.core_state(probe), before)
            self.assertEqual(probe.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name LIKE 'account_event_%'").fetchone()[0], 0)
            I.ensure_event_schema(probe)
            self.assertEqual(self.core_state(probe), before)
            self.assertEqual(probe.execute('SELECT version FROM account_event_schema').fetchone()[0], 1)
            changes = probe.total_changes
            I.ensure_event_schema(probe)
            self.assertEqual(probe.total_changes, changes)
            probe.close()

    def test_event_component_refuses_future_or_incomplete_data_without_repair(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}): self.event_poll()
        for mode in ('future', 'future-mixed', 'missing', 'missing-column'):
            probe = sqlite3.connect(':memory:'); probe.row_factory = sqlite3.Row
            self.db.backup(probe)
            if mode.startswith('future'):
                probe.executescript('DROP TABLE account_event_schema; CREATE TABLE account_event_schema(version INTEGER); INSERT INTO account_event_schema VALUES(2);')
                if mode == 'future-mixed': probe.execute('INSERT INTO account_event_schema VALUES(1)')
            elif mode == 'missing-column':
                probe.executescript('ALTER TABLE account_event_grants RENAME TO old_grants;'
                    'CREATE TABLE account_event_grants(steamid TEXT,event TEXT,recorded INTEGER);'
                    'INSERT INTO account_event_grants SELECT steamid,event,recorded FROM old_grants; DROP TABLE old_grants;')
            else: probe.execute('DROP TABLE account_event_grants')
            probe.commit()
            before = list(map(tuple, probe.execute('SELECT * FROM account_event_items')))
            names = list(map(tuple, probe.execute("SELECT name,sql FROM sqlite_master ORDER BY name")))
            with self.assertRaisesRegex(RuntimeError, 'Unsupported/incomplete'):
                I.ensure_event_schema(probe)
            self.assertEqual(list(map(tuple, probe.execute('SELECT * FROM account_event_items'))), before)
            self.assertEqual(list(map(tuple, probe.execute("SELECT name,sql FROM sqlite_master ORDER BY name"))), names)
            probe.close()

    def test_event_data_survives_actual_prior_inventory_consumer_and_core_guard(self):
        with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}): self.event_poll()
        self.change(3, 1)
        data = (Path(__file__).parent / 'testdata/inventory-before-santa.py.txt').read_bytes()
        self.assertEqual(hashlib.sha256(data).hexdigest(), 'c70f2598cf57f7ae656feb689bc5bc667134fb8287f24bec71f8c6dd907047e2')
        legacy = types.ModuleType('inventory_before_santa')
        exec(compile(data, 'inventory-before-santa.py.txt', 'exec'), legacy.__dict__)
        S._refuse_newer_schema(self.db)  # unchanged actual core guard accepts unchanged26
        self.assertEqual((S.SCHEMA_VERSION, self.db.execute('PRAGMA user_version').fetchone()[0]), (26, 26))
        before = {t: list(map(tuple, self.db.execute('SELECT * FROM ' + t))) for t in ('account_event_items', 'account_event_grants')}
        with self.db:
            legacy.ensure(self.db, IDS[0])
            legacy.equip(self.db, IDS[0], 1, 1, legacy.snapshot(self.db, IDS[0])['revision'])
            legacy.equip(self.db, IDS[0], 2, 1, legacy.snapshot(self.db, IDS[0])['revision'])
        self.assertEqual([r['id'] for r in legacy.snapshot(self.db, IDS[0])['items']], [1, 2])
        for t, rows in before.items(): self.assertEqual(list(map(tuple, self.db.execute('SELECT * FROM ' + t))), rows)
        revision = I.snapshot(self.db, IDS[0])['revision']
        with self.db: I.ensure(self.db, IDS[0])
        restored = I.snapshot(self.db, IDS[0])
        self.assertEqual(restored['revision'], revision + 1)
        self.assertEqual((restored['outline'], restored['santa']), (1, 0))
        self.assertGreater(restored['hat'], 0, 'honour the actual old consumer party-head choice')
        self.assertIn(3, [r['id'] for r in restored['items']], 'only reconcile equipment; gift remains permanent')
        self.assertEqual(list(map(tuple, self.db.execute('SELECT * FROM account_event_grants'))), before['account_event_grants'])
        with self.db: I.equip(self.db, IDS[0], 3, 1, restored['revision'])
        self.assertEqual(I.public(self.db, IDS[0])['santa'], 1)
        self.db.execute('PRAGMA user_version=27')
        with self.assertRaisesRegex(RuntimeError, 'newer than'):
            S._refuse_newer_schema(self.db)  # no weakening of ahead-core refusal
        self.db.execute('PRAGMA user_version=26')  # isolated fixture only; no live DB change

    # P2287: date window, operator switch through surfd.env, signed main-menu earn.
    def season(self, when=utc(2027, 12, 12, 12)):
        # No env override; the fixture clock moves and lobby sessions are re-minted at it.
        env = patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("SURFD_CHRISTMAS_EVENT", None)
        self.now = when
        S._rate.clear()
        self.tokens = [self.hello(i + 1)["social"] for i in range(4)]
        self.heartbeat("p27510", 27510, "surf_test")

    def signin(self, i=0):
        return self.menu_read(self.menu_form(i, "presence"))

    def count(self, table):
        return self.db.execute("SELECT COUNT(*) FROM " + table).fetchone()[0]

    def test_christmas_season_window_edges_and_operator_overrides(self):
        unset = {}.get
        for when, on in ((utc(2026, 11, 30, 23, 59, 59), False), (utc(2026, 12, 1), True),
                         (utc(2026, 12, 31, 23, 59, 59), True), (utc(2027, 1, 1), True),
                         (utc(2027, 1, 8, 23, 59, 59), True), (utc(2027, 1, 9), False),
                         (utc(2027, 7, 1), False), (utc(2031, 12, 1), True)):
            self.assertEqual(I.christmas_active(when, unset), on, time_label(when))
        for flag in ("", " ", "yes", "2", "true"):
            self.assertTrue(I.christmas_active(utc(2026, 12, 25), {"SURFD_CHRISTMAS_EVENT": flag}.get), flag)
            self.assertFalse(I.christmas_active(utc(2026, 11, 30), {"SURFD_CHRISTMAS_EVENT": flag}.get), flag)
        self.assertTrue(I.christmas_active(utc(2027, 7, 1), {"SURFD_CHRISTMAS_EVENT": "1"}.get))
        self.assertTrue(I.christmas_active(utc(2027, 7, 1), {"SURFD_CHRISTMAS_EVENT": " 1 "}.get))
        self.assertFalse(I.christmas_active(utc(2026, 12, 25), {"SURFD_CHRISTMAS_EVENT": "0"}.get))
        self.assertFalse(I.christmas_active(utc(2026, 12, 25)), 'default reader is os.environ (setUp forces 0)')
        with patch.dict(os.environ):
            os.environ.pop("SURFD_CHRISTMAS_EVENT")
            self.assertFalse(I.christmas_active(), 'fixture clock 1800000000 is 15 Jan 2027')
            self.now = utc(2026, 12, 12)
            self.assertTrue(I.christmas_active(), 'no now: reads the clock')

    def test_christmas_menu_signin_grants_once_and_reports_it_once(self):
        self.season()
        self.assertEqual(self.count("account_cosmetics"), 0)
        first = self.signin()
        self.assertEqual((first["ok"], first["status"], first.get("granted")), (1, 200, [3]))
        self.assertEqual(self.count("social_menu_presence"), 1, 'presence row still written')
        for i in (0, 0, 3):  # fresh proofs, then the same account's second install
            self.now += 11
            again = self.signin(i)
            self.assertEqual(again["ok"], 1)
            self.assertNotIn("granted", again)
        self.assertEqual((self.count("account_event_items"), self.count("account_event_grants")), (1, 1))
        kit = self.kit().get_json()
        self.assertEqual([r["id"] for r in kit["items"]], [1, 2, 3])
        self.assertEqual((kit["items"][2], kit["santa"]), ({"id": 3, "colour": 0, "equipped": 0}, 0),
                         'earning must not auto-equip')
        modern = self.event_poll().get_json()["players"][0]["inventory"]
        self.assertEqual(modern["items"], kit["items"])
        legacy = self.event_poll(modern=False).get_json()["players"][0]["inventory"]
        self.assertEqual([r["id"] for r in legacy["items"]], [1, 2], 'older SSQC wire unchanged')
        self.assertNotIn("santa", legacy)
        self.assertEqual([r["id"] for r in I.public(self.db, IDS[0])["items"]], [1, 2, 3])
        self.assertEqual(self.count("account_event_grants"), 1, 'lobby presence after menu earn: no second claim')
        other = self.signin(1)
        self.assertEqual(other.get("granted"), [3], 'each account earns its own')

    def test_christmas_menu_signin_off_season_or_switched_off_grants_nothing(self):
        with patch.dict(os.environ):
            os.environ.pop("SURFD_CHRISTMAS_EVENT")
            reply = self.signin()  # fixture clock: 15 Jan 2027
        self.assertEqual((reply["ok"], "granted" in reply), (1, False))
        self.assertEqual(self.count("account_cosmetics"), 0, 'off season: no starter writes either')
        self.season()
        env_file = fixture.HOME / "xmas-p2287.env"
        self.addCleanup(lambda: env_file.unlink(missing_ok=True))
        env_file.write_text("SURFD_KEY=testkey\nSURFD_CHRISTMAS_EVENT=0\n")
        with patch.object(S, "ENV_PATH", str(env_file)):
            self.assertNotIn("granted", self.signin())
            self.event_poll()
            self.assertEqual(self.count("account_event_grants"), 0, 'surfd.env 0 stops menu and lobby earning')
            with patch.dict(os.environ, {"SURFD_CHRISTMAS_EVENT": "1"}):
                self.now += 11
                self.assertEqual(self.signin().get("granted"), [3], 'process env wins over surfd.env')
        self.season(utc(2027, 6, 1))
        env_file.write_text("SURFD_KEY=testkey\nSURFD_CHRISTMAS_EVENT=1\n")
        with patch.object(S, "ENV_PATH", str(env_file)):
            self.assertEqual(self.signin(1).get("granted"), [3], 'surfd.env 1 forces it on off season')

    def test_christmas_menu_signin_unlinked_or_banned_gets_nothing(self):
        self.season()
        with self.db:
            self.db.execute("UPDATE accounts SET banned_at=1 WHERE steamid=?", (IDS[1],))
            self.db.execute("DELETE FROM keylinks WHERE steamid=?", (IDS[2],))
        for i in (1, 2):
            reply = self.signin(i)
            self.assertEqual((reply["ok"], reply["status"]), (0, 403))
            self.assertNotIn("granted", reply)
        self.assertEqual((self.count("account_event_items"), self.count("account_event_grants"),
                          self.count("social_menu_presence")), (0, 0, 0))
        self.assertFalse(I.grant_christmas_presence(self.db, IDS[1], self.now, {}.get), 'banned')
        self.assertEqual(self.signin().get("granted"), [3], 'control: a linked account in the same run earns')

    def test_christmas_menu_signin_full_or_failing_grant_keeps_presence(self):
        self.season()
        self.kit()
        with patch.object(I, "CAPACITY", 2):
            full = self.signin()
        self.assertEqual((full["ok"], "granted" in full), (1, False))
        self.assertEqual((self.count("account_event_items"), self.count("account_event_grants")), (0, 0),
                         'a full inventory does not consume eligibility')
        revision = self.kit().get_json()["revision"]
        for error in (ValueError("Inventory is full"), sqlite3.IntegrityError("fixture grant failure")):
            def failing(db, sid, now, setting, error=error):
                db.execute("UPDATE account_cosmetics SET revision=revision+1 WHERE steamid=?", (sid,))
                raise error
            self.now += 11
            with patch.object(I, "grant_christmas_presence", failing):
                reply = self.signin()
            self.assertEqual((reply["ok"], reply["status"], "granted" in reply), (1, 200, False), repr(error))
            self.assertEqual(self.db.execute("SELECT seen FROM social_menu_presence").fetchone()[0], self.now)
            self.assertEqual(self.kit().get_json()["revision"], revision, 'partial grant rolled back')
        self.now += 11
        self.assertEqual(self.signin().get("granted"), [3], 'room again: earned on the next sign-in')

    def test_christmas_menu_signin_never_refills_a_revoked_hat_across_seasons(self):
        self.season(utc(2026, 12, 20))
        self.assertEqual(self.signin().get("granted"), [3])
        stamp = self.db.execute("SELECT event,recorded FROM account_event_grants").fetchone()
        self.assertEqual(tuple(stamp), (I.CHRISTMAS_EVENT, utc(2026, 12, 20)))
        with self.db:
            I.administer(self.db, IDS[0], "revoke", 3)
            I.administer(self.db, IDS[1], "revoke", 3)  # revoked before ever earning
        for when in (utc(2027, 1, 8, 12), utc(2027, 12, 2), utc(2028, 12, 24)):
            self.season(when)
            for i in (0, 1):
                reply = self.signin(i)
                self.assertEqual(reply["ok"], 1)
                self.assertNotIn("granted", reply, time_label(when))
            self.event_poll((0, 1))
        self.assertEqual(self.count("account_event_items"), 0)
        rows = {r["steamid"]: (r["event"], r["recorded"], r["revoked"])
                for r in self.db.execute("SELECT * FROM account_event_grants")}
        self.assertEqual(rows, {IDS[0]: (I.CHRISTMAS_EVENT, utc(2026, 12, 20), 1),
                                IDS[1]: (I.CHRISTMAS_EVENT, utc(2026, 12, 20), 1)})
        self.assertEqual(self.signin(2).get("granted"), [3], 'control: a new account still earns in 2028')


def time_label(when):
    return "%04d-%02d-%02d %02d:%02d:%02d" % tuple(I.time.gmtime(when))[:6]


if __name__ == "__main__":
    unittest.main()
