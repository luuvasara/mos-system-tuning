import config from '../plugin.config.js';

// The one call the page makes: MOS's own API with the signed-in admin's token.
export async function run(...args) {
  const res = await fetch('/api/v1/mos/plugins/query', {
    method: 'POST',
    headers: { Authorization: `Bearer ${localStorage.getItem('authToken')}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ command: `mos-${config.name}`, args, timeout: 30, parse_json: true }),
  });
  const answer = await res.json();
  if (!res.ok) throw new Error(answer.error || res.statusText);
  if (answer.timed_out) throw new Error('No answer within 30 seconds.');
  if (answer.success && answer.output && typeof answer.output === 'object') return answer.output;
  throw new Error(String(answer.output || 'The program gave no answer.').trim().slice(0, 500));
}
