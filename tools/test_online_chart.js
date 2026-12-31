// node --test tools/test_online_chart.js — drive the homepage without a network.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');
const script = readFileSync(join(__dirname, '../src/release/site/site.js'), 'utf8');

test('online chart keeps gaps, updates the count and hides stale data', async () => {
  const svg = { appendChild() {}, insertBefore(line) { this.path = line.d; } };
  const count = {}, peak = {};
  const online = { hidden: true, querySelector: s => ({ svg, strong: count, 'figcaption span': peak })[s] };
  const document = {
    getElementById: id => id === 'online' ? online : null,
    querySelectorAll: () => [], querySelector: () => null, addEventListener() {},
    createElementNS: () => ({ setAttribute(k, v) { this[k] = v; }, appendChild() {} })
  };
  let refresh, url, credentials;
  let body = { t: 90000, players: 2, interval: 300, samples: [[88500, 4], [88800, 0], [89700, 1]] };
  const fetch = async (path, options) => {
    url = path;
    credentials = options.credentials;
    return { ok: !!body, json: () => body };
  };
  runInNewContext(script, { window: { fetch, AbortController }, document, fetch, AbortController,
    setTimeout, clearTimeout, setInterval(fn, ms) { assert.equal(ms, 30000); refresh = fn; } });
  const flush = () => new Promise(resolve => setImmediate(resolve));
  await flush();
  assert.equal(url, 'board/api/online');
  assert.equal(credentials, 'omit');
  assert.equal(online.hidden, false);
  assert.equal(count.textContent, 2);
  assert.equal(peak.textContent, '24h sampled peak: 4');
  assert.deepEqual(svg.path.match(/[ML]/g), ['M', 'L', 'M', 'L']);
  body = { t: 90030, players: 0, interval: 300, samples: [] };
  refresh(); await flush();
  assert.equal(count.textContent, 0);
  assert.equal(svg.path, 'M576 76');
  body = null;
  refresh(); await flush();
  assert.equal(online.hidden, true);
});
