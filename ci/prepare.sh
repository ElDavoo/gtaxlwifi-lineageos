#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Makes room on a GitHub runner: 122 GB instead of 85, as a compressed volume at /b, and swap for the analysis step of the build
set -euo pipefail
sudo rm -rf /usr/share/dotnet /usr/local/lib/android /opt/ghc /opt/hostedtoolcache /usr/share/swift /usr/local/.ghcup /usr/local/share/boost /usr/lib/jvm /usr/share/miniconda /opt/microsoft /opt/google /opt/az /usr/local/julia* /usr/local/share/powershell /usr/local/share/chromium
sudo rm -rf /usr/local/share/vcpkg /home/linuxbrew /usr/lib/google-cloud-sdk /usr/local/aws-cli /usr/local/aws-sam-cli /usr/local/lib/node_modules /usr/local/n /usr/local/go /opt/pipx /usr/share/gradle* /usr/share/kotlinc /usr/lib/mono /usr/lib/dotnet /usr/local/share/*driver* /usr/share/az_* /usr/lib/llvm-* /usr/lib/firefox /var/lib/mysql /var/lib/postgresql
sudo docker image prune -af > /dev/null 2>&1 || true
sudo swapoff -a; sudo rm -f /swapfile
sudo apt-get -qq update
sudo apt-get -qq install -y bc bison build-essential btrfs-progs ccache curl flex fontconfig git git-lfs gcc-aarch64-linux-gnu libelf-dev libssl-dev libxml2-utils lz4 openjdk-21-jdk-headless python3 python3-mako python3-ply python3-yaml python3-protobuf rsync unzip zip zlib1g-dev zstd > /dev/null
sudo ln -sf python3 /usr/bin/python
# 12 GB stay. /swap1 is for the analysis step only, build.sh gives its room to /b afterwards
for x in "swap 12" "swap1 20"; do set -- $x; sudo fallocate -l $2G /$1; sudo chmod 600 /$1; sudo mkswap -q /$1; sudo swapon -p 10 /$1; done
# What goes there is compressed in memory first, and most of it stays there: the analysis step has 40 GB of small objects and visits all of them again and again to find what it can throw away
for x in compressor=zstd max_pool_percent=60 enabled=Y; do echo ${x#*=} | sudo tee /sys/module/zswap/parameters/${x%=*} > /dev/null || true; done
FREE=$(($(df --output=avail -BG / | tail -1 | tr -dc 0-9) - 4))
sudo truncate -s ${FREE}G /b.img; sudo mkfs.btrfs -q -m single -d single /b.img
# no nodatasum: btrfs does not compress files without checksums
sudo mkdir -p /b; sudo mount -o loop,compress-force=zstd:3,noatime,discard=async /b.img /b
sudo chown "$USER" /b
# Some runners have a second disk at /mnt: its room joins /b
if mountpoint -q /mnt; then
	sudo rm -f /mnt/swapfile
	MORE=$(($(df --output=avail -BG /mnt | tail -1 | tr -dc 0-9) - 2))
	if [ "$MORE" -gt 10 ]; then
		sudo truncate -s ${MORE}G /mnt/b2.img; sudo btrfs device add -q "$(sudo losetup -f --show /mnt/b2.img)" /b
		echo "$MORE GB of /mnt for /b"
	fi
fi
# the sandbox of the build needs user namespaces
sudo sysctl -qw kernel.apparmor_restrict_unprivileged_userns=0 vm.swappiness=100 vm.page-cluster=0 vm.watermark_scale_factor=100 vm.max_map_count=1048576 fs.inotify.max_user_watches=1048576
# the runner's own programs must not be swapped out by the build, or GitHub gives the machine up in the middle of the analysis
U=$(cut -d: -f3 /proc/self/cgroup | tail -1); echo "the runner is in $U"
for x in system.slice:1536M "${U##*/}":1G; do sudo systemctl set-property --runtime "${x%:*}" MemoryLow="${x#*:}" || true; done
# what else takes room: for the next time
sudo du -xsh /usr/local/* /usr/lib/* /usr/share/* /opt/* /home/* /var/lib/* 2> /dev/null | sort -h | tail -12 || true
free -g; df -h / /b /mnt
sudo touch /b.stamp        # for the time that is left
