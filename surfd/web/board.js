// Public leaderboard page.  Every URL is relative (the proxy adds a prefix),
// and every server string is set with textContent: names are player-chosen.
//
// Views behind one hash route -- map list, one board, one run, one player,
// player search and the two chapter ladders.  The run view's canvas work lives in runview.js; this file
// does the fetching, the lists and the routing.
(function () {
  'use strict';

  var PAGE = 50;
  var MAP_PAGE = 100, mapLimit = MAP_PAGE, listKey = null;
  var runviewLoad = null;
  var state = {
    base: null, catalogue: null, maps: null, sort: 'active', mt: 0, view: null, seq: 0, run: null
  };

  // Difficulty tiers come from Momentum's own map metadata (tools/msml.py reads
  // the game's _cache; surfd serves it as `mt`).  A map with no rating has no
  // `mt` at all rather than tier 0 -- unrated and "tier zero" are not the same
  // claim, and the filter has to be able to say so.
  var TIER_MAX = 10;

  function $(id) { return document.getElementById(id); }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) { e.className = cls; }
    if (text !== undefined && text !== null) { e.textContent = String(text); }
    return e;
  }

  // Quake colour codes: ^0-^9, ^xRGB, ^&FB and a few style letters; ^^ is a caret.
  // surfd has a copy of this rule (web_plain) for matching a search; change both.
  function plain(s) {
    return String(s).replace(/\^(\^|x[0-9A-Fa-f]{3}|&[0-9A-Fa-f-]{2}|[0-9abhmrsu])/g,
      function (m, c) { return c === '^' ? '^' : ''; });
  }

  function fmt(ms) {
    var m = Math.floor(ms / 60000), s = Math.floor(ms / 1000) % 60, r = ms % 1000;
    return m + ':' + (s < 10 ? '0' : '') + s + '.' + ('00' + r).slice(-3);
  }

  function gap(ms) {
    return ms < 60000 ? '+' + (ms / 1000).toFixed(3) : '+' + fmt(ms);
  }

  function ago(t) {
    var d = Math.max(0, Date.now() / 1000 - t);
    if (d < 3600) { return Math.max(1, Math.floor(d / 60)) + 'm ago'; }
    if (d < 86400) { return Math.floor(d / 3600) + 'h ago'; }
    return Math.floor(d / 86400) + 'd ago';
  }

  function day(t) {
    return new Date(t * 1000).toISOString().slice(0, 10);
  }

  function n0(x) { return x || 0; }

  function vchip() {
    var c = el('span', 'vchip', 'VERIFIED');
    c.title = 'Re-simulated exactly by the server, or reviewed';
    return c;
  }

  // Source, in one word, with why it matters in the tooltip.  The blue
  // is LN_FGNCOL from cl_lines.qc, so an imported row reads the same colour here
  // as the imported line does in the game.
  var SRC = {
    momentum: ['MOM', 'Imported from Momentum Mod. The time is theirs; the line '
      + 'is reconstructed from their demo and is lower fidelity than ours.'],
    momentum_hl1: ['MOM HL1', 'Imported from the Momentum Mod BHOP-HL1 leaderboard.'],
    ksf: ['KSF', 'Imported from the KSF Counter-Strike: Source servers. Time '
      + 'only — KSF publishes no demo we can read.'],
    ranked: ['WOS', 'Set on an official World of Surf server and re-simulated here.']
  };

  function srcChip(tier) {
    var s = SRC[tier];
    if (!s) { return null; }
    var c = el('span', 'src src-' + tier, s[0]);
    c.title = s[1];
    return c;
  }

  function mtBadge(mt) {
    if (!mt) { return null; }
    var b = el('span', 'mt', 'T' + mt);
    b.title = 'Momentum difficulty tier ' + mt;
    return b;
  }

  function legName(track, leg) {
    if (track <= 0) { return leg <= 0 ? 'Main' : 'Stage ' + leg; }
    return leg <= 0 ? 'Bonus ' + track : 'Bonus ' + track + ' · Stage ' + leg;
  }

  function cap(s) { return s.charAt(0).toUpperCase() + s.slice(1); }
  // KSF's styles sit beside native styles (surfd.STYLES_KSF); tabbed where held.
  var KSF_STYLES = ['sw', 'hsw', 'bw'];
  var STYLE_NAMES = { tas: 'TAS (assisted)', clean: 'Forward (FW)', sw: 'Sideways (SW)',
                      hsw: 'Half-Sideways (HSW)', bw: 'Backwards (BW)' };
  function styleName(s) { return STYLE_NAMES[s] || cap(s); }

  function showError(msg) {
    var e = $('err');
    e.textContent = msg || '';
    e.hidden = !msg;
  }

  function get(url) {
    return fetch(url, { credentials: 'omit' }).then(function (r) {
      if (r.status === 429) { throw new Error('Too many requests, try again in a minute'); }
      if (r.status === 404) { throw new Error('Not found'); }
      if (r.status === 422) { throw new Error('That recording could not be read'); }
      if (!r.ok) { throw new Error('Could not load the board (HTTP ' + r.status + ')'); }
      return r.json();
    }, function () { throw new Error('Could not reach the server'); });
  }

  // ---- hash --------------------------------------------------------------
  //   #m=<map>&t=&l=&s=&tier=   one board; optional viewer, name, offset, focus (original rank) or around=1
  //   #r=<rid>                  one run
  //   #progress=<handle>&left=main,stages,bonuses,one   maps for one player
  //   #ladder=story|events[&viewer=<handle>]  chapter and medal progress
  //   #p=<handle>               one player
  //   #who=<query>[&source=...]  player search (WOS unless specified)
  function readHash() {
    var o = {};
    location.hash.replace(/^#/, '').split('&').forEach(function (kv) {
      var i = kv.indexOf('=');
      if (i <= 0) { return; }
      try { o[kv.slice(0, i)] = decodeURIComponent(kv.slice(i + 1)); } catch (e) { /* skip */ }
    });
    return o;
  }

  // Unqualified links open WOS. A KSF-only style or TAS still implies its board.
  function mapTier(style, tier) {
    if (tier === 'ahop_old') { return KSF_STYLES.indexOf(style) >= 0 ? 'ksf' : tier; }   // P3045: its TAS runs too
    if (style === 'tas') { return 'community'; }
    if (tier === 'community') { return 'ranked'; }    // P2199: held runs are on no board (an old link)
    return tier || (KSF_STYLES.indexOf(style) >= 0 ? 'ksf' : 'ranked');
  }

  function hashFor(map, track, leg, style, tier) {
    tier = mapTier(style, tier);
    return '#m=' + encodeURIComponent(map) + '&t=' + track + '&l=' + leg +
      '&s=' + style + (tier === 'ranked' ? '' : '&tier=' + tier);
  }

  function link(cls, href, text) {
    var a = el('a', cls, text);
    a.href = href;
    return a;
  }

  // Outbound links in one place.  Momentum's profiles take Momentum's own user
  // number (/profile/<steamid> is their 404): surfd sends it as `momid` once
  // its importer has seen the player on a refreshed board.  KSF addresses its
  // players by STEAM_0 id (`ksfid`, from surfd).  A row links to its board on
  // the site it came from.
  function outLink(href, text) {
    var a = link('dimlink', href, text);
    a.rel = 'noopener';
    return a;
  }
  function steamUrl(id) { return 'https://steamcommunity.com/profiles/' + encodeURIComponent(id); }

  // A player's Steam picture, from this site's own copy (the page may load
  // images from nowhere else).  Only for a row surfd says has one (`av`), so
  // nothing here asks for a picture that is not there.
  function avatar(who, cls) {
    var i = el('img', cls || 'av');
    i.alt = '';
    i.loading = 'lazy';
    i.decoding = 'async';
    // A picture that will not load (gone since the row was built, or this
    // address is over its budget) leaves no broken-image box.
    i.addEventListener('error', function () { if (i.parentNode) { i.parentNode.removeChild(i); } });
    i.src = 'avatar/' + encodeURIComponent(who);
    return i;
  }
  function ksfUrl(id) { return 'https://ksf.surf/players/' + encodeURIComponent(id); }
  function momUrl(id) { return 'https://dashboard.momentum-mod.org/profile/' + encodeURIComponent(id); }
  function boardUrl(tier, map) {
    if (tier === 'ksf') { return 'https://ksf.surf/maps/' + encodeURIComponent(map) + '/records'; }
    if (tier === 'momentum' || tier === 'momentum_hl1') {
      return 'https://dashboard.momentum-mod.org/maps/' + encodeURIComponent(map);
    }
    return null;
  }

  function disposeRun() {
    var viewer = state.run;
    state.run = null;   // destroy() pauses; its callback no longer owns the URL.
    if (viewer) { viewer.destroy(); }
  }

  function showOnly(id) {
    $('board-intro').hidden = id === 'ladder' || id === 'people';
    $('progress-nav').hidden = id === 'run';
    ['list', 'map', 'run', 'player', 'people', 'ladder'].forEach(function (k) {
      $(k).hidden = k !== id;
    });
    if (state.run && id !== 'run') { disposeRun(); }
  }

  // WHICH TAB IS LIT IS PART OF THE ROUTE.  aria-current was written into
  // board.html once and never moved, so Leaderboard stayed lit on top of a
  // profile and Players never lit up at all -- five views, one highlight,
  // permanently on the wrong one. Download is a different document and is never
  // current here.
  function navTab(which) {
    var as = document.querySelectorAll('.tabs a[data-tab]');
    Array.prototype.forEach.call(as, function (a) {
      if (a.getAttribute('data-tab') === which) {
        a.setAttribute('aria-current', 'page');
      } else {
        a.removeAttribute('aria-current');
      }
    });
  }

  // A browser preference, never authentication. Only explicit picks persist;
  // opening a shared link or exploring the standings cannot replace a pick.
  var PICK_KEY = 'wos.board.viewer', savedViewer = null, storageAvailable = true;
  function readPick() {
    try {
      var pick = JSON.parse(window.localStorage.getItem(PICK_KEY) || 'null');
      if (pick && typeof pick.who === 'string' && handlePattern.test(pick.who) &&
          typeof pick.name === 'string') { savedViewer = {who: pick.who, name: pick.name.slice(0, 80)}; }
    } catch (e) { /* unavailable or invalid local preference */ }
  }

  function ladderHash(mode, who) {
    return '#ladder=' + mode + (who ? '&viewer=' + who : '');
  }

  function pickPlayer(who, name, mode) {
    savedViewer = who ? {who: who, name: plain(name).slice(0, 80)} : null;
    try {
      if (savedViewer) { window.localStorage.setItem(PICK_KEY, JSON.stringify(savedViewer)); }
      else { window.localStorage.removeItem(PICK_KEY); }
      storageAvailable = true;
    } catch (e) { storageAvailable = false; }
    var target = mode ? ladderHash(mode, who) : progressHash(who, []);
    if (location.hash === target || (!location.hash && target === '#')) { route(); }
    else { location.hash = target; }
  }

  function viewerName(who) {
    if (state.prof && state.prof.handle === who) { return state.prof.name; }
    if (state.selectedPlayer && state.selectedPlayer.who === who) { return state.selectedPlayer.name; }
    if (savedViewer && savedViewer.who === who) { return savedViewer.name; }
    return who;
  }

  function progressNav(mode, who, name) {
    var box = $('view-as');
    box.textContent = '';
    ['maps', 'story', 'events'].forEach(function (id) {
      var tab = $('tab-' + id);
      tab.href = id === 'maps' ? progressHash(who, []) : ladderHash(id, who);
      if (mode === id || (id === 'maps' && !$('list').hidden)) { tab.setAttribute('aria-current', 'page'); }
      else { tab.removeAttribute('aria-current'); }
    });
    var pick = '#who=&pick=' + (mode || 'maps');
    if (who) {
      box.appendChild(el('span', '', 'Viewing'));
      box.appendChild(link('plink', '#p=' + who, name || viewerName(who)));
      if (name && (!savedViewer || savedViewer.who !== who)) {
        box.appendChild(boardButton('Remember', function () { pickPlayer(who, name, mode); }, 'button'));
      }
      box.appendChild(link('button', pick, 'Change'));
      if (savedViewer && savedViewer.who !== who) {
        box.appendChild(link('plink', mode ? ladderHash(mode, savedViewer.who) : progressHash(savedViewer.who, []), 'My pick'));
      } else {
        box.appendChild(boardButton('Clear', function () { pickPlayer('', '', mode); }, 'text-btn'));
      }
    } else { box.appendChild(link('button', pick, 'Choose player')); }
    if (!storageAvailable) { box.appendChild(el('small', '', 'Browser storage unavailable')); }
  }

  // ---- map list ----------------------------------------------------------
  var GROUP_KEYS = ['main', 'stages', 'bonuses'];
  var COURSE_FILTERS = GROUP_KEYS.concat('one');
  var courseCache = {}, progress = '', filters = [], descending = true;
  var columns = [
    ['az', 'Map'], ['author', 'Mapper'], ['tier', 'Tier'], ['type', 'Type'],
    ['zones', 'Zones'], ['bonuses', 'Bonuses'], ['finishers', 'Finishers'],
    ['wr', 'WR'], ['pb', 'PB'], ['progress', 'Progress', 'Sort by courses left']
  ];

  function courseData(row, known) {
    if (typeof row.map !== 'string' || !row.map || typeof row.author !== 'string' ||
        ['', 'linear', 'staged'].indexOf(row.type) < 0 ||
        ['tier', 'cp', 'finishers', 'wr', 'rank', 'pb'].some(function (key) {
          return !Number.isSafeInteger(row[key]) || row[key] < 0;
        }) || !GROUP_KEYS.every(function (key) {
          return typeof row[key] === 'string' && (key === 'main' ? /^[01u?]$/ : /^[01u?-]*$/).test(row[key]);
        })) { throw new Error('Invalid course data'); }
    // Guests can see the shape of a board, never a personal result.
    if (!known) {
      GROUP_KEYS.forEach(function (k) { row[k] = row[k].replace(/[01]/g, 'u'); });
    }
    if (row.main !== '1') { row.pb = row.rank = 0; }
    var all = row.main + row.stages + row.bonuses;
    row.left = /[?u]/.test(all) ? null : all.split('0').length - 1;
    row.one = row.left === 1 && all.includes('1');
    return row;
  }

  // Only publish a complete catalogue. A late or failed page must not turn a
  // prefix of a player's boards into a completion percentage.
  function courses(handle, seq, render) {
    var key = handle ? 'player' : 'guest', cached = courseCache[key];
    if (cached && cached.handle === handle && Date.now() - cached.at < 60000) {
      render(cached); return;
    }
    var result = { handle: handle, rows: new Map() };
    function page() {
      var offset = result.rows.size;
      return get('api/courses?offset=' + offset + '&limit=400' + (handle ? '&player=' + handle : ''))
        .then(function (body) {
          if (seq !== state.seq) { return; }
          if (body.v !== 1 || body.style !== 'clean' || body.source !== 'wos' ||
              body.requested_player !== handle || typeof body.player_known !== 'boolean' ||
              body.offset !== offset || !Array.isArray(body.rows) || body.rows.length > 400 ||
              (typeof body.more !== 'boolean' && body.more !== 0 && body.more !== 1) ||
              ((body.more || offset) && !body.rows.length) || (offset && result.known !== body.player_known)) {
            throw new Error('Invalid course catalogue');
          }
          result.known = body.player_known;
          body.rows.forEach(function (r) {
            var c = courseData(r, handle && result.known), name = c.map.toLowerCase();
            if (result.rows.has(name)) { throw new Error('Duplicate course map'); }
            result.rows.set(name, c);
          });
          if (body.more) { return page(); }
          result.at = Date.now();
          if (result.rows.size && (!handle || result.known)) { courseCache[key] = result; }
          return result;
        });
    }
    page().then(function (data) {
      if (seq === state.seq) { render(data); }
    }, function () { if (seq === state.seq) { render(null); } });
  }

  function countGroup(s) {
    return s.includes('?') ? null : s.replace(/-/g, '').length;
  }

  function playerContext() {
    if (!$('player').hidden && state.prof) { return '&viewer=' + state.prof.handle + '&from=profile'; }
    return progress ? '&viewer=' + progress + (filters.length ? '&left=' + filters.join(',') : '') : '';
  }

  function courseLink(c, key, i, text) {
    var track = key === 'bonuses' ? i + 1 : 0, leg = key === 'stages' ? i + 1 : 0;
    var name = legName(track, leg), status = c[key][i];
    var a = c.board === false ? el('span', '', text || name) :
      link('plink', hashFor(c.map, track, leg, 'clean') + playerContext(), text || name);
    a.title = name + ': ' + (status === '1' ? 'time set' : status === '0' ? 'no clean time yet' : 'progress unknown');
    a.setAttribute('aria-label', c.map + ' · ' + a.title);
    return a;
  }

  function courseStrip(c) {
    var cell = el('td', 'progress'), strip = el('div', 'strip');
    cell.appendChild(strip);
    GROUP_KEYS.forEach(function (key) {
      var s = c ? c[key] : key === 'main' ? '?' : '';
      if (!s || !s.replace(/-/g, '')) { return; }
      var group = el('span', 'tokens ' + key);
      s.split('').forEach(function (v, i) {
        if (v === '-') { return; }
        if (v === '?') {
          if (s[i - 1] === '?') { return; }
          var unknown = el('span', 'token unknown', '?');
          unknown.title = !c ? 'Course data unavailable' : cap(key) + ' unknown';
          group.appendChild(unknown);
          return;
        }
        var a = courseLink(c, key, i, v === '1' ? '✓' : v === '0' ? '–' : '?');
        a.className = 'token ' + (v === '1' ? 'done' : v === '0' ? 'open' : 'unknown');
        group.appendChild(a);
      });
      strip.appendChild(group);
    });
    return cell;
  }

  function sortValue(m) {
    var c = m.course;
    switch (state.sort) {
      case 'active': return m.last;
      case 'az': return m.map.toLowerCase();
      case 'runs': return m.runs;
      case 'times': return m.imp + m.runs;
      case 'demos': return n0(m.reps);
      case 'tier': return m.mt || null;
      case 'wr': return m.time || null;
      case 'author': return c && c.author.toLowerCase() || null;
      case 'type': return c && c.type || null;
      case 'pb': return c && c.pb || null;
      case 'progress': return c ? c.left : null;
      case 'zones': return m.zones;
      case 'bonuses': return c ? countGroup(c.bonuses) : null;
      case 'finishers': return c ? c.finishers : null;
    }
  }

  function compareMaps(a, b) {
    var x = sortValue(a), y = sortValue(b);
    if (x === y || (x == null && y == null)) { return byName(a, b); }
    if (x == null || y == null) { return x == null ? 1 : -1; }
    return (x < y ? -1 : 1) * (descending ? -1 : 1);
  }

  function byName(a, b) {
    var x = a.map.toLowerCase(), y = b.map.toLowerCase();
    return x < y ? -1 : x > y ? 1 : 0;
  }

  function tierRow() {
    var row = $('tiers');
    if (row.firstChild) { return; }
    var mk = function (v, label, title) {
      var b = el('button', 'chip', label);
      b.type = 'button';
      b.title = title;
      b.setAttribute('aria-pressed', state.mt === v ? 'true' : 'false');
      b.addEventListener('click', function () {
        state.mt = state.mt === v ? 0 : v;
        Array.prototype.forEach.call(row.children, function (o) {
          o.setAttribute('aria-pressed',
            o === b && state.mt === v ? 'true' : 'false');
        });
        renderList();
      });
      return b;
    };
    row.appendChild(mk(-1, 'Unrated', 'Maps Momentum has not given a tier'));
    for (var t = 1; t <= TIER_MAX; t++) {
      row.appendChild(mk(t, 'T' + t, 'Momentum difficulty tier ' + t));
    }
  }

  function passTier(m) {
    if (!state.mt) { return true; }
    if (state.mt === -1) { return !m.mt; }
    return m.mt === state.mt;
  }

  function mapCell(name, c) {
    var cell = el('td', 'az'), disabled = c && c.board === false;
    var a = disabled ? el('span', '', name) : link('plink', '#m=' + encodeURIComponent(name) + playerContext(), name);
    a.title = disabled ? 'No leaderboard available' : name;
    cell.appendChild(a);
    return cell;
  }

  function pbCell(c) {
    var pb = el('td', 'pb', !c || /[?u]/.test(c.main) ? '?' : c.pb ? fmt(c.pb) : '—');
    if (c && c.pb) {
      pb.className += ' timed';
      pb.title = (c.rank ? '#' + c.rank : '') + (c.wr ? ' · ' + (c.rank === 1 ? 'WR' : c.wr === c.pb ? 'Tied time' : gap(c.pb - c.wr)) : '');
    }
    return pb;
  }

  function mapRow(m, archive) {
    var c = m.course, tr = el('tr'), cell = mapCell(m.map, c), bits = [];
    if (c && c.board === false) { bits.push('no leaderboard'); }
    if (m.runs) {
      bits.push(m.runs + (m.runs === 1 ? ' run' : ' runs') + (m.last ? ' · ' + ago(m.last) : ''));
    }
    if (archive && m.imp) { bits.push(m.imp + ' imported'); }
    if (archive && m.reps) { bits.push(m.reps + ' to watch'); }
    if (!bits.length && m.have !== undefined && !(c && c.finishers)) { bits.push('no WOS times yet'); }
    if (m.have === 0 || m.have === false) { bits.push('not installed here'); }
    if (c && c.author) { cell.appendChild(el('small', 'mapper-short', c.author)); }
    if (bits.length) { cell.appendChild(el('small', '', bits.join(' · '))); }
    if (m.time) { cell.appendChild(el('small', 'wr-short', 'WR ' + fmt(m.time))); }
    if (c && c.pb) { cell.appendChild(el('small', 'pb-short', 'PB ' + fmt(c.pb))); }
    tr.appendChild(cell);
    var author = el('td', 'author');
    if (c && c.author) {
      c.author.split(/, */).forEach(function (name, i) {
        if (i) { author.appendChild(document.createTextNode(', ')); }
        var button = el('button', 'text-btn', name);
        button.type = 'button';
        button.title = 'Show maps by ' + name;
        button.addEventListener('click', function () { $('q').value = name; renderList(); });
        author.appendChild(button);
      });
    } else { author.textContent = '—'; }
    tr.appendChild(author);
    tr.appendChild(el('td', 'tier t' + n0(m.mt), m.mt ? 'T' + m.mt : '—'));
    tr.appendChild(el('td', 'type', c && c.type ? cap(c.type) : '—'));
    tr.appendChild(el('td', 'zones', m.zones == null ? '—' : m.zones + (c.type === 'linear' ? ' CP' : ' S')));
    var bonuses = c && countGroup(c.bonuses);
    tr.appendChild(el('td', 'bonuses', bonuses == null ? '?' : bonuses || '—'));
    tr.appendChild(el('td', 'finishers', c ? c.finishers.toLocaleString() : '—'));
    var wr = el('td', 'wr', m.time ? fmt(m.time) : '—');
    if (m.time && m.wr && m.time === m.wr.ms) {
      var holder = el('small', '', plain(m.wr.name));
      holder.title = holder.textContent;
      if (m.wr.ver) { holder.appendChild(vchip()); }
      wr.appendChild(holder);
    }
    tr.appendChild(wr);
    tr.appendChild(pbCell(c));
    tr.appendChild(courseStrip(c));
    return tr;
  }

  function renderList(append) {
    if (!state.maps) { return; }
    var archive = $('archive').checked, type = $('maptype').value;
    var maps = archive ? state.maps : state.wosMaps;
    var q = $('q').value.trim().toLowerCase();
    var key = JSON.stringify([q, state.sort, descending, state.mt, archive, type, progress, filters]);
    var same = key === listKey;
    if (!same) { mapLimit = MAP_PAGE; listKey = key; }
    var list = maps.filter(function (m) {
      var c = m.course;
      return (!q || m.map.toLowerCase().includes(q) || (c && c.author.toLowerCase().includes(q))) &&
        passTier(m) && (!type || (c && c.type === type)) &&
        filters.every(function (k) { return c && (k === 'one' ? c.one : c[k].includes('0')); });
    }).sort(compareMaps);
    var rows = $('maps');
    var start = append === true && same ? rows.children.length : 0;
    var frag = document.createDocumentFragment();
    var timed = 0, watch = 0, shown = Math.min(list.length, mapLimit);
    maps.forEach(function (m) {
      if (m.runs > 0 || (m.course && m.course.finishers)) { timed++; }
      if (archive) { watch += n0(m.reps); }
    });
    list.slice(start, shown).forEach(function (m) { frag.appendChild(mapRow(m, archive)); });
    if (!start) { rows.textContent = ''; }
    rows.appendChild(frag);
    var bits = [maps.length + ' maps'];
    if (state.base) { bits.push(timed + ' with WOS times'); }
    if (archive && state.base) { bits.push(watch.toLocaleString() + ' imported runs to watch'); }
    if (q || state.mt || type || filters.length) { bits.push(list.length + ' matching'); }
    if (shown < list.length) { bits.push('showing ' + shown + ' of ' + list.length); }
    $('nomaps').hidden = !!list.length;
    $('mapsmore').hidden = shown >= list.length;
    $('summary').textContent = bits.join(' · ');
  }

  // Match on the full build name (the two feeds may differ in disk casing).
  function mergeMaps() {
    var data = state.catalogue, maps = new Map();
    (state.base || []).forEach(function (m) { maps.set(m.map.toLowerCase(), Object.assign({}, m)); });
    if (data) {
      data.rows.forEach(function (c, name) {
        var m = maps.get(name) || { map: c.map, last: 0, runs: 0, imp: 0 };
        m.course = c.board === false && maps.has(name) ? Object.assign({}, c, {board: true}) : c;
        m.mt = c.tier || m.mt;
        m.zones = c.type === 'linear' ? c.cp || null : countGroup(c.stages) || null;
        maps.set(name, m);
      });
    }
    state.maps = Array.from(maps.values());
    state.maps.forEach(function (m) {
      m.imp = n0(m.imp);
      m.time = m.course ? m.course.wr : m.wr && m.wr.ms;
    });
    state.wosMaps = state.maps.filter(function (m) {
      return m.have === undefined || m.have || m.runs > 0 || (m.course && m.course.finishers > 0);
    });
    $('tiers').hidden = !state.tiers && !state.maps.some(function (m) { return m.mt; });
    renderList();
  }

  function progressHash(handle, left) {
    return handle ? '#progress=' + handle + (left.length ? '&left=' + left.join(',') : '') : '#';
  }

  function filterState() {
    Array.prototype.forEach.call($('coursefilters').children, function (b) {
      b.setAttribute('aria-pressed', filters.includes(b.getAttribute('data-left')) ? 'true' : 'false');
    });
    mapBack(progress, filters);
  }

  function mapBack(handle, left) {
    $('mapback').href = progressHash(handle, left);
    $('mapback').textContent = handle ? '← Back to Maps' : '← All maps';
  }

  function resetFilters() {
    $('q').value = $('maptype').value = '';
    $('archive').checked = false;
    state.mt = 0;
    Array.prototype.forEach.call($('tiers').children, function (b) { b.setAttribute('aria-pressed', 'false'); });
    filters = [];
    state.sort = 'active'; descending = true;
    sortState();
  }

  function showList(h) {
    var fromProfile = !$('player').hidden;
    showOnly('list');
    document.title = 'World of Surf Leaderboard';
    tierRow();
    var seq = state.seq, handle = handlePattern.test(h.progress) ? h.progress : savedViewer ? savedViewer.who : '';
    progressNav('', handle);
    var left = (h.left || '').split(',').filter(function (k) { return COURSE_FILTERS.includes(k); });
    if (handle !== progress || (handle && (filters.join() !== left.join() || fromProfile))) { resetFilters(); }
    progress = handle;
    filters = handle ? left : [];
    filterState();
    var context = $('coursecontext'), loading = !state.base;
    context.textContent = 'WOS · Clean · ' + (handle ? viewerName(handle) : 'Choose a player to see progress');
    $('coursefilters').hidden = true;
    $('coursenote').textContent = 'Loading course data…';
    $('maptype').disabled = true;
    $('maps').textContent = '';
    $('mapsmore').hidden = $('nomaps').hidden = true;
    $('summary').textContent = 'Loading maps…';
    state.maps = state.catalogue = null;
    if (loading) {
      get('api/maps').then(function (body) {
        if (seq !== state.seq) { return; }
        loading = false;
        state.base = body.maps || [];
        state.tiers = body.tiers;
        if (!filters.length || state.catalogue) { mergeMaps(); }
      }, function (e) {
        if (seq !== state.seq) { return; }
        loading = false;
        $('summary').textContent = '';
        showError(e.message + '. Activity and archive data unavailable.');
        if (state.catalogue) { mergeMaps(); }
      });
    }
    courses(handle, seq, function (data) {
      state.catalogue = data;
      var available = !!(data && data.rows.size), known = handle && available && data.known;
      $('coursefilters').hidden = !known;
      $('maptype').disabled = !available;
      if (!available) { $('maptype').value = ''; }
      $('coursenote').textContent = !available ? 'Course data unavailable. Reload to try again.' :
        handle && !known ? 'Player progress unavailable. Showing maps without progress.' : '';
      if (!known) { filters = []; filterState(); }
      if (!loading && (state.base || available)) { mergeMaps(); }
    });
    if (state.base && !state.maps && !filters.length) { mergeMaps(); }
  }

  // ---- one map -----------------------------------------------------------
  function boardButton(label, go, cls) {
    var b = el('button', cls, label);
    b.type = 'button';
    b.addEventListener('click', go);
    return b;
  }

  function tabButton(label, n, pressed, go) {
    var b = boardButton(label, go);
    b.setAttribute('aria-pressed', pressed ? 'true' : 'false');
    if (n !== null) { b.appendChild(el('span', 'n', n)); }
    return b;
  }

  function actionButton(label, go) {
    return boardButton(label, go, 'button');
  }

  function go(v, track, leg, style, tier) {
    location.hash = hashFor(v.map, track, leg, style, tier) + v.context;
  }

  var TIER_TABS = [['ranked', 'WOS'], ['ksf', 'CS:S (KSF)'], ['momentum', 'Momentum Mod']];
  var TIER_NAMES = { ranked: 'WOS', ksf: 'CS:S (KSF)', momentum: 'Momentum Mod',
                     momentum_hl1: 'Momentum BHOP-HL1',
                     ahop_old: 'WOS, before the new ahop',
                     combined: 'All games', imported: 'Imported records', community: 'TAS' };

  function renderTabs(v, counts) {
    var legs = $('legs'), styles = $('styles'), srcs = $('srcs');
    legs.textContent = ''; styles.textContent = ''; srcs.textContent = '';

    var seen = {}, pairs = [];
    v.boards.concat([{ track: 0, leg: 0 }, { track: v.track, leg: v.leg }]).forEach(function (b) {
      var k = b.track + ':' + b.leg;
      if (!seen[k]) { seen[k] = 1; pairs.push(b); }
    });
    pairs.sort(function (a, b) { return (a.track - b.track) || (a.leg - b.leg); });
    v.pairs = pairs;
    pairs.forEach(function (p, i) {
      var option = el('option', '', legName(p.track, p.leg));
      option.value = String(i);
      legs.appendChild(option);
      if (p.track === v.track && p.leg === v.leg) { v.course = i; }
    });
    legs.value = String(v.course);
    $('prevleg').disabled = v.course === 0;
    $('nextleg').disabled = v.course === pairs.length - 1;
    legs.disabled = pairs.length === 1;

    // Counted for the source tab in use: under "Ours" a KSF style is empty,
    // and a tab that opens on "No sideways times" is a tab not to draw.
    var here = {};
    v.boards.forEach(function (b) {
      if (b.track === v.track && b.leg === v.leg) {
        here[b.style] = b.style === 'tas' && v.tier !== 'ahop_old' ? n0(b.nt)
          : v.tier === 'ranked' || v.tier === 'community' ? b.n
          : v.tier === 'combined' ? b.n + n0(b.ni)
          : v.tier === 'momentum' ? n0(b.nm)
          : v.tier === 'momentum_hl1' ? n0(b.nh)
          : v.tier === 'ahop_old' ? n0(b.no)
          : v.tier === 'ksf' ? n0(b.nk) : n0(b.ni);
      }
    });
    ['clean', 'segmented', 'tas'].concat(KSF_STYLES.filter(function (s) {
      return v.tier === 'ksf' || here[s] > 0 || s === v.style;
    })).forEach(function (s) {
      styles.appendChild(tabButton(styleName(s),
        v.tier === 'ksf' && KSF_STYLES.indexOf(s) >= 0 && !here[s] ? null : here[s] || 0, s === v.style,
        function () { go(v, v.track, v.leg, s,
          v.tier === 'ahop_old' && KSF_STYLES.indexOf(s) < 0 ? v.tier : s === 'tas' ? 'community' : KSF_STYLES.indexOf(s) >= 0 ? 'ksf'
            : v.tier === 'community' ? 'ranked' : v.tier); }));
    });

    var cnt = { ranked: n0(counts.ranked), momentum: n0(counts.momentum),
                momentum_hl1: n0(counts.momentum_hl1), ksf: n0(counts.ksf),
                ahop_old: n0(counts.ahop_old), community: n0(counts.community) };
    // P3045: ahop times made before the new movement are a board of their own, never ranked against the new ones.
    var withOld = v.tier === 'ahop_old' || v.boards.some(function (b) { return b.no > 0; });
    if (v.style === 'tas') {
      (withOld ? [['community', 'TAS'], ['ahop_old', TIER_NAMES.ahop_old]] : []).forEach(function (p) {
        srcs.appendChild(tabButton(p[1], cnt[p[0]], p[0] === v.tier,
          function () { go(v, v.track, v.leg, v.style, p[0]); }));
      });
      srcs.appendChild(el('span', 'of', 'TAS · assisted, not verified physics'));
      return;
    }
    // Old shared links still work, without offering a mixed board to new visitors.
    if (v.tier === 'combined' || v.tier === 'imported') {
      srcs.appendChild(el('span', 'of', TIER_NAMES[v.tier]));
    }
    var withHL1 = v.tier === 'momentum_hl1' || v.boards.some(function (b) { return b.nh > 0; });
    var tabs = withHL1 ? TIER_TABS.concat([['momentum_hl1', TIER_NAMES.momentum_hl1]]) : TIER_TABS;
    if (withOld) { tabs = tabs.concat([['ahop_old', TIER_NAMES.ahop_old]]); }
    tabs.forEach(function (p) {
      srcs.appendChild(tabButton(p[1],
        KSF_STYLES.indexOf(v.style) >= 0 && p[0] !== 'ksf' ? null : cnt[p[0]], p[0] === v.tier,
        function () { go(v, v.track, v.leg,
          p[0] !== 'ksf' && KSF_STYLES.indexOf(v.style) >= 0 ? 'clean' : v.style, p[0]); }));
    });
  }

  var handlePattern = /^[0-9a-f]{12}$/;
  var favourites = new Set(), localOnly = false;
  try {
    var saved = JSON.parse(window.localStorage.getItem('wos.board.favourites') || '[]');
    if (Array.isArray(saved)) {
      saved.forEach(function (id) { if (typeof id === 'string' && handlePattern.test(id)) { favourites.add(id); } });
    }
  } catch (e) { localOnly = true; }

  function toggleFavourite(v, id) {
    if (favourites.has(id)) { favourites.delete(id); } else { favourites.add(id); }
    try { window.localStorage.setItem('wos.board.favourites', JSON.stringify(Array.from(favourites))); }
    catch (e) { localOnly = true; }
    drawResults(v);
  }

  function signed(ms) {
    return ms === 0 ? '0.000' : ms < 0 ? '−' + gap(-ms).slice(1) : gap(ms);
  }

  function action(label, title, fn) {
    var b = el('button', 'text-btn', label);
    b.type = 'button';
    b.title = title;
    b.setAttribute('aria-label', title);
    b.addEventListener('click', fn);
    return b;
  }

  // Store the clicked window, not the entire prefix fetched by Show more.
  function boardLink(v, r, href, text, cls) {
    var a = link(cls, href, text);
    a.addEventListener('click', function (e) {
      if (e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) { return; }
      var index = v.rows.indexOf(r), offset = v.offset + Math.floor(index / v.page) * v.page;
      var back = v.around && r.r === v.focus ? currentWindow(v) : windowHash(v, offset, v.name) + '&focus=' + r.r;
      state.returnTo = { hash: back, destination: href };
      history.replaceState(null, '', back);
    });
    return a;
  }

  function appendRows(v, rows) {
    var tbody = $('rows');
    rows.forEach(function (r) {
      var tier = r.tr || v.tier;
      if (tier === 'combined' || tier === 'imported') { tier = 'momentum'; }
      var tr = el('tr', tier !== 'ranked' && tier !== 'ahop_old' ? 'foreign' : '');
      tr.setAttribute('data-rank', r.r);
      if (r.r === 1) { tr.className += ' leader'; }
      if (v.viewer && r.who === v.viewer) { tr.className += ' selected'; }
      if (r.r === v.focus) { tr.className += ' target'; v.target = tr; }
      tr.appendChild(el('td', 'num', r.r));
      var who = el('td', 'name');
      if (r.av) { who.appendChild(avatar(r.who)); }
      var name = plain(r.name) || '(no name)';
      if (handlePattern.test(r.who)) {
        var saved = favourites.has(r.who);
        var star = action(saved ? '★' : '☆', (saved ? 'Remove ' : 'Save ') + name +
          (saved ? ' from' : ' to') + ' Friends in this browser', function () { toggleFavourite(v, r.who); });
        star.setAttribute('aria-pressed', String(saved));
        who.appendChild(star);
      }
      who.appendChild(boardLink(v, r, '#p=' + r.who, name, 'plink'));
      // P1569: a run continued from other players' shared saves: "+N", every runner on hover.
      if (r.helpers && r.helpers.length) {
        var plus = el('span', 'helped', ' +' + r.helpers.length);
        plus.title = 'With help: ' + r.helpers.map(plain).concat([plain(r.name)]).join(', ');
        who.appendChild(plus);
        who.title = plus.title;
      }
      // Which game, where the board holds more than one.
      if (v.tier === 'combined' || v.tier === 'imported') {
        var c = srcChip(r.tr || 'ranked');
        if (c) { who.appendChild(c); }
      }
      tr.appendChild(who);
      var time = el('td', 'num', fmt(r.ms));
      // P1615: a segmented run's segment count (from its recording), on hover.
      if (r.segs > 0) {
        time.className = 'num segs';
        time.title = r.segs === 1 ? '1 segment' : r.segs + ' segments';
      }
      tr.appendChild(time);
      var ref = v.reference;
      var diff = ref.ms ? r.r === ref.rank ? 'Ref' : signed(r.ms - ref.ms) : '—';
      tr.appendChild(el('td', 'num gap' + (r.ms < ref.ms ? ' faster' : ''), diff));
      tr.appendChild(el('td', 'date', day(r.when)));
      var act = el('td', 'act');
      act.appendChild(action('Compare', 'Use ' + name + ' (#' + r.r + ') as reference', function () {
        v.pick = { name: name, rank: r.r, ms: r.ms, who: r.who };
        v.ref = 'pick';
        drawResults(v);
      }));
      if (handlePattern.test(r.who) && r.who !== v.viewer) {
        act.appendChild(action('Select', 'Show PB and times around ' + name, function () {
          location.hash = v.base + '&viewer=' + r.who + '&around=1';
        }));
      }
      if (r.rep) {
        act.appendChild(boardLink(v, r, '#r=' + r.rep, 'Watch', 'watch'));
        act.appendChild(boardLink(v, r, 'watch.html#r=' + r.rep, '3D', 'watch'));
      } else if (r.run) {
        act.appendChild(boardLink(v, r, '#r=' + r.run, 'Full run', 'watch dim'));
      }
      if (r.ver) { act.appendChild(vchip()); }
      tr.appendChild(act);
      tbody.appendChild(tr);
    });
  }

  // P1448: one source's queue state, as the note says it.
  function fetchWord(x) {
    var st = (x || {}).state;
    return st === 'queued' || st === 'partial' ? 'queued'
      : st === 'done' || st === 'exhausted' ? 'up to date'
      : st === 'limited' ? 'at its limit' : st === 'busy' ? 'busy' : 'not listed';
  }

  function postFetch(q) {
    return fetch(q + '&fetch=1', { method: 'POST', credentials: 'omit',
      headers: { 'Content-Type': 'application/json' }, body: '{}' }).then(function (r) {
      if (r.status === 404) { throw new Error('Neither KSF nor Momentum lists this.'); }
      if (r.status === 429) { throw new Error('Busy; try again in a minute.'); }
      if (!r.ok) { throw new Error('Fetch returned HTTP ' + r.status); }
      return r.json();
    });
  }

  // P1448: Fetch asks KSF and Momentum for this leg (refreshed, up to 100 more times,
  // KSF's replays first), whichever lists it, including a leg with no times here yet.
  function renderKsfTopup(v, body) {
    var box = $('ksftopup');
    box.textContent = '';
    var ksf = body.ksf_topup || { state: 'idle' }, mom = body.mom_topup || { state: 'idle' };
    if (v.tier === 'ranked' || v.tier === 'momentum_hl1' || v.tier === 'ahop_old' || v.style === 'tas' || v.style === 'segmented' ||
        !(ksf.eligible || mom.eligible && v.style === 'clean')) { return; }
    var busy = function (x) { return ['queued', 'partial'].indexOf(x.state) >= 0; };
    var button = actionButton('Fetch', function () {
      button.disabled = true;
      note.textContent = 'Queuing…';
      var h = { m: v.key, t: v.track, l: v.leg, s: v.style, tier: v.tier };
      postFetch(mapQuery(h, 0)).then(function (r) {
        if (state.view !== v) { return; }
        note.textContent = 'KSF ' + fetchWord(r.ksf) + ', Momentum ' + fetchWord(r.momentum) +
          '. Times and replays arrive in the background; refresh in a few minutes.';
      }, function (e) {
        if (state.view !== v) { return; }
        note.textContent = e.message; button.disabled = false;
      });
    });
    button.disabled = busy(ksf) || busy(mom);
    button.title = 'Ask KSF and Momentum Mod for this leg: refreshed, up to 100 more times, and KSF replays';
    var note = el('span', 'muted', busy(ksf) || busy(mom)
      ? 'Queued for the background crawl. Refresh shortly.'
      : 'Fetches this leg from KSF and Momentum Mod into our database, not just this page.');
    box.appendChild(button); box.appendChild(note);
    box.appendChild(actionButton('Refresh', function () {
      showMap(readHash(), true);
    }));
  }

  function stat(label, value, detail) {
    var box = el('div');
    box.appendChild(el('small', '', label));
    box.appendChild(el('strong', '', value));
    box.appendChild(el('small', '', detail));
    box.title = [label, value, detail].filter(Boolean).join(' · ');
    $('boardstats').appendChild(box);
    return box;
  }

  function boardStats(v) {
    var s = v.summary, pb = v.pb, name = state.prof && state.prof.handle === v.viewer ? state.prof.name : '';
    var match = v.viewer && v.rows.find(function (r) { return r.who === v.viewer; });
    if (match) { name = plain(match.name) || name; }
    // Keep the selection recognisable after paging away from their time.
    if (v.viewer && name) { state.selectedPlayer = { who: v.viewer, name: name }; }
    if (!name && state.selectedPlayer && state.selectedPlayer.who === v.viewer) { name = state.selectedPlayer.name; }
    if (!name) { name = v.viewer; }
    $('boardstats').textContent = '';
    stat('Leader', v.best ? fmt(v.best) : '—', v.leader || (v.count ? 'Unavailable' : 'No times'));
    if (!v.viewer) {
      stat('Board', v.count.toLocaleString(), v.count === 1 ? 'time' : 'times');
      var guest = stat('Player PB', '—', '');
      guest.appendChild(v.summary ? action('Choose player', 'Find a player and use Select beside their time', function () {
        $('boardname').focus();
        $('boardname').placeholder = 'Find, then use Select…';
      }) : link('plink', '#who=', 'Choose player'));
      stat('Compare', v.pick ? '#' + v.pick.rank : '—', v.pick ? v.pick.name : 'Use Compare on a row');
      return;
    }
    stat('PB · ' + name, pb ? fmt(pb) : '—', pb ? '#' + s.pb_rank + ' of ' + v.count :
      v.summary ? 'No time here' : 'Unavailable');
    var gapBox = stat('PB to #1', pb && v.best ? signed(pb - v.best) : '—', '');
    gapBox.appendChild(link('plink', v.base, 'Clear player'));
    var next = pb && s.pb_rank > 1 && s.ahead_ms > 0 && s.ahead_ms <= pb;
    stat('Next rank', next ? '#' + (s.pb_rank - 1) : '—', next ?
      ((pb - s.ahead_ms + 1) / 1000).toFixed(3) + ' s faster to pass' : pb && s.pb_rank === 1 ? 'Leading' : '');
  }

  function pickChanged(pick, rows) {
    return rows.some(function (r) {
      return r.r === pick.rank && (r.who !== pick.who || r.ms !== pick.ms);
    });
  }

  function reference(v) {
    state.comparison = { base: v.base, viewer: v.viewer, ref: v.ref, pick: v.pick };
    var select = $('ref');
    select.textContent = '';
    function option(key, label, rank, ms) {
      var opt = el('option', '', label);
      opt.value = key;
      select.appendChild(opt);
      if (v.ref === key) {
        v.reference = { rank: rank, ms: ms };
        $('gaphead').textContent = 'To ' + (key === 'pb' ? 'PB' : '#' + rank);
      }
    }
    option('leader', 'Leader · #1', 1, v.best);
    if (v.pb) { option('pb', 'PB · #' + v.summary.pb_rank, v.summary.pb_rank, v.pb); }
    if (v.pick) { option('pick', v.pick.name + ' · #' + v.pick.rank, v.pick.rank, v.pick.ms); }
    select.value = v.ref;
    select.disabled = select.children.length === 1;
  }

  function drawResults(v, added) {
    if (!added) { boardStats(v); }
    reference(v);
    var visible = v.friends ? v.rows.filter(function (r) { return favourites.has(r.who); }) : v.rows;
    if (!added || v.friends) {
      $('rows').textContent = '';
      v.target = null;
      appendRows(v, visible);
    } else { appendRows(v, added); }
    $('table').hidden = !visible.length;
    var end = v.offset + v.rows.length;
    $('range').textContent = (v.rows.length ? (v.offset + 1) + '–' + end : '0') + ' of ' + v.total +
      (v.name ? ' matches · original ranks' : ' times');
    $('previous').disabled = !v.offset;
    $('next').disabled = end >= v.total;
    $('top').setAttribute('aria-pressed', String(!v.offset && !v.name && !v.around && !v.friends));
    $('around').setAttribute('aria-pressed', String(v.around && !v.friends));
    $('friends').setAttribute('aria-pressed', String(v.friends));
    $('friendnote').hidden = !v.friends && !localOnly;
    $('friendnote').textContent = '★ Friends: favourites saved ' + (localOnly ? 'for this page only' : 'in this browser') +
      '. ' + (v.friends ? visible.length + ' in loaded rows only.' : '') +
      (v.friends && end < v.total ? ' Use Next or Show more to check further.' : '');
    var empty = $('empty');
    empty.hidden = !!visible.length;
    if (!visible.length) {
      if (v.rows.length) { empty.textContent = 'No favourites here. Turn off Friends and use ☆ beside a name.'; }
      else if (v.name) { empty.textContent = 'No players match this search. Choose Top to clear it.'; }
      else if (v.offset) { empty.textContent = 'No times in this range. Choose Top to start again.'; }
      else {
        empty.textContent = v.style === 'tas' ? 'No TAS times on ' + legName(v.track, v.leg) + ' yet'
          : 'No ' + styleName(v.style).toLowerCase() + ' times on ' + legName(v.track, v.leg) +
            ' for ' + (TIER_NAMES[v.tier] || 'WOS') + ' yet';
        if (v.tier === 'ranked') { empty.textContent += '. Select CS:S (KSF) or Momentum Mod to see imported times.'; }
      }
    }
    $('more').hidden = !v.rows.length || end >= v.total;
    pumpMore();
  }

  function renderMap(body, v) {
    v.map = body.disp;
    v.key = body.map;
    v.track = body.track;
    v.leg = body.leg;
    v.style = body.style;
    v.tier = mapTier(body.style, body.tier);
    v.base = hashFor(v.map, v.track, v.leg, v.style, v.tier);
    v.boards = body.boards || [];
    v.total = body.n || 0;
    v.page = body.limit || PAGE;
    v.offset = body.offset || 0;
    v.rows = body.rows || [];
    v.summary = body.summary;
    var s = v.summary || {}, first = v.rows.find(function (r) { return r.r === 1; });
    v.count = v.summary ? s.total : v.total;
    v.best = s.leader_ms || (first && first.ms);
    v.leader = plain(s.leader_name || (first && first.name) || '');
    v.pb = v.viewer && s.pb_rank && s.pb_ms;
    v.around = !!(v.requestNear && body.near && body.near.who === v.viewer && body.near.found);
    if (v.around) { v.focus = s.pb_rank; }
    if (!v.summary && v.name) {
      v.name = '';
      $('mapstatus').textContent = 'Board search unavailable. Showing unfiltered times.';
    } else if (v.requestNear && !v.around) {
      $('mapstatus').textContent = body.near ? 'Player not located. Showing top times.' : 'Around player unavailable. Showing top times.';
    } else { $('mapstatus').textContent = ''; }
    if (state.comparison && state.comparison.base === v.base && state.comparison.viewer === v.viewer) {
      var pick = state.comparison.pick;
      if (pick && pick.rank <= v.count && !pickChanged(pick, v.rows)) { v.pick = pick; }
      v.ref = state.comparison.ref;
    }
    if (!(v.ref === 'pb' && v.pb || v.ref === 'pick' && v.pick)) { v.ref = 'leader'; }
    state.view = v;
    document.title = body.disp + ' · World of Surf Leaderboard';
    var title = $('title');
    title.textContent = body.disp;
    var badge = mtBadge(body.mt);
    if (badge) { title.appendChild(document.createTextNode(' ')); title.appendChild(badge); }
    if (body.builds && body.builds.length > 1) {
      var builds = el('div', 'muted');
      builds.appendChild(document.createTextNode('Related builds: '));
      body.builds.forEach(function (name, i) {
        if (i) { builds.appendChild(document.createTextNode(' · ')); }
        builds.appendChild(link('', hashFor(name, v.track, v.leg, v.style, v.tier) + v.context, name));
      });
      builds.title = 'Imported times are shared; native WOS times stay with the build they were set on.';
      $('builds').appendChild(builds);
    }
    renderTabs(v, body.counts || {});
    renderKsfTopup(v, body);
    $('scope').textContent = TIER_NAMES[v.tier] + ' · ' + styleName(v.style) + ' · ' + legName(v.track, v.leg);
    $('boardtools').hidden = false;
    $('boardname').value = v.name;
    $('boardname').placeholder = 'Find on this board…';
    $('boardname').disabled = !v.summary;
    $('boardsearch').hidden = !v.summary;
    $('rank').value = '';
    $('rank').max = String(v.count);
    $('jump').hidden = !v.count;
    $('around').disabled = !v.pb;
    drawResults(v);
    var note = $('mapnote');
    note.textContent = body.have ? ''
      : body.bsp ? 'This map is on the servers but has no zones yet, so times cannot be set here.'
      : 'This map is not installed on the World of Surf servers.';
    note.hidden = !!body.have;
    // Downloads: the BSP whenever the servers hold it, the zones once it has them (`have`).
    var get = '../get.html?map=' + encodeURIComponent(body.disp);
    $('mapdl').href = get + '&get=map';
    $('mapdl').hidden = !body.bsp;
    $('zonedl').href = get + '&get=zones';
    $('zonedl').hidden = !body.have;
    var full = currentWindow(v);
    revealTarget(v);
    if (location.hash !== full && history.replaceState) {
      history.replaceState(null, '', full);
    }
  }

  function mapQuery(h, offset) {
    // Name the default course/style so the API cannot auto-pick an imported-only leg or TAS.
    var style = h.s || 'clean';
    var q = 'api/map?map=' + encodeURIComponent(h.m) +
      '&track=' + encodeURIComponent(h.t || '0') + '&leg=' + encodeURIComponent(h.l || '0') +
      '&style=' + encodeURIComponent(style) + '&tier=' + encodeURIComponent(mapTier(style, h.tier));
    return q + (offset ? '&offset=' + offset : '');
  }

  // THE PICTURE IS LOADED BY A PROBE AND ONLY THEN SHOWN.  Pointing the visible
  // <img> straight at the URL and hiding it on error shows a broken-image icon
  // for however long the 404 takes, which is the failure the menu's backdrop
  // has (ui_map_backdrop draws no_texture on a miss). A detached Image() takes
  // the hit; on success the element gets the same URL and the browser serves it
  // from cache, so nothing is fetched twice.
  function setHero(map) {
    var img = $('maphero');
    $('fullshot').hidden = img.hidden = true;
    img.removeAttribute('src');
    if (!map) { return; }
    var want = String(map);
    img.setAttribute('data-for', want);
    var probe = new Image();
    probe.onload = function () {
      // Arriving late for a map the reader has already left must not paint
      // that map's picture over this one.
      if (img.getAttribute('data-for') !== want) { return; }
      img.src = probe.src;
      $('fullshot').href = probe.src;
      $('fullshot').hidden = img.hidden = false;
    };
    probe.src = 'shot/' + encodeURIComponent(want);
  }

  function windowHash(v, offset, name) {
    return v.base + v.context + (name ? '&name=' + encodeURIComponent(name) : '') +
      (offset ? '&offset=' + offset : '') + (v.friends ? '&friends=1' : '');
  }

  function currentWindow(v) {
    if (v.around) { return v.base + v.context + '&around=1' + (v.friends ? '&friends=1' : ''); }
    return windowHash(v, v.offset, v.name) + (v.focus ? '&focus=' + v.focus : '');
  }

  function revealTarget(v) {
    if (v.target && v.target.scrollIntoView) { v.target.scrollIntoView({block: 'nearest'}); }
  }

  function boardQuery(v, offset, around) {
    return mapQuery(v.route, around ? 0 : offset) + '&summary=1' + (v.viewer ? '&viewer=' + v.viewer : '') +
      (around ? '&near=' + v.viewer : v.name ? '&name=' + encodeURIComponent(v.name) : '');
  }

  function showMap(h, refresh) {
    showOnly('map');
    state.view = null;
    if (refresh) { state.comparison = null; }
    if (window.scrollTo) { window.scrollTo(0, 0); }
    var viewer = handlePattern.test(h.viewer) ? h.viewer : savedViewer ? savedViewer.who : '';
    progressNav('', viewer);
    var left = (h.left || '').split(',').filter(function (k) { return COURSE_FILTERS.includes(k); });
    var around = !!viewer && h.around === '1';
    var v = { route: h, viewer: viewer, requestNear: around, friends: h.friends === '1',
      name: around ? '' : Array.from(h.name || '').slice(0, 64).join('').trim(), focus: Number(h.focus),
      context: viewer ? '&viewer=' + viewer + (h.from === 'profile' ? '&from=profile' : left.length ? '&left=' + left.join(',') : '') : '' };
    mapBack(viewer, left);
    if (h.from === 'story' || h.from === 'events') {
      v.context += '&from=' + h.from;
      $('mapback').href = ladderHash(h.from, viewer);
      $('mapback').textContent = '← Back to ' + cap(h.from);
    } else if (viewer && h.from === 'profile') {
      $('mapback').href = '#p=' + viewer;
      $('mapback').textContent = '← Back to Progress';
    }
    showError('');
    document.title = h.m + ' · World of Surf Leaderboard';
    $('title').textContent = h.m;
    $('mapstatus').textContent = 'Loading times…';
    $('boardtools').hidden = $('table').hidden = $('mapretry').hidden = $('more').hidden = $('empty').hidden = $('mapnote').hidden = true;
    $('more').disabled = false;
    $('more').textContent = 'Show more';
    $('mapdetails').open = false;
    $('prevleg').disabled = $('nextleg').disabled = $('legs').disabled = true;
    ['scope', 'builds', 'rows', 'legs', 'styles', 'srcs', 'boardstats', 'ksftopup', 'moreerror'].forEach(function (id) {
      $(id).textContent = '';
    });
    pumpMore();
    setHero(h.m);
    // P1700: the TAS board of this map; a stage is no TAS course (uploads are whole), so it opens the map's main
    var tas = 'https://play.proto.bar/tasup/board?map=' + encodeURIComponent(String(h.m || '').toLowerCase());
    if (/^[0-9]+$/.test(String(h.t)) && !Number(h.l)) { tas += '&track=' + Number(h.t); }
    $('maptas').href = tas;
    $('mapdl').hidden = $('zonedl').hidden = true;
    var seq = ++state.seq;
    var offset = /^\d{1,9}$/.test(h.offset) ? Number(h.offset) : 0;
    get(boardQuery(v, offset, around) + (refresh ? '&refresh=' + Date.now() : '')).then(function (body) {
      if (seq === state.seq) { renderMap(body, v); }
    }, function (e) {
      if (seq !== state.seq) { return; }
      $('mapstatus').textContent = 'Times unavailable. ' + e.message;
      $('mapretry').hidden = false;
    });
  }

  function more() {
    var v = state.view;
    if (!v || $('more').disabled || $('more').hidden) { return; }
    if (v.changed) { showMap(readHash(), true); return; }
    var offset = v.offset + v.rows.length;
    $('more').disabled = true;
    $('moreerror').textContent = '';
    get(boardQuery(v, offset, false)).then(function (body) {
      if (state.view !== v) { return; }
      $('more').disabled = false;
      var rows = body.rows || [], s = body.summary;
      if (!rows.length || body.offset !== offset || body.n !== v.total || body.map !== v.key ||
          body.track !== v.track || body.leg !== v.leg || body.style !== v.style || body.tier !== v.tier ||
          !!s !== !!v.summary || s && (s.total !== v.count || s.leader_ms !== v.summary.leader_ms ||
            s.pb_rank !== v.summary.pb_rank || s.pb_ms !== v.summary.pb_ms || s.ahead_ms !== v.summary.ahead_ms) ||
          v.pick && pickChanged(v.pick, rows) || rows[0].r <= v.rows[v.rows.length - 1].r) {
        $('moreerror').textContent = 'Board changed. Reload to see current times.';
        v.changed = true;
        $('more').textContent = 'Reload board';
        pumpMore();
        return;
      }
      $('more').textContent = 'Show more';
      v.rows.push.apply(v.rows, rows);
      drawResults(v, rows);
    }, function (e) {
      if (state.view !== v) { return; }
      $('more').disabled = false;
      $('more').textContent = 'Retry more';
      $('moreerror').textContent = e.message;
      pumpMore();
    });
  }

  // Scrolling to the "Show more" button loads the next page; the button stays as
  // the keyboard path and the fallback without IntersectionObserver.  Bounded by
  // the board: each page advances the offset. Friends and retries are manual.
  var moreObs = null;

  function autoMore() {
    return state.view && !state.view.friends && !$('more').hidden && !$('moreerror').textContent;
  }

  function pumpMore() {
    if (!moreObs) { return; }
    // unobserve/observe re-delivers the current state, so a button still on
    // screen asks again.
    var b = $('more');
    moreObs.unobserve(b);
    if (autoMore()) { moreObs.observe(b); }
  }

  function watchMore() {
    if (typeof window.IntersectionObserver !== 'function') { return; }
    var b = $('more');
    moreObs = new window.IntersectionObserver(function (entries) {
      for (var i = 0; i < entries.length; i++) {
        if (entries[i].isIntersecting && !b.disabled && autoMore()) {
          more();
          return;
        }
      }
    }, { rootMargin: '300px 0px' });
    moreObs.observe(b);
  }

  // ---- one run -----------------------------------------------------------
  function dlRow(dl, k, v) {
    dl.appendChild(el('dt', null, k));
    dl.appendChild(el('dd', null, v));
  }

  function renderRun(body, at) {
    var imported = body.tr !== 'ranked' && body.tr !== 'ahop_old';
    document.title = plain(body.name) + ' on ' + body.disp + ' · World of Surf';
    var h = $('runtitle');
    h.textContent = '';
    h.appendChild(el('span', 'rt-time', fmt(body.ms)));
    h.appendChild(el('span', 'rt-sep', '·'));
    h.appendChild(link('rt-map', hashFor(body.disp, body.track, body.leg,
      body.style, body.tr), body.disp));

    var sub = $('runsub');
    sub.textContent = '';
    sub.appendChild(link('plink', '#p=' + body.who, plain(body.name)));
    var chip = srcChip(body.tr);
    if (chip) { sub.appendChild(chip); }
    sub.appendChild(el('span', 'why', legName(body.track, body.leg) + ' · ' +
      styleName(body.style) + ' · ' + day(body.when)));
    if (body.ext) { sub.appendChild(outLink(steamUrl(body.ext), 'Steam profile ↗')); }
    var ob = boardUrl(body.tr, body.map);
    if (ob) { sub.appendChild(outLink(ob, 'Momentum board ↗')); }

    var st = $('runstats');
    st.textContent = '';
    var add = function (label, value, title) {
      var d = el('div', 'stat');
      var n = el('span', 'sv', value);
      d.appendChild(n);
      d.appendChild(el('span', 'sl', label));
      if (title) { d.title = title; }
      st.appendChild(d);
    };
    add('top speed', Math.round(body.stats.max_speed) + ' u/s');
    add('average', Math.round(body.stats.avg_speed) + ' u/s');
    add('duration', body.stats.duration.toFixed(2) + ' s');
    add('samples', body.n + (body.stride > 1 ? ' /' + body.stride : ''),
        body.stride > 1 ? 'Plotted every ' + body.stride + 'th sample' : '');

    disposeRun();
    var viewer = new window.FSRun.View($('runcanvas'), body, {
      tint: imported ? 0.45 : 0,
      at: at,
      onpause: function (t) {
        if (!history.replaceState || state.run !== viewer ||
            location.hash.split('&')[0] !== '#r=' + body.rid) { return; }
        history.replaceState(null, '', '#r=' + body.rid +
          (Math.abs(t) > 0.05 ? '&at=' + t.toFixed(2) : ''));
      }
    });

    state.run = viewer;

    // The imported caveat goes next to the line, not in a footnote: the shape
    // is reconstructed from a demo that was never meant to be replayed here.
    //
    // KEYED ON `momdemo`, NOT ON "IS IT IMPORTED".  Since the re-import
    // (tools/momreimport.py) 5260 of the 5281 imported runs are written from their
    // own demo -- real eye angles, buttons, moves -- so calling every imported path
    // "derived" understated them, and this line is the only thing on the page that
    // says where the shape came from.  The 21 that carry no `momdemo` really are
    // derived from positions and must keep the stronger wording; a KSF row has no
    // recording at all, so it never reaches this page.
    var warn = $('runwarn');
    var demo = body.head && body.head.momdemo;
    warn.textContent = !imported ? ''
      : demo
        ? 'Imported from Momentum. The time and the path are both the source’s,'
          + ' read from its own demo — lower fidelity than a run recorded here,'
          + ' which samples every physics tick.'
        : 'Reconstructed from an imported demo. The time is the source’s; the '
          + 'path is derived and lower fidelity than a run recorded here.';
    warn.hidden = !imported;

    var dl = $('runhead');
    dl.textContent = '';
    dlRow(dl, 'map', body.head.map || body.map);
    dlRow(dl, 'leg', legName(body.track, body.leg));
    dlRow(dl, 'ticks', String(body.ticks));
    if (body.head.tickrate) { dlRow(dl, 'tick interval', body.head.tickrate + ' s'); }
    if (body.head.clock) { dlRow(dl, 'clock', body.head.clock); }
    if (body.head.startseg !== undefined) {
      dlRow(dl, 'start segment', String(body.head.startseg));
    }
    dlRow(dl, 'recording', (body.bytes > 0
      ? (body.bytes / 1024).toFixed(0) + ' KiB' : 'size unknown'));
    if (body.truncated) { dlRow(dl, 'note', 'the file was read up to a limit'); }
    // The game's own replay route: /board/ is proxied from proto.bar, /api/ only
    // from play.proto.bar, so a relative ../api/ link 404s (Patch 825).
    $('rundl').href = 'https://play.proto.bar/api/replay/' + body.rid;
    $('run3d').href = 'watch.html#r=' + body.rid;

    var sp = $('runsplits');
    sp.textContent = '';
    var splits = body.splits || [];
    $('splitwrap').hidden = splits.length === 0;
    splits.forEach(function (s, i) {
      var li = el('li');
      li.appendChild(el('span', 'sp-k', 'Split ' + (s[0] !== undefined ? s[0] : i + 1)));
      var secs = body.rate ? s[1] * body.rate : null;
      li.appendChild(el('span', 'sp-v', secs === null ? s[1] + ' ticks'
        : window.FSRun.fmt(secs * 1000)));
      sp.appendChild(li);
    });
  }

  function loadRunview() {
    if (window.FSRun) { return Promise.resolve(); }
    if (runviewLoad) { return runviewLoad; }
    runviewLoad = new Promise(function (resolve, failLoad) {
      var script = el('script');
      script.src = 'runview.js';
      script.onload = function () {
        if (window.FSRun) { resolve(); }
        else { failed(); }
      };
      function failed() {
        script.remove();
        runviewLoad = null;
        failLoad(new Error('The run viewer could not load. Please retry.'));
      }
      script.onerror = failed;
      document.head.appendChild(script);
    });
    return runviewLoad;
  }

  function showRun(rid, at) {
    showOnly('run');
    var seq = ++state.seq;
    disposeRun();
    $('runretry').hidden = true;
    $('runtitle').textContent = 'Loading…';
    Promise.all([get('api/run/' + encodeURIComponent(rid)), loadRunview()]).then(function (results) {
      var body = results[0];
      if (seq !== state.seq) { return; }
      showError('');
      // undefined, not 0: the viewer opens at t0 (which is negative --
      // the prestrafe) unless the link actually named a moment.
      var n = Number(at);
      renderRun(body, (at !== undefined && at !== '' && isFinite(n))
                        ? n : undefined);
    }, function (e) {
      if (seq !== state.seq) { return; }
      $('runtitle').textContent = '';
      $('runretry').hidden = false;
      showError(e.message === 'Not found'
        ? 'That run is not available to watch' : e.message);
    });
  }

  // ---- players -----------------------------------------------------------
  function peopleSource(source) {
    return source === 'ksf' || source === 'momentum' ? source : 'ranked';
  }

  function peopleHash(q, source) {
    return '#who=' + encodeURIComponent(q) + (source === 'ranked' ? '' : '&source=' + source);
  }

  function personRow(p, source, q, mode) {
    var li = el('li');
    var a = el('a');
    a.href = '#p=' + p.who + '&who=' + encodeURIComponent(q) +
      (source === 'ranked' ? '' : '&source=' + source);
    if (p.av) { a.appendChild(avatar(p.who)); }
    a.appendChild(el('span', 'who', plain(p.name) || '(no name)'));
    a.appendChild(srcChip(source));
    var n = n0(p[source === 'momentum' ? 'mom' : source]);
    a.appendChild(el('span', 'wr', n + (n === 1 ? ' time' : ' times')));
    li.appendChild(a);
    if (source === 'ranked' && handlePattern.test(p.who)) {
      li.className = 'pick-row';
      a.appendChild(el('small', 'player-id', '#' + p.who));
      var use = boardButton('View as', function () { pickPlayer(p.who, p.name, mode); }, 'button');
      use.setAttribute('aria-label', 'View as ' + plain(p.name) + ' #' + p.who);
      li.appendChild(use);
    }
    return li;
  }

  function pickMode(h) { return h.pick === 'story' || h.pick === 'events' ? h.pick : ''; }

  function pickerHash(q, source, h) {
    return peopleHash(q, source) + (pickMode(h) || h.pick === 'maps' ? '&pick=' + h.pick : '');
  }

  function showPeople(q, source, mode) {
    showOnly('people');
    document.title = 'Players · World of Surf';
    $('picker-hint').hidden = source !== 'ranked';
    $('pick-back').href = mode ? ladderHash(mode, '') : '#';
    $('pick-back').textContent = mode ? '← Back to ' + cap(mode) : '← All maps';
    progressNav(mode, savedViewer ? savedViewer.who : '');
    if (mode || readHash().pick === 'maps') {
      $('view-as').textContent = '';
      if (document.activeElement !== $('pq')) { $('pq').focus(); }
    }
    var box = $('pq'), tabs = $('playersources');
    if (box.value !== q) { box.value = q; }
    tabs.textContent = '';
    TIER_TABS.forEach(function (p) {
      tabs.appendChild(tabButton(p[1], null, p[0] === source, function () {
        location.hash = pickerHash(box.value.trim(), p[0], readHash());
      }));
    });
    var seq = ++state.seq;
    $('people-list').textContent = '';
    $('psummary').textContent = 'Loading ' + TIER_NAMES[source] + ' players…';
    get('api/players?source=' + source + (q ? '&q=' + encodeURIComponent(q) : ''))
      .then(function (body) {
        if (body.source !== source) { throw new Error('Player source filter is unavailable.'); }
        return body;
      })
      .then(function (body) {
        if (seq !== state.seq) { return; }
        showError('');
        var ul = $('people-list');
        ul.textContent = '';
        var frag = document.createDocumentFragment();
        (body.players || []).forEach(function (p) { frag.appendChild(personRow(p, source, q, mode)); });
        ul.appendChild(frag);
        var shown = (body.players || []).length;
        $('psummary').textContent = body.n === 0
          ? (q ? 'No ' + TIER_NAMES[source] + ' players match “' + q + '”' : 'No ' + TIER_NAMES[source] + ' players yet')
          : body.n + ' ' + TIER_NAMES[source] + ' player' + (body.n === 1 ? '' : 's') +
            (shown < body.n ? ' · showing the top ' + shown : '');
      }, function (e) {
        if (seq !== state.seq) { return; }
        $('people-list').textContent = '';
        $('psummary').textContent = '';
        showError(e.message);
      });
  }

  function bar(done, of) {
    var wrap = el('div', 'bar');
    var fill = el('i');
    fill.style.width = (of > 0 ? Math.round((done / of) * 100) : 0) + '%';
    wrap.appendChild(fill);
    return wrap;
  }

  function renderCourses(handle, data) {
    var note = $('profilenote');
    if (!data || !data.known || !data.rows.size) {
      note.textContent = 'WOS clean progress unavailable.';
      return;
    }
    mapBack(handle, []);
    $('browsemaps').href = progressHash(handle, []);
    $('browsemaps').hidden = false;
    var maps = Array.from(data.rows.values()), near = maps.filter(function (c) { return c.one; });
    var hasLeft = false;
    GROUP_KEYS.forEach(function (k, i) {
      var done = 0, left = 0;
      maps.forEach(function (c) {
        done += c[k].split('1').length - 1;
        left += c[k].split('0').length - 1;
      });
      var total = done + left, label = ['Maps', 'Stages', 'Bonuses'][i];
      if (left) { hasLeft = true; }
      var tile = left ? link('course-stat', progressHash(handle, [k])) : el('div', 'course-stat');
      tile.appendChild(el('b', '', label));
      tile.appendChild(el('strong', '', total ? done + ' / ' + total : '—'));
      tile.appendChild(bar(done, total));
      var pct = total ? Math.floor(done / total * 100) : 0;
      tile.appendChild(el('small', '', !total ? 'No known courses' : left ? pct + '% · ' + left + ' left →' : '100% · Complete'));
      $('coursebars').appendChild(tile);
    });
    note.textContent = (hasLeft ? 'Open a bar to browse what’s left. ' : '') +
      'Unknown courses and checkpoints are excluded.';
    if (!near.length) { return; }
    $('near').hidden = false;
    $('nearcount').textContent = (near.length > 6 ? '6 of ' : '') + near.length + (near.length === 1 ? ' map' : ' maps');
    $('browseone').href = progressHash(handle, ['one']);
    near.sort(byName).slice(0, 6).forEach(function (c) {
      var tr = el('tr'), missing = el('td');
      tr.appendChild(mapCell(c.map, c));
      tr.appendChild(el('td', 'tier t' + c.tier, c.tier ? 'T' + c.tier : '—'));
      tr.appendChild(el('td', 'finishers', c.finishers.toLocaleString()));
      tr.appendChild(pbCell(c));
      var key = GROUP_KEYS.find(function (k) { return c[k].includes('0'); });
      missing.appendChild(courseLink(c, key, c[key].indexOf('0')));
      tr.appendChild(missing);
      tr.appendChild(courseStrip(c));
      $('nearrows').appendChild(tr);
    });
  }

  function renderProfile(body) {
    document.title = plain(body.name) + ' · World of Surf';
    var h = $('ptitle');
    h.textContent = '';
    if (body.av) { h.appendChild(avatar(body.who, 'av av-big')); }
    h.appendChild(document.createTextNode(plain(body.name) || '(no name)'));
    var sub = $('psub');
    sub.textContent = '';
    if (handlePattern.test(body.who) && (body.src === 'ranked' || (body.by_tier || {}).ranked)) {
      sub.appendChild(boardButton('View as this player', function () { pickPlayer(body.who, body.name, ''); }, 'button'));
      sub.appendChild(link('button', ladderHash('story', body.who), 'Story'));
      sub.appendChild(link('button', ladderHash('events', body.who), 'Events'));
    }
    var chip = srcChip(body.src);
    if (chip) { sub.appendChild(chip); }
    if (body.ext) { sub.appendChild(outLink(steamUrl(body.ext), 'Steam profile ↗')); }
    if (body.momid) { sub.appendChild(outLink(momUrl(body.momid), 'Momentum Mod profile ↗')); }
    if (body.ksfid) { sub.appendChild(outLink(ksfUrl(body.ksfid), 'KSF profile ↗')); }
    if (body.last) { sub.appendChild(el('span', 'why', 'last time ' + ago(body.last))); }
    var ks = body.ksf_sync || {}, kt = '';
    if (ks.state === 'queued' || ks.state === 'partial') {
      kt = 'KSF completion check in progress; refresh later';
    } else if (ks.state === 'complete') {
      kt = 'KSF main-map completions checked in FW / SW / HSW / BW';
    } else if (n0((body.by_tier || {}).ksf)) {
      kt = 'KSF completion list is not fully checked yet';
    }
    if (kt) {
      if (n0(ks.unavailable)) { kt += '; ' + ks.unavailable + ' unavailable records excluded'; }
    }
    var ms = body.mom_sync || {};
    if (ms.state === 'queued' || ms.state === 'partial') { kt += (kt ? '; ' : '') + 'Momentum records being fetched'; }
    var kspan = el('span', 'why', kt);
    sub.appendChild(kspan);
    // P1448: Fetch asks KSF and Momentum Mod for every record of this player.
    if (body.ext || body.momid || body.ksfid) {
      var fb = actionButton('Fetch records', function () {
        fb.disabled = true;
        kspan.textContent = 'Queuing…';
        postFetch('api/map?player=' + encodeURIComponent(body.who)).then(function (r) {
          var w = function (x) {
            var st = (x || {}).state;
            return st === 'queued' || st === 'partial' ? 'queued' : st === 'complete' ? 'up to date'
              : st === 'limited' || st === 'busy' ? 'busy' : 'no records there';
          };
          kspan.textContent = 'KSF ' + w(r.ksf_sync) + ', Momentum ' + w(r.mom_sync) +
            '. Records arrive in the background; refresh later.';
        }, function (e) { kspan.textContent = e.message; fb.disabled = false; });
      });
      fb.title = 'Ask KSF and Momentum Mod for all of this player\'s records';
      sub.appendChild(fb);
    }

    var st = $('pstats');
    st.textContent = '';
    var add = function (v, label, title, note) {
      var d = el('div', 'stat');
      d.appendChild(el('span', 'sv', v));
      d.appendChild(el('span', 'sl', label));
      if (note) { d.appendChild(el('span', 'sn', note)); }
      if (title) { d.title = title; }
      st.appendChild(d);
    };
    add(body.n, body.n === 1 ? 'time' : 'times');
    // LEAD WITH FIRST PLACES, CAVEAT UNDERNEATH. Most imported stage boards
    // hold exactly one row -- the only person we have a time for -- so a
    // profile can be first on 35 boards and contested on none. Leading with
    // the contested count was true and read as broken: 1,629 times and a big
    // 0. The sub-line carries the caveat instead of the headline.
    var wrc = n0(body.wrc), wr = n0(body.wr);
    add(wr, wr === 1 ? 'first place' : 'first places',
        wrc + ' of those ' + (wrc === 1 ? 'is' : 'are') +
        ' on a board where somebody else has a time too; the rest are boards' +
        ' nobody else is on',
        wr === 0 ? null : (wrc === wr ? 'all contested' : wrc + ' contested'));
    if (n0(body.top10)) {
      add(body.top10, 'top tens', 'Top ten on a board with more than one time');
    }
    add(body.maps, 'maps');
    var c = body.completion, completionTile;
    if (c) {
      add(c.done + ' / ' + c.of, 'maps finished by tier',
          'Main tracks in the difficulty breakdown below. Its map pool and source can differ from WOS clean progress.');
      completionTile = st.lastChild.firstChild;
    }

    var wrap = $('compwrap');
    $('pcomp').textContent = '';
    $('compmode').hidden = true;
    $('compsource').hidden = true;
    if (!c) {
      // A MISSING CATALOGUE IS NOT 0%.  surfd sends completion: null when it has
      // no map difficulty data, and the page has to say that rather than draw
      // empty bars that look like a player who has done nothing.
      wrap.hidden = false;
      $('compnote').textContent =
        'Difficulty tiers are unavailable on this server, so per-tier '
        + 'completion cannot be shown.';
      $('compnote').hidden = false;
    } else {
      $('compnote').hidden = true;
      wrap.hidden = c.tiers.length === 0;
    }

    var bt = body.by_tier || {};
    state.prof = { handle: body.who, name: plain(body.name) || body.who, shown: 0, total: 0, page: body.limit || 100, maps: {},
                   completion: {all: c, wos: body.completion_wos}, source: 'all', completionTile: completionTile,
                   multi: ['ranked', 'momentum', 'ksf']
                     .filter(function (k) { return n0(bt[k]) > 0; }).length > 1 };
    if (c) {
      var want = readHash();
      renderComp(body.who, c, c.modes && (want.cm === 'surf' || want.cm === 'bhop') ? want.cm : '', want.ct, want.cs);
    }
    profileRows(body, state.prof.page);
  }

  // `&cm=surf|bhop` (P853) and `&ct=<tier>` (or `u`, the unrated maps) in the
  // address, so "which tier 3 bhop maps has she left" is a link.
  function compHash(handle, mode, tier) {
    if (history.replaceState) {
      history.replaceState(null, '', '#p=' + encodeURIComponent(handle) + (mode ? '&cm=' + mode : '') +
        (tier === undefined ? '' : '&ct=' + (tier === null ? 'u' : tier)) +
        (state.prof && state.prof.source === 'wos' ? '&cs=wos' : ''));
    }
  }

  // The bars of every kind of map, or of surf or bhop alone (P853). A surfd
  // before P853 sends no `modes`, and the switch stays hidden.
  var COMP_MODES = [['', 'All'], ['surf', 'Surf'], ['bhop', 'Bhop']];
  function renderComp(handle, c, mode, open, source) {
    var P = state.prof;
    source = source === 'wos' && P.completion.wos ? 'wos' : 'all';
    P.source = source;
    c = P.completion[source];
    var total = P.completionTile;
    if (total) { total.textContent = c.done + ' / ' + c.of; }
    var sources = $('compsource');
    sources.textContent = '';
    sources.hidden = !P.completion.wos;
    if (P.completion.wos) {
      [['wos', 'WOS'], ['all', 'Everything']].forEach(function (s) {
        sources.appendChild(tabButton(s[1], '', s[0] === source, function () {
          if (s[0] === source) { return; }
          renderComp(handle, c, mode, null, s[0]);
          compHash(handle, mode);
        }));
      });
    }
    var comp = $('pcomp'), seg = $('compmode'), shown = mode ? c.modes[mode] : c;
    comp.textContent = '';
    seg.textContent = '';
    seg.hidden = !c.modes;
    if (c.modes) {
      COMP_MODES.forEach(function (m) {
        var t = m[0] ? c.modes[m[0]] : c;
        seg.appendChild(tabButton(m[1], t.done + ' / ' + t.of, m[0] === mode, function () {
          if (m[0] === mode) { return; }
          compHash(handle, m[0]);
          renderComp(handle, c, m[0], null, source);
        }));
      });
    }
    shown.tiers.forEach(function (t) {
      var row = el('button', 'crow cbtn');
      row.type = 'button';
      row.setAttribute('aria-expanded', 'false');
      var lbl = el('span', 'ck', 'Tier ' + t.tier);
      lbl.title = 'Momentum difficulty tier ' + t.tier + ': show the maps';
      row.appendChild(lbl);
      row.appendChild(bar(t.done, t.of));
      row.appendChild(el('span', 'cv', t.done + ' / ' + t.of));
      comp.appendChild(row);
      var box = el('div', 'cmaps');
      box.hidden = true;
      comp.appendChild(box);
      row.addEventListener('click', function () { toggleTier(handle, t.tier, row, box, mode); });
      if (open === String(t.tier)) { window.setTimeout(function () { row.click(); }, 0); }
    });
    if (shown.untiered) {
      var note = el('button', 'crow crow-dim cbtn');
      note.type = 'button';
      note.setAttribute('aria-expanded', 'false');
      note.appendChild(el('span', 'ck', 'Unrated'));
      note.appendChild(el('span', 'cfree',
        shown.untiered + ' maps carry no difficulty tier'));
      comp.appendChild(note);
      var ubox = el('div', 'cmaps');
      ubox.hidden = true;
      comp.appendChild(ubox);
      note.addEventListener('click', function () { toggleTier(handle, null, note, ubox, mode); });
      if (open === 'u') { window.setTimeout(function () { note.click(); }, 0); }
    }
    if (!shown.of) { comp.appendChild(el('p', 'cwait', 'No ' + mode + ' maps on this site')); }
  }

  // WHICH MAPS, per difficulty tier: finished (in which game, with the time)
  // and not yet.  One request for the whole list (of the kind on show), the
  // first time a tier is opened, kept for the profile on screen.
  function tierMaps(handle, mode) {
    var P = state.prof;
    var key = P.source + ':' + mode;
    if (!P.maps[key]) {
      P.maps[key] = get('api/player/' + encodeURIComponent(handle) + '/maps?completion_source=' + P.source +
        (mode ? '&mode=' + mode : ''));
    }
    return P.maps[key];
  }

  function mapList(title, maps, done) {
    var wrap = el('div', 'cgroup');
    wrap.appendChild(el('h4', 'cgh', title + ' ' + maps.length));
    var ul = el('ul', 'cml');
    maps.forEach(function (m) {
      var li = el('li', done ? 'cm done' : (m.have ? 'cm' : 'cm away'));
      li.appendChild(link('plink', hashFor(m.map, 0, 0, m.s || 'clean', m.tr) + playerContext(), m.map));
      if (done) {
        li.appendChild(el('span', 'ct', fmt(m.ms)));
        (m.games || []).forEach(function (g) {
          var c = srcChip(g);
          if (c) { li.appendChild(c); }
        });
      } else if (!m.have) {
        li.title = 'Not installed on the World of Surf servers';
      }
      ul.appendChild(li);
    });
    wrap.appendChild(ul);
    return wrap;
  }

  function toggleTier(handle, tier, row, box, mode) {
    var open = box.hidden;
    box.hidden = !open;
    row.setAttribute('aria-expanded', open ? 'true' : 'false');
    compHash(handle, mode, open ? tier : undefined);
    if (!open || box.firstChild) { return; }
    box.appendChild(el('p', 'cwait', 'Loading…'));
    var P = state.prof, source = P.source;
    tierMaps(handle, mode).then(function (body) {
      if (state.prof !== P || P.source !== source) { return; }
      var g = tier === null ? body.unrated
        : (body.tiers || []).filter(function (t) { return t.tier === tier; })[0];
      box.textContent = '';
      if (!g) { box.appendChild(el('p', 'cwait', 'No maps in this tier')); return; }
      // Finished is "has a game", as surfd counts it, not "has a time above 0".
      var done = g.maps.filter(function (m) { return !!m.tr; });
      var left = g.maps.filter(function (m) { return !m.tr; });
      box.appendChild(mapList('Finished', done, true));
      box.appendChild(mapList('Not yet', left, false));
    }, function (e) {
      if (state.prof !== P) { return; }
      P.maps[source + ':' + mode] = null;
      box.textContent = '';
      box.appendChild(el('p', 'cwait', e.message));
    });
  }

  // surfd sorts main tracks first, then bonuses, then stages (best first within
  // each), so a heading goes in wherever the group changes.
  var GROUPS = ['Main', 'Bonuses', 'Stages'];
  function groupOf(r) { return r.leg > 0 ? 2 : (r.track > 0 ? 1 : 0); }

  // The whole table from ONE response, headings included.  "Show more" re-asks
  // for every row shown plus a page: surfd recomputes the order per request, so
  // appending the next offset could skip or repeat rows when a board changed.
  function profileRows(body, asked) {
    var P = state.prof, tbody = $('prows'), rows = body.rows || [], group = -1;
    tbody.textContent = '';
    rows.forEach(function (r) {
      var g = groupOf(r);
      if (g !== group) {
        if (group !== -1 || g !== 0) {
          var hr = el('tr', 'grp');
          var hc = el('td', null, GROUPS[g]);
          hc.colSpan = 6;
          hr.appendChild(hc);
          tbody.appendChild(hr);
        }
        group = g;
      }
      var multi = P.multi;
      var tr = el('tr', r.tr !== 'ranked' ? 'foreign' : '');
      var pos = el('td', 'num');
      pos.appendChild(el('span', r.r === 1 ? 'gold' : null, '#' + r.r));
      pos.appendChild(el('span', 'of', ' / ' + r.of));
      tr.appendChild(pos);
      var mp = el('td', 'name');
      mp.appendChild(link('plink', hashFor(r.disp, r.track, r.leg, r.style, r.tr) + playerContext() + '&around=1', r.disp));
      // Only when the profile actually spans sources: a chip on every row of a
      // single-source profile is noise that says the same thing 100 times.
      if (multi) {
        var ch = srcChip(r.tr);
        if (ch) { mp.appendChild(ch); }
      }
      if (r.style && r.style !== 'clean') { mp.appendChild(el('span', 'of', ' ' + styleName(r.style))); }
      tr.appendChild(mp);
      tr.appendChild(el('td', 'leg', legName(r.track, r.leg)));
      tr.appendChild(el('td', 'num', fmt(r.ms)));
      tr.appendChild(el('td', 'date', day(r.when)));
      var act = el('td', 'act');
      if (r.rep) {
        act.appendChild(link('watch', '#r=' + r.rep, 'Watch'));
        act.appendChild(link('watch', 'watch.html#r=' + r.rep, '3D'));
      }
      var ob = boardUrl(r.tr, r.map);
      if (ob) {
        var o = outLink(ob, r.tr === 'ksf' ? 'KSF ↗' : 'MOM ↗');
        o.className = 'watch dim';
        o.title = r.tr === 'ksf' ? 'This map on ksf.surf' : 'This map on Momentum Mod';
        act.appendChild(o);
      }
      tr.appendChild(act);
      tbody.appendChild(tr);
    });
    P.shown = rows.length;
    P.total = n0(body.total);
    $('ptable').hidden = rows.length === 0;
    // Fewer rows than asked is the end, including a limit surfd capped.
    $('pmore').hidden = P.shown >= P.total || rows.length < asked;
  }

  function moreProfile() {
    var P = state.prof, b = $('pmore');
    if (!P) { return; }
    b.disabled = true;
    var seq = state.seq, want = P.shown + P.page;
    get('api/player/' + encodeURIComponent(P.handle) + '?offset=0&limit=' + want).then(function (body) {
      b.disabled = false;
      if (seq !== state.seq || state.prof !== P) { return; }
      profileRows(body, want);
    }, function (e) {
      b.disabled = false;
      if (seq === state.seq && state.prof === P) { showError(e.message); }
    });
  }

  function showProfile(handle) {
    showOnly('player');
    progressNav('', savedViewer ? savedViewer.who : '');
    mapBack('', []);
    state.prof = null;
    $('ptitle').textContent = 'Loading…';
    $('pstats').textContent = $('psub').textContent = $('prows').textContent = '';
    $('compwrap').hidden = $('compnote').hidden = $('ptable').hidden = $('pmore').hidden = true;
    $('courseprofile').hidden = $('near').hidden = $('browsemaps').hidden = true;
    $('coursebars').textContent = $('nearrows').textContent = '';
    var seq = ++state.seq;
    get('api/player/' + encodeURIComponent(handle)).then(function (body) {
      if (seq !== state.seq) { return; }
      showError('');
      renderProfile(body);
      if (body.who === handle && /^[0-9a-f]{12}$/.test(handle)) {
        $('courseprofile').hidden = false;
        $('profilenote').textContent = 'Loading course progress…';
        courses(handle, seq, function (data) { renderCourses(handle, data); });
      }
    }, function (e) {
      if (seq !== state.seq) { return; }
      $('ptitle').textContent = '';
      showError(e.message === 'Not found' ? 'No such player' : e.message);
    });
  }

  // ---- Story and Events ---------------------------------------------------
  var medals = ['', 'Bronze', 'Silver', 'Gold', 'Platinum'];
  function count(n) { return Number.isSafeInteger(n) && n >= 0; }
  function validLadder(b, mode, who) {
    function person(p) {
      return p && typeof p.who === 'string' && handlePattern.test(p.who) && typeof p.name === 'string' &&
        count(p.trophies) && count(p.opened) && p.opened > 0 && p.opened <= b.chapters.length;
    }
    if (!b || b.v !== 1 || b.list !== mode || b.requested_player !== who || !count(b.now) ||
        !count(b.at) || typeof b.pending !== 'boolean' || !/^[0-9a-f]{12}$/.test(b.rev) ||
        !Array.isArray(b.chapters) || !b.chapters.length || b.chapters.length > 40 ||
        !b.chapters.every(function (c) { return c && typeof c.title === 'string' && count(c.bar); }) ||
        !Array.isArray(b.leaders) || !count(b.total) || b.leaders.length !== Math.min(100, b.total) ||
        !b.leaders.every(person) || !Array.isArray(b.levels) || b.levels.length > 200) { return false; }
    var p = b.player, last = 0, totals = [0, 0, 0, 0], points = 0;
    if (p !== null && (!who || !person(p) || p.who !== who || !Array.isArray(p.medals) || p.medals.length !== 4 ||
        (p.rank === null) !== (p.trophies === 0) ||
        !(p.rank === null || (count(p.rank) && p.rank > 0 && p.rank <= b.total)))) { return false; }
    return b.levels.every(function (lv) {
      if (!lv || !count(lv.number) || lv.number <= last || !count(lv.chapter) || lv.chapter < 1 ||
          lv.chapter > b.chapters.length || typeof lv.map !== 'string' || !count(lv.track) ||
          typeof lv.timed !== 'boolean' || typeof lv.mode !== 'string' ||
          !(lv.window === null || (Array.isArray(lv.window) && lv.window.length === 2 &&
            lv.window.every(count) && lv.window[0] < lv.window[1])) ||
          !Array.isArray(lv.goals) || !lv.goals.every(function (g) {
            return g && count(g.points) && g.points >= 1 && g.points <= 4 && typeof g.text === 'string' && typeof g.live === 'boolean';
          })) { return false; }
      last = lv.number;
      if (p) {
        if (!count(lv.earned) || lv.earned > 4 || typeof lv.finished !== 'boolean') { return false; }
        if (lv.earned) { totals[lv.earned - 1]++; points += lv.earned; }
      }
      return true;
    }) && (!p || (points === p.trophies && totals.every(function (n, i) { return n === p.medals[i]; })));
  }

  function levelState(lv, now) {
    if (!lv.map) { return 'Coming soon'; }
    if (lv.window && now < lv.window[0]) { return 'Opens ' + day(lv.window[0]); }
    if (lv.window && now >= lv.window[1]) { return 'Ended ' + day(lv.window[1] - 1); }
    if (!lv.timed) { return 'Untimed'; }
    return '';
  }

  function finishes(rows, now) {
    var active = rows.filter(function (lv) { return lv.finished || !levelState(lv, now); });
    return active.length ? active.filter(function (lv) { return lv.finished; }).length + ' / ' + active.length + ' finished' : '';
  }

  function levelRow(lv, data) {
    var row = el('li', 'level-row'), p = data.player, status = levelState(lv, data.now);
    var info = el('div', 'level-info');
    row.appendChild(el('span', 'level-number', String(lv.number).padStart(2, '0')));
    if (!lv.map) { row.appendChild(el('span', 'soon', status)); return row; }
    var pic = el('img', 'level-shot');
    pic.alt = ''; pic.loading = 'lazy'; pic.decoding = 'async';
    pic.addEventListener('error', function () { pic.hidden = true; });
    pic.src = 'shot/' + encodeURIComponent(lv.map);
    row.appendChild(pic);
    var board = hashFor(lv.map, lv.track, 0, 'clean') + '&from=' + data.list + (p ? '&viewer=' + p.who : '');
    var title = el('div', 'level-title');
    title.appendChild(link('plink', board, lv.map));
    if (lv.track) { title.appendChild(el('span', '', 'Bonus ' + lv.track)); }
    if (lv.mode) { title.appendChild(el('span', '', lv.mode)); }
    if (!status && lv.window) { status = 'Through ' + day(lv.window[1] - 1) + ' UTC'; }
    if (status) { title.appendChild(el('span', '', status)); }
    info.appendChild(title);
    var goals = el('div', 'goals');
    lv.goals.forEach(function (g) {
      var goal = el('span', 'goal medal-' + g.points);
      goal.appendChild(el('b', '', medals[g.points] + ' '));
      goal.appendChild(document.createTextNode(g.live ? g.text : 'Coming soon'));
      goals.appendChild(goal);
    });
    if (!lv.goals.length) { goals.textContent = 'No medals offered'; }
    info.appendChild(goals);
    row.appendChild(info);
    if (p) {
      var result = el('div', 'level-result');
      if (lv.earned) { result.appendChild(el('b', 'medal-' + lv.earned, medals[lv.earned])); }
      if (lv.finished) { result.appendChild(el('span', 'finished', '✓ Finished')); }
      else if (!levelState(lv, data.now)) { result.appendChild(el('span', '', 'No finish')); }
      row.appendChild(result);
    }
    return row;
  }

  function chapterList(data, filter) {
    var box = $('chapters'), p = data.player, expanded = false;
    box.textContent = '';
    data.chapters.forEach(function (ch, j) {
      var rows = data.levels.filter(function (lv) { return lv.chapter === j + 1; });
      var visible = rows.filter(function (lv) {
        if (filter === 'Finished') { return lv.finished; }
        if (filter === 'Unfinished') { return !lv.finished && !levelState(lv, data.now); }
        if (filter === 'No medal') { return !lv.earned && !levelState(lv, data.now) && lv.goals.some(function (g) { return g.live; }); }
        return true;
      });
      if (!visible.length) { return; }
      var panel = el('details', 'chapter'), head = el('summary'), num = j + 1;
      panel.id = 'ladder-ch-' + num;
      var title = ch.title && ch.title !== 'Chapter ' + num ? ' · ' + ch.title : '';
      head.appendChild(el('strong', '', 'Chapter ' + num + title));
      if (p) {
        var tally = finishes(rows, data.now);
        if (tally) { head.appendChild(el('span', '', tally)); }
      }
      var gate = ch.bar + ' trophies';
      if (p && num <= p.opened) { gate = 'Unlocked'; }
      else if (p) { gate = 'Locked · ' + gate; }
      else if (!j) { gate = 'Open to all'; }
      head.appendChild(el('span', 'gate' + (p && num <= p.opened ? ' finished' : ''), gate));
      panel.appendChild(head);
      // Build images only when their chapter is actually explored.
      var loaded = false;
      function populate() {
        if (loaded || !panel.open) { return; }
        loaded = true;
        var list = el('ul');
        visible.forEach(function (lv) { list.appendChild(levelRow(lv, data)); });
        panel.appendChild(list);
      }
      panel.addEventListener('toggle', populate);
      if (!expanded && (filter !== 'All' || !p || num === p.opened)) {
        panel.open = expanded = true;
        populate();
      }
      box.appendChild(panel);
    });
    if (!box.children.length) { box.appendChild(el('p', 'summary', 'No levels match this filter.')); }
  }

  function renderLadder(data) {
    var p = data.player, mode = data.list, title = cap(mode);
    var hero = $('ladder-summary'), controls = $('ladder-filters'), leaders = $('leaders');
    hero.textContent = controls.textContent = leaders.textContent = '';
    var note = $('ladder-status');
    note.textContent = '';
    if (data.pending) {
      note.appendChild(el('span', '', 'Results as of ' + new Date(data.at * 1000).toLocaleString() + ' · update pending. '));
      note.appendChild(boardButton('Refresh', route, 'button'));
    }
    if (!p && data.requested_player) { note.appendChild(el('p', '', 'Player unavailable. Showing the public ladder.')); }
    if (p) {
      state.selectedPlayer = { who: p.who, name: plain(p.name) };
      progressNav(mode, p.who, plain(p.name));
    }
    hero.appendChild(el('small', 'eyebrow', title + ' / ' + (p ? 'Player progress' : 'Chapter guide')));
    if (p) {
      var name = el('h2', '', plain(p.name) + (p.rank ? ' · #' + p.rank : ''));
      var tally = finishes(data.levels, data.now);
      if (tally) { name.appendChild(el('small', 'finish-count', tally)); }
      hero.appendChild(name);
      var stats = el('div', 'medal-counts');
      stats.appendChild(el('strong', '', p.trophies + (p.trophies === 1 ? ' trophy' : ' trophies')));
      p.medals.forEach(function (n, i) { stats.appendChild(el('span', 'medal-' + (i + 1), n + ' ' + medals[i + 1])); });
      hero.appendChild(stats);
      var next = data.chapters[p.opened];
      if (next && next.bar > p.trophies) {
        hero.appendChild(bar(p.trophies, next.bar));
        var remaining = next.bar - p.trophies;
        hero.appendChild(el('p', '', remaining + ' more ' + (remaining === 1 ? 'trophy' : 'trophies') + ' to open chapter ' + (p.opened + 1) + ' · ' + p.trophies + ' / ' + next.bar));
      } else if (!next) { hero.appendChild(el('p', '', 'All ' + data.chapters.length + ' chapters unlocked')); }
      else { hero.appendChild(el('p', '', 'Next chapter has no trophy requirement.')); }
      if (data.levels.some(function (lv) { return lv.chapter === p.opened; })) {
        hero.appendChild(boardButton('Jump to chapter ' + p.opened + ' ↓', function () {
          controls.firstChild.click();
          var chapter = $('ladder-ch-' + p.opened);
          chapter.firstChild.focus();
          chapter.scrollIntoView({block: 'start'});
        }, 'button'));
      }
      ['All', 'Finished', 'Unfinished', 'No medal'].forEach(function (label) {
        controls.appendChild(tabButton(label, null, label === 'All', function () {
          Array.prototype.forEach.call(controls.children, function (b) { b.setAttribute('aria-pressed', b.textContent === label ? 'true' : 'false'); });
          chapterList(data, label);
        }));
      });
    } else {
      hero.appendChild(el('h2', '', mode === 'story' ? 'Explore the Story' : 'Explore Events'));
      hero.appendChild(el('p', '', 'Each level’s best medal earns 1–4 trophies. Open a chapter to see its maps and goals.'));
      hero.appendChild(link('button', '#who=&pick=' + mode, 'Find your progress →'));
    }
    $('leader-panel').open = !window.matchMedia || !window.matchMedia('(max-width: 880px)').matches;
    $('leader-count').textContent = (data.total > data.leaders.length ? 'Top ' + data.leaders.length + ' of ' : '') + data.total +
      ' public ' + (data.total === 1 ? 'player' : 'players') + ' · Select a name to explore';
    data.leaders.forEach(function (runner, index) {
      var li = el('li'), a = link('', ladderHash(mode, runner.who));
      if (p && runner.who === p.who) { a.setAttribute('aria-current', 'true'); }
      a.appendChild(el('span', '', '#' + (index + 1)));
      a.appendChild(el('b', '', plain(runner.name)));
      a.appendChild(el('small', '', 'Ch. ' + runner.opened));
      var score = el('strong', '', runner.trophies);
      score.title = runner.trophies + ' trophies';
      a.appendChild(score);
      li.appendChild(a);
      leaders.appendChild(li);
    });
    chapterList(data, 'All');
    $('journey').hidden = false;
  }

  function showLadder(h) {
    var mode = h.ladder, seq = state.seq;
    var who = handlePattern.test(h.viewer) ? h.viewer : savedViewer ? savedViewer.who : '';
    showOnly('ladder');
    if (window.scrollTo) { window.scrollTo(0, 0); }
    progressNav(mode, who);
    document.title = cap(mode) + ' · World of Surf';
    $('journey').hidden = true;
    $('ladder-status').textContent = 'Loading ' + cap(mode) + '…';
    get('api/story?list=' + mode + (who ? '&player=' + who : '')).then(function (body) {
      if (seq !== state.seq) { return; }
      if (!validLadder(body, mode, who)) { throw new Error('Invalid ladder'); }
      renderLadder(body);
    }).catch(function () {
      if (seq !== state.seq) { return; }
      $('ladder-status').textContent = cap(mode) + ' progress is unavailable. ';
      $('ladder-status').appendChild(boardButton('Retry', route, 'button'));
    });
  }

  // ---- routing -----------------------------------------------------------
  function route() {
    var h = readHash();
    state.view = null;
    var back = state.returnTo && state.returnTo.destination === location.hash ? state.returnTo.hash : '';
    state.returnTo = null;
    showError('');
    // A profile belongs to Players; its course catalogue belongs to Maps.
    navTab((h.p || h.who !== undefined) ? 'people' : 'board');
    if (h.r) {
      $('runback').href = back || '#';
      $('runback').textContent = back ? '← Back to board' : '← All maps';
      showRun(h.r, h.at);
      return;
    }
    if (h.p) {
      $('playersback').textContent = back ? '← Back to board' : '← Players';
      $('playersback').href = back || peopleHash(h.who || '', peopleSource(h.source));
      showProfile(h.p);
      return;
    }
    if (h.who !== undefined) { showPeople(h.who, peopleSource(h.source), pickMode(h)); return; }
    if (h.m) { showMap(h); return; }
    state.seq++;
    if (h.ladder === 'story' || h.ladder === 'events') { showLadder(h); return; }
    showList(h);
  }

  function sortState() {
    var archive = $('archive').checked;
    if (!archive && (state.sort === 'times' || state.sort === 'demos')) { state.sort = 'active'; descending = true; }
    Array.prototype.forEach.call(document.querySelectorAll('.chip[data-sort]'), function (c) {
      var sort = c.getAttribute('data-sort');
      c.hidden = !archive && (sort === 'times' || sort === 'demos');
      c.setAttribute('aria-pressed', sort === state.sort && !((sort === 'tier' || sort === 'az') && descending) ? 'true' : 'false');
    });
    Array.prototype.forEach.call($('maphead').children, function (th, i) {
      if (columns[i][0] === state.sort) { th.setAttribute('aria-sort', descending ? 'descending' : 'ascending'); }
      else { th.removeAttribute('aria-sort'); }
    });
  }

  function updateFilters() {
    filterState();
    if (progress && history.replaceState) { history.replaceState(null, '', progressHash(progress, filters)); }
    renderList();
  }

  function selectCourse(i) {
    var v = state.view, p = v.pairs[i];
    if (p) { go(v, p.track, p.leg, v.style, v.tier); }
  }

  function boardControls() {
    $('mapretry').addEventListener('click', function () { showMap(readHash(), true); });
    $('legs').addEventListener('change', function () { selectCourse(Number(this.value)); });
    $('prevleg').addEventListener('click', function () { selectCourse(state.view.course - 1); });
    $('nextleg').addEventListener('click', function () { selectCourse(state.view.course + 1); });
    $('top').addEventListener('click', function () {
      var v = state.view;
      if (location.hash !== v.base + v.context) { location.hash = v.base + v.context; return; }
      $('boardname').value = '';
      if (window.scrollTo) { window.scrollTo(0, 0); }
    });
    $('around').addEventListener('click', function () {
      var v = state.view;
      if (v.around && !v.friends) { revealTarget(v); }
      else { location.hash = v.base + v.context + '&around=1'; }
    });
    $('previous').addEventListener('click', function () {
      var v = state.view;
      location.hash = windowHash(v, Math.max(0, v.offset - v.page), v.name);
    });
    $('next').addEventListener('click', function () {
      var v = state.view;
      location.hash = windowHash(v, v.offset + v.rows.length, v.name);
    });
    $('jump').addEventListener('submit', function (e) {
      e.preventDefault();
      var v = state.view, rank = Number($('rank').value);
      if (!Number.isInteger(rank) || rank < 1 || rank > v.count) { return; }
      if (v.focus === rank && !v.name && !v.friends && !v.around) { revealTarget(v); return; }
      location.hash = v.base + v.context + '&offset=' + (rank - 1) + '&focus=' + rank;
    });
    $('boardsearch').addEventListener('submit', function (e) {
      e.preventDefault();
      var v = state.view, name = $('boardname').value.trim();
      location.hash = v.base + v.context + (name ? '&name=' + encodeURIComponent(name) : '');
    });
    $('ref').addEventListener('change', function () {
      var v = state.view;
      v.ref = $('ref').value;
      drawResults(v);
    });
    $('friends').addEventListener('click', function () {
      var v = state.view;
      v.friends = !v.friends;
      history.replaceState(null, '', currentWindow(v));
      drawResults(v);
    });
  }

  var tsearch = 0;

  document.addEventListener('DOMContentLoaded', function () {
    readPick();
    $('q').addEventListener('input', renderList);
    $('mapsmore').addEventListener('click', function () {
      var shown = $('maps').children.length;
      mapLimit += MAP_PAGE;
      renderList(true);
      var next = $('maps').children[shown];
      if (next) {
        var focus = next.querySelector('a');
        if (!focus) { next.tabIndex = -1; focus = next; }
        focus.focus();
      }
    });
    $('runretry').addEventListener('click', route);
    $('maptype').addEventListener('change', renderList);
    ['mapreset', 'clearfilters'].forEach(function (id) {
      $(id).addEventListener('click', function () { resetFilters(); updateFilters(); });
    });
    Array.prototype.forEach.call($('coursefilters').children, function (b) {
      var key = b.getAttribute('data-left');
      b.addEventListener('click', function () {
        if (filters.includes(key)) { filters = filters.filter(function (k) { return k !== key; }); }
        else { filters.push(key); }
        updateFilters();
      });
    });
    columns.forEach(function (col) {
      var th = el('th', col[0]), b = el('button', 'text-btn', col[1]);
      b.type = 'button';
      b.title = col[2] || 'Sort by ' + col[1];
      b.addEventListener('click', function () {
        descending = state.sort === col[0] ? !descending : col[0] === 'finishers';
        state.sort = col[0];
        sortState(); renderList();
      });
      th.appendChild(b);
      $('maphead').appendChild(th);
    });
    Array.prototype.forEach.call(document.querySelectorAll('.chip[data-sort]'), function (c) {
      c.addEventListener('click', function () {
        state.sort = c.getAttribute('data-sort');
        descending = state.sort !== 'az' && state.sort !== 'tier';
        sortState(); renderList();
      });
    });
    $('archive').addEventListener('change', function () { sortState(); renderList(); });
    sortState();
    boardControls();
    $('more').addEventListener('click', more);
    $('pmore').addEventListener('click', moreProfile);
    watchMore();
    $('pq').addEventListener('input', function () {
      var v = $('pq').value.trim();
      window.clearTimeout(tsearch);
      tsearch = window.setTimeout(function () {
        var h = readHash();
        if (h.who !== undefined && !h.p) {
          location.hash = pickerHash(v, peopleSource(h.source), h);
        }
      }, 220);
    });
    window.addEventListener('hashchange', route);
    route();
  });
})();
