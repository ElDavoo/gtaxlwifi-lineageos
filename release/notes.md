LineageOS 24 (Android 17) for the **Samsung Galaxy Tab A 10.1 2016 LTE (SM-T585, gtaxllte)** on a mainline Linux kernel. Unofficial build, **@VARIANT@** variant.

> **This build has not been installed on a tablet yet.** The parts in it have been running on one SM-T585, mostly as add-ons to another build; the build as a whole has not. Be ready to go back to the stock firmware.

## What is in it

| Part | What runs | State |
|---|---|---|
| Kernel | mainline Linux 7.3, [linux-exynos7870 `gtaxllte/7.3`](https://github.com/ElDavoo/linux-exynos7870/tree/gtaxllte/7.3) | |
| LTE: data, SMS, calls, VoLTE, Wi-Fi calling | [shannond](https://github.com/ElDavoo/hardware_samsung_shannond/tree/gtaxllte) instead of Samsung's RIL | data works; calls, call sound, VoLTE and Wi-Fi calling are not proven |
| GPS, GLONASS, BeiDou, Galileo with OSNMA | [open library](https://github.com/ElDavoo/open-exynos-gnss) and [open firmware](https://github.com/ElDavoo/open-exynos-gnss-firmware) | |
| Video decoder and encoder | [open firmware](https://github.com/ElDavoo/open-exynos-mfc) | |
| Wi-Fi | [open firmware](https://github.com/ElDavoo/open-qca9377-firmware), with radio tables and a calibration file taken from Samsung's stock firmware (closed) | it has been running on one SM-T585 |
| Bluetooth | patch and settings from [linux-firmware](https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git) (closed, redistributable) | the settings file loads and finds devices on an SM-T585; **pairing and sound are not tried with it** |
| **Grip (SAR) sensors** | less mobile and Wi-Fi transmit power while the tablet is held at an antenna, [how](https://github.com/ElDavoo/android_device_samsung_gtaxllte/tree/lineage-24.0/grip) | **new**: the sensors run on the kernel's `sx9500` driver. On an SM-T585 both notice a hand and Wi-Fi drops to 11 dBm on 5 GHz; the modem stayed at or below 14 dBm instead of up to 21 (tried by hand on another build, the modem with an earlier version of the grip service); **waking from sleep is not tried** |
| **Vibration motor** (the SM-T580 has none) | a [driver built next to the kernel](https://github.com/ElDavoo/android_device_samsung_gtaxllte/tree/lineage-24.0/kmod/vibrator) and LineageOS' vibrator service | **new**: driver and service ran on one SM-T585 as an add-on to another build; **nobody has confirmed the buzz yet** |
| Graphics | Mesa with three fixes: missing or black content in Firefox, and a crash of the buffer allocator | **new in this build**; tested on one SM-T585 as an add-on, not in this build |

**Samsung and Qualcomm parts:** the calibration file `board.bin` and the radio tables inside the Wi-Fi firmware come from the SM-T580's stock firmware (T580XXS5CTK1). They belong to their owners and are not covered by the open licences. The modem's own firmware and settings are not in these files: they are copied from the tablet's RADIO and EFS partitions at the first start, and both are only read.

**No certification.** Nothing here has been measured for radio or SAR compliance. The grip sensors use Samsung's thresholds and power limits, but use it at your own risk.

## Install

**Installing erases the tablet**, unless you already run a build signed with the same keys.

1. Once: convert the partition table with `gtaxlwifi-repartition.zip` of the SM-T580 port, following its [install guide](https://github.com/alessandro-fontana/gtaxlwifi-lineageos/blob/lineage-24.0/docs/INSTALL.md). On the SM-T585 the released zip drops the small `CP_DEBUG` partition; [this change](https://github.com/alessandro-fontana/gtaxlwifi-lineageos/pull/22) keeps it. Keep a copy of `EFS` first.
2. In download mode, flash `gtaxllte-boot.img` to `BOOT` and `gtaxllte-recovery.img` to `RECOVERY`.
3. In that recovery, wipe data and sideload `gtaxllte-install.zip`.

**Do not use the SM-T580 port's boot or install files** on top of this.

@KEYS@

## Sources

Device trees [gtaxllte](https://github.com/ElDavoo/android_device_samsung_gtaxllte) and [gtaxlwifi `t585`](https://github.com/ElDavoo/android_device_samsung_gtaxlwifi/tree/t585), manifest and build scripts [branch `ci`](https://github.com/ElDavoo/gtaxlwifi-lineageos/tree/ci). It builds on the [SM-T580 port](https://github.com/alessandro-fontana/gtaxlwifi-lineageos) by Alessandro Fontana.
