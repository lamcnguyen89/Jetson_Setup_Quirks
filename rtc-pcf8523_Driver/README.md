# PCF8523 module for this Jetson Orin NX

Prepared on December 13, 2026 for L4T R36.5.2, kernel `5.15.199-tegra`.
The running kernel has `CONFIG_RTC_DRV_PCF8523` disabled, but matching
headers and `Module.symvers` are installed. This builds the upstream driver
as an external module without replacing the kernel.

`rtc-pcf8523.c` is unchanged from Linux stable v5.15.199 and retains its
`GPL-2.0-only` license and copyright notice:
<https://github.com/gregkh/linux/blob/v5.15.199/drivers/rtc/rtc-pcf8523.c>.

Build as your normal user, then install from a local terminal:

```bash
make -C rtc-pcf8523_Driver
sudo bash rtc-pcf8523_Driver/install.sh
```

The installer checks the module's kernel release and requires
`timedatectl` to report `NTPSynchronized=yes` before making changes.
If the system clock is not synchronized, enable network time with
`sudo timedatectl set-ntp true`, wait for `timedatectl status` to report
`System clock synchronized: yes`, then rerun the installer.

It installs the module under
`/lib/modules/$(uname -r)/updates/`, runs `depmod`, loads it, and checks that
the driver binds to `7-0068`. It reuses the existing `pcf8523` registration.
It checks that bus 7 is still `c250000.i2c` and enables
`jetson-pcf8523.service` to load the module, register the device, and restore
the system time from it early on subsequent boots. It does not edit the
bootloader or device tree. Installation initializes the external RTC;
system-clock restoration takes effect on the next boot.

The installer finds the actual RTC device path, writes the synchronized
system time to it in UTC, then reads it back to verify success. This also
initializes a new RTC whose time was previously invalid. A write or
read-back failure makes the installer exit with an error. Rerunning the
installer refreshes the RTC from the system clock again.

It also installs and starts `jetson-pcf8523-sync.timer`. Starting about two
minutes after boot and repeating every five minutes, its service checks
`NTPSynchronized=yes`, copies system time to the PCF8523 in UTC, and reads
it back. Unsynchronized or unavailable clock status skips the write and
retries on a later tick. Failed RTC writes or reads are logged as errors.
The timer uses [monotonic intervals](https://www.freedesktop.org/software/systemd/man/249/systemd.timer.html),
so clock corrections do not change its interval. Reconnecting to the network
does not write immediately; allow time for NTP to synchronize and for the
next timer tick. A synchronized status reflects the system clock's state;
it is not a live network-connectivity test.

To repeat the time initialization manually if needed:

```bash
sudo hwclock --rtc=/dev/rtc2 --systohc --utc
sudo hwclock --rtc=/dev/rtc2 --show --utc
```

Replace `/dev/rtc2` if the installer reports a different number, and
confirm the system time is correct before writing it. Battery retention
still needs a complete power-off test.

## Use the PCF8523 at startup

Rerun the installer to enable startup restoration (no module rebuild is
needed if it is already built for the running kernel):

```bash
sudo bash rtc-pcf8523_Driver/install.sh
```

At boot, `jetson-pcf8523.service` runs after local filesystems, module
loading, udev coldplug, and `fake-hwclock.service`, and before
`systemd-timesyncd.service`, `time-set.target`, and `sysinit.target`. It
loads/registers the PCF8523, discovers its actual `/dev/rtcN` path via
`7-0068`, verifies that its time can be read, and restores the system
clock with `hwclock --hctosys --utc --noadjfile`. An unreadable or invalid
RTC time makes the service fail without setting the system clock; the
boot can continue, and network time remains enabled. This ordering uses
systemd's [time-set.target](https://www.freedesktop.org/software/systemd/man/249/systemd.special.html)
and allows [systemd-timesyncd](https://www.freedesktop.org/software/systemd/man/249/systemd-timesyncd.service.html)
to refine the clock when online.

The installer initializes the RTC before enabling restoration and does
not restart the restoration service during installation. It migrates the
old `multi-user.target` enablement to `sysinit.target`. The startup helper
only reads the RTC. The separate sync timer refreshes the board only while the
system clock reports synchronized. It does not start or restart the boot
restoration service when writing the RTC.

After reboot, verify that restoration succeeded:

```bash
systemctl status jetson-pcf8523.service
sudo journalctl -b -u jetson-pcf8523.service --no-pager
date --utc
sudo hwclock --rtc=/dev/rtc2 --show --utc --noadjfile
systemctl list-timers --all jetson-pcf8523-sync.timer
sudo journalctl -b -u jetson-pcf8523-sync.service --no-pager
```

The log should contain `System time restored from PCF8523 (/dev/rtc2).`
Use the actual RTC number from the log if different. For a battery test,
shut down cleanly, remove Jetson power for a few minutes, and boot without
network connectivity; check the service log and time before reconnecting.

This kernel still selects internal `rtc0` for its own automatic RTC
operations, and `timedatectl` may show the internal RTC time. The startup
service explicitly selects the PCF8523; `/dev/rtc` is not changed. This
restores time during early userspace startup, after the kernel has booted.

For an immediate manual restoration, with a known valid external RTC time:

```bash
sudo hwclock --rtc=/dev/rtc2 --hctosys --utc --noadjfile
```

The external module must be rebuilt and installed for each new kernel.
If module loading fails, inspect `sudo journalctl -k -b` and
`systemctl status jetson-pcf8523.service`. Do not force-load a mismatched
module. Build and registration follow the Linux documentation for
[external modules](https://docs.kernel.org/kbuild/modules.html) and
[I2C instantiation](https://docs.kernel.org/i2c/instantiating-devices.html).

To remove this installation (after stopping any applications using the RTC):

```bash
sudo systemctl disable --now jetson-pcf8523-sync.timer
sudo systemctl stop jetson-pcf8523-sync.service
sudo systemctl disable --now jetson-pcf8523.service
# This removes the sysfs registration; do not use for a device-tree-created device.
echo 0x68 | sudo tee /sys/bus/i2c/devices/i2c-7/delete_device
sudo modprobe -r rtc-pcf8523
sudo rm -f /etc/systemd/system/jetson-pcf8523.service \
  /etc/systemd/system/jetson-pcf8523-sync.service \
  /etc/systemd/system/jetson-pcf8523-sync.timer \
  /usr/local/sbin/jetson-pcf8523-register \
  /usr/local/sbin/jetson-pcf8523-restore \
  /usr/local/sbin/jetson-pcf8523-sync \
  "/lib/modules/$(uname -r)/updates/rtc-pcf8523.ko"
sudo depmod -a
sudo systemctl daemon-reload
```
