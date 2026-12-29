#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: build.sh TOP MINUTES TARGETS...   - builds until it is done (exit 0) or the time is over (exit 124); what was compiled stays in ccache for the next run
set -uo pipefail
# (No MemoryHigh: above it the kernel does not only swap, but makes the program wait as a punishment.)
# In a group of its own: a build that takes all the memory or processor time cuts the runner off from GitHub, and then even the log is lost
if [ -z "${IN_SCOPE:-}" ]; then
	(umask 077; printf %s "${STATUS_TOKEN:-}" > /tmp/token); unset STATUS_TOKEN
	exec sudo systemd-run --quiet --scope --uid="$(id -u)" --gid="$(id -g)" -p MemoryMax="${MEM:-14G}" -p MemorySwapMax=infinity -p OOMPolicy=continue -p ManagedOOMMemoryPressure=auto -p ManagedOOMSwap=auto -p CPUWeight=20 -p IOWeight=20 \
		env IN_SCOPE=1 HOME="$HOME" USER="$USER" PATH="$PATH" LUNCH="${LUNCH:-}" JOBS="${JOBS:-}" REPO="${GITHUB_REPOSITORY:-}" SHA="${GITHUB_SHA:-}" ${BUILD_NUMBER:+BUILD_NUMBER="$BUILD_NUMBER"} ${BUILD_DATETIME:+BUILD_DATETIME="$BUILD_DATETIME"} CCACHE_SIZE="${CCACHE_SIZE:-}" bash "$(realpath "$0")" "$@"
fi
# only for the messages below, not passed on to the build
TOKEN=$(cat /tmp/token 2>/dev/null); rm -f /tmp/token
TOP=$1; T=$2; shift 2; cd "$TOP" || exit 1
export USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache CCACHE_DIR=${CCACHE_DIR:-/b/ccache} CCACHE_COMPILERCHECK=content CCACHE_SLOPPINESS=time_macros,include_file_mtime,include_file_ctime,file_macro CCACHE_NOHASHDIR=1
# No debug information: it is most of what out/ takes on the disk, and what ends up on the device is stripped anyway
export CLANG_DEFAULT_DEBUG_LEVEL=debug_level_0 ART_BUILD_HOST_DEBUG=false USE_DEX2OAT_DEBUG=false
export BUILD_USERNAME=ci BUILD_HOSTNAME=ci
export ALLOW_MISSING_DEPENDENCIES=true NINJA_HIGHMEM_NUM_JOBS=1 GOGC=${GOGC:-60} BUILD_BROKEN_DISABLE_BAZEL=1 _JAVA_OPTIONS=-Xmx5g LC_ALL=C
ccache -M ${CCACHE_SIZE:-9G} > /dev/null; ccache -z > /dev/null
# no closed files: what the trees of the devices ask for then has to exist, empty
if [ ! -d vendor/samsung/gtaxlwifi ]; then mkdir -p vendor/samsung/gtaxlwifi; : > vendor/samsung/gtaxlwifi/gtaxlwifi-vendor.mk; : > vendor/samsung/gtaxlwifi/BoardConfigVendor.mk; fi
tell() { # TEXT [NAME] - a commit status: it can be read while the build runs, and after the runner is gone
	[ -z "$TOKEN" ] || printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" | curl -sf -K - -o /dev/null -X POST "https://api.github.com/repos/$REPO/statuses/$SHA" -d "{\"state\":\"pending\",\"context\":\"${2:-progress}\",\"description\":\"$(echo "$1" | tr -d '"\\' | cut -c1-135)\"}"
}
# The analysis step takes up to 47 GB. The disk is not full yet at that time: more swap until the compiling begins. Without it everything stands still as soon as the first one is full
more_swap() { [ ! -e /swap2 ] && [ "$(df --output=avail -BG / | tail -1 | tr -dc 0-9)" -gt 26 ] && sudo -n fallocate -l 20G /swap2 && sudo -n chmod 600 /swap2 && sudo -n mkswap -q /swap2 && sudo -n swapon -p 1 /swap2 && echo "20 GB more swap"; }
# Its room is needed at once when the analysis is over: with it on / there are only 2 GB left for /b.img, and when those are used up
# the compilers write broken files. The analysis is over when soong_build has run for minutes and is gone
SOONG=0
less_swap() {
	[ -e /swap2 ] || return 0
	! pgrep -x soong_build > /dev/null || { SOONG=$((SOONG + 1)); return 0; }
	[ "$SOONG" -ge 30 ] || [ "$(tail -c 40 /tmp/progress 2> /dev/null | tr '\r' '\n' | tail -1 | cut -d/ -f2)" -gt 1000 ] 2> /dev/null || return 0
	sudo -n swapoff /swap2 && sudo -n rm -f /swap2 && echo "-- $(date +%T) the additional swap is gone"
}
# When the real build has begun (more than 20000 steps), nobody needs /swap1 any more, but /b gets full: it gets the room
more_room() {
	[ -e /swap1 ] && [ ! -e /swap2 ] && ! pgrep -x soong_build > /dev/null && [ "$(tail -c 40 /tmp/progress 2> /dev/null | tr '\r' '\n' | tail -1 | cut -d/ -f2)" -gt 20000 ] 2> /dev/null || return 0
	sudo -n swapoff /swap1 && sudo -n rm -f /swap1 || return 0
	# what /b has not used yet is still free on /, but no longer to be given away
	local add=$(($(df --output=avail -BG / | tail -1 | tr -dc 0-9) - ($(stat -c %s /b.img) - $(stat -c %b /b.img) * 512) / 1073741824 - 4))
	[ "$add" -gt 0 ] && sudo -n truncate -s +${add}G /b.img && sudo -n losetup -c "$(findmnt -no SOURCE /b)" && sudo -n btrfs filesystem resize max /b > /dev/null && echo "-- $(date +%T) $add GB more for /b"
}
rm -f /tmp/progress /tmp/output; more_swap
CG=/sys/fs/cgroup$(cut -d: -f3 /proc/self/cgroup | tail -1)
( n=0; while sleep 10; do n=$((n + 1)); less_swap; more_room; P=$(ps -eo rss,comm --sort=-rss | awk 'NR==2{printf "%s %.1fG", $2, $1/1048576}')
	[ $((n % 18)) = 0 ] || { [ $((n % 3)) != 0 ] || [ $n -gt 180 ] || echo "-- $(date +%T) $(free -m | awk '/Mem/{print "mem "$3} /Swap/{print "swap "$3}' | tr '\n' ' ')largest: $P"; continue; }
	L="$(date +%T) load $(cut -d' ' -f1 /proc/loadavg), $(free -g | awk '/Mem/{print "mem "$3"/"$2} /Swap/{print "swap "$3}' | tr '\n' ' ')$(awk '/^Zswap:/{a=$2}/^Zswapped:/{b=$2}END{printf "zswap %.1f for %.1fG ", a/1048576, b/1048576}' /proc/meminfo)free $(df --output=avail -BG /b | tail -1 | tr -d ' ') $(df --output=avail -BG / | tail -1 | tr -d ' ') $(tail -c 300 /tmp/progress 2>/dev/null | grep -aoE '[0-9]+% [0-9]+/[0-9]+' | tail -1) $P"
	echo "== $L"; tell "$L"
	# the log can only be read when the job is over: the mistakes so far go into a status of their own
	F=$(grep -ac '^FAILED:' /tmp/output 2> /dev/null); [ "${F:-0}" = "${SAID:-0}" ] || { SAID=$F; tell "$F failed: $(grep -a '^FAILED:' /tmp/output | head -3 | sed 's/^FAILED: //; s|.*/||' | tr '\n' ' '); $(grep -aE 'No space left|missing dependencies|^error|: error' /tmp/output | head -1)" errors; }
done ) & W=$!
timeout -s INT "${T}m" bash -c 'source build/envsetup.sh > /dev/null; lunch '"${LUNCH:-lineage_gtaxlwifi-cp2a-userdebug}"' && m -j'"${JOBS:-4}"' "$@"' _ "$@" 2>&1 | tee /tmp/output >(grep --line-buffered -aoE '^\[ *[0-9]+% [0-9]+/[0-9]+' > /tmp/progress) | grep --line-buffered -vE '^\[ *[0-9]+% [0-9]*[1-9]/' ; R=${PIPESTATUS[0]}
kill $W; [ ! -e /swap2 ] || { sudo -n swapoff /swap2 && sudo -n rm -f /swap2; }; echo "exit $R; $(tr '\n' ' ' < "$CG/memory.events" 2>/dev/null)"; sudo -n dmesg 2>/dev/null | grep -iE "out of memory|oom|killed process" | tail -8; ccache -s; df -h /b; [ -f out/error.log ] && tail -60 out/error.log
exit "$R"
