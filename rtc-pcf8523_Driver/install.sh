#!/bin/bash
set -euo pipefail

if (( EUID != 0 )); then
    echo 'Run this installer with sudo.' >&2
    exit 1
fi
script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
kernel_release=$(uname -r)
module="$script_dir/rtc-pcf8523.ko"
if [[ ! -f "$module" ]]; then
    echo "Build first as your normal user: make -C '$script_dir'" >&2
    exit 1
fi
module_release=$(modinfo -F vermagic "$module")
if [[ ${module_release%% *} != "$kernel_release" ]]; then
    echo "Module targets ${module_release%% *}; running kernel is $kernel_release. Rebuild first." >&2
    exit 1
fi
if [[ $(cat /sys/bus/i2c/devices/i2c-7/name) != c250000.i2c ]]; then
    echo 'Unexpected I2C bus mapping; stopping.' >&2
    exit 1
fi

# Never overwrite the battery-backed clock with an unverified system time.
if ! time_synchronized=$(timedatectl show --property=NTPSynchronized --value); then
    echo 'Cannot verify system clock synchronization; installation stopped before changing the RTC.' >&2
    exit 1
fi
if [[ "$time_synchronized" != yes ]]; then
    echo 'System clock is not synchronized; installation stopped before changing the RTC.' >&2
    echo 'Enable network time with: sudo timedatectl set-ntp true' >&2
    echo 'Wait for timedatectl status to report "System clock synchronized: yes", then rerun this installer.' >&2
    exit 1
fi

install -D -m 0644 "$module" "/lib/modules/$kernel_release/updates/rtc-pcf8523.ko"
depmod -a "$kernel_release"
# Verify hardware binding and initialize the RTC before enabling boot restoration.
bash "$script_dir/register-rtc.sh"

rtc_paths=(/sys/bus/i2c/devices/7-0068/rtc/rtc*)
rtc_device="/dev/$(basename "${rtc_paths[0]}")"
echo "Initializing $rtc_device from the synchronized system clock (UTC)."
if ! hwclock --rtc="$rtc_device" --systohc --utc; then
    echo 'Driver installed, but writing the RTC time failed.' >&2
    exit 1
fi
if ! hwclock --rtc="$rtc_device" --show --utc; then
    echo 'Driver installed, but reading back the initialized RTC failed.' >&2
    exit 1
fi
install -D -m 0755 "$script_dir/register-rtc.sh" /usr/local/sbin/jetson-pcf8523-register
install -D -m 0755 "$script_dir/restore-rtc.sh" /usr/local/sbin/jetson-pcf8523-restore
install -D -m 0755 "$script_dir/sync-rtc.sh" /usr/local/sbin/jetson-pcf8523-sync
install -D -m 0644 "$script_dir/jetson-pcf8523.service" /etc/systemd/system/jetson-pcf8523.service
install -D -m 0644 "$script_dir/jetson-pcf8523-sync.service" /etc/systemd/system/jetson-pcf8523-sync.service
install -D -m 0644 "$script_dir/jetson-pcf8523-sync.timer" /etc/systemd/system/jetson-pcf8523-sync.timer
systemctl daemon-reload
# Remove the previous multi-user.target link and enable the new early-boot unit.
systemctl reenable jetson-pcf8523.service
systemctl enable --now jetson-pcf8523-sync.timer

echo "Driver installed; RTC initialized and read back successfully. RTC: $rtc_device"
echo 'Automatic registration and system-clock restoration enabled for the next boot.'
echo 'Automatic RTC refresh enabled: checks every 5 minutes and writes only when system time reports synchronized.'
