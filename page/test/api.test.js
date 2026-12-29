import test from 'node:test';
import assert from 'node:assert/strict';
import { run } from '../src/api.js';

globalThis.localStorage = { getItem: () => 'x' };

test('a refusal in plain text or HTML is told as one, not read as an answer', async () => {
  for (const [status, body] of [[429, 'Too many requests'], [502, '<html>Bad Gateway</html>'], [200, '<!doctype html>']]) {
    globalThis.fetch = async () => new Response(body, { status });
    await assert.rejects(run('zfs', 'status'), new RegExp(`MOS answered ${status} with something this page cannot read`));
  }
});

test('control: an answer is read', async () => {
  globalThis.fetch = async () => new Response(JSON.stringify({ success: true, output: { a: 1 } }), { status: 200 });
  assert.deepEqual(await run('zfs', 'status'), { a: 1 });
});
