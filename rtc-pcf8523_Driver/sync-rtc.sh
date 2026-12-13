#!/bin/bash
set -euo pipefail

# Network access alone does not establish that the system time is correct.
if ! time_synchronized=$(timedatectl show --property=NTPSynchronized --value); then
    echo 'Skipping PCF8523 update: cannot verify system clock synchronization.'
    exit 0
fi
if [[ "$time_synchronized" != yes ]]; then
    echo 'Skipping PCF8523 update: system clock is not synchronized.'
    exit 0
fi

# Select the external clock explicitly; the default /dev/rtc is internal.
device=/sys/bus/i2c/devices/7-0068
if [[ ! -L "$device/driver" || $(basename "$(readlink -f "$device/driver")") != rtc-pcf8523 ]]; then
    echo 'PCF8523 driver is not bound; RTC time was not changed.' >&2
    exit 1
fi

for rtc in "$device"/rtc/rtc*; do
    [[ -d "$rtc" ]] || continue
    rtc_device="/dev/$(basename "$rtc")"
    if ! hwclock --rtc="$rtc_device" --systohc --utc --noadjfile; then
        echo "Failed to update PCF8523 ($rtc_device) from system time." >&2
        exit 1
    fi
    if ! hwclock --rtc="$rtc_device" --show --utc --noadjfile; then
        echo "PCF8523 ($rtc_device) was written, but read-back failed." >&2
        exit 1
    fi
    echo "PCF8523 ($rtc_device) updated from synchronized system time."
    exit 0
done
echo 'No PCF8523 RTC device found; RTC time was not changed.' >&2
exit 1
