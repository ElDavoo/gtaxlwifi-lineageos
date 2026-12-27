#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: build.sh TOP MINUTES TARGETS...   - builds until it is done (exit 0) or the time is over (exit 124); what was compiled stays in ccache for the next run
set -uo pipefail
TOP=$1; T=$2; shift 2; cd "$TOP" || exit 1
export USE_CCACHE=1 CCACHE_EXEC=/usr/bin/ccache CCACHE_DIR=${CCACHE_DIR:-/b/ccache} CCACHE_COMPILERCHECK=content CCACHE_SLOPPINESS=time_macros,include_file_mtime,include_file_ctime,file_macro CCACHE_NOHASHDIR=1
export ALLOW_MISSING_DEPENDENCIES=true NINJA_HIGHMEM_NUM_JOBS=1 GOGC=${GOGC:-40} BUILD_BROKEN_DISABLE_BAZEL=1 _JAVA_OPTIONS=-Xmx5g LC_ALL=C
ccache -M ${CCACHE_SIZE:-9G} > /dev/null; ccache -z > /dev/null
# no closed files: what the trees of the devices ask for then has to exist, empty
if [ ! -d vendor/samsung/gtaxlwifi ]; then mkdir -p vendor/samsung/gtaxlwifi; : > vendor/samsung/gtaxlwifi/gtaxlwifi-vendor.mk; : > vendor/samsung/gtaxlwifi/BoardConfigVendor.mk; fi
( while sleep 300; do echo "== $(date +%T) load $(cut -d' ' -f1 /proc/loadavg), memory $(free -g | awk '/Mem/{print $3"/"$2} /Swap/{print "swap "$3}' | tr '\n' ' '), free $(df --output=avail -BG /b | tail -1), ccache $(ccache -s 2>/dev/null | grep -m1 -i hits | tr -s ' ')"; done ) & W=$!
timeout -s INT "${T}m" bash -c 'source build/envsetup.sh > /dev/null; lunch '"${LUNCH:-lineage_gtaxlwifi-cp2a-userdebug}"' && m -j'"${JOBS:-5}"' "$@"' _ "$@" 2>&1 | grep --line-buffered -vE '^\[ *[0-9]+% [0-9]*[1-9]/' ; R=${PIPESTATUS[0]}
kill $W; ccache -s; df -h /b; [ -f out/error.log ] && tail -60 out/error.log
exit "$R"
