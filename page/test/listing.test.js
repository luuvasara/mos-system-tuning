import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const read = (file) => fs.readFileSync(new URL(`../../${file}`, import.meta.url), 'utf8');

test('homepage, support and author are written once, in the listing', () => {
  const listing = JSON.parse(read('plugins/system-tuning.json'));
  for (const key of ['homepage', 'support', 'author']) assert.ok(listing[key], key);
  assert.doesNotMatch(read('page/plugin.config.js'), /^\s*(homepage|author|support|donate):/m);
  assert.ok(read('page/vite.config.js').includes('plugins/${config.name}.json'));
});
