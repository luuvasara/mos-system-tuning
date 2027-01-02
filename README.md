<img src="images/system-tuning.png" alt="System Tuning icon" width="96" align="right">

# System Tuning for MOS: ZFS ARC memory limit (zfs_arc_max), sysctl and kernel modules at start

Set the ZFS ARC limit (zfs_arc_max), sysctl kernel values and kernel modules on a
[MOS](https://github.com/mos-nas/mos-releases) NAS server, from a page in MOS. MOS 0.6.4 has no page for these. Each stays
as MOS has it until you set it, and what you set is kept over restarts.

## Why this plugin

ZFS may use most of the memory for its cache, which virtual machines and containers also want. Some programs also ask for a kernel value or a kernel module, for example Elasticsearch. On MOS 0.6.4 each of these means writing a file on the boot stick by hand, because there is no page for them.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/screenshot-1-dark.png">
  <img src="images/screenshot-1.png" alt="ZFS cache card: memory the cache uses now, the limit, the hit rate, free memory, and the field to set a limit with a suggested value">
</picture>

*See what the ZFS cache takes and cap it when virtual machines or containers run short.*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/screenshot-2-dark.png">
  <img src="images/screenshot-2.png" alt="Kernel values: each offered setting with its current value, the MOS default, and a field to set it">
</picture>

*Kernel values are set from the page, checked, and set again at every start.*

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/screenshot-3-dark.png">
  <img src="images/screenshot-3.png" alt="Kernel modules loaded at start: one module listed with its state, and a field to add another">
</picture>

*A module some program asks for is loaded at every start.*

## ZFS cache: what it shows

- The memory the ZFS cache uses now and its present limit, and where the limit comes from.
- The hit rate: the share of reads answered from memory, counted since ZFS was loaded.
- The total and available memory (`MemAvailable`; the ZFS cache is not counted in it).

## The ZFS setting

**Automatic (ZFS decides)** or a limit in GiB.

- Applied at once, read back from ZFS, and kept over restarts.
- A suggested value: 2 GiB + 1 GiB for each started TiB of pool size, at most half the memory. A rule of thumb from the
  [Proxmox VE guide](https://pve.proxmox.com/pve-docs/chapter-sysadmin.html#sysadmin_zfs_limit_memory_usage).
- Refused: a value at or below ZFS's minimum (normally 1/32 of the memory; ZFS 2.4 ignores such a value without an error),
  and a value that leaves less than 2 GiB for everything else.
- Checked again at every start: a saved limit that no longer leaves 2 GiB, ex. after memory was taken out, is not applied.
  It is removed, ZFS decides again, and one notification says so.
- Too low a limit means more reads from the disks: slower, and the disks spin up more. No data is lost.
- Lowering the limit does not empty the cache at once. The
  [OpenZFS manual](https://openzfs.github.io/openzfs-docs/man/v2.4/4/zfs.4.html) says it shrinks only under memory
  pressure.

## ZFS cache: what it writes

- `/sys/module/zfs/parameters/zfs_arc_max`, for now.
- `/boot/optional/modprobe.d/zz-mos-system-tuning.conf` (and its copy in `/etc/modprobe.d`), for the next start. MOS copies
  that folder at every start; modprobe reads the files by name, so this one comes after your `zfs.conf` and wins. Your files
  are never changed.
- A limit that your own file or a command set is shown, and replaced only if you tick "Replace it".
- "Automatic" and uninstall remove the plugin's files and put back at once your own file's value, or else ZFS's default.

## Kernel values and modules

- A few values by name (ex. `fs.inotify.max_user_watches`, `vm.max_map_count`, `vm.overcommit_memory`), each with when to
  change it, its source and MOS's value; any other by its name. Empty means leave as is.
- Applied at once and read back. A value the kernel does not take is not kept.
- Modules to load at start (ex. `ntsync`).
- Both are applied at every start **before pools, Docker and virtual machines**, modules first.
- Refused: values that name a program the kernel would run (ex. `kernel.core_pattern`); values that cannot be switched back
  before a restart (ex. `kernel.modules_disabled`); `vm.dirty_bytes` and `vm.dirty_background_bytes` (use the values in %);
  `vm.nr_hugepages`
  and `vm.nr_hugepages_mempolicy`, which MOS sets itself from the virtual machine settings; `vm.min_free_kbytes` above a
  tenth of the memory, which would leave programs without it.
- "Leave as is" and uninstall put back at once what was there before. A value changed by hand since stays. A loaded module
  stays until the next restart.

"MOS's value" is what the kernel had before this plugin first changed it since the last start, so a line of your own in `pre-start.sh` or in `sysctl.d` counts as part of it. Keys of network devices with a dot in the name (ex. a VLAN `eth0.100`) cannot be set here.

### Undo from the stick

Everything set here is one text file on the MOS stick: `optional/plugins/system-tuning/kernel.conf`. If the server no longer
starts properly after a change, put the stick into another computer and delete the file, or just the line.

## Install

From the MOS hub repository `https://github.com/luuvasara/mos-templates`. The OpenZFS Driver from the hub is needed for
ZFS itself. Nothing is changed at install.

## Develop

`./test.sh` runs every test in containers, on a made-up `/proc`, `/sys` and `/boot`. `./build.sh` makes the package.

## Licence and credits

GPL-2.0, see [LICENSE](LICENSE). The suggested ZFS limit follows the
[Proxmox VE guide](https://pve.proxmox.com/pve-docs/chapter-sysadmin.html#sysadmin_zfs_limit_memory_usage). Each kernel
value on the page links the document its hint comes from.
