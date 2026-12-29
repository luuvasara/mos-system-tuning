// The kernel values the page offers by name. Each says when to change it and where that comes from; a value without a
// source is not listed (any other can be added by its name).
const vm = 'https://docs.kernel.org/admin-guide/sysctl/vm.html';
const suse = 'https://documentation.suse.com/sles/15-SP6/html/SLES-all/cha-tuning-memory.html#cha-tuning-memory-vm-writeback';
const quic = 'https://github.com/quic-go/quic-go/wiki/UDP-Buffer-Sizes';

export const KNOWN = [
  {
    key: 'fs.inotify.max_user_watches', title: 'Watched files and folders',
    why: 'Raise it when a program that watches many folders, ex. Syncthing, logs that the inotify limit is reached; ex. 1048576. MOS already sets it far above the Linux default.',
    source: 'Syncthing FAQ', url: 'https://docs.syncthing.net/users/faq.html#inotify-limits',
  },
  {
    key: 'vm.max_map_count', title: 'Memory maps per program',
    why: 'Elasticsearch in Docker needs it high, ex. 1048576, or may not start. Otherwise leave it.',
    source: 'Elastic documentation', url: 'https://www.elastic.co/docs/deploy-manage/deploy/self-managed/vm-max-map-count',
  },
  {
    key: 'vm.overcommit_memory', title: 'Memory promises (overcommit)',
    why: 'Redis asks for 1: with 0 its saving in the background can fail when memory is short. 1 means the kernel never refuses a request for memory, so leave it unless a program asks.',
    source: 'Redis documentation', url: 'https://redis.io/docs/latest/operate/oss_and_stack/management/admin/',
  },
  {
    key: 'net.core.rmem_max', title: 'UDP receive buffer, bytes',
    why: 'Programs using the quic-go library (HTTP/3) warn when it is small; its authors suggest 7500000.',
    source: 'quic-go wiki', url: quic,
  },
  {
    key: 'net.core.wmem_max', title: 'UDP send buffer, bytes',
    why: 'The same for sending; suggested 7500000.',
    source: 'quic-go wiki', url: quic,
  },
  {
    key: 'vm.dirty_background_ratio', title: 'Start writing to disk, % of memory',
    why: 'Written data waits in memory; at this share the kernel starts writing it out. Lower, ex. 5, keeps less waiting; higher can speed up short bursts. Right as it is unless big copies stall.',
    source: 'SUSE tuning guide', url: suse,
  },
  {
    key: 'vm.dirty_ratio', title: 'Writers must wait, % of memory',
    why: 'At this share of unwritten data, programs that write are held until the disks catch up. Set it above the value before this one.',
    source: 'SUSE tuning guide', url: suse,
  },
  {
    key: 'vm.swappiness', title: 'Use of swap (0 to 200)',
    why: 'Swap is disk space or compressed memory used when memory is full. This is how cheap the kernel thinks swapping is against re-reading files: lower swaps less. Matters only with swap; with swap in memory (zram) values above 100 can make sense.',
    source: 'Linux kernel documentation', url: vm,
  },
];

export const known = (key) => KNOWN.find((k) => k.key === key);

// The rows: the listed ones in their order, then the owner's own.
export function rows(status) {
  const by = new Map((status?.values || []).map((v) => [v.key, v]));
  return [
    ...KNOWN.filter((k) => by.has(k.key)).map((k) => ({ ...k, ...by.get(k.key) })),
    ...(status?.values || []).filter((v) => !known(v.key)).map((v) => ({ title: v.key, why: 'A line of your own.', ...v })),
  ];
}

// What MOS has, and what the kernel has now when that is something else.
export function facts(row) {
  if (!row.present) return `${row.key}: not on this machine now.`;
  const mos = row.before ?? 'not known until the next restart';
  const now = row.now !== row.before ? ` Now: ${row.now}.` : '';
  return `${row.key}. MOS's value: ${mos}.${now}`;
}

// Saved values the kernel does not have now, ex. refused at start or changed by hand, and not being edited.
export function unapplied(list, todo) {
  const typed = new Set(todo.map((t) => t[1]));
  return list.filter((row) => row.present && row.saved != null && row.now !== row.saved && !typed.has(row.key))
    .map((row) => ['set', row.key, row.saved]);
}

// What Save has to do: a changed field sets its value, an emptied one goes back to "leave as is".
export function changes(list, draft) {
  return list.flatMap((row) => {
    const typed = (draft[row.key] ?? row.saved ?? '').trim();
    if (typed === (row.saved ?? '')) return [];
    return [typed ? ['set', row.key, typed] : ['unset', row.key]];
  });
}
