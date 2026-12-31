// node --test tools/test_celebrations.js — no network/clock or browser dependency.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const { runInNewContext } = require('node:vm');
const script = readFileSync(join(__dirname, '../src/release/site/site.js'), 'utf8');

function render(version, utc, reduce = false, landing = true) {
  const created = [];
  const parent = { insertBefore: (node, before) => { assert.equal(before, brand); } };
  const brand = { parentNode: parent, querySelector: s => s === '.beta' ? { title: version + ' · 18 December' } : null };
  const wrap = {};
  const hero = {
    querySelector: s => ({ '.hero-brand': brand, '.wrap': wrap })[s],
    insertBefore: (node, before) => { assert.equal(before, wrap); }
  };
  const document = {
    getElementById: () => null, querySelectorAll: () => [],
    querySelector: s => landing && s === '.landing .hero' ? hero : null,
    createElement: tag => {
      const node = {
        tag, style: { setProperty() {} }, children: [],
        setAttribute(k, v) { this[k] = v; }, appendChild(n) { this.children.push(n); }
      };
      created.push(node);
      return node;
    }
  };
  const matchMedia = () => ({ matches: reduce });
  runInNewContext(script, { document, matchMedia, window: { matchMedia }, Date: class extends Date { constructor() { super(utc); } } });
  const find = cls => created.filter(n => n.className === cls);
  const fireworks = find('salute');
  for (const layer of fireworks.concat(find('flurries'))) { assert.equal(layer['aria-hidden'], 'true'); }
  return {
    title: find('milestone').map(n => n.textContent).join(''),
    sparks: fireworks.map(n => n.children.length),
    flakes: find('flurries').reduce((n, layer) => n + layer.children.length, 0)
  };
}

test('count milestones and version rollovers, not the whole minor series', () => {
  for (const v of ['0.1.100', '0.1.200', '1.4.300']) {
    assert.deepEqual(render(v, '2026-10-12'), { title: 'Another 100 updates!', sparks: [12, 12], flakes: 0 });
  }
  for (const v of ['0.2.0', '1.0.0', '1.1.0']) { assert.equal(render(v, '2026-10-12').title, 'Major Release!'); }
  for (const v of ['0.0.0', '0.1.99', '0.1.101', '0.1.100-dev', 'dev']) {
    assert.deepEqual(render(v, '2026-10-12'), { title: '', sparks: [], flakes: 0 });
  }
});

test('the visual window ends before the last day of the hat offer', () => {
  for (const when of ['2026-12-01T00:00:00Z', '2027-01-07T23:59:59Z', '2028-12-25T12:00:00Z']) {
    assert.equal(render('0.1.99', when).flakes, 42);
  }
  for (const when of ['2026-11-30T23:59:59Z', '2027-01-08T00:00:00Z']) { assert.equal(render('0.1.99', when).flakes, 0); }
});

test('no particles on reduced motion, no decoration off the landing page', () => {
  assert.deepEqual(render('0.1.100', '2026-12-25', true), { title: 'Another 100 updates!', sparks: [], flakes: 0 });
  assert.deepEqual(render('0.1.100', '2026-12-25', false, false), { title: '', sparks: [], flakes: 0 });
});
