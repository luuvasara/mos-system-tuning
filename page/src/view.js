// What the page says about the numbers. All sizes are bytes; 1 GiB = 1024³.
export const GIB = 1024 ** 3;

export function size(bytes) {
  if (bytes >= GIB) return `${(bytes / GIB).toFixed(1)} GiB`;
  return `${Math.round(bytes / 1024 ** 2)} MiB`;
}

// Reads answered from memory since ZFS was loaded.
export function hitRate({ hits, misses }) {
  if (!(hits + misses)) return 'no reads yet';
  return `${((100 * hits) / (hits + misses)).toFixed(1)} %`;
}

// The range of the field in GiB with one decimal, rounded inwards so that both ends are accepted.
export const lowest = (s) => Math.ceil((s.min / GIB) * 10) / 10;
export const highest = (s) => Math.floor((s.max / GIB) * 10) / 10;
export const inGib = (bytes) => Math.round((bytes / GIB) * 10) / 10;
export const toBytes = (gib) => Math.round(Number(gib) * GIB);

// Why the typed limit cannot be set, or "". The program holds it to the same rules.
export function problem(gib, s) {
  if (highest(s) < lowest(s)) return 'This machine has too little memory for a limit: 2 GiB must stay for everything else.';
  const v = Number(gib);
  if (String(gib).trim() === '' || !Number.isFinite(v)) return 'Type a number of GiB, ex. 8.';
  if (toBytes(v) < s.min) return `At least ${lowest(s)} GiB: ZFS ignores a limit at or below its minimum (${size(s.min - 1)} here).`;
  if (toBytes(v) > s.max) return `At most ${highest(s)} GiB: 2 GiB of the ${size(s.total)} must stay for everything else.`;
  return '';
}

export function suggestion(s) {
  if (s.pool_bytes < 0) return 'No suggestion: zpool did not answer, so the size of your pools is not known.';
  if (!s.suggested) return 'No suggestion: no ZFS pool is imported, so there is nothing to work it out from.';
  return `${inGib(s.suggested)} GiB: 2 GiB + 1 GiB for each started TiB in your pools (${(s.pool_bytes / 1024 ** 4).toFixed(1)} TiB, parity included), ` +
    'and never above half the memory. A rule of thumb from the Proxmox VE guide, not a measurement of your use.';
}

// Where the present limit comes from.
export function origin(s) {
  if (s.zfs !== 'loaded') return 'The ZFS driver is not loaded.';
  if (s.param === 0 && s.saved === 0) return 'ZFS decides.';
  if (s.param === 0) return 'ZFS has not been given the saved limit yet.';
  if (s.param === s.saved) return 'Set on this page.';
  if (s.other && s.param === s.other.value) return `Set by your file ${s.other.file}.`;
  return 'Set outside this page, ex. by a command or a script.';
}

// A saved limit that ZFS does not have: it can be applied again without changing anything.
export const unapplied = (s) => s.zfs === 'loaded' && !!s.saved && s.c_max !== s.saved;

// A value that is not ours is replaced only when the person says so.
export const foreign = (s) => s.zfs === 'loaded' && s.param !== 0 && s.param !== s.saved;
