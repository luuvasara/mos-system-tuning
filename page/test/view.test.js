import test from 'node:test';
import assert from 'node:assert/strict';
import { GIB, foreign, highest, hitRate, lowest, origin, problem, size, suggestion, toBytes, unapplied } from '../src/view.js';

const s = { zfs: 'loaded', min: GIB + 1, max: 30 * GIB, total: 32 * GIB, param: 0, saved: 0, other: null, suggested: 5 * GIB, pool_bytes: 2560 * GIB };

test('sizes and hit rate', () => {
  assert.equal(size(5 * GIB), '5.0 GiB');
  assert.equal(size(64 * 1024 ** 2), '64 MiB');
  assert.equal(hitRate({ hits: 900, misses: 100 }), '90.0 %');
  assert.equal(hitRate({ hits: 0, misses: 0 }), 'no reads yet');
});

test('the ends of the field are accepted, just outside is refused', () => {
  assert.equal(lowest(s), 1.1);
  assert.equal(highest(s), 30);
  assert.equal(problem('1.1', s), '');
  assert.equal(problem(30, s), '');
  assert.match(problem('1', s), /At least 1.1 GiB/);
  assert.match(problem('30.1', s), /At most 30 GiB/);
  assert.match(problem('', s), /Type a number/);
  assert.match(problem('abc', s), /Type a number/);
  assert.match(problem(1, { ...s, max: GIB / 2 }), /too little memory/);
  assert.equal(toBytes('8'), 8589934592);
});

test('where the limit comes from', () => {
  assert.equal(origin(s), 'ZFS decides.');
  assert.equal(origin({ ...s, param: 8, saved: 8 }), 'Set on this page.');
  assert.equal(origin({ ...s, param: 6, other: { file: '/x.conf', value: 6 } }), 'Set by your file /x.conf.');
  assert.equal(origin({ ...s, param: 6, saved: 8 }), 'Set outside this page, ex. by a command or a script.');
  assert.equal(foreign({ ...s, param: 6, saved: 8 }), true);
  assert.equal(foreign({ ...s, param: 8, saved: 8 }), false);
  assert.equal(foreign(s), false);
});

test('the suggestion says how it was worked out', () => {
  assert.match(suggestion(s), /^5 GiB: .*2\.5 TiB/);
  assert.match(suggestion({ ...s, suggested: 0 }), /No suggestion/);
});

test('a saved limit ZFS does not have can be applied again', () => {
  assert.equal(unapplied({ ...s, saved: 8 * GIB, c_max: 30 * GIB }), true);
  assert.equal(unapplied({ ...s, saved: 8 * GIB, c_max: 8 * GIB }), false);
  assert.equal(unapplied({ ...s, c_max: 30 * GIB }), false);
  assert.equal(unapplied({ ...s, zfs: 'no-module', saved: 8 * GIB, c_max: 0 }), false);
});

test('zpool not answering is not "no pool"', () => {
  assert.match(suggestion({ ...s, suggested: 0, pool_bytes: -1 }), /zpool did not answer/);
});
