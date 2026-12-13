# PCF8523_RTC_Battery_Board Hardware and Software Install

**Yes, the PCF8523 real-time clock (RTC) is compatible with the NVIDIA Jetson Orin NX.** It communicates over I²C, operates at 3.3 V, supports battery-backed timekeeping, and has a native Linux RTC driver (`rtc-pcf8523`\).

It is suitable for maintaining the system date and time when the Jetson is powered off or operating without an internet connection.

## 1\. Hardware compatibility

| Parameter | PCF8523 | Jetson Orin NX compatibility |
|--------|--------|--------|
| Interface | I²C | Yes |
| Supply voltage | 3.3 V supported | Yes |
| I²C logic level | 3.3 V when powered at 3.3 V | Yes, on compatible carrier |
| I²C address | `0x68` \(7-bit) | Yes |
| Battery backup | Supported | Independent of Jetson |
| Linux driver | `rtc-pcf8523` | Supported by Linux |
| Device tree support | `nxp,pcf8523` | Yes |
| Interrupt connection | Optional | Not required for timekeeping | :chatgpt-content-reference{index="7"}


## 2\. Wiring diagram

Assuming the NVIDIA Orin Nano reference carrier board with the 40-pin expansion header\:

Four-wire connection using 3.3 V power and I²C logic.

| PCF8523 | Jetson physical pin |
|--------|--------|
| VCC / VIN | Pin 1 (3.3 V) |
| SDA | Pin 3 |
| SCL | Pin 5 |
| GND | Pin 6 |
| INT / SQW | Leave disconnected |

Use I²C pull-up resistors to **3.3 V, not 5 V**\. Check whether the breakout board already includes pull-ups. The header and bus numbering may differ on third-party carrier boards. [physicalfleet.io](https://physicalfleet.io/pinout/jetson-orin-nano)[forums.developer.nvidia.com](https://forums.developer.nvidia.com/t/jetson-orin-nano-devkit-i2c-configuration/354432)

## 3\. JetPack / Linux configuration

### Step 1 — Detect the RTC

```
sudo apt install i2c-tools
sudo i2cdetect -l
sudo i2cdetect -y -r 7
```



Bus 7 is commonly used for pins 3 and 5 on JetPack 5 and 6 with the reference carrier. Verify your bus number first.

The PCF8523 should appear at address `0x68`\.

### Step 2 — Check kernel driver support

```
zcat /proc/config.gz | grep RTC_DRV_PCF8523
```



| Output | Meaning |
|--------|--------|
| `CONFIG_RTC_DRV_PCF8523=y` | Driver built into kernel |
| `CONFIG_RTC_DRV_PCF8523=m` | Loadable kernel module |
| Not set | Kernel driver needs to be enabled |

The upstream Linux kernel supports this driver, but its inclusion in your specific JetPack kernel must be verified. [github.com](https://github.com/torvalds/linux/blob/master/drivers/rtc/rtc-pcf8523.c)[github.com](https://github.com/torvalds/linux/blob/master/drivers/rtc/Kconfig)

### Step 3 — Register the RTC

For initial testing, assuming bus 7 and no existing device registration\:

```
sudo modprobe rtc-pcf8523

echo pcf8523 0x68 | sudo tee \
/sys/bus/i2c/devices/i2c-7/new_device
```



Identify the assigned RTC device\:

```
ls -l /dev/rtc*
cat /sys/class/rtc/rtc*/name
```



The external RTC may appear as `/dev/rtc2`, since the Jetson already has internal RTC devices.

### Step 4 — Set and read the RTC

Assuming the PCF8523 is assigned `rtc2` and the system time is correct\:

```
# Write system time to RTC
sudo hwclock --rtc=/dev/rtc2 --systohc --utc

# Read RTC time
sudo hwclock --rtc=/dev/rtc2 --show

# Restore system time from RTC
sudo hwclock --rtc=/dev/rtc2 --hctosys --utc
```



## 4\. Permanent device tree integration

For production deployment, add the following node under the appropriate I²C controller in the device tree\:

```
rtc@68 {
    compatible = "nxp,pcf8523";
    reg = <0x68>;
    status = "okay";
};
```



This allows the kernel to register the device automatically during boot. [linux.googlesource.com](https://linux.googlesource.com/linux/kernel/git/tip/tip/%2B/refs/heads/perf/urgent/Documentation/devicetree/bindings/rtc/nxp%2Cpcf8523.yaml?autodive=0%2F%2F%2F%2F%2F%2F%2F%2F%2F)

You will also need to configure Linux to use the external RTC as the system time source during startup and synchronize it when the system clock is corrected. Simply registering the RTC does not automatically make it the default clock.

## 5\. PCF8523 vs. internal RTC vs. DS3231

| Feature | Orin NX built-in RTC | PCF8523 | DS3231 |
|--------|--------|--------|--------|
| External RTC chip required | No | Yes | Yes |
| Battery backup | Supported via PMIC\_BBAT | Yes | Yes |
| Temperature compensation | No | No | Yes |
| Power consumption | Higher | Very low | Higher than PCF8523 |
| Timekeeping accuracy | Relatively low | Crystal dependent | High |
| Linux support | Yes | Yes | Yes |

NVIDIA specifies the Orin NX internal RTC accuracy at approximately −11 to +20 seconds per day. [forums.developer.nvidia.com](https://forums.developer.nvidia.com/t/jetson-orin-nx-hw-faq/249117)

## Recommendation

- **Built-in RTC\:** Simplest option if the carrier board exposes the `PMIC_BBAT` connection.
- **PCF8523\:** Good for low-power, battery-backed embedded systems.
- **DS3231\:** Preferable for accurate offline timekeeping over extended periods and varying temperatures.

The PCF8523 is both electrically and software compatible with the Jetson Orin NX. The remaining variables are your **carrier board model and JetPack version**, which determine the exact I²C bus, available kernel drivers, and device tree configuration.

## Why does SQW remain disconnected?

The **SQW (Square Wave) pin is an optional output**, not a required connection for RTC timekeeping.

The PCF8523 uses its internal 32.768 kHz crystal oscillator to maintain time independently. The Jetson Orin NX reads and writes the time through the I²C interface (SDA and SCL).

Leaving SQW disconnected does not affect\:

- Date and time accuracy.
- Battery-backed timekeeping.
- I²C communication.
- Linux RTC driver functionality for normal timekeeping.

## What is SQW used for?

The PCF8523 provides a programmable, open-drain square-wave output with frequencies ranging from 1 Hz to 32.768 kHz. [nxp.com](https://www.nxp.com/docs/en/data-sheet/PCF8523.pdf#page=32)[nxp.com](https://www.nxp.com/docs/en/data-sheet/PCF8523.pdf#page=33)

| Application | SQW required? |
|--------|--------|
| Reading date and time | No |
| Setting system time during boot | No |
| Maintaining time during power loss | No |
| Generating a pulse every second | Yes |
| External clock generation | Yes |
| Hardware oscillator calibration | Optional |
| Alarm-based wake-up | Interrupt configuration required |

## When would you connect it to the Jetson?

```svg
<svg viewBox="0 0 340 143" width="100%" xmlns="http://www.w3.org/2000/svg"><rect x="5" y="5" width="105" height="100" rx="7" stroke="#3979c5" fill="#3979c5" fill-opacity=".08" /><rect x="230" y="5" width="105" height="100" rx="7" stroke="#76b900" fill="#76b900" fill-opacity=".08" /><g fill="currentColor" font-size="11" text-anchor="middle" font-weight="bold"><text x="57" y="22">PCF8523</text><text x="282" y="22">Jetson Orin NX</text></g><path d="M110 79 H127 V44 H147 V79 H167 V44 H187 V79 H207 V44 H230" fill="none" stroke="#3979c5" stroke-width="2" /><g fill="currentColor" font-size="11"><text x="100" y="82" text-anchor="end">SQW</text><text x="240" y="48">GPIO input</text></g><path d="M147 44 V37 l-4 -3 8 -5 -8 -5 8 -5 -4 -3 V9" stroke="currentColor" stroke-width="1.2" fill="none" /><text x="154" y="13" font-size="10" fill="currentColor">3.3 V</text><text x="157" y="32" font-size="9" fill="currentColor">10 kΩ</text><text x="170" y="123" text-anchor="middle" font-size="11" fill="currentColor">Optional 1 Hz timing signal</text><text x="170" y="139" text-anchor="middle" font-size="10" fill="currentColor">Common ground required</text></svg>
```

Example connection assuming a 3.3 V-compatible carrier board GPIO and no existing pull-up resistor.

You could connect SQW to a Jetson GPIO input to receive periodic timing pulses or implement hardware-based timing synchronization.

However, connecting SQW alone will not automatically synchronize the Jetson system clock. Additional software configuration is required.

**For standard battery-backed RTC operation on the Jetson Orin NX, leave SQW unconnected (NC).** You can also disable the square-wave output through the PCF8523 configuration register if it is unused. Do not tie SQW directly to ground or VCC.

## Can you give a practical Use cAse for SQW?

A practical use case for the PCF8523 SQW pin with the Jetson Orin NX is **hardware-triggered sensor data acquisition at one-second intervals**\.

Suppose your Jetson is deployed as an industrial monitoring or edge AI device that records temperature, pressure, vibration, or camera data every second without an internet connection.

Instead of relying on a software timer such as Python's `time.sleep(1)`, you can configure the PCF8523 to generate a 1 Hz square-wave signal and connect it to a Jetson GPIO input.

## Example: Industrial sensor logging

```svg
<svg viewBox="0 0 340 225" width="100%" xmlns="http://www.w3.org/2000/svg"><rect x="6" y="12" width="112" height="73" rx="7" fill="#3979c5" fill-opacity=".09" stroke="#3979c5" /><rect x="211" y="12" width="122" height="190" rx="7" fill="#76b900" fill-opacity=".09" stroke="#76b900" /><rect x="6" y="139" width="112" height="63" rx="7" fill="#888888" fill-opacity=".08" stroke="#888888" /><g fill="currentColor" font-size="11" text-anchor="middle"><text x="62" y="32" font-weight="bold">PCF8523 RTC</text><text x="62" y="49">1 Hz clock</text><text x="95" y="71">SQW</text><text x="272" y="32" font-weight="bold">Jetson Orin NX</text><text x="246" y="71">GPIO IN</text><text x="62" y="162" font-weight="bold">Sensor</text><text x="62" y="180">Temperature</text></g><path d="M118 67 H130 V47 H146 V67 H162 V47 H178 V67 H211" fill="none" stroke="#3979c5" stroke-width="2" /><path d="M118 174 H205" stroke="currentColor" stroke-width="1.5" stroke-dasharray="4 3" /><path d="M199 170 L207 174 L199 178" fill="none" stroke="currentColor" stroke-width="1.5" /><path d="M272 80 V101" stroke="currentColor" stroke-width="1.5" /><rect x="223" y="101" width="98" height="35" rx="4" stroke="#888888" fill="none" /><text x="272" y="122" fill="currentColor" font-size="11" text-anchor="middle">GPIO event</text><path d="M272 136 V154" stroke="currentColor" stroke-width="1.5" /><rect x="223" y="154" width="98" height="35" rx="4" stroke="#888888" fill="none" /><text x="272" y="175" fill="currentColor" font-size="11" text-anchor="middle">Record data</text></svg>
```

---

Blue: RTC square-wave signal. Green: sensor acquisition events triggered by rising edges.

Every rising edge triggers the Jetson to acquire sensor data and store it.

| RTC pulse | Temperature | Action |
|--------|--------|--------|
| 12:00:00 | 25.2°C | Record |
| 12:00:01 | 25.3°C | Record |
| 12:00:02 | 25.1°C | Record |
| 12:00:03 | 25.4°C | Record |

The RTC provides an independent hardware timing reference, although Linux scheduling can still introduce latency in processing GPIO events. NVIDIA's GPIO library supports rising-edge detection. [github.com](https://github.com/NVIDIA/jetson-gpio)[nxp.com](https://www.nxp.com/docs/en/data-sheet/PCF8523.pdf#page=32)

## Other practical use cases

| Application | Purpose of SQW |
|--------|--------|
| Multi-camera systems | Common timing reference for external trigger circuitry |
| Multiple Jetson devices | Shared periodic timing signal |
| Hardware watchdog | Independent heartbeat reference for monitoring circuitry |
| Oscillator calibration | Measure RTC frequency drift |
| System clock calibration | Measure system clock drift relative to the RTC |
| Industrial automation | Periodic acquisition trigger |

## Is SQW necessary for your Jetson?

If your application only needs to retain the correct date and time during power loss, **SQW provides no necessary benefit.**

However, if you are designing a custom carrier board, I would route SQW to an available voltage-compatible GPIO through an optional 0 Ω resistor footprint. This allows you to enable the feature in the future without redesigning the PCB. Include an appropriate pull-up provision since SQW is an open-drain output.

## So I've already soldered a jumper pin and attached a jumper cable to the SQW line. Which GPIO pin should I attach it to on the Jetson?

Connect the PCF8523 **SQW jumper cable to physical pin 29 (GPIO01)** on the Jetson's 40-pin expansion header, assuming you are using the NVIDIA P3768 reference carrier board with your Orin NX.

Pin 29 is a general-purpose GPIO that supports input operation at 3.3 V. It does not interfere with the RTC's I²C connections on pins 3 and 5. [developer.download.nvidia.com](https://developer.download.nvidia.com/assets/embedded/secure/jetson/orin_nano/docs/Jetson-Orin-Nano-DevKit-Carrier-Board-Specification_SP-11324-001_v1.3.pdf?__token__=exp%3D1797130268~hmac%3D9bd49244b9665c2fccc4c0c8fd6cf4e7d468ae6b2d45591aff436853bc5ca51b#page=27)[jetsonhacks.com](https://jetsonhacks.com/nvidia-jetson-orin-nano-gpio-header-pinout/)

## Complete wiring

| PCF8523 RTC | Jetson physical pin |
|--------|--------|
| VCC / VIN | Pin 1 – 3.3 V |
| SDA | Pin 3 |
| SCL | Pin 5 |
| GND | Pin 6 |
| **SQW** | **Pin 29 – GPIO01** |

### Jetson 40-pin expansion header

Physical pin 29 is the 15th pin along the odd-numbered column, counting from pin 1.

## SQW pull-up resistor

The PCF8523 has an open-drain square-wave output. If your breakout does not already have an SQW pull-up resistor, add a 10 kΩ resistor to 3.3 V. [nxp.com](https://www.nxp.com/products/PCF8523)

```svg
<svg viewBox="0 0 320 125" width="100%" xmlns="http://www.w3.org/2000/svg"><text x="160" y="12" font-size="12" text-anchor="middle" fill="currentColor">3.3 V (Pin 17)</text><path d="M160 20 V32 l-5 4 10 5 -10 5 10 5 -10 5 5 4 V83" stroke="currentColor" stroke-width="1.5" fill="none" /><text x="174" y="50" font-size="11" fill="currentColor">10 kΩ</text><rect x="5" y="64" width="92" height="39" rx="5" stroke="#888888" fill="#888888" fill-opacity=".08" /><rect x="223" y="64" width="92" height="39" rx="5" stroke="#16a34a" fill="#16a34a" fill-opacity=".08" /><path d="M97 83 H223" stroke="#16a34a" stroke-width="2" /><circle cx="160" cy="83" r="3.5" fill="#16a34a" /><g fill="currentColor" font-size="11" text-anchor="middle"><text x="51" y="80">PCF8523</text><text x="51" y="94">SQW</text><text x="269" y="80">Jetson</text><text x="269" y="94">Pin 29</text></g></svg>
```

## Test the GPIO signal

Once SQW is configured to output 1 Hz and pin 29 is configured as a GPIO input, you can test it using Python\:

```
import Jetson.GPIO as GPIOfrom datetime import datetimeGPIO.setmode(GPIO.BOARD)GPIO.setup(29, GPIO.IN)try:    while True:        GPIO.wait_for_edge(29, GPIO.RISING)        print("RTC pulse:", datetime.now())finally:    GPIO.cleanup()
```



You should receive one event per second. NVIDIA's Jetson.GPIO library explicitly supports physical pin 29 on the Orin NX. [github.com](https://github.com/NVIDIA/jetson-gpio/blob/master/lib/python/Jetson/GPIO/gpio_pin_data.py)[github.com](https://github.com/NVIDIA/jetson-gpio)

**Important\:** Power off the Jetson before connecting the jumper. Configure pin 29 as an input, not an output, and never pull SQW up to 5 V.

If you are using a third-party carrier board rather than the NVIDIA reference carrier, verify its pinout before connecting.