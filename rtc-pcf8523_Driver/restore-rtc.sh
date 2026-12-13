#!/bin/bash
set -euo pipefail

# Discover the external clock by its I2C device, since rtcN can change.
device=/sys/bus/i2c/devices/7-0068
if [[ ! -L "$device/driver" || $(basename "$(readlink -f "$device/driver")") != rtc-pcf8523 ]]; then
    echo 'PCF8523 driver is not bound; system time was not changed.' >&2
    exit 1
fi

for rtc in "$device"/rtc/rtc*; do
    [[ -d "$rtc" ]] || continue
    rtc_device="/dev/$(basename "$rtc")"
    # Invalid time / oscillator-stop / low-battery errors must stop restoration.
    if ! hwclock --rtc="$rtc_device" --show --utc --noadjfile; then
        echo "Cannot read a valid time from $rtc_device; system time was not changed." >&2
        exit 1
    fi
    if ! hwclock --rtc="$rtc_device" --hctosys --utc --noadjfile; then
        echo "Failed to restore system time from $rtc_device." >&2
        exit 1
    fi
    echo "System time restored from PCF8523 ($rtc_device)."
    exit 0
done
echo 'No PCF8523 RTC device found; system time was not changed.' >&2
exit 1
