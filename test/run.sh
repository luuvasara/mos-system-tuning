#!/bin/bash
# The program against a made-up /proc, /sys and /boot, with a stand-in for what OpenZFS 2.4.4
# does with a written limit. Needs bash, jq and kmod. Nothing real is read or written.
set -u
cd "$(dirname "$0")/.." || exit 1
G=1073741824
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
pass=0 fail=0
is() { if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "PASS $1"; else fail=$((fail + 1)); echo "FAIL $1: got '$2', want '$3'"; fi; }
has() { case $2 in *"$3"*) pass=$((pass + 1)); echo "PASS $1" ;; *) fail=$((fail + 1)); echo "FAIL $1: no '$3' in '$2'" ;; esac; }

mkdir -p "$T/stub"
printf '#!/bin/sh\n[ -f "%s/zfail" ] && exit 1\n[ -f "%s/pools" ] && cat "%s/pools"\nexit 0\n' "$T" "$T" "$T" >"$T/stub/zpool"
# the real sync, noting what was asked for
printf '#!/bin/sh\necho "$*" >>"%s/synced"\nexec /bin/sync "$@"\n' "$T" >"$T/stub/sync"
printf '#!/bin/sh\necho "$*" >>"%s/notified"\n' "$T" >"$T/stub/notify"
chmod 755 "$T"/stub/*

R=$T/root
P=$R/sys/module/zfs/parameters/zfs_arc_max
A=$R/proc/spl/kstat/zfs/arcstats
OWN=$R/boot/optional/modprobe.d/zz-mos-system-tuning.conf
ETC=$R/etc/modprobe.d/zz-mos-system-tuning.conf
HIS=$R/boot/optional/modprobe.d/zfs.conf

# a machine with 32 GiB, ZFS 2.4.4 loaded, nothing set
machine() {
	rm -rf "$R" "$T/notified" "$T/pools" "$T/deaf"
	mkdir -p "$R/sys/module/zfs/parameters" "$R/proc/spl/kstat/zfs" "$R/boot/optional/modprobe.d" "$R/etc/modprobe.d" "$R/run"
	echo 2.4.4-1 >"$R/sys/module/zfs/version"
	echo 0 >"$P"
	echo 0 >"$R/sys/module/zfs/parameters/zfs_arc_min"
	printf '9 1 0x01\nname type data\nhits 4 900\nmisses 4 100\nc_min 4 %s\nc_max 4 %s\nsize 4 %s\n' $G $((31 * G)) $((5 * G)) >"$A"
	printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' $((32 * 1048576)) $((20 * 1048576)) >"$R/proc/meminfo"
}
unload() { rm -rf "$R/sys/module/zfs" "$R/proc/spl"; }
cmax() { awk '$1 == "c_max" {print $3}' "$A"; }
param() { cat "$P"; }
setk() { sed -i "s/^$1 4 .*/$1 4 $2/" "$A"; }
# run ARGS: the program, with writes to the parameter answered as arc_tuning_update() does:
# taken only when not 0, above c_min and below all memory; anything else is silently ignored.
run() {
	out=$(
		export ZM_ROOT=$R PATH="$T/stub:$PATH"
		# shellcheck disable=SC1091
		. bin/tuning
		write_param() {
			echo "$1" >"$P"
			[ -f "$T/deaf" ] && return 0
			if [ "$1" != 0 ] && [ "$1" -gt "$(awk '$1 == "c_min" {print $3}' "$A")" ] && [ "$1" -lt $((32 * G)) ]; then setk c_max "$1"; fi
		}
		# a kernel that refuses "nonsense" and takes 999 as 100
		write_sys() {
			case $2 in
			nonsense) return 1 ;;
			999) echo 100 >"$1" ;;
			*) echo "$2" >"$1" ;;
			esac
		}
		main "$@" 2>"$T/err"
	)
	rc=$?
	err=$(cat "$T/err")
}
j() { jq -r "$1" <<<"$out" 2>/dev/null; }

machine
run zfs status
is "status: answers" "$rc" 0
is "status: ZFS is there" "$(j .zfs)" loaded
is "status: what ZFS uses, its limit, hits, misses" "$(j '"\(.size) \(.c_max) \(.hits) \(.misses)"')" "$((5 * G)) $((31 * G)) 900 100"
is "status: memory" "$(j '"\(.total) \(.available)"')" "$((32 * G)) $((20 * G))"
is "status: allowed range is above ZFS's minimum, 2 GiB below all memory" "$(j '"\(.min) \(.max)"')" "$((G + 1)) $((30 * G))"
is "status: ZFS's own default, 2.4" "$(j .default)" $((31 * G))
is "status: nothing saved, no other file" "$(j '"\(.saved) \(.other)"')" "0 null"
is "status: no pool, no suggestion" "$(j .suggested)" 0
printf '%s\n%s\n' $((2 * 1024 * G)) $((1024 * G / 2)) >"$T/pools"
run zfs status
is "status: suggestion is 2 GiB + 1 GiB per started TiB (2.5 TiB)" "$(j '"\(.suggested) \(.pool_bytes)"')" "$((5 * G)) $((2560 * G))"
echo $((100 * 1024 * G)) >"$T/pools"
run zfs status
is "status: suggestion is never above half the memory" "$(j .suggested)" $((16 * G))
echo 2.2.7-1 >"$R/sys/module/zfs/version"
run zfs status
is "status: ZFS 2.2 takes half by default" "$(j .default)" $((16 * G))

machine
is "control: no file before anything is set" "$([ -e "$OWN" ] && echo there || echo none)" none
run zfs set $((8 * G))
is "set: accepted" "$rc" 0
is "set: ZFS has it at once" "$(param) $(cmax)" "$((8 * G)) $((8 * G))"
is "set: the answer says what ZFS took" "$(j .c_max)" $((8 * G))
is "set: kept for the next start" "$(grep -v '^#' "$OWN")" "options zfs zfs_arc_max=$((8 * G))"
is "set: and for a driver loaded later in this start" "$(cmp "$OWN" "$ETC" && echo same)" same
is "set: no temporary file left" "$(find "$R/boot" "$R/etc" -type f | wc -l)" 2
run zfs set $((9 * G))
is "set again: our own value needs no confirmation" "$rc $(cmax)" "0 $((9 * G))"

for bad in "$G below" "$((30 * G + 1)) above" "0 whole" "abc whole" "-5 whole" "99999999999999999999 whole" "08 whole"; do
	machine
	run zfs set "${bad% *}"
	is "set ${bad% *}: refused" "$rc $(param) $(cmax) $([ -e "$OWN" ] && echo file || echo none)" "1 0 $((31 * G)) none"
	has "set ${bad% *}: says why" "$err" "${bad#* }"
done
machine
run zfs set $((G + 1))
is "control: one byte above the minimum is accepted" "$rc $(cmax)" "0 $((G + 1))"
run zfs set $((30 * G))
is "control: exactly the highest value is accepted" "$rc $(cmax)" "0 $((30 * G))"

machine
touch "$T/deaf"
run zfs set $((8 * G))
is "ZFS ignores the value: an error, nothing kept" "$rc $([ -e "$OWN" ] && echo file || echo none)" "1 none"
has "and it says what ZFS has" "$err" "$((31 * G))"
is "and the parameter is as before" "$(param)" 0

machine
echo $((4 * G)) >"$P"
setk c_max $((4 * G))
run zfs set $((8 * G))
is "set by hand: not overwritten" "$rc $(param)" "1 $((4 * G))"
has "set by hand: says so" "$err" "$((4 * G))"
run zfs auto
is "set by hand: automatic leaves it too" "$rc $(param)" "1 $((4 * G))"
run start
is "set by hand: the start step leaves it" "$rc $(param)" "0 $((4 * G))"
run remove
is "set by hand: uninstall leaves it" "$rc $(param) $(cmax)" "0 $((4 * G)) $((4 * G))"
run zfs set $((8 * G)) replace
is "control: with replace it is taken over" "$rc $(cmax)" "0 $((8 * G))"

machine
run zfs set $((8 * G))
run zfs auto
is "automatic: ZFS's default at once, parameter back to 0" "$rc $(param) $(cmax)" "0 0 $((31 * G))"
is "automatic: our files are gone" "$(find "$R/boot" "$R/etc" -type f | wc -l)" 0

machine
printf '# mine\noptions zfs zfs_arc_max=%s zfs_txg_timeout=10\noptions zfs zfs_arc_min=0\n' $((6 * G)) >"$HIS"
cp "$HIS" "$T/his"
echo $((6 * G)) >"$P"
setk c_max $((6 * G))
run zfs status
is "the owner's file is shown" "$(j '"\(.other.file) \(.other.value)"')" "/boot/optional/modprobe.d/zfs.conf $((6 * G))"
run zfs set $((8 * G))
is "the owner's value is not overwritten unasked" "$rc $(cmax)" "1 $((6 * G))"
has "and the file is named" "$err" "zfs.conf"
run zfs set $((8 * G)) replace
is "with replace: ours applies" "$rc $(cmax)" "0 $((8 * G))"
is "the owner's file is untouched" "$(cmp "$HIS" "$T/his" && echo same)" same
run zfs auto
is "automatic with an owner's file: their value applies" "$rc $(cmax) $(param)" "0 $((6 * G)) $((6 * G))"
is "their file is still untouched" "$(cmp "$HIS" "$T/his" && echo same)" same
run zfs set $((8 * G)) replace
run remove
is "uninstall: their value back at once, our files gone, theirs kept" "$rc $(cmax) $([ -e "$OWN" ] || [ -e "$ETC" ] && echo ours || echo none) $(cmp "$HIS" "$T/his" && echo same)" "0 $((6 * G)) none same"
printf 'options zfs zfs_arc_max=%s\n' $((3 * G)) >"$R/boot/optional/modprobe.d/zzz-late.conf"
run zfs status
is "a file that is read after ours is pointed out" "$(j .later)" /boot/optional/modprobe.d/zzz-late.conf

machine
run zfs set $((8 * G))
echo 0 >"$P"
setk c_max $((31 * G))
rm "$ETC"
run start
is "after a restart: applied again" "$rc $(param) $(cmax) $(cmp "$OWN" "$ETC" && echo same)" "0 $((8 * G)) $((8 * G)) same"
machine
run start
is "control: nothing saved, the start step changes nothing" "$rc $(param) $(cmax) $(find "$R/boot" "$R/etc" -type f | wc -l)" "0 0 $((31 * G)) 0"
machine
run zfs set $((8 * G))
echo 0 >"$P"
setk c_max $((31 * G))
touch "$T/deaf"
run start
has "not taken at start: a notification" "$(cat "$T/notified" 2>&1)" "System Tuning"

machine
unload
run zfs status
is "no driver: status says so" "$rc $(j .zfs)" "0 no-module"
run zfs set $((8 * G))
is "no driver: the limit is kept for when it loads" "$rc $(grep -v '^#' "$OWN")" "0 options zfs zfs_arc_max=$((8 * G))"
has "no driver: and it says so" "$(j .note)" "driver"
run start
is "no driver: the start step is quiet" "$rc" 0
run zfs auto
is "no driver: back to automatic" "$rc $([ -e "$OWN" ] && echo file || echo none)" "0 none"

# --- kernel values and modules ---
K=$R/boot/optional/plugins/system-tuning/kernel.conf
printf '#!/bin/sh\nshift $(($# - 1))\n[ "$1" = missing ] && { echo "modprobe: FATAL: Module missing not found." >&2; exit 1; }\necho "$1" >>"%s/probed"\nmkdir -p "%s/sys/module/$(echo "$1" | tr - _)"\n' "$T" "$R" >"$T/stub/modprobe"
chmod 755 "$T/stub/modprobe"
kmachine() {
	machine
	rm -f "$T/probed"
	mkdir -p "$R/proc/sys/vm" "$R/proc/sys/fs/inotify" "$R/proc/sys/net/ipv4" "$R/proc/sys/kernel" "$R/lib/modules"
	echo 10 >"$R/proc/sys/vm/dirty_background_ratio"
	echo 60 >"$R/proc/sys/vm/swappiness"
	echo 524288 >"$R/proc/sys/fs/inotify/max_user_watches"
	printf '4096\t131072\t6291456\n' >"$R/proc/sys/net/ipv4/tcp_rmem"
	echo core >"$R/proc/sys/kernel/core_pattern"
	printf 'Filename\tType\tSize\n' >"$R/proc/swaps"
}
v() { cat "$R/proc/sys/$1"; }
kept() { grep -v '^#' "$K" 2>/dev/null | tr '\n' ';'; }

kmachine
run kernel status vm.swappiness vm.nothing
is "kernel status: present value, nothing saved, missing key marked" "$rc $(j '.values[] | "\(.key) \(.present) \(.now) \(.saved) \(.before)"' | tr '\n' ';')" "0 vm.nothing false null null null;vm.swappiness true 60 null 60;"
is "kernel status: no swap, no module" "$(j '"\(.swap) \(.modules | length)"')" "false 0"
echo '/dev/zram0 partition 1' >>"$R/proc/swaps"
run kernel status
is "kernel status, control: swap is seen" "$(j .swap)" true

kmachine
run kernel set vm.swappiness 10
is "kernel set: applied at once" "$rc $(v vm/swappiness)" "0 10"
is "kernel set: kept" "$(kept)" "vm.swappiness = 10;"
is "kernel set: the value from before is told" "$(j '.values[0] | "\(.now) \(.saved) \(.before)"')" "10 10 60"
run kernel set vm.swappiness 20
is "kernel set again: the first value stays the one from before" "$(j '.values[0].before') $(kept)" "60 vm.swappiness = 20;"
run kernel set net.ipv4.tcp_rmem "4096  131072 16777216"
is "kernel set: a value of several numbers" "$rc $(kept)" "0 vm.swappiness = 20;net.ipv4.tcp_rmem = 4096 131072 16777216;"
is "kernel set: no temporary file left" "$(find "$R/boot/optional/plugins" -type f | wc -l)" 1

kmachine
run kernel set vm.swappiness 60
is "kernel set to what is there already: MOS's value is still known" "$(j '.values[0] | "\(.saved) \(.before)"')" "60 60"

for bad in "vm.nothing 1 no-such" "vm..swappiness 1 name" "../x 1 name" "vm/swappiness 1 name" "kernel.core_pattern |/tmp/x program"; do
	read -r key val why <<<"$bad"
	kmachine
	run kernel set "$key" "$val"
	is "kernel set $key: refused, nothing kept" "$rc $([ -e "$K" ] && echo file || echo none) $(v vm/swappiness) $(v kernel/core_pattern)" "1 none 60 core"
	case $why in no-such) why="no kernel value" ;; name) why="is written like" ;; esac
	has "kernel set $key: says why" "$err" "$why"
done
kmachine
run kernel set vm.swappiness $'1\n2'
is "kernel set: two lines refused" "$rc $(v vm/swappiness)" "1 60"
run kernel set vm.swappiness ""
is "kernel set: empty refused" "$rc $(v vm/swappiness)" "1 60"

kmachine
run kernel set vm.swappiness nonsense
is "the kernel refuses a value: an error, not kept, value as before" "$rc $([ -e "$K" ] && echo file || echo none) $(v vm/swappiness)" "1 none 60"
has "and it says what stays" "$err" "stays 60"
run kernel set vm.swappiness 999
is "the kernel takes something else: put back, not kept" "$rc $([ -e "$K" ] && echo file || echo none) $(v vm/swappiness)" "1 none 60"

kmachine
run kernel set vm.swappiness 10
run kernel unset vm.swappiness
is "leave as is: the value from before at once, nothing kept" "$rc $(v vm/swappiness) $(kept)" "0 60 "
run kernel set vm.swappiness 10
echo 33 >"$R/proc/sys/vm/swappiness"
run kernel unset vm.swappiness
is "leave as is after a change by hand: the hand's value stays" "$rc $(v vm/swappiness) $(kept)" "0 33 "

kmachine
run kernel load ntsync
is "module: loaded at once and kept" "$rc $(cat "$T/probed") $(kept)" "0 ntsync module ntsync;"
is "module: status says loaded" "$(j '.modules[] | "\(.name) \(.loaded)"')" "ntsync true"
run kernel load missing
is "module that does not load: an error, not kept" "$rc $(kept)" "1 module ntsync;"
has "and it says why" "$err" "not found"
run kernel load "a b"
is "module name with a space: refused" "$rc $(kept)" "1 module ntsync;"
run kernel load -r
is "module name that looks like an option: refused" "$rc $(kept)" "1 module ntsync;"
run kernel forget ntsync
is "module forgotten: not unloaded now" "$rc $(kept) $([ -d "$R/sys/module/ntsync" ] && echo loaded)" "0  loaded"

# after a restart
kmachine
mkdir -p "${K%/*}"
printf '# by hand\nvm.swappiness = 10\nmodule br-x\nfs.inotify.max_user_watches=1048576\nrubbish\nvm.gone = 1\n' >"$K"
run start
is "start: modules and values applied" "$(cat "$T/probed") $(v vm/swappiness) $(v fs/inotify/max_user_watches)" "br-x 10 1048576"
is "start: one bad line does not stop the rest, and the step succeeds" "$rc" 0
has "start: says which line" "$err" "rubbish"
has "start: a notification about what was not applied" "$(cat "$T/notified" 2>&1)" "vm.gone"
is "start: the file is left as written" "$(grep -c . "$K")" 6
run kernel status
is "start: the value from before is recorded" "$(j '.values[] | select(.key=="vm.swappiness") | .before')" 60
kmachine
run start
is "control: no file, the start step changes nothing and is quiet" "$rc $(v vm/swappiness) $([ -e "$T/probed" ] && echo probed) $([ -e "$T/notified" ] && echo told)" "0 60  "

# uninstall
kmachine
run kernel set vm.swappiness 10
run kernel set vm.dirty_background_ratio 5
echo 7 >"$R/proc/sys/vm/dirty_background_ratio"
run zfs set $((8 * G))
run remove
is "uninstall: our value back, the hand's value stays, both sections gone" "$rc $(v vm/swappiness) $(v vm/dirty_background_ratio) $([ -e "$K" ] || [ -e "$OWN" ] && echo file || echo none)" "0 60 7 none"

kmachine
run kernel set vm.swappiness nonsense
echo 33 >"$R/proc/sys/vm/swappiness"
run kernel set vm.swappiness 10
is "a refused first change leaves no value from before" "$(j '.values[0].before')" 33

kmachine
mkdir -p "$R/proc/sys/net/ipv4"
: >"$R/proc/sys/net/ipv4/ip_local_reserved_ports"
run kernel set net.ipv4.ip_local_reserved_ports 8080
run kernel unset net.ipv4.ip_local_reserved_ports
is "leave as is: an empty value from before is put back" "$rc $(v net/ipv4/ip_local_reserved_ports)" "0 "

for k in kernel.modules_disabled vm.dirty_bytes; do
	kmachine
	echo 0 >"$R/proc/sys/${k//.//}"
	run kernel set "$k" 1
	is "kernel set $k: refused, nothing kept" "$rc $([ -e "$K" ] && echo file || echo none) $(v "${k//.//}")" "1 none 0"
done
kmachine
echo 0 >"$R/proc/sys/vm/dirty_background_ratio"
run kernel set vm.dirty_background_ratio 5
is "a % value that is set in bytes is left so" "$rc $(v vm/dirty_background_ratio)" "1 0"
has "and it says why" "$err" "in bytes"

machine
printf 'options zfs \\\n  zfs_arc_max=%s\n' $((6 * G)) >"$HIS"
run zfs status
is "a continued line in the owner's file is read" "$(j .other.value)" $((6 * G))
machine
mkdir -p "$R/lib/modprobe.d"
echo "options zfs zfs_arc_max=$((5 * G))" >"$R/lib/modprobe.d/zfs.conf"
run zfs set $((8 * G)) replace
run zfs auto
is "automatic: a value from /lib/modprobe.d comes back" "$rc $(cmax)" "0 $((5 * G))"

# A file that is there and cannot be read (also by root): every read of it gives an I/O error.
unreadable() { rm -f "$1" && ln -s /proc/self/mem "$1"; }
there() { [ -L "$1" ] && echo untouched || { [ -e "$1" ] && echo rewritten || echo gone; }; }

kmachine
mkdir -p "${K%/*}"
unreadable "$K"
run kernel set vm.swappiness 10
is "kernel.conf cannot be read: set refuses and leaves the file" "$rc $(there "$K")" "1 untouched"
run kernel unset vm.swappiness
is "kernel.conf cannot be read: leave as is refuses and leaves the file" "$rc $(there "$K")" "1 untouched"
run kernel load ntsync
is "kernel.conf cannot be read: a module is not written over it" "$rc $(there "$K")" "1 untouched"
run kernel status
is "kernel.conf cannot be read: status does not say there is nothing" "$rc" 1
run start
is "kernel.conf cannot be read: the start step fails and notifies" "$rc $([ -s "$T/notified" ] && echo told)" "1 told"
run remove
is "kernel.conf cannot be read: uninstall keeps it" "$rc $(there "$K")" "1 untouched"

machine
run zfs set $((8 * G))
unreadable "$OWN"
run zfs status
is "our file cannot be read: status is an error, not 'nothing saved'" "$rc" 1
run zfs auto
is "our file cannot be read: automatic keeps it" "$rc $(there "$OWN")" "1 untouched"
run start
is "our file cannot be read: the start step fails and notifies" "$rc $([ -s "$T/notified" ] && echo told)" "1 told"
run remove
is "our file cannot be read: uninstall keeps it" "$rc $(there "$OWN")" "1 untouched"

machine
run zfs set $((8 * G))
ln -s /proc/self/mem "$HIS"
run zfs auto
is "the owner's file cannot be read: automatic does not put the default in its place" "$rc $(cmax) $([ -e "$OWN" ] && echo kept)" "1 $((8 * G)) kept"

# the stick is not writable: nothing may stay half done, and the same press works once it is
machine
rmdir "$R/boot/optional/modprobe.d" && : >"$R/boot/optional/modprobe.d"
run zfs set $((8 * G))
is "stick not writable: nothing is changed" "$rc $(param) $(cmax)" "1 0 $((31 * G))"
rm "$R/boot/optional/modprobe.d" && mkdir "$R/boot/optional/modprobe.d"
run zfs set $((8 * G))
is "stick writable again: the same press works, no confirmation" "$rc $(cmax)" "0 $((8 * G))"

kmachine
echo 999 >"$R/proc/sys/vm/swappiness"
run kernel set vm.swappiness 10
run kernel unset vm.swappiness
is "the old value is refused: an error, and the line stays" "$rc $(v vm/swappiness) $(kept)" "1 10 vm.swappiness = 10;"
run remove
is "uninstall that cannot put a value back says so" "$rc $([ -e "$K" ] && echo file || echo none)" "1 none"

machine
touch "$T/zfail"
run zfs status
is "zpool fails: pools not known, not 'no pool'" "$rc $(j '"\(.pool_bytes) \(.suggested)"')" "0 -1 0"
rm "$T/zfail"

kmachine
rm -f "$T/synced"
run kernel set vm.swappiness 10
has "a new folder is made durable in its parent too" " $(tr '\n' ' ' <"$T/synced") " " $R/boot/optional/plugins "
machine
rmdir "$R/boot/optional/modprobe.d"
rm -f "$T/synced"
run zfs set $((8 * G))
has "the same for the modprobe folder" " $(tr '\n' ' ' <"$T/synced") " " $R/boot/optional "

kmachine
echo 90112 >"$R/proc/sys/vm/min_free_kbytes"
echo 0 >"$R/proc/sys/vm/nr_hugepages_mempolicy"
run kernel set vm.min_free_kbytes $((31 * 1048576))
is "min_free_kbytes near all memory: refused" "$rc $(v vm/min_free_kbytes) $([ -e "$K" ] && echo file || echo none)" "1 90112 none"
run kernel set vm.min_free_kbytes 1048576
is "control: 1 GiB of 32 is accepted" "$rc $(v vm/min_free_kbytes)" "0 1048576"
run kernel set vm.nr_hugepages_mempolicy 10000
is "the other name for huge pages: refused too" "$rc $(v vm/nr_hugepages_mempolicy)" "1 0"
kmachine
mkdir -p "${K%/*}"
echo 90112 >"$R/proc/sys/vm/min_free_kbytes"
echo "vm.min_free_kbytes = $((31 * 1048576))" >"$K"
run start
is "at start the saved value is checked again" "$rc $(v vm/min_free_kbytes)" "0 90112"
has "and the person is told" "$(cat "$T/notified" 2>&1)" "vm.min_free_kbytes"

# Real kmod: the options of two files reach the module in the order of the file names, and the
# kernel lets the last one win.
mkdir -p "$T/k/lib/modules/6.0.0/kernel" "$T/conf"
: >"$T/k/lib/modules/6.0.0/kernel/zfs.ko"
PATH="$PATH:/usr/sbin:/sbin" depmod -b "$T/k" 6.0.0 2>"$T/depmod.log"
order() { PATH="$PATH:/usr/sbin:/sbin" modprobe -d "$T/k" -S 6.0.0 -C "$T/conf" --show-depends zfs 2>&1 | grep -o 'zfs_arc_max=[0-9]*' | tr '\n' ' '; }
echo 'options zfs zfs_arc_max=1' >"$T/conf/zfs.conf"
echo 'options zfs zfs_arc_max=2' >"$T/conf/zz-mos-system-tuning.conf"
is "kmod: ours comes after zfs.conf" "$(order)" "zfs_arc_max=1 zfs_arc_max=2 "
mv "$T/conf/zz-mos-system-tuning.conf" "$T/conf/aa.conf"
is "kmod, control: an earlier name comes first" "$(order)" "zfs_arc_max=2 zfs_arc_max=1 "

# memory was taken out: a saved limit the page would refuse is not applied
small() { printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' $((16 * 1048576)) $((8 * 1048576)) >"$R/proc/meminfo"; }
machine
run zfs set $((15 * G))
small
echo 0 >"$P" && setk c_max $((15 * G))
run start
is "too high for the memory: not applied, removed, told once" "$(param) $([ -e "$OWN" ] || [ -e "$ETC" ] && echo file || echo none) $(grep -c 'too high' "$T/notified")" "0 none 1"
run start
is "and not told again" "$(grep -c 'too high' "$T/notified")" 1
machine
run zfs set $((15 * G))
small # the driver took it from the file at this start
run start
is "too high and already taken by the driver: ZFS's default again" "$(param) $(cmax)" "0 $((15 * G))"
machine
run zfs set $((14 * G))
small
printf 'MemTotal:       %s kB\nMemAvailable:   %s kB\n' $((16 * 1048576 - 65536)) $((8 * 1048576)) >"$R/proc/meminfo"
run start
is "a few MiB less than when it was set: kept" "$([ -e "$OWN" ] && echo kept) $([ -e "$T/notified" ] && echo told || echo quiet)" "kept quiet"

# The name is chosen in page/plugin.config.js; the files that must repeat it agree.
name=$(sed -n "s/^ *name: '\([a-z0-9-]*\)',$/\1/p" page/plugin.config.js)
title=$(sed -n "s/^ *displayName: '\([A-Za-z0-9 ]*\)',$/\1/p" page/plugin.config.js)
is "name: the program's own lines agree" "$(grep -E '^(SLUG|TITLE)=' bin/tuning | tr '\n' ' ')" "SLUG=$name TITLE='$title' "
is "name: the functions file calls it" "$(grep -E '^P=' functions)" "P=/usr/bin/plugins/mos-$name"
is "name: the hub template agrees" "$(jq -r '"\(.name)|\(.repository)|\(.icon)"' "plugins/$name.json")" "$title|https://github.com/luuvasara/mos-$name|https://raw.githubusercontent.com/luuvasara/mos-$name/main/images/$name.png"

echo "== $pass PASS, $fail FAIL"
[ "$fail" = 0 ]
