#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: sync.sh TOP STATE   - the sources, only the newest state, in portions: the git data of each is deleted at once, or everything would be there twice.
# STATE/manifest.xml has the revisions of the run before and is followed; without it, it is written
set -euo pipefail; trap 'echo "failed in line $LINENO: $BASH_COMMAND"' ERR
HERE=$(cd "$(dirname "$0")/.." && pwd); TOP=$1; STATE=$2; mkdir -p "$TOP" ~/bin; cd "$TOP"; : > /tmp/revs; : > /tmp/patched
curl -sf https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo; chmod +x ~/bin/repo; export PATH=~/bin:$PATH
git config --global user.name ci; git config --global user.email ci@example.org; git config --global color.ui false; git lfs install > /dev/null
repo init -q -u https://github.com/LineageOS/android.git -b lineage-24.0 --depth=1 --git-lfs 2>&1 | tail -15
if [ -f "$STATE/manifest.xml" ]; then
	# states written before 29 December 2026 name the default branch for projects whose remote has its own (AOSP's tags)
	# and pin our own projects to the commits of that run: they follow their branches of this device's manifest again, as a new run does
	python3 -I - "$STATE/manifest.xml" "$HERE/${MANIFEST:-local_manifests/gtaxlwifi.xml}" << 'END'
import sys, xml.etree.ElementTree as E
tree = E.parse(sys.argv[1]); root = tree.getroot()
own = {r.get('name'): r.get('revision') for r in root.iter('remote') if r.get('revision')}
default = root.find('default').get('revision')
branch = {p.get('path') or p.get('name'): p.get('revision') for p in E.parse(sys.argv[2]).getroot().iter('project') if p.get('revision')}
for p in root.iter('project'):
    if p.get('remote') in own and p.get('upstream') == default:
        p.set('upstream', own[p.get('remote')])
    path = p.get('path') or p.get('name')
    if (p.get('name') or '').startswith(('ElDavoo/', 'alessandro-fontana/')) and path in branch:
        p.set('revision', branch[path])
tree.write(sys.argv[1], encoding='UTF-8', xml_declaration=True)
END
	cp "$STATE/manifest.xml" .repo/manifests/pinned.xml; repo init -q -m pinned.xml --depth=1 --git-lfs 2>&1 | tail -15
else
	mkdir -p .repo/local_manifests; cp "$HERE"/${MANIFEST:-local_manifests/gtaxlwifi.xml} .repo/local_manifests/
fi
# not needed for a device: tools for other hosts, emulators, other devices, their kernels. Prebuilt tools come last and one by one: they are the large ones
repo manifest -o /tmp/manifest.xml > /dev/null 2>&1
python3 - > /tmp/projects << 'END'
import re, xml.etree.ElementTree as E
no = re.compile(r'prebuilts/(android-emulator|qemu-kernel|remoteexecution-client|.*(darwin|musl|mingw32))|kernel/prebuilts/|device/google/(?!cuttlefish$)|device/generic/(goldfish|car|uml)|toolchain/(?!pgo-profiles)|external/chromium-webview/prebuilt/x86|hardware/(qcom-caf|qcom|nxp|broadcom/(?!libbt))/|prebuilts/abi-dumps/|prebuilts/vndk/|prebuilts/clang/kernel/|prebuilts/module_sdk/|tools/netsim')
l = [(p.get('path') or p.get('name'), p.get('name'), p.get('groups') or '') for p in E.parse('/tmp/manifest.xml').getroot().iter('project')]
l = [(a, b) for a, b, g in l if 'notdefault' not in re.split('[, ]+', g) and not no.match(a)]
for a, b in sorted(l, key=lambda x: (x[0].startswith('prebuilts/'), x[0])): print(a, b)
END
echo "$(wc -l < /tmp/projects) projects"
rm -f /tmp/part.*; grep -v '^prebuilts/' /tmp/projects | split -l 60 - /tmp/part.a; grep '^prebuilts/' /tmp/projects | split -a 3 -l 1 - /tmp/part.p

# several versions of the compilers are in one project, one of each is used
prune() {
	local top=$1 used; [ -d "$top" ] || return 0
	used=$(grep -rhoE "$2" build/soong/cc/config build/soong/rust/config build/make/core vendor/lineage/{config,build} device/samsung 2> /dev/null | sort -u || true)
	used="$used $(find "$top" -maxdepth 3 -type l -printf '%l\n' | grep -oE "$2" | sort -u || true)"
	[ "$(echo "$used" | wc -w)" -gt 0 ] || { echo "no version found for $top, all stay"; return 0; }
	for d in "$top"/*/; do
		d=$(basename "$d"); echo "$d" | grep -qxE "$2" || continue
		echo "$used" | tr ' ' '\n' | grep -qxF "$d" && echo "$top: keeps $d" || rm -rf "${top:?}/$d"
	done
}

for p in /tmp/part.*; do
	cut -d' ' -f1 "$p" > /tmp/paths
	for try in 1 2 3 4; do
		# shellcheck disable=SC2046
		repo sync -q -c --no-tags --no-clone-bundle --force-sync -j$((try > 2 ? 2 : 8)) $(cat /tmp/paths) > /tmp/sync.log 2>&1 && break
		tail -5 /tmp/sync.log; [ $try = 4 ] && exit 1; sleep $((try * 20))
	done
	while read -r path name; do echo "$path $(git -C "$path" rev-parse HEAD)" >> /tmp/revs; rm -rf ".repo/projects/$path.git" ".repo/project-objects/$name.git" "$path/.git"; done < "$p"
	case $(head -1 /tmp/paths) in
	prebuilts/clang/host/linux-x86) prune prebuilts/clang/host/linux-x86 'clang-r[0-9]+[a-z]?';;
	prebuilts/rust-toolchain/linux-x86) prune prebuilts/rust-toolchain/linux-x86 '1\.[0-9]+\.[0-9]+(\.[a-z0-9]+)?'; ls prebuilts/rust-toolchain/linux-x86 | head -20;;
	prebuilts/rust) prune prebuilts/rust/linux-x86 '1\.[0-9]+\.[0-9]+(\.[a-z0-9]+)?'; rm -rf prebuilts/rust/{darwin-x86,linux-musl-x86,linux-musl-arm64,windows-x86};;
	esac
	sync -f /b; echo "$(date +%T) $(basename "$p") $(head -1 /tmp/paths): $(df --output=avail -BG /b | tail -1) free"
done
# only for its signing key: the software keymint and gatekeeper of the mainline devices are signed with it
find device/google/cuttlefish -mindepth 1 -maxdepth 1 ! -name apex -exec rm -rf {} +; find device/google/cuttlefish/apex -mindepth 1 -maxdepth 1 ! -name keys -exec rm -rf {} +
[ -f device/google/cuttlefish/apex/keys/Android.bp ] || { echo "FAILED: the keys of device/google/cuttlefish are not there"; exit 1; }
while read -r dir series; do
	for f in "$HERE"/patches/"$series"/*.patch; do
		patch -d "$dir" -p1 -s --no-backup-if-mismatch < "$f" || { echo "FAILED: $f"; exit 1; }
		sed -n 's|^+++ b/\([^\t]*\).*|\1|p' "$f" | while read -r x; do [ ! -f "$dir/$x" ] || echo "$dir/$x"; done >> /tmp/patched
	done
done << 'END'
frameworks/base                    frameworks_base
hardware/interfaces                hardware_interfaces
external/minigbm-upstream          external_minigbm-upstream
hardware/linaro/libpm              hardware_linaro_libpm
external/v4l2_codec2               external_v4l2_codec2
external/tinyhal                   external_tinyhal
packages/apps/Aperture             packages_apps_Aperture
external/mesa                      external_mesa
END
# Rust has no switch for this (C and C++: CLANG_DEFAULT_DEBUG_LEVEL in build.sh)
grep -q '"-C debuginfo=2",' build/soong/rust/config/global.go || { echo "FAILED: the debug information of Rust is set elsewhere now"; exit 1; }
sed -i 's/"-C debuginfo=2",/"-C debuginfo=0",/' build/soong/rust/config/global.go
echo build/soong/rust/config/global.go >> /tmp/patched
# The build writes build-manifest.xml with `repo manifest -r`, which needs the git data deleted above. The same manifest, with the
# revisions noted above, takes its place. The rule has no prerequisites: make runs it only while the file is missing
python3 -I - /tmp/manifest.xml /tmp/revs /tmp/build-manifest.xml << 'END'
import sys, xml.etree.ElementTree as E
tree = E.parse(sys.argv[1]); revs = dict(l.split() for l in open(sys.argv[2]) if len(l.split()) == 2)
for p in tree.getroot().iter('project'):
    path = p.get('path') or p.get('name')
    if path in revs:
        p.set('revision', revs[path])
tree.write(sys.argv[3], encoding='UTF-8', xml_declaration=True)
END
rule=vendor/lineage/build/tasks/build-manifest_xml.mk
grep -qF 'manifest -o - -r |' "$rule" || { echo "FAILED: the build-manifest rule changed"; exit 1; }
sed -i 's#REPO_TRACE=0 python3 \.repo/repo/repo manifest -o - -r#cat /tmp/build-manifest.xml#' "$rule"
grep -qF 'cat /tmp/build-manifest.xml |' "$rule" || { echo "FAILED: the build-manifest rule was not changed"; exit 1; }
# a source that still names the type removed on 29 December would explain the sepolicy failure of rounds 12 to 14: this only reports it
grep -rl gtaxllte_i2c_device device vendor hardware external 2>/dev/null | sed 's/^/source still names gtaxllte_i2c_device: /' || true
# the otatools package needs one host tool of device/generic/goldfish, which is left out above: its module alone, from ci/goldfish
if [ ! -e device/generic/goldfish ]; then mkdir -p device/generic/goldfish; cp "$HERE"/ci/goldfish/Android.bp "$HERE"/ci/goldfish/mk_combined_img.py device/generic/goldfish/; fi
# what build.sh would make at the start of the build: here, to get the old time with all the rest
if [ ! -d vendor/samsung/gtaxlwifi ]; then mkdir -p vendor/samsung/gtaxlwifi; : > vendor/samsung/gtaxlwifi/gtaxlwifi-vendor.mk; : > vendor/samsung/gtaxlwifi/BoardConfigVendor.mk; fi
# The revisions, for the run that goes on from this one. Our own projects stay at their branches: a fix gets in
if [ ! -f "$STATE/manifest.xml" ]; then
	python3 -I - /tmp/manifest.xml /tmp/revs "$STATE/manifest.xml" << 'END'
import sys, xml.etree.ElementTree as E
tree = E.parse(sys.argv[1]); revs = dict(l.split() for l in open(sys.argv[2]) if len(l.split()) == 2)
default = tree.getroot().find('default')
own = {r.get('name'): r.get('revision') for r in tree.getroot().iter('remote')}
for p in tree.getroot().iter('project'):
    path, name = p.get('path') or p.get('name'), p.get('name')
    if path not in revs or name.startswith(('ElDavoo/', 'alessandro-fontana/')):
        continue
    branch = p.get('upstream') or p.get('revision') or own.get(p.get('remote')) or (default.get('revision') if default is not None else None)
    if branch and len(branch) != 40:
        p.set('upstream', branch)
    p.set('revision', revs[path])
tree.write(sys.argv[3], encoding='UTF-8', xml_declaration=True)
END
	echo "$(grep -c . /tmp/revs) revisions noted"
fi
du -sh --apparent-size . 2>/dev/null; df -h /b
