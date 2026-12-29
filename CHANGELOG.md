# Changelog

## 2026.1229.1

- Shows the ZFS cache's memory, limit, hit rate and the machine's memory.
- Sets a limit (zfs_arc_max) or goes back to automatic, at once and over restarts; reads back what ZFS took.
- Leaves a limit set by hand or by your own modprobe file unless you say so.
- Kernel values (sysctl) by name, each with its source and MOS's value, or any other; "leave as is" puts the old one back.
- Kernel modules to load at start. Both are applied before pools, Docker and virtual machines.
