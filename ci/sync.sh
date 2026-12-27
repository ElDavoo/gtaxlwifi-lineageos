#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# usage: sync.sh TOP   - the sources, only the newest state, in portions: the git data of each is deleted at once, or everything would be there twice
set -euo pipefail; trap 'echo "failed in line $LINENO: $BASH_COMMAND"' ERR
HERE=$(cd "$(dirname "$0")/.." && pwd); TOP=$1; mkdir -p "$TOP" ~/bin; cd "$TOP"
curl -sf https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo; chmod +x ~/bin/repo; export PATH=~/bin:$PATH
git config --global user.name ci; git config --global user.email ci@example.org; git config --global color.ui false; git lfs install > /dev/null
repo init -q -u https://github.com/LineageOS/android.git -b lineage-24.0 --depth=1 --git-lfs 2>&1 | tail -15
mkdir -p .repo/local_manifests; cp "$HERE"/${MANIFEST:-local_manifests/gtaxlwifi.xml} .repo/local_manifests/
# not needed for a device: emulators, other devices, their kernels
repo list --all 2>&1 > /tmp/list || { tail -5 /tmp/list; exit 1; }
sed 's/ : / /' /tmp/list | grep -vE '^(prebuilts/android-emulator|kernel/prebuilts/|device/google/|device/generic/(goldfish|car|trusty|uml)|prebuilts/(gradle-plugin|manifest-merger|bundletool)|toolchain/|external/(kernel-headers-not|android-studio))' > /tmp/projects
echo "$(wc -l < /tmp/projects) projects"
split -l 60 /tmp/projects /tmp/part.
for p in /tmp/part.*; do
	cut -d' ' -f1 "$p" > /tmp/paths
	for try in 1 2 3 4; do
		# shellcheck disable=SC2046
		repo sync -q -c --no-tags --no-clone-bundle --force-sync -j$((try > 2 ? 2 : 8)) $(cat /tmp/paths) > /tmp/sync.log 2>&1 && break
		tail -5 /tmp/sync.log; [ $try = 4 ] && exit 1; sleep $((try * 20))
	done
	while read -r path name; do rm -rf ".repo/projects/$path.git" ".repo/project-objects/$name.git" "$path/.git"; done < "$p"
	echo "$(date +%T) $p: $(df --output=avail -BG /b | tail -1) free"
done
while read -r dir series; do
	for f in "$HERE"/patches/"$series"/*.patch; do patch -d "$dir" -p1 -s --no-backup-if-mismatch < "$f" || { echo "FAILED: $f"; exit 1; }; done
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
du -sh --apparent-size . 2>/dev/null; df -h /b
