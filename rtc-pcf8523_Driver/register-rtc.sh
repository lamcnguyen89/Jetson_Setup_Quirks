#!/bin/bash
set -euo pipefail

# This adapter and address were checked on this Orin NX, L4T R36.5.2.
adapter=/sys/bus/i2c/devices/i2c-7
device=/sys/bus/i2c/devices/7-0068
if [[ ! -r "$adapter/name" || $(cat "$adapter/name") != c250000.i2c ]]; then
    echo 'Expected bus 7 (c250000.i2c) is unavailable; check the carrier/bus mapping.' >&2
    exit 1
fi
if [[ -e "$device" && $(cat "$device/name") != pcf8523 ]]; then
    echo 'Bus 7 address 0x68 belongs to another device; stopping.' >&2
    exit 1
fi

modprobe rtc-pcf8523
if [[ ! -e "$device" ]]; then
    printf 'pcf8523 0x68\n' > "$adapter/new_device"
fi

if [[ ! -L "$device/driver" || $(basename "$(readlink -f "$device/driver")") != rtc-pcf8523 ]]; then
    echo 'PCF8523 did not bind. Inspect: journalctl -k -b | grep -i pcf8523' >&2
    exit 1
fi

for rtc in "$device"/rtc/rtc*; do
    if [[ -d "$rtc" ]]; then
        echo "PCF8523 registered as /dev/$(basename "$rtc")"
        exit 0
    fi
done
echo 'Driver bound, but no RTC class device was created.' >&2
exit 1
