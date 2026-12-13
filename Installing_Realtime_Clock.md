# Installing a PCF8523 Real-Time Clock on the Jetson Orin NX

This guide covers wiring a battery-backed PCF8523 RTC, installing its Linux
driver, initializing its time, and using it to set the Jetson's system clock
at startup without an internet connection.

The software in this repository was prepared for this configuration:

| Component | Configuration |
| --- | --- |
| Jetson | Orin NX on the NVIDIA P3768 reference carrier |
| Operating system | Ubuntu 22.04.5 LTS, Jetson Linux L4T R36.5.2 |
| Kernel | `5.15.199-tegra` |
| RTC | PCF8523, I²C address `0x68` |
| I²C adapter | Bus 7, `c250000.i2c` |
| External RTC device | `/dev/rtc2` on this system; numbering can change |

The installer checks this adapter mapping. For another carrier or kernel,
verify the wiring and driver compatibility before using these scripts.

## 1. Prepare the hardware

You need a PCF8523 breakout that supports 3.3 V power and logic, a compatible
backup battery, and four jumper wires. Solder the breakout's header pins if
they are not already fitted, and inspect the joints for bridges.

Install the battery with the polarity marked on the holder. Use the battery
type specified by your breakout's manufacturer; the Adafruit PCF8523 board
uses a 3 V CR1220. The battery powers timekeeping while the Jetson is off.
[Adafruit battery instructions](https://learn.adafruit.com/adafruit-pcf8523-real-time-clock/real-time-clock).

Shut down the Jetson and disconnect its power before attaching wires:

```bash
sudo poweroff
```

Locate pin 1 using the carrier board's markings and pinout. The numbers below
are **physical positions on the 40-pin expansion header**, not GPIO numbers.

| PCF8523 breakout pin | Jetson physical pin | Function |
| --- | --- | --- |
| VCC / VIN, as labeled on your board | **1** | 3.3 V power |
| SDA | **3** | I²C data |
| SCL | **5** | I²C clock |
| GND | **6** | Common ground |
| SQW / INT | Leave unconnected | Optional square-wave or interrupt output |

The P3768 header exposes bus 7 on pins 3 and 5. Check the
[header pinout](https://jetsonhacks.com/nvidia-jetson-orin-nano-gpio-header-pinout/)
and [NVIDIA carrier hardware documentation](https://docs.nvidia.com/jetson/orin-nano-devkit/user-guide/latest/hardware_layout.html)
when identifying the connector and pin orientation.

Power the breakout from **3.3 V**. Any I²C pull-ups must connect to 3.3 V;
check your breakout's schematic for existing pull-ups. Keep the wires short
and secure the board so its contacts cannot touch the carrier or heatsink.
The [Adafruit pin descriptions](https://learn.adafruit.com/adafruit-pcf8523-real-time-clock/pinouts)
identify the power, I²C, and optional SQW connections.

SQW is unnecessary for reading the date/time or restoring system time at
boot. The software here does not configure square-wave output or GPIO pulse
capture. An already soldered SQW header pin can remain unconnected.

Reconnect power and start the Jetson after checking the four connections.

## 2. Prepare the software

Run the following commands on the Jetson. Start in this repository:

```bash
cd ~/SoftwareDev/Jetson_Setup_Quirks
sudo apt update
sudo apt install build-essential i2c-tools kmod util-linux
```

Check the running kernel, L4T release, and installed build headers:

```bash
uname -r
cat /etc/nv_tegra_release
ls -l "/lib/modules/$(uname -r)/build/Module.symvers"
```

The headers and `Module.symvers` must match the **running kernel**. They
were already present on this device. If missing, install NVIDIA's matching
`nvidia-l4t-kernel-headers` package for your L4T release and repeat the check.
An external module uses the installed kernel's build information and symbol
versions. [Linux external-module documentation](https://docs.kernel.org/kbuild/modules.html).

## 3. Check the I²C connection

List the adapters, confirm bus 7, then probe only the RTC's address:

```bash
sudo i2cdetect -l
cat /sys/bus/i2c/devices/i2c-7/name
sudo i2cdetect -y -r 7 0x68 0x68
```

The adapter name should be `c250000.i2c` for these scripts.

| Scan result at `0x68` | Meaning |
| --- | --- |
| `68` | A device acknowledges this address; verify that it is your PCF8523. |
| `UU` | Linux has claimed the address; inspect the existing device. |
| `--` | No response; check power, ground, SDA/SCL, and the bus mapping. |

The PCF8523 uses fixed address `0x68`, so another device with that address
cannot share the same bus. An address response alone does not identify the
chip. [PCF8523 pinout and address](https://learn.adafruit.com/adafruit-pcf8523-real-time-clock/pinouts).

If a client already exists, inspect it:

```bash
cat /sys/bus/i2c/devices/7-0068/name
readlink -f /sys/bus/i2c/devices/7-0068/driver
```

Before registration, these paths may not exist. The installer creates the
client when needed and reuses an existing `pcf8523` client.

## 4. Synchronize the system clock

Connect the Jetson to the internet and enable network time:

```bash
sudo timedatectl set-ntp true
timedatectl status
```

Wait until the output includes:

```text
System clock synchronized: yes
```

Confirm the displayed date and time are correct. The installer requires
`NTPSynchronized=yes` before making changes, because it will copy system
time into the battery-backed RTC. Initial installation requires this
synchronization; later startup restoration can work offline.

## 5. Build and install the driver

On this device, the kernel configuration reports
`# CONFIG_RTC_DRV_PCF8523 is not set`, and the original installation had no
`rtc-pcf8523` module. This repository builds the upstream Linux stable
v5.15.199 driver as a separate module against the installed headers.

Build as your normal user, then run the installer with `sudo`:

```bash
make -C rtc-pcf8523_Driver
sudo bash rtc-pcf8523_Driver/install.sh
```

The installer:

1. Checks the module's kernel release, adapter mapping, and system clock synchronization.
2. Installs `rtc-pcf8523.ko` under `/lib/modules/$(uname -r)/updates/` and runs `depmod`.
3. Loads the driver, registers `pcf8523` at bus 7/address `0x68` if needed, and verifies binding.
4. Finds the assigned RTC device, writes synchronized system time to it in UTC, and reads it back.
5. Installs the startup helpers and enables `jetson-pcf8523.service` for early boot.
6. Starts `jetson-pcf8523-sync.timer` to refresh the RTC from synchronized system time every five minutes.

A successful run ends with messages like:

```text
Driver installed; RTC initialized and read back successfully. RTC: /dev/rtc2
Automatic registration and system-clock restoration enabled for the next boot.
Automatic RTC refresh enabled: checks every 5 minutes and writes only when system time reports synchronized.
```

If the module is already built for the running kernel, rerunning just the
installer applies updated scripts and initializes the RTC again. It enables
boot restoration without restarting that restoration service immediately.

See the [driver README](rtc-pcf8523_Driver/README.md),
[installer](rtc-pcf8523_Driver/install.sh), and
[startup service](rtc-pcf8523_Driver/jetson-pcf8523.service) for the implementation.

## 6. Verify the RTC and startup restoration

Check the registered device name and read the external clock:

```bash
cat /sys/class/rtc/rtc2/name
sudo hwclock --rtc=/dev/rtc2 --show --utc --noadjfile
date --utc
systemctl is-enabled jetson-pcf8523.service
```

The name should identify `rtc-pcf8523` at `7-0068`, and the two times should
be close. Replace `/dev/rtc2` and `rtc2` if the installer reports another number.
The startup scripts discover this number automatically through `7-0068`.

When ready, reboot:

```bash
sudo reboot
```

After startup, inspect the service:

```bash
systemctl status jetson-pcf8523.service
sudo journalctl -b -u jetson-pcf8523.service --no-pager
```

Expect `active (exited)` with a successful exit status and a message like:

```text
System time restored from PCF8523 (/dev/rtc2).
```

During boot, the service registers the RTC and reads its time before setting
the system clock. It runs after `fake-hwclock.service` and before
`systemd-timesyncd.service`. Network time remains available to refine the
system clock when online. An invalid or unreadable RTC makes the service
fail without restoring time, while boot can continue.

The kernel still selects its internal `rtc0` for its own RTC operations.
`/dev/rtc` and the RTC time shown by `timedatectl` may therefore refer to
the internal clock. Use the explicit PCF8523 device path and startup log
to check the external RTC. Restoration happens during early userspace
startup, after the kernel has booted.

## 7. Test battery-backed operation

1. Complete installation and verify that the external RTC reads correctly.
2. Shut down cleanly with `sudo poweroff` and disconnect Jetson power.
3. Leave the RTC battery installed and wait a few minutes.
4. Disconnect Ethernet and prevent Wi-Fi from reconnecting for this test.
5. Power up and check `date --utc` and the startup service log before reconnecting to the network.

The time should include the elapsed power-off interval, and the service log
should confirm restoration from the PCF8523. This test verifies both battery
retention and startup restoration without NTP masking an incorrect RTC.

## 8. Keep the RTC synchronized automatically

The installer enables `jetson-pcf8523-sync.timer`, which first runs about two
minutes after boot and then every five minutes. The associated service checks
that `timedatectl` reports `NTPSynchronized=yes`, writes system time to the
PCF8523 in UTC, and reads it back. If clock synchronization cannot be verified
or the system is unsynchronized, it skips the write and retries later. RTC
write/read failures are reported in the service log. The timer uses
[monotonic intervals](https://www.freedesktop.org/software/systemd/man/249/systemd.timer.html).

This provides both directions automatically: **RTC → system at boot**, then
**synchronized system → RTC periodically**. After reconnecting to the network,
allow time for NTP to synchronize and for the next timer tick. The check uses
the system clock's reported synchronization state, which can persist after
a network disconnect; it does not test live internet connectivity.

To apply this update to an existing installation, rerun the installer while
system time is synchronized. No module rebuild or reboot is required to start
the periodic updates:

```bash
sudo bash rtc-pcf8523_Driver/install.sh
```

Check the next scheduled run and recent results:

```bash
systemctl list-timers --all jetson-pcf8523-sync.timer
sudo journalctl -b -u jetson-pcf8523-sync.service --no-pager
```

After a successful update, expect a message such as:

```text
PCF8523 (/dev/rtc2) updated from synchronized system time.
```

For an immediate update with the same synchronization check:

```bash
sudo systemctl start jetson-pcf8523-sync.service
```

To refresh the RTC manually, confirm system time is correct and synchronized,
then run:

```bash
sudo hwclock --rtc=/dev/rtc2 --systohc --utc
sudo hwclock --rtc=/dev/rtc2 --show --utc --noadjfile
```

To set the system clock immediately from a known valid external RTC:

```bash
sudo hwclock --rtc=/dev/rtc2 --hctosys --utc --noadjfile
```

`--systohc` copies **system → RTC**. `--hctosys` copies **RTC → system**.
Keep the RTC in UTC; Linux handles the displayed local timezone.

## 9. Troubleshooting

| Symptom | Check or action |
| --- | --- |
| No response at `0x68` | Power off before checking wiring, battery holder orientation, and carrier pinout. Verify the adapter mapping. |
| Installer says the system clock is not synchronized | Enable NTP, wait for synchronization, and rerun installation. |
| `hwclock` reports `Invalid argument` | The RTC may have invalid time, an oscillator-stop flag, or a low battery. Rerun the installer with synchronized system time; inspect kernel logs if the error persists. |
| `modprobe` cannot find the module | Build/install for the running kernel and check the installer's output. |
| Module version mismatch or unknown symbols | Check matching kernel headers and `Module.symvers`, then rebuild. |
| Startup service fails | Inspect the service and kernel logs below for driver, bus, or RTC read errors. |
| Periodic RTC updates are skipped | Check `timedatectl status`. Updates require synchronized system time; inspect the sync service log and timer status. |
| Time is lost after power removal | Check battery type, polarity, contact, and voltage; repeat initialization and the offline power-cycle test. |

Collect diagnostics with:

```bash
sudo journalctl -b -u jetson-pcf8523.service --no-pager
sudo journalctl -b -u jetson-pcf8523-sync.service --no-pager
sudo journalctl -k -b --no-pager | grep -iE 'pcf8523|rtc'
modinfo rtc-pcf8523
```

After a kernel update and booting into the new kernel, rebuild and reinstall
against its matching headers while network time is synchronized:

```bash
make -C rtc-pcf8523_Driver clean
make -C rtc-pcf8523_Driver
sudo bash rtc-pcf8523_Driver/install.sh
```

Recheck restoration after reboot. The
[driver README](rtc-pcf8523_Driver/README.md) also includes removal instructions.
