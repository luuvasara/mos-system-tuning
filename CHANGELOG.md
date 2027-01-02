# Changelog

## 2027.102.1

- A saved ZFS limit that no longer leaves 2 GiB of memory free, ex. after memory was taken out, is not applied at start: it is removed, ZFS decides again, and a notification says so.

## 2027.101.1

- The package takes its homepage, author and support link from the hub entry.

## 2026.1231.2

- Words in tinted boxes are written in the text colour, so that they can be read in the light theme too (orange on light orange was 2.1:1). The tint and the icon keep the colour.
- The Plugins page shows a picture for the plugin instead of a one-colour symbol.

## 2026.1229.2

- A file on the stick that cannot be read is an error: nothing is applied as "not set", saved over or removed.
- A limit that cannot be saved is taken back, so the same press works once the stick is writable.
- "Leave as is" keeps the line when the kernel refuses the old value; uninstall reports a value it could not put back.
- "Save and apply" works without a change when a saved value is not in effect; a module that is not loaded has "Load now".
- `vm.min_free_kbytes` above a tenth of the memory and `vm.nr_hugepages_mempolicy` are refused, also at start.
- A refusal by MOS (ex. too many requests) is told in words; a failed reading is tried again; an unanswered zpool is not "no pool".
- A status answer slower than 5 seconds no longer leaves the ZFS card empty.

## 2026.1229.1

- Shows the ZFS cache's memory, limit, hit rate and the machine's memory.
- Sets a limit (zfs_arc_max) or goes back to automatic, at once and over restarts; reads back what ZFS took.
- Leaves a limit set by hand or by your own modprobe file unless you say so.
- Kernel values (sysctl) by name, each with its source and MOS's value, or any other; "leave as is" puts the old one back.
- Kernel modules to load at start. Both are applied before pools, Docker and virtual machines.
