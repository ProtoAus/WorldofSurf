// Synthetic DOM/network controls for the public scripts; no browser/layout claim.
'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { execFileSync } = require('node:child_process');
const baseIndex = process.argv.indexOf('--base');
const base = baseIndex >= 0 ? process.argv[baseIndex + 1] : null;
const path = require('node:path');
const root = path.resolve(__dirname, '..');
class Element {
  constructor(tag = 'div') {
    this.tagName = tag; this.children = []; this.events = {}; this.attrs = {};
    this.value = ''; this.style = {}; this.hidden = false; this.checked = false;
    this.classList = { add() {} };
  }
  set textContent(s) { this.text = String(s); this.children = []; }
  get textContent() { return (this.text || '') + this.children.map(x => x.textContent).join(''); }
  appendChild(e) {
    if (e.tagName === 'fragment') { e.children.forEach(x => this.appendChild(x)); return e; }
    this.children.push(e); e.parentNode = this; return e;
  }
  remove() { this.parentNode.children = this.parentNode.children.filter(x => x !== this); }
  setAttribute(k, v) { this.attrs[k] = v; }
  getAttribute(k) { return this.attrs[k]; }
  removeAttribute(k) { delete this.attrs[k]; }
  addEventListener(k, f) { this.events[k] = f; }
  querySelectorAll() { return []; }
  querySelector(tag) {
    for (const child of this.children) {
      if (child.tagName === tag) return child;
      const match = child.querySelector(tag);
      if (match) return match;
    }
    return null;
  }
  focus() { this.focused = true; }
  get firstChild() { return this.children[0]; }
}
function harness(file) {
  const ids = {}, requests = [], timers = new Map(), events = {}, winEvents = {};
  const chips = ['active', 'az', 'runs', 'times', 'demos', 'tier'].map(k => { const e = new Element('button'); e.setAttribute('data-sort', k); return e; });
  let tid = 0;
  const document = {
    head: new Element('head'), hidden: false,
    getElementById(id) { return ids[id] || (ids[id] = new Element()); },
    createElement: t => new Element(t), createDocumentFragment: () => new Element('fragment'),
    createTextNode: t => { const e = new Element(); e.textContent = t; return e; },
    querySelectorAll: s => s === '.chip[data-sort]' ? chips : [], addEventListener: (k, f) => { events[k] = f; }
  };
  const context = {
    wosDownload: { NAME: /^[a-z0-9_]+$/i, button(kind, map) { const e = new Element('a'); e.href = kind + '/' + map; return e; } },
    document, location: { hash: '' },
    history: { replaceState(_state, _title, hash) { context.location.hash = hash; } }, console, Date,
    Image: function () {},
    localStorage: { getItem(k) { return this[k]; }, setItem(k, v) { this[k] = v; }, removeItem(k) { delete this[k]; } },
    setTimeout(f, ms) { timers.set(++tid, { f, ms }); return tid; },
    clearTimeout(id) { timers.delete(id); },
    fetch(url) {
      return new Promise((resolve, reject) => requests.push({ url, resolve: doc => resolve({ ok: true, json: () => Promise.resolve(doc) }), reject }));
    },
    addEventListener: (k, f) => { winEvents[k] = f; }
  };
  context.window = context;
  vm.createContext(context);
  vm.runInContext(base ? execFileSync('git', ['show', base + ':' + file], { cwd: root, encoding: 'utf8' }) : fs.readFileSync(path.join(root, file), 'utf8'), context);
  return { ids, requests, document, events, winEvents, context, chips,
    timer(ms) { const e = [...timers].find(([, t]) => t.ms === ms); assert.ok(e, 'timer ' + ms); timers.delete(e[0]); e[1].f(); } };
}
const tick = async () => { for (let n = 0; n < 12; n++) await Promise.resolve(); };
async function board() {
  const h = harness('surfd/web/board.js');
  h.events.DOMContentLoaded();
  assert.equal(h.document.head.children.length, 0, 'no viewer on list route');
  const maps = Array.from({ length: 2500 }, (_, i) => ({ map: 'surf_' + String(i).padStart(4, '0'), runs: i % 2, imp: 0, last: i, mt: i % 2 + 1, have: 1 }));
  maps.push({ map: 'surf_archive', have: 0, runs: 0, imp: 56, reps: 1 });
  h.requests[0].resolve({ maps, tiers: true }); await tick();
  assert.equal(h.ids.maps.children.length, 100);
  assert.match(h.ids.summary.textContent, /2500 maps · 1250 with WOS times/);
  assert.ok(h.chips[3].hidden, 'mixing record counts is not a default sort');
  h.ids.q.value = 'surf_archive'; h.ids.q.events.input();
  assert.equal(h.ids.maps.children.length, 0);
  h.ids.archive.checked = true; h.ids.archive.events.change();
  assert.equal(h.ids.maps.children.length, 1, 'archive toggle recovers imported-only maps');
  assert.match(h.ids.maps.children[0].textContent, /56 imported/);
  h.chips[3].events.click();
  h.ids.archive.checked = false; h.ids.archive.events.change();
  assert.equal(h.chips[0].getAttribute('aria-pressed'), 'true', 'reset archive sort');
  h.ids.q.value = ''; h.ids.q.events.input();
  const firstMapNode = h.ids.maps.children[0];
  h.ids.mapsmore.events.click();
  assert.equal(h.ids.maps.children.length, 200);
  assert.equal(h.ids.maps.children[0], firstMapNode, 'load-more appends without rebuilding existing rows');
  assert.equal(h.ids.maps.children[100].querySelector('a').focused, true, 'expansion focuses first new map');
  h.ids.q.value = 'surf_0000'; h.ids.q.events.input();
  assert.equal(h.ids.maps.children.length, 1, 'search beyond initial active page');
  assert.equal(h.ids.maps.children[0].querySelector('a').href, '#m=surf_0000');
  assert.equal(h.ids.mapsmore.hidden, true);
  h.ids.q.value = ''; h.ids.q.events.input();
  assert.equal(h.ids.maps.children.length, 100, 'search reset restores cap');
  h.chips[1].events.click();
  assert.equal(h.ids.maps.children[0].querySelector('a').href, '#m=surf_0000', 'sort covers entire catalogue');
  h.ids.mapsmore.events.click();
  h.ids.tiers.children[2].events.click();
  assert.equal(h.ids.maps.children.length, 100, 'tier filter resets cap');
  assert.match(h.ids.summary.textContent, /1250 matching/);
  assert.equal(h.ids.maps.children[0].querySelector('a').href, '#m=surf_0001');
  h.ids.tiers.children[2].events.click();
  assert.match(h.ids.summary.textContent, /2500 maps/);
  const route = hash => { h.context.location.hash = hash; h.winEvents.hashchange(); };
  route('#r=one'); route('#r=two');
  assert.equal(h.document.head.children.length, 1, 'viewer singleflight');
  route('');
  h.document.head.children[0].onerror(); await tick();
  assert.equal(h.ids.err.hidden, true, 'stale script failure does not paint list error');
  route('#r=three');
  assert.equal(h.document.head.children.length, 1, 'failed script can retry');
  h.document.head.children[0].onerror(); await tick();
  assert.equal(h.ids.runretry.hidden, false);
  assert.match(h.ids.err.textContent, /retry/);
  h.ids.runretry.events.click();
  assert.equal(h.document.head.children.length, 1, 'retry button loads new external script');
  assert.equal(h.document.head.children[0].src, 'runview.js');
  h.context.FSRun = { View: function () { throw Error('stale render'); } };
  route(''); h.document.head.children[0].onload();
  h.requests.filter(r => r.url.startsWith('api/run/')).forEach(r => r.resolve({})); await tick();
  assert.equal(h.ids.err.hidden, true, 'stale success never instantiates viewer');
  assert.equal(h.ids.maps.children.length, 100, 'back route preserves map cap');
  let views = 0, destroyed = 0;
  const pauses = [];
  h.context.FSRun = { View: function (_canvas, _body, opts) {
    views++; pauses.push(opts.onpause);
    this.destroy = () => { destroyed++; opts.onpause(0.25); };
  } };
  route('#r=four');
  h.requests[h.requests.length - 1].resolve({ tr: 'ranked', name: 'Runner', disp: 'surf_test', map: 'surf_test', ms: 1234,
    track: 0, leg: 0, style: 'clean', when: 1, stats: { max_speed: 1, avg_speed: 1, duration: 1 }, head: {}, rid: 'four' });
  await tick();
  assert.equal(views, 1, 'loaded viewer renders current run');
  assert.match(h.ids.runtitle.textContent, /surf_test/);
  pauses[0](0.5);
  assert.equal(h.context.location.hash, '#r=four&at=0.50', 'current pause publishes timestamp');
  route('#r=five');
  assert.equal(h.context.location.hash, '#r=five', 'disposal cannot publish prior run hash');
  h.requests[h.requests.length - 1].reject(Error('synthetic failure')); await tick();
  h.ids.runretry.events.click();
  assert.equal(h.requests[h.requests.length - 1].url, 'api/run/five', 'retry targets failed destination, not disposed run');
  route('');
  assert.equal(destroyed, 1, 'replacement destroys old viewer once');
  pauses[0](1);
  assert.equal(h.context.location.hash, '', 'obsolete pause cannot hijack another route');
  console.log('PASS board: cap/search/focus/reset/back, lazy retry and callback-faithful stale navigation controls');
}
async function boardCourses() {
  const h = harness('surfd/web/board.js'), ids = h.ids;
  const route = hash => { h.context.location.hash = hash; h.winEvents.hashchange(); };
  const reply = async doc => { h.requests.at(-1).resolve(doc); await tick(); };
  const player = 'abc123def456', other = '123456abcdef';
  const course = { map: 'surf_fixture_v2', author: 'Mapper, Co-Author', tier: 3, type: 'staged', cp: 0,
    finishers: 32, main: '1', stages: '1-0', bonuses: '-1', pb: 12345, rank: 2, wr: 12345 };
  const linear = { ...course, map: 'surf_fixture', author: 'Other', type: 'linear', cp: 4, stages: '', wr: 11000,
    bonuses: '1-0', finishers: 2, pb: 13000 };
  const partial = { ...linear, map: 'surf_partial', main: '0', bonuses: '?', stages: '1', pb: 0, rank: 0 };
  const untouched = { ...partial, map: 'surf_unplayed', bonuses: '', stages: '' };
  const page = { v: 1, source: 'wos', style: 'clean', requested_player: player, player_known: true,
    offset: 0, more: false, rows: [course] };
  ids.coursefilters = new Element();
  for (const key of ['main', 'stages', 'bonuses', 'one']) {
    const b = new Element('button'); b.setAttribute('data-left', key); ids.coursefilters.appendChild(b);
  }
  h.context.location.hash = '#p=' + player; h.events.DOMContentLoaded();
  await reply({ who: player, name: '^2Runner', n: 1, maps: 1, src: 'ranked' });
  assert.equal(h.requests.at(-1).url, 'api/courses?offset=0&limit=400&player=' + player);
  await reply({ ...page, more: true });
  assert.equal(ids.coursebars.children.length, 0, 'no incomplete totals');
  assert.equal(h.requests.at(-1).url, 'api/courses?offset=1&limit=400&player=' + player);
  await reply({ ...page, offset: 1, rows: [linear, partial, untouched] });
  assert.deepEqual(ids.coursebars.children.map(x => x.querySelector('strong').textContent), ['2 / 4', '2 / 3', '2 / 3']);
  assert.equal(ids.nearrows.children.length, 2, 'exclude unknown groups and untouched maps');
  assert.match(ids.nearrows.children[1].children[3].title, /#2 · Tied time/);
  assert.deepEqual(ids.nearrows.children.map(x => x.children[4].firstChild.href),
    ['#m=surf_fixture&t=3&l=0&s=clean', '#m=surf_fixture_v2&t=0&l=3&s=clean'].map(url => url + '&viewer=' + player + '&from=profile'));
  route(ids.browseone.href);
  assert.equal(h.requests.at(-1).url, 'api/maps', 'reuse completed course pages from profile');
  await reply({ maps: [{ map: 'Surf_fixture_v2', runs: 2, have: 1, last: 3 },
    { map: 'surf_archive', have: 0, runs: 0, imp: 4 }] });
  assert.match(ids.coursecontext.textContent, /Runner/);
  assert.equal(ids.maps.children.length, 2, 'join exact build case-insensitively and include catalogue-only maps');
  const [main, stages, bonuses, one] = ids.coursefilters.children;
  assert.equal(one.getAttribute('aria-pressed'), 'true');
  stages.events.click();
  assert.equal(ids.maps.children.length, 1);
  const strip = ids.maps.firstChild.children[9].firstChild;
  assert.equal(strip.children[1].children.length, 2, 'no token for numbering gaps');
  assert.equal(strip.children[1].children[1].href, '#m=surf_fixture_v2&t=0&l=3&s=clean&viewer=' + player + '&left=one,stages');
  assert.equal(strip.children[2].children[0].href, '#m=surf_fixture_v2&t=2&l=0&s=clean&viewer=' + player + '&left=one,stages');
  bonuses.events.click(); assert.equal(ids.maps.children.length, 0, 'filters intersect');
  stages.events.click(); assert.match(ids.maps.textContent, /4 CP/);
  assert.equal(ids.mapback.href, '#progress=' + player + '&left=one,bonuses');
  ids.mapreset.events.click(); main.events.click();
  assert.equal(ids.maps.children.length, 2, 'main still filterable with unrelated unknown group');
  ids.mapreset.events.click();
  ids.q.value = 'co-author'; ids.q.events.input();
  assert.equal(ids.maps.children.length, 1); assert.match(ids.maps.textContent, /Surf_fixture_v2/);
  ids.maptype.value = 'linear'; ids.maptype.events.change(); assert.equal(ids.maps.children.length, 0);
  ids.mapreset.events.click();
  const pb = ids.maphead.children[8]; pb.firstChild.events.click();
  assert.match(ids.maps.firstChild.textContent, /0:12.345/);
  pb.firstChild.events.click(); assert.match(ids.maps.firstChild.textContent, /0:13.000/);
  assert.equal(pb.getAttribute('aria-sort'), 'descending');
  route(ids.coursebars.children[1].href);
  assert.equal(ids.maps.children.length, 1);
  assert.equal(stages.getAttribute('aria-pressed'), 'true');
  route('#progress=' + other + '&left=one');
  assert.equal(ids.maps.children.length, 0, 'prior player is cleared while loading');
  await reply({ ...page, requested_player: other, player_known: false, rows: [{ ...course, wr: 11000 }] });
  assert.equal(ids.coursefilters.hidden, true); assert.match(ids.coursenote.textContent, /unavailable/);
  assert.doesNotMatch(ids.maps.textContent, /✓|–|0:12.345/);
  route('');
  assert.equal(h.requests.at(-1).url, 'api/courses?offset=0&limit=400');
  await reply({ ...page, requested_player: '', player_known: false, rows: [
    { ...course, bonuses: 'u?', wr: 11000 }, { ...linear, bonuses: 'u' },
    { ...partial, map: 'surf_no_board', board: false, main: '?', stages: '?', bonuses: '?' }
  ] });
  assert.doesNotMatch(ids.maps.textContent, /✓|–|0:12.345/);
  const guest = ids.maps.firstChild.children[9].firstChild.children[2];
  assert.equal(guest.children[0].href, '#m=surf_fixture_v2&t=1&l=0&s=clean');
  assert.equal(guest.children[1].tagName, 'span', 'uncertainty is not bonus 2');
  assert.equal(ids.maps.firstChild.children[5].textContent, '?');
  assert.equal(ids.maps.children[1].children[5].textContent, '1', 'one guest bonus is a known course');
  assert.equal(ids.maps.children[2].querySelector('a'), null, 'untimed map has no broken leaderboard links');
  const third = 'eeeeeeeeeeee';
  route('#progress=' + third); const stale = h.requests.at(-1);
  route(''); stale.resolve({ ...page, requested_player: third }); await tick(); assert.doesNotMatch(ids.maps.textContent, /✓|–|0:12.345/);
  route('#progress=' + third); await reply({ ...page, requested_player: third, more: true });
  h.requests.at(-1).reject(Error('offline')); await tick();
  assert.match(ids.coursenote.textContent, /unavailable/); assert.equal(ids.coursefilters.hidden, true);
  assert.match(ids.maps.textContent, /Surf_fixture_v2/); assert.doesNotMatch(ids.maps.textContent, /✓|–|0:12.345/);
  route('#progress=' + third); await reply({ ...page, requested_player: other });
  assert.match(ids.coursenote.textContent, /unavailable/); assert.doesNotMatch(ids.maps.textContent, /✓|–|0:12.345/);
  route('#p=' + other); await reply({ who: other, name: 'Someone', n: 1, maps: 1 });
  await reply({ ...page, requested_player: other, rows: [{ ...partial, bonuses: '' }] });
  assert.equal(ids.mapback.href, '#progress=' + other, 'never return a different player from a course board');
  assert.equal(ids.nearrows.firstChild.children[4].firstChild.href, '#m=surf_partial&t=0&l=0&s=clean&viewer=' + other + '&from=profile');
  assert.equal(ids.coursebars.children[2].querySelector('small').textContent, 'No known courses');
  route('#p=' + player);
  assert.equal(ids.courseprofile.hidden, true); assert.equal(ids.nearrows.children.length, 0);
  assert.equal(ids.pstats.children.length, 0, 'a profile error must not leave the last player’s numbers');
  await reply({ who: player, name: 'Runner', n: 1, maps: 1 });
  await reply({ ...page, rows: [{ ...course, map: 'bad', stages: '10x' }] });
  assert.match(ids.profilenote.textContent, /unavailable/); assert.equal(ids.coursebars.children.length, 0);
  assert.equal(ids.near.hidden, true); assert.equal(ids.browsemaps.hidden, true);
  console.log('PASS course pages, profile totals, filters, sort, exact course links, guest/unknown/failure and route changes');
}
async function boardSources() {
  const h = harness('surfd/web/board.js');
  const route = hash => { h.context.location.hash = hash; h.winEvents.hashchange(); };
  const reply = async (tier, name, style = 'clean', track = 0, leg = 0) => {
    const req = h.requests.at(-1);
    const q = new URLSearchParams(req.url.split('?')[1]);
    assert.equal(q.get('tier'), tier);
    assert.equal(q.get('style'), style);
    assert.equal(Number(q.get('track')), track);
    assert.equal(Number(q.get('leg')), leg);
    const rows = name ? [{ r: 1, who: 'player', name, when: 1, ms: 3000, tr: tier }] : [];
    req.resolve({ tier, style, track, leg, map: 'surf_fixture', disp: 'surf_fixture', have: 1,
      n: rows.length, rows, counts: { ranked: 1, ksf: 2, momentum: 3 },
      ksf_topup: { eligible: true }, mom_topup: { eligible: true } });
    await tick();
  };
  h.context.location.hash = '#m=surf_fixture'; h.events.DOMContentLoaded();
  assert.match(h.requests.at(-1).url, /track=0&leg=0&style=clean&tier=ranked&summary=1$/);
  await reply('ranked', 'Native runner');
  assert.match(h.ids.rows.textContent, /Native runner/);
  assert.equal(h.ids.ksftopup.children.length, 0, 'no import controls on WOS');
  assert.deepEqual(h.ids.srcs.children.map(b => b.textContent), ['WOS1', 'CS:S (KSF)2', 'Momentum Mod3']);
  assert.equal(h.ids.srcs.children[0].getAttribute('aria-pressed'), 'true');
  h.ids.srcs.children[1].events.click(); h.winEvents.hashchange();
  await reply('ksf', 'Source runner');
  assert.equal(h.ids.srcs.children[1].getAttribute('aria-pressed'), 'true');
  assert.match(h.ids.rows.textContent, /Source runner/);
  assert.doesNotMatch(h.ids.rows.textContent, /Native runner/);
  assert.match(h.context.location.hash, /tier=ksf$/);
  assert.match(h.ids.ksftopup.textContent, /Fetch/);
  h.ids.srcs.children[2].events.click(); h.winEvents.hashchange();
  await reply('momentum', 'Momentum runner');
  assert.match(h.ids.rows.textContent, /Momentum runner/);
  route('#m=surf_fixture&t=1&l=2&s=sw');
  await reply('ksf', 'Sideways runner', 'sw', 1, 2);
  assert.match(h.context.location.hash, /t=1&l=2&s=sw&tier=ksf$/);
  h.ids.srcs.children[0].events.click(); h.winEvents.hashchange();
  await reply('ranked', null, 'clean', 1, 2);
  assert.match(h.ids.empty.textContent, /for WOS yet.*CS:S.*Momentum/);
  route('#m=surf_fixture&s=tas');
  await reply('community', 'TAS runner', 'tas');
  assert.match(h.ids.srcs.textContent, /assisted/);
  route('#m=surf_fixture&tier=combined');
  await reply('combined', 'Legacy combined runner');
  assert.match(h.context.location.hash, /tier=combined$/);
  assert.match(h.ids.srcs.textContent, /All games/);
  console.log('PASS source boards: WOS default, CS:S/Momentum opt-in, TAS, source-specific styles and legacy links');
}
async function boardWindows() {
  const h = harness('surfd/web/board.js'), { ids, context, requests } = h;
  const route = hash => { context.location.hash = hash; h.winEvents.hashchange(); };
  const click = id => { ids[id].events.click(); h.winEvents.hashchange(); };
  const submit = id => { ids[id].events.submit({ preventDefault() {} }); h.winEvents.hashchange(); };
  const query = () => new URLSearchParams(requests.at(-1).url.split('?')[1]);
  const reply = async body => { requests.at(-1).resolve(body); await tick(); };
  const viewer = 'abc123def456', other = 'abc000def000';
  const path = '#m=surf_fixture&t=0&l=0&s=clean&viewer=' + viewer + '&left=one,stages';
  const row = (r, ms, who, name) => ({ r, ms, who, name, when: 1, tr: 'ranked' });
  const leader = row(1, 47100, 'aaa000bbb000', '^3Harbor');
  const ahead = row(136, 53073, other, 'Aster'), pb = row(137, 53115, viewer, 'Rider');
  const summary = { total: 812, leader_ms: 47100, leader_name: '^3Harbor', pb_rank: 137, pb_ms: 53115, ahead_ms: 53073 };
  const body = { map: 'surf_fixture', disp: 'surf_fixture', have: 1, bsp: 1, tier: 'ranked', track: 0, leg: 0,
    style: 'clean', offset: 0, n: 812, limit: 2, summary, rows: [leader, row(2, 47100, other, 'Rider')],
    boards: [{track: 0, leg: 3}, {track: 2, leg: 0}, {track: 0, leg: 3}] };
  context.location.hash = path; h.events.DOMContentLoaded();
  assert.equal(query().get('viewer'), viewer); await reply(body);
  assert.equal(ids.mapback.href, '#progress=' + viewer + '&left=one,stages');
  assert.deepEqual(ids.legs.children.map(x => x.textContent), ['Main', 'Stage 3', 'Bonus 2']);
  assert.equal(ids.prevleg.disabled, true);
  assert.match(ids.boardstats.textContent, /0:47.100Harbor.*0:53.115#137 of 812.*\+6.015.*#1360.043 s faster to pass/);
  const selectedViews = () => ['top', 'around', 'friends'].filter(id => ids[id].getAttribute('aria-pressed') === 'true');
  assert.deepEqual(selectedViews(), ['top']);
  assert.equal(ids.rows.children[1].children[3].textContent, '0.000', 'tie is not first');
  click('around');
  assert.equal(query().get('near'), viewer); assert.equal(query().has('offset'), false);
  await reply({ ...body, offset: 135, near: { who: viewer, found: true }, rows: [ahead, pb] });
  assert.match(ids.rows.children[1].className, /selected.*target/);
  assert.deepEqual(selectedViews(), ['around']);
  ids.friends.events.click(); assert.deepEqual(selectedViews(), ['friends']);
  ids.friends.events.click(); assert.deepEqual(selectedViews(), ['around']);
  assert.equal(context.location.hash, path + '&around=1', 'refresh retains Around and progress filters');
  assert.equal(ids.rows.children[1].children[3].textContent, '+6.015');
  ids.rows.firstChild.children[5].firstChild.events.click();
  assert.equal(ids.gaphead.textContent, 'To #136');
  assert.equal(ids.rows.children[1].children[3].textContent, '+0.042');
  click('top'); await reply(body);
  assert.equal(ids.rows.firstChild.children[3].textContent, '−5.973', 'persist reference away from its page');
  ids.ref.value = 'pb'; ids.ref.events.change();
  assert.equal(ids.gaphead.textContent, 'To PB');
  assert.equal(ids.rows.firstChild.children[3].textContent, '−6.015');
  ids.boardname.value = 'Rid & er'; submit('boardsearch');
  assert.equal(query().get('name'), 'Rid & er'); assert.equal(query().has('near'), false);
  await reply({ ...body, n: 1, rows: [pb] });
  assert.deepEqual(selectedViews(), [], 'search results are not the Top view');
  assert.match(ids.range.textContent, /1 of 1 matches · original ranks/);
  assert.equal(ids.rows.firstChild.firstChild.textContent, '137');
  assert.equal(ids.rank.max, '812');
  route(path + '&name=Rider');
  await reply({ ...body, n: 3, rows: [body.rows[1], pb] });
  ids.more.events.click();
  assert.equal(query().get('offset'), '2'); assert.equal(query().get('name'), 'Rider');
  await reply({ ...body, n: 3, offset: 2, rows: [row(799, 97401, '000013579aaa', 'Rider')] });
  assert.deepEqual(ids.rows.children.map(tr => tr.firstChild.textContent), ['2', '137', '799']);
  assert.equal(ids.more.hidden, true); assert.equal(ids.next.disabled, true);
  route(path + '&name=Missing'); await reply({ ...body, n: 0, rows: [] });
  assert.match(ids.empty.textContent, /No players match/);
  assert.match(ids.boardstats.textContent, /#137 of 812/, 'empty search is not an empty board');
  ids.rank.value = '812'; submit('jump');
  assert.equal(query().get('offset'), '811'); assert.equal(query().has('name'), false);
  await reply({ ...body, offset: 811, rows: [row(812, 98000, other, 'Rider')] });
  assert.deepEqual(selectedViews(), [], 'a rank jump clears the view underline');
  assert.match(ids.rows.firstChild.className, /target/); assert.equal(ids.next.disabled, true);
  click('previous'); assert.equal(query().get('offset'), '809');
  await reply({ ...body, offset: 809, rows: [row(810, 96000, other, 'Rider'), row(811, 97000, viewer, 'Rider')] });
  const count = requests.length;
  ids.rows.firstChild.children[1].firstChild.events.click();
  assert.deepEqual(JSON.parse(context.localStorage['wos.board.favourites']), [other]);
  ids.friends.events.click(); assert.equal(requests.length, count, 'local list never submitted');
  assert.match(ids.friendnote.textContent, /1 in loaded rows only/);
  assert.equal(ids.rows.children.length, 1, 'match handles, not display names');
  assert.equal(ids.rows.firstChild.firstChild.textContent, '810');
  click('next'); assert.doesNotMatch(requests.at(-1).url, /friends|abc000def000/);
  await reply({ ...body, offset: 811, rows: [row(812, 98000, viewer, 'Rider')] });
  assert.match(ids.empty.textContent, /No favourites/);
  ids.friends.events.click();
  click('nextleg'); assert.equal(query().get('leg'), '3');
  assert.equal(query().get('viewer'), viewer); assert.equal(query().has('offset'), false);
  await reply({ ...body, leg: 3, summary: { ...summary, ahead_ms: 53115 } });
  assert.equal(ids.gaphead.textContent, 'To #1', 'different course forgets comparisons');
  assert.match(ids.boardstats.textContent, /0.001 s faster/);
  ids.legs.value = '2'; ids.legs.events.change.call(ids.legs); h.winEvents.hashchange();
  assert.equal(query().get('track'), '2'); assert.equal(query().get('leg'), '0');
  await reply({ ...body, track: 2, summary: { ...summary, pb_rank: 0, pb_ms: 0 } });
  assert.equal(ids.around.disabled, true); assert.match(ids.boardstats.textContent, /No time here/);
  route('#m=surf_fixture&offset=135');
  await reply({ ...body, summary: undefined, offset: 135, rows: [ahead, pb] });
  assert.equal(ids.rows.children[1].children[3].textContent, '—', 'never infer #1 from a loaded minimum');
  assert.match(ids.boardstats.textContent, /Choose player/); assert.doesNotMatch(ids.boardstats.textContent, /No time here/);
  assert.equal(ids.boardsearch.hidden, true);
  ids.rows.firstChild.children[5].children[1].events.click(); h.winEvents.hashchange();
  assert.equal(query().get('viewer'), other); assert.equal(query().get('near'), other);
  route(path); await reply(body);
  ids.more.events.click(); const stale = requests.at(-1);
  route('#m=surf_away&tier=ksf');
  assert.equal(ids.rows.children.length, 0); assert.equal(ids.srcs.children.length, 0);
  assert.equal(ids.more.disabled, false); assert.equal(ids.mapdl.hidden, true);
  const ksf = { ...body, map: 'surf_away', disp: 'surf_away', tier: 'ksf', ksf_topup: { eligible: true } };
  await reply(ksf); assert.match(ids.ksftopup.textContent, /Fetch/);
  ids.more.events.click(); const previous = requests.at(-1);
  stale.reject(Error('offline')); await tick();
  assert.equal(ids.more.disabled, true, 'stale failure cannot enable another request');
  assert.equal(ids.moreerror.textContent, ''); assert.equal(ids.err.hidden, true);
  ids.ksftopup.children[2].events.click();
  assert.equal(query().has('refresh'), true); assert.equal(ids.ksftopup.children.length, 0);
  requests.at(-1).reject(Error('offline')); await tick();
  assert.equal(ids.mapretry.hidden, false); assert.equal(ids.boardtools.hidden, true);
  assert.match(ids.mapstatus.textContent, /unavailable/);
  ids.mapretry.events.click(); await reply(ksf);
  previous.resolve({ ...ksf, offset: 2, rows: [ahead, pb] }); await tick();
  assert.equal(ids.rows.children.length, 2, 'late page not appended after refresh');
  ids.more.events.click(); requests.at(-1).reject(Error('offline')); await tick();
  assert.equal(ids.rows.children.length, 2); assert.equal(ids.more.disabled, false);
  assert.match(ids.more.textContent, /Retry/); assert.match(ids.moreerror.textContent, /reach/);
  ids.more.events.click(); assert.equal(query().get('offset'), '2');
  await reply({ ...ksf, offset: 2, rows: [row(3, 48000, other, 'Another'), row(4, 49000, viewer, 'Fourth')] });
  assert.equal(ids.moreerror.textContent, ''); assert.equal(ids.rows.children.length, 4);
  const link = ids.rows.children[3].children[1].querySelector('a');
  link.events.click({}); route(link.href);
  assert.match(ids.playersback.href, /tier=ksf&offset=2&focus=4/);
  route(ids.playersback.href); assert.equal(query().get('offset'), '2');
  await reply({ ...ksf, offset: 2, rows: [row(3, 48000, other, 'Another'), row(4, 49000, viewer, 'Fourth')] });
  assert.match(ids.rows.children[1].className, /target/);
  ids.more.events.click();
  await reply({ ...ksf, offset: 4, rows: [row(5, 51000, other, 'Fifth')], summary: { ...summary, leader_ms: 45000 } });
  assert.equal(ids.rows.children.length, 2, 'do not splice windows with different leaders');
  assert.match(ids.moreerror.textContent, /Board changed/); ids.more.events.click();
  assert.equal(query().get('offset'), '2'); assert.equal(query().has('refresh'), true);
  await reply({ ...ksf, offset: 2, rows: [row(3, 48000, other, 'Another'), row(4, 49000, viewer, 'Fourth')] });
  assert.equal(ids.moreerror.textContent, '');
  route('#m=surf_fixture&viewer=12345678&around=1');
  assert.equal(query().has('viewer'), false); assert.equal(query().has('near'), false);
  await reply({ ...body, rows: [{ ...leader, rep: 'run-one', ver: true }] });
  ids.boardstats.children[2].children[3].events.click(); assert.equal(ids.boardname.focused, true);
  assert.equal(ids.mapdl.href, '../get.html?map=surf_fixture&get=map');
  assert.equal(ids.zonedl.href, '../get.html?map=surf_fixture&get=zones');
  const actions = ids.rows.firstChild.children[5];
  assert.match(actions.textContent, /Watch3DVERIFIED/i);
  const replay = actions.querySelector('a'); replay.events.click({}); route(replay.href);
  assert.match(ids.runback.href, /surf_fixture.*focus=1/);
  route(path + '&from=profile'); await reply(body); assert.equal(ids.mapback.href, '#p=' + viewer);
  context.localStorage.setItem = () => { throw Error('blocked'); };
  ids.rows.firstChild.children[1].firstChild.events.click();
  assert.match(ids.friendnote.textContent, /this page only/);
  console.log('PASS board windows: PB/near, original ranks, tied targets, comparison, local friends, navigation and stale pages');
}
async function peopleSources() {
  const h = harness('surfd/web/board.js');
  const route = hash => { h.context.location.hash = hash; h.winEvents.hashchange(); };
  const player = { who: 'abc123def456', name: 'Multi-source player', n: 991, ranked: 3, mom: 980, ksf: 8 };
  const result = (source, n = 1) => ({ source, n, players: n ? [player] : [] });
  h.context.location.hash = '#who=';
  h.events.DOMContentLoaded();
  assert.equal(h.requests.at(-1).url, 'api/players?source=ranked');
  h.requests.at(-1).resolve(result('ranked')); await tick();
  assert.match(h.ids['people-list'].textContent, /3 times/);
  assert.doesNotMatch(h.ids['people-list'].textContent, /991/);
  assert.equal(h.ids.playersources.children[0].getAttribute('aria-pressed'), 'true');
  assert.deepEqual(h.ids.playersources.children.map(b => b.textContent), ['WOS', 'CS:S (KSF)', 'Momentum Mod']);
  h.ids.pq.value = 'Multi';
  h.ids.playersources.children[1].events.click(); h.winEvents.hashchange();
  assert.equal(h.requests.at(-1).url, 'api/players?source=ksf&q=Multi');
  h.requests.at(-1).resolve(result('ksf')); await tick();
  assert.match(h.ids['people-list'].textContent, /8 times/);
  const profile = h.ids['people-list'].children[0].children[0].href;
  route(profile);
  assert.equal(h.ids.playersback.href, '#who=Multi&source=ksf');
  assert.equal(h.requests.at(-1).url, 'api/player/abc123def456');
  route(h.ids.playersback.href);
  const old = h.requests.at(-1);
  h.ids.playersources.children[2].events.click(); h.winEvents.hashchange();
  assert.equal(h.requests.at(-1).url, 'api/players?source=momentum&q=Multi');
  h.requests.at(-1).resolve(result('momentum')); await tick();
  old.resolve(result('ksf')); await tick();
  assert.match(h.ids['people-list'].textContent, /980 times/);
  h.ids.pq.value = 'missing player'; h.ids.pq.events.input(); h.timer(220); h.winEvents.hashchange();
  assert.equal(h.requests.at(-1).url, 'api/players?source=momentum&q=missing%20player');
  h.requests.at(-1).resolve(result('momentum', 0)); await tick();
  assert.match(h.ids.psummary.textContent, /No Momentum Mod players match/);
  route('#who=&source=bad');
  assert.equal(h.requests.at(-1).url, 'api/players?source=ranked');
  h.requests.at(-1).resolve({ n: 1, players: [player] }); await tick();
  assert.equal(h.ids['people-list'].children.length, 0, 'refuse a legacy mixed response');
  assert.match(h.ids.err.textContent, /source filter is unavailable/);
  console.log('PASS player directory: filtered requests, source counts, deep links, search and stale responses');
}
async function chapterProgress() {
  const h = harness('surfd/web/board.js');
  const { ids, context, requests } = h;
  const key = 'wos.board.viewer';
  const person = { who: '123456789abc', name: 'Two names', ranked: 1 };
  const other = { who: '123456789abd', name: person.name, ranked: 2 };
  const route = hash => { context.location.hash = hash; h.winEvents.hashchange(); };
  const level = { number: 1, chapter: 1, track: 2, map: 'surf_tide', mode: '', timed: true,
    goals: [{ points: 1, text: 'Reach stage 2', live: true }], window: null, earned: 1, finished: false };
  const data = { v: 1, list: 'story', rev: '314159265358', pending: false, at: 1, now: 2,
    requested_player: person.who, player: { ...person, rank: 1, trophies: 1, opened: 1, medals: [1, 0, 0, 0] },
    chapters: [{ title: 'Warmup', bar: 0 }, { title: 'Breakers', bar: 3 }],
    levels: [level, { ...level, number: 2, map: 'surf_early', track: 0, earned: 0, finished: true },
      { ...level, number: 3, map: 'surf_later', window: [5, 10], earned: 0 },
      { ...level, number: 4, map: 'surf_untimed', timed: false, earned: 0 },
      { ...level, number: 5, chapter: 2, map: '', timed: false, earned: 0 }],
    total: 1, leaders: [{ ...person, trophies: 1, opened: 1 }] };
  const reply = async b => { requests.at(-1).resolve(b); await tick(); };
  context.location.hash = '#who=&pick=story';
  h.events.DOMContentLoaded();
  ids.pq.value = 'Two'; ids.pq.events.input(); h.timer(220); h.winEvents.hashchange();
  assert.equal(context.location.hash, '#who=Two&pick=story');
  await reply({ source: 'ranked', n: 2, players: [other, person] });
  ids['people-list'].children[1].querySelector('button').events.click();
  assert.equal(JSON.parse(context.localStorage[key]).who, person.who);
  assert.equal(context.location.hash, '#ladder=story&viewer=' + person.who);
  h.winEvents.hashchange();
  assert.equal(requests.at(-1).url, 'api/story?list=story&player=' + person.who);
  await reply(data);
  assert.equal(ids.journey.hidden, false);
  assert.match(ids['ladder-summary'].textContent, /2 more trophies/);
  assert.match(ids['ladder-summary'].textContent, /1 \/ 2 finished/);
  assert.match(ids.chapters.textContent, /Locked · 3 trophies/);
  assert.match(ids.chapters.textContent, /BronzeNo finish/);
  assert.equal(ids.chapters.querySelector('a').href, '#m=surf_tide&t=2&l=0&s=clean&from=story&viewer=' + person.who);
  ids['ladder-filters'].children[2].events.click();
  assert.match(ids.chapters.textContent, /surf_tide/);
  assert.doesNotMatch(ids.chapters.textContent, /early|later|untimed|Coming soon/);
  ids['ladder-filters'].children[3].events.click();
  assert.match(ids.chapters.textContent, /surf_early/);
  assert.doesNotMatch(ids.chapters.textContent, /surf_tide/);
  ids['ladder-filters'].children[1].events.click();
  assert.match(ids.chapters.textContent, /✓ Finished/);
  route(ids.chapters.querySelector('a').href);
  assert.equal(ids.mapback.href, '#ladder=story&viewer=' + person.who);
  route('#ladder=events');
  const stale = requests.at(-1);
  assert.equal(stale.url, 'api/story?list=events&player=' + person.who);
  route('#ladder=story&viewer=' + other.who);
  await reply({ ...data, requested_player: other.who, player: { ...data.player, who: other.who }, pending: true });
  assert.match(ids['ladder-status'].textContent, /update pending/);
  assert.equal(JSON.parse(context.localStorage[key]).who, person.who, 'exploring does not overwrite a pick');
  stale.reject(Error('offline')); await tick(); assert.equal(ids.journey.hidden, false);
  route('#ladder=story'); await reply({ ...data, levels: [] });
  assert.equal(ids.journey.hidden, true, 'a partial snapshot cannot turn into zero progress');
  ids['ladder-status'].querySelector('button').events.click(); await reply({ ...data, player: null });
  assert.match(ids['ladder-status'].textContent, /Player unavailable/);
  assert.equal(ids['ladder-filters'].children.length, 0);
  route('#ladder=story'); await reply(data);
  ids['view-as'].querySelector('button').events.click(); h.winEvents.hashchange();
  assert.equal(context.localStorage[key], undefined);
  assert.equal(requests.at(-1).url, 'api/story?list=story');
  route('#who=&pick=maps'); await reply({ source: 'ranked', n: 1, players: [person] });
  context.localStorage.setItem = () => { throw Error('blocked'); };
  ids['people-list'].querySelector('button').events.click(); h.winEvents.hashchange();
  assert.match(ids['view-as'].textContent, /storage unavailable/);
  assert.equal(ids['tab-maps'].getAttribute('aria-current'), 'page');
  assert.equal(ids['tab-story'].getAttribute('aria-current'), undefined);
  assert.ok(requests.some(r => r.url.endsWith('&player=' + person.who) && r.url.startsWith('api/courses?')));
  console.log('PASS public ladders: picker, progress, trophies, exact tracks, filters, stale, unknown, clear and storage denial');
}
async function zoning() {
  const h = harness('src/release/site/zoning.js');
  h.requests[0].resolve({ made: '2026-01-01', cell: [1, 1, 2, 2], rows: [
    { n: 'surf_case', s: -1, t: 1, m: '', k: '', p: 1, z: 2, b: 0 },
    { n: 'surf_other', s: -1, t: 2, m: 'Mapper', k: '', p: 2, z: 2, b: 0 }
  ] }); await tick();
  const avail = h.requests.find(r => r.url === 'board/api/availability');
  assert.ok(h.requests.find(r => r.url.endsWith('/history')), 'history starts before availability resolves');
  assert.ok(avail);
  h.events.visibilitychange();
  assert.equal(h.requests.filter(r => r.url === 'board/api/availability').length, 1, 'no overlapping poll');
  avail.resolve({ v: 1, t: 1, maps: [{ map: 'Surf_Case', have: 1 }] }); await tick(); h.timer(0);
  assert.equal(h.ids.zlist.children.length, 1, 'done excluded');
  h.ids.zdone.checked = true; h.ids.zdone.events.change(); h.timer(0);
  assert.equal(h.ids.zlist.children.length, 2);
  const first = h.ids.zlist.children[0];
  assert.equal(h.ids.zlist.children[1].children[3].children[0].href, 'map/Surf_Case', 'download keeps canonical casing');
  h.timer(60000);
  h.requests.filter(r => r.url === 'board/api/availability')[1].resolve({ v: 1, t: 2, maps: [{ map: 'Surf_Case', have: 1 }] });
  await tick(); h.timer(0);
  assert.equal(h.ids.zlist.children[0], first, 'unchanged availability preserves rows');
  assert.equal(h.requests.filter(r => r.url.endsWith('/history')).length, 1, 'no overlapping history');
  h.ids.zq.value = 'mapper'; h.ids.zq.events.input(); h.timer(150); h.timer(0);
  assert.equal(h.ids.zlist.children.length, 1);
  h.timer(60000); h.requests.filter(r => r.url === 'board/api/availability')[2].reject(Error('offline'));
  await tick(); h.timer(0);
  assert.equal(h.ids.zlist.children.length, 1, 'failure preserves catalogue and controls');
  assert.match(h.ids.znote.textContent, /unavailable/);
  console.log('PASS zoning: independent history, overlap guards, unchanged row identity, debounce and offline preservation');
}
async function zoningHistory() {
  const h = harness('src/release/site/zoning.js');
  h.requests[0].resolve({ made: '2026-01-01', cell: [1, 1, 2, 2], rows: [
    { n: 'surf_case', s: -1, t: 1, m: '', k: '', p: 1, z: 2, b: 0 }
  ] }); await tick();
  h.requests.find(r => r.url === 'board/api/availability').resolve({ v: 1, t: 1,
    maps: [{ map: 'Surf_Case', have: 0 }] });
  await tick(); h.timer(0);
  assert.equal(h.ids.zlist.children[0].children[3].children[0].href, 'map/Surf_Case',
    'incomplete map keeps canonical BSP spelling from have=0 metadata');
  h.requests.find(r => r.url.endsWith('/history')).resolve({ ok: true, now: 100,
    rows: [{ map: 'Surf_Case', kind: 'publish', at: 90, by: 'Synthetic' }] });
  await tick(); h.timer(0);
  assert.equal(h.ids.zlist.children.length, 0, 'resolved history marks published map done');
  assert.match(h.ids.zstats.textContent, /1 zoned/);
  h.ids.zdone.checked = true; h.ids.zdone.events.change(); h.timer(0);
  assert.match(h.ids.zlist.children[0].className, /done/);
  h.timer(60000);
  h.requests.filter(r => r.url === 'board/api/availability')[1].reject(Error('offline'));
  await tick(); h.timer(0);
  assert.match(h.ids.zlist.children[0].className, /done/, 'live failure retains prior zoned status');
  h.requests.filter(r => r.url.endsWith('/history'))[1].resolve({ ok: true, now: 120,
    rows: [{ map: 'Surf_Case', kind: 'rollback', at: 110, by: 'Synthetic' }] });
  await tick(); h.timer(0);
  assert.doesNotMatch(h.ids.zlist.children[0].className, /done/, 'resolved rollback removes history-only completion');
  assert.match(h.ids.zstats.textContent, /1 map to zone/);
  console.log('PASS zoning history: have=0 canonical names, publication, offline last-good status and rollback');
}
(async () => {
  if (!process.argv.includes('--zoning-only')) { await board(); await boardCourses(); await boardSources(); await boardWindows(); await peopleSources(); await chapterProgress(); }
  await zoning(); await zoningHistory();
})().catch(e => { console.error(e); process.exitCode = 1; });
