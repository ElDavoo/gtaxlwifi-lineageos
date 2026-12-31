#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# What one run hands to the next, so that it goes on instead of starting over: out/, the compiler cache, the
# revisions of the sources. Without out/ every run repeated the analysis (80 minutes) and all that ccache
# does not cover, and the build would never have ended.
#
#   state.sh restore TOP STATE   after sync.sh: the times of the sources, then out/ and ccache of the run before
#   state.sh save TOP STATE out|no-out   into STATE/up, for the artifact of this run. Deletes the sources
set -euo pipefail; trap 'echo "failed in line $LINENO: $BASH_COMMAND"' ERR; export LC_ALL=C
MODE=$1 TOP=$2 STATE=$3

case $MODE in
restore)
	cd "$TOP"
	# The sources are downloaded anew by every run, so all of them are newer than what was built. They get one old time.
	# Only what differs in content from the run before stays new. Such changes can only be in our own projects and in
	# the files that sync.sh patches
	{ find device/samsung kernel/mainline/exynos7870-mainline hardware/samsung/shannond external/libsamsung-ipc external/open-exynos-gnss external/gtaxl-loader external/libcamera -type f
	  cat /tmp/patched; } | sort -u | tr '\n' '\0' | xargs -0 sha256sum > "$STATE/hashes.new"
	date +%T
	find . -path ./out -prune -o -path ./.repo -prune -o -print0 | xargs -0 -n 1000 -P 4 touch -h -d @1577836800
	if [ -f "$STATE/hashes" ]; then
		# new, changed or gone. The directory too: that is how the build notices a file that came or went
		comm -3 <(sort "$STATE/hashes") <(sort "$STATE/hashes.new") | sed 's/^\t//' | cut -c67- | sort -u > /tmp/changed
		echo "changed since the run before: $(wc -l < /tmp/changed) files"; head -40 /tmp/changed
		while IFS= read -r f; do
			d=$(dirname "$f"); while [ ! -d "$d" ]; do d=$(dirname "$d"); done
			touch -h "$d"; [ ! -f "$f" ] || touch -h "$f"
		done < /tmp/changed
	fi
	mv "$STATE/hashes.new" "$STATE/hashes"
	date +%T
	# each part is deleted as soon as it is read: the disk does not hold everything twice
	if compgen -G "$STATE/in/out.tar.zst.*" > /dev/null; then
		for f in "$STATE"/in/out.tar.zst.*; do cat "$f"; rm "$f"; done | zstd -q -d | tar -xpf -
		echo "out=1" >> "${GITHUB_OUTPUT:-/dev/null}"
		echo "$(date +%T) out/ of the run before is back"
	fi
	# the sepolicy made from the sources is made again: rounds 13 and 14 still merged a file_contexts with a type that no source defines, from the restored out/ (the sources are older than it)
	rm -rf out/soong/.intermediates/system/sepolicy out/target/product/*/vendor/etc/selinux out/target/product/*/system/etc/selinux
	if compgen -G "$STATE/in/ccache.tar.*" > /dev/null; then
		rm -rf /b/ccache
		for f in "$STATE"/in/ccache.tar.*; do cat "$f"; rm "$f"; done | tar -C /b -xf -
		echo "$(date +%T) ccache of the run before is back"
	fi
	# without /swap1 (the workflow removes it when out/ comes back) its room is for /b
	if [ ! -e /swap1 ] && [ -f /b.img ]; then
		add=$(($(df --output=avail -BG / | tail -1 | tr -dc 0-9) - ($(stat -c %s /b.img) - $(stat -c %b /b.img) * 512) / 1073741824 - 6))
		[ "$add" -le 0 ] || { sudo truncate -s +${add}G /b.img && sudo losetup -c "$(findmnt -no SOURCE /b)" && sudo btrfs filesystem resize max /b > /dev/null && echo "$add GB more for /b"; }
	fi
	df -h / /b
	;;
save)
	UP=$STATE/up; rm -rf "$UP"; mkdir -p "$UP"
	cp "$STATE/manifest.xml" "$STATE/hashes" "$STATE/stamp" "$UP/"
	# room on /: the swap and the sources are not needed any more
	sudo swapoff -a || true; sudo rm -f /swap /swap1 /swap2
	cd "$TOP"; find . -mindepth 1 -maxdepth 1 ! -name out -exec rm -rf {} +
	sync -f /b; sudo fstrim /b || true
	if [ -d /b/ccache ]; then tar -C /b -cf - ccache | split -b 4G - "$UP/ccache.tar."; rm -rf /b/ccache; sync -f /b; sudo fstrim /b || true; fi
	df -h / /b
	if [ "$4" = out ] && [ -d out ]; then
		# each file is deleted once it is in the archive: late in the build the disk does not hold both
		# 1 is only "a file changed while it was read", and nothing changes them any more but the deleting
		# tar ends with 2 for two harmless things: a socket of the build (left out here) and a directory that is still written to while it is emptied
		{ tar --format=posix --pax-option=delete=atime,delete=ctime --remove-files --exclude=out/.path_interposer_log -cf - out 2> "$UP/tar.log" || [ $? = 1 ] || ! grep -qvE 'Cannot rmdir: Directory not empty|Exiting with failure status' "$UP/tar.log"; } | zstd -q -T0 -3 | split -b 4G - "$UP/out.tar.zst."
		cat "$UP/tar.log" 2>/dev/null; rm -f "$UP/tar.log"
	fi
	ls -l "$UP"; df -h /
	;;
esac
