import test from 'node:test';
import assert from 'node:assert/strict';
import { KNOWN, changes, facts, rows } from '../src/kernel.js';

const row = (key, o = {}) => ({ key, present: true, now: '60', saved: null, before: '60', ...o });

test('every listed value has its reason and a source', () => {
  for (const k of KNOWN) {
    assert.ok(k.why && k.source && k.url.startsWith('https://'), k.key);
  }
});

test('rows: the listed ones first, the owner\'s own after', () => {
  const list = rows({ values: [row('a.b', { saved: '1' }), row('vm.swappiness')] });
  assert.deepEqual(list.map((r) => r.key), ['vm.swappiness', 'a.b']);
});

test("MOS's value stands beside each, and the present one when it differs", () => {
  assert.equal(facts(row('vm.swappiness')), "vm.swappiness. MOS's value: 60.");
  assert.equal(facts(row('vm.swappiness', { now: '10', saved: '10' })), "vm.swappiness. MOS's value: 60. Now: 10.");
  assert.match(facts(row('vm.swappiness', { before: null, saved: '60' })), /not known/);
  assert.match(facts(row('vm.gone', { present: false })), /not on this machine/);
});

test('save: only what changed; an emptied field is left as is', () => {
  const list = [row('a.a'), row('b.b', { saved: '5' }), row('c.c', { saved: '5' }), row('d.d', { saved: '5' })];
  assert.deepEqual(changes(list, {}), []);
  assert.deepEqual(changes(list, { 'a.a': ' 10 ', 'b.b': '', 'c.c': '5' }), [['set', 'a.a', '10'], ['unset', 'b.b']]);
});
