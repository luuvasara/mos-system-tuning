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
printf '#!/bin/sh\n[ -f "%s/pools" ] && cat "%s/pools"\nexit 0\n' "$T" "$T" >"$T/stub/zpool"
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
		. bin/mos-system-tuning
		write_param() {
			echo "$1" >"$P"
			[ -f "$T/deaf" ] && return 0
			if [ "$1" != 0 ] && [ "$1" -gt "$(awk '$1 == "c_min" {print $3}' "$A")" ] && [ "$1" -lt $((32 * G)) ]; then setk c_max "$1"; fi
		}
		main "$@" 2>"$T/err"
	)
	rc=$?
	err=$(cat "$T/err")
}
j() { jq -r "$1" <<<"$out" 2>/dev/null; }

machine
run status
is "status: answers" "$rc" 0
is "status: ZFS is there" "$(j .zfs)" loaded
is "status: what ZFS uses, its limit, hits, misses" "$(j '"\(.size) \(.c_max) \(.hits) \(.misses)"')" "$((5 * G)) $((31 * G)) 900 100"
is "status: memory" "$(j '"\(.total) \(.available)"')" "$((32 * G)) $((20 * G))"
is "status: allowed range is above ZFS's minimum, 2 GiB below all memory" "$(j '"\(.min) \(.max)"')" "$((G + 1)) $((30 * G))"
is "status: ZFS's own default, 2.4" "$(j .default)" $((31 * G))
is "status: nothing saved, no other file" "$(j '"\(.saved) \(.other)"')" "0 null"
is "status: no pool, no suggestion" "$(j .suggested)" 0
printf '%s\n%s\n' $((2 * 1024 * G)) $((1024 * G / 2)) >"$T/pools"
run status
is "status: suggestion is 2 GiB + 1 GiB per started TiB (2.5 TiB)" "$(j '"\(.suggested) \(.pool_bytes)"')" "$((5 * G)) $((2560 * G))"
echo $((100 * 1024 * G)) >"$T/pools"
run status
is "status: suggestion is never above half the memory" "$(j .suggested)" $((16 * G))
echo 2.2.7-1 >"$R/sys/module/zfs/version"
run status
is "status: ZFS 2.2 takes half by default" "$(j .default)" $((16 * G))

machine
is "control: no file before anything is set" "$([ -e "$OWN" ] && echo there || echo none)" none
run set $((8 * G))
is "set: accepted" "$rc" 0
is "set: ZFS has it at once" "$(param) $(cmax)" "$((8 * G)) $((8 * G))"
is "set: the answer says what ZFS took" "$(j .c_max)" $((8 * G))
is "set: kept for the next start" "$(grep -v '^#' "$OWN")" "options zfs zfs_arc_max=$((8 * G))"
is "set: and for a driver loaded later in this start" "$(cmp "$OWN" "$ETC" && echo same)" same
is "set: no temporary file left" "$(find "$R/boot" "$R/etc" -type f | wc -l)" 2
run set $((9 * G))
is "set again: our own value needs no confirmation" "$rc $(cmax)" "0 $((9 * G))"

for bad in "$G below" "$((30 * G + 1)) above" "0 whole" "abc whole" "-5 whole" "99999999999999999999 whole" "08 whole"; do
	machine
	run set "${bad% *}"
	is "set ${bad% *}: refused" "$rc $(param) $(cmax) $([ -e "$OWN" ] && echo file || echo none)" "1 0 $((31 * G)) none"
	has "set ${bad% *}: says why" "$err" "${bad#* }"
done
machine
run set $((G + 1))
is "control: one byte above the minimum is accepted" "$rc $(cmax)" "0 $((G + 1))"
run set $((30 * G))
is "control: exactly the highest value is accepted" "$rc $(cmax)" "0 $((30 * G))"

machine
touch "$T/deaf"
run set $((8 * G))
is "ZFS ignores the value: an error, nothing kept" "$rc $([ -e "$OWN" ] && echo file || echo none)" "1 none"
has "and it says what ZFS has" "$err" "$((31 * G))"
is "and the parameter is as before" "$(param)" 0

machine
rmdir "$R/boot/optional/modprobe.d" && : >"$R/boot/optional/modprobe.d"
run set $((8 * G))
is "cannot be written to the stick: an error, applied now" "$rc $(cmax)" "1 $((8 * G))"
has "and it says that it is not kept" "$err" "not kept"

machine
echo $((4 * G)) >"$P"
setk c_max $((4 * G))
run set $((8 * G))
is "set by hand: not overwritten" "$rc $(param)" "1 $((4 * G))"
has "set by hand: says so" "$err" "$((4 * G))"
run auto
is "set by hand: automatic leaves it too" "$rc $(param)" "1 $((4 * G))"
run start
is "set by hand: the start step leaves it" "$rc $(param)" "0 $((4 * G))"
run remove
is "set by hand: uninstall leaves it" "$rc $(param) $(cmax)" "0 $((4 * G)) $((4 * G))"
run set $((8 * G)) replace
is "control: with replace it is taken over" "$rc $(cmax)" "0 $((8 * G))"

machine
run set $((8 * G))
run auto
is "automatic: ZFS's default at once, parameter back to 0" "$rc $(param) $(cmax)" "0 0 $((31 * G))"
is "automatic: our files are gone" "$(find "$R/boot" "$R/etc" -type f | wc -l)" 0

machine
printf '# mine\noptions zfs zfs_arc_max=%s zfs_txg_timeout=10\noptions zfs zfs_arc_min=0\n' $((6 * G)) >"$HIS"
cp "$HIS" "$T/his"
echo $((6 * G)) >"$P"
setk c_max $((6 * G))
run status
is "the owner's file is shown" "$(j '"\(.other.file) \(.other.value)"')" "/boot/optional/modprobe.d/zfs.conf $((6 * G))"
run set $((8 * G))
is "the owner's value is not overwritten unasked" "$rc $(cmax)" "1 $((6 * G))"
has "and the file is named" "$err" "zfs.conf"
run set $((8 * G)) replace
is "with replace: ours applies" "$rc $(cmax)" "0 $((8 * G))"
is "the owner's file is untouched" "$(cmp "$HIS" "$T/his" && echo same)" same
run auto
is "automatic with an owner's file: their value applies" "$rc $(cmax) $(param)" "0 $((6 * G)) $((6 * G))"
is "their file is still untouched" "$(cmp "$HIS" "$T/his" && echo same)" same
run set $((8 * G)) replace
run remove
is "uninstall: their value back at once, our files gone, theirs kept" "$rc $(cmax) $([ -e "$OWN" ] || [ -e "$ETC" ] && echo ours || echo none) $(cmp "$HIS" "$T/his" && echo same)" "0 $((6 * G)) none same"
printf 'options zfs zfs_arc_max=%s\n' $((3 * G)) >"$R/boot/optional/modprobe.d/zzz-late.conf"
run status
is "a file that is read after ours is pointed out" "$(j .later)" /boot/optional/modprobe.d/zzz-late.conf

machine
run set $((8 * G))
echo 0 >"$P"
setk c_max $((31 * G))
rm "$ETC"
run start
is "after a restart: applied again" "$rc $(param) $(cmax) $(cmp "$OWN" "$ETC" && echo same)" "0 $((8 * G)) $((8 * G)) same"
machine
run start
is "control: nothing saved, the start step changes nothing" "$rc $(param) $(cmax) $(find "$R/boot" "$R/etc" -type f | wc -l)" "0 0 $((31 * G)) 0"
machine
run set $((8 * G))
echo 0 >"$P"
setk c_max $((31 * G))
touch "$T/deaf"
run start
has "not taken at start: a notification" "$(cat "$T/notified" 2>&1)" "System Tuning"

machine
unload
run status
is "no driver: status says so" "$rc $(j .zfs)" "0 no-module"
run set $((8 * G))
is "no driver: the limit is kept for when it loads" "$rc $(grep -v '^#' "$OWN")" "0 options zfs zfs_arc_max=$((8 * G))"
has "no driver: and it says so" "$(j .note)" "driver"
run start
is "no driver: the start step is quiet" "$rc" 0
run auto
is "no driver: back to automatic" "$rc $([ -e "$OWN" ] && echo file || echo none)" "0 none"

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

echo "== $pass PASS, $fail FAIL"
[ "$fail" = 0 ]
