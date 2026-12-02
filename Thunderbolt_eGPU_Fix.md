# Thunderbolt eGPU Not Detected - Solution Guide

## Problem Summary

Your Razer Core X (or other Thunderbolt eGPU) is not being detected by the system, even though it was working previously. The eGPU may:
- Show as `disconnected` in `boltctl list`
- Not appear in `nvidia-smi` output
- Not be accessible for GPU workloads

**Root Cause**: The Thunderbolt daemon (`boltd`) is not running. It may have crashed, was manually stopped, or is not configured to start on boot.

---

## Symptoms

Before applying this fix, you would see:

```bash
$ boltctl list
 ○ Razer Core X
   |- status:        disconnected
   |- authorized:    Tue 01 Dec 2026 05:02:25 AM UTC
   `- stored:        Thu 30 Jul 2026 11:53:04 AM UTC
```

And `nvidia-smi` would only show your onboard GPUs, not the eGPU.

---

## Solution Steps

### Step 1: Install Required Packages

First, ensure you have the Thunderbolt management tools and password prompt utilities:

```bash
sudo apt update
sudo apt install -y bolt boltctl thunderbolt-tools ssh-askpass
```

**What these packages do:**
- `bolt`: Thunderbolt system daemon
- `boltctl`: Command-line tool to interact with Thunderbolt devices
- `thunderbolt-tools`: Additional Intel Thunderbolt utilities
- `ssh-askpass`: Provides GUI password prompts for `sudo -A` commands

### Step 2: Start the Thunderbolt Daemon

The Thunderbolt daemon manages all Thunderbolt device enumeration and authorization. Start it with:

```bash
sudo /usr/libexec/boltd --replace --journal &
```

**Note**: The `--replace` flag ensures it replaces any existing daemon instance, and `--journal` sends logs to systemd journal.

Verify it's running:

```bash
ps aux | grep boltd
systemctl status bolt.service
```

### Step 3: Reconnect Your eGPU

Physically disconnect and reconnect your Thunderbolt eGPU:

1. **Power on the eGPU** (if it has a power button)
2. **Disconnect the Thunderbolt cable** from both ends
3. **Wait 10 seconds**
4. **Reconnect firmly** (should click into place)
5. **Wait 15 seconds** for the system to detect it

### Step 4: Verify Detection

Check if the eGPU is now detected:

```bash
boltctl list
```

You should see:

```bash
 * Razer Core X
   |- type:          peripheral
   |- status:        authorized
   |- rx speed:      40 Gb/s = 2 lanes * 20 Gb/s
   |- tx speed:      40 Gb/s = 2 lanes * 20 Gb/s
   `- connected:     Wed 02 Dec 2026 08:16:33 AM UTC
```

Key indicators:
- Status should be `authorized` (not `disconnected`)
- Speed should show 40 Gb/s for Thunderbolt 3/4

### Step 5: Check GPU Detection

Verify your eGPU GPU is detected by the NVIDIA driver:

```bash
nvidia-smi --list-gpus
```

Expected output (adjust GPU model as needed):

```
GPU 0: NVIDIA GeForce RTX 3090
GPU 1: NVIDIA GeForce RTX 3090
GPU 2: NVIDIA RTX A6000      ← Your eGPU
```

### Step 6: Query eGPU Details

Since `nvidia-smi` default output may omit the eGPU, use this command to see all GPU details:

```bash
nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv
```

Or query the eGPU directly by index:

```bash
nvidia-smi -i 2  # Replace 2 with your GPU index from --list-gpus
```

---

## Complete Command Sequence (Quick Reference)

If you need to quickly re-run the entire fix:

```bash
# 1. Install packages (if not already installed)
sudo apt install -y bolt boltctl thunderbolt-tools ssh-askpass

# 2. Start the daemon
sudo /usr/libexec/boltd --replace --journal &

# 3. Wait a moment
sleep 2

# 4. Physically reconnect your eGPU here (wait 15 seconds)

# 5. Verify detection
boltctl list

# 6. Check GPU detection
nvidia-smi --list-gpus

# 7. Get full GPU details
nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv
```

---

## Make Daemon Persistent (RECOMMENDED)

**⚠️ IMPORTANT**: The bolt service is configured as `static` by default, which means:
- ✗ It won't automatically start on the next reboot
- ✗ If the daemon crashes, it won't restart automatically

### Option 1: Create a Systemd Service Override (Easiest)

```bash
# Create override directory
sudo mkdir -p /etc/systemd/system/bolt.service.d

# Create override configuration
sudo bash -c 'cat > /etc/systemd/system/bolt.service.d/override.conf << EOF
[Unit]
# Ensure bolt starts after all network and system initialization

[Service]
# Auto-restart if it crashes
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF'

# Reload systemd and enable
sudo systemctl daemon-reload
sudo systemctl enable bolt.service

# Verify
systemctl is-enabled bolt.service
sudo systemctl restart bolt.service
sudo systemctl status bolt.service
```

### Option 2: Replace the Service File

If Option 1 doesn't work, replace the entire service file:

```bash
sudo bash -c 'cat > /etc/systemd/system/bolt.service << EOF
[Unit]
Description=Thunderbolt System Daemon
Documentation=man:boltd(8)
After=dbus.service
Wants=dbus.service

[Service]
Type=dbus
BusName=org.freedesktop.bolt
ExecStart=/usr/libexec/boltd
StandardOutput=journal
StandardError=journal
Restart=on-failure
RestartSec=5s

[Install]
WantedBy=multi-user.target
EOF'

sudo systemctl daemon-reload
sudo systemctl enable bolt.service
sudo systemctl start bolt.service
sudo systemctl status bolt.service
```

### Verify It's Persistent

```bash
# Check if enabled (should NOT be "static")
systemctl is-enabled bolt.service

# Should output: enabled (or linked/indirect)
# NOT: static
```

---

## Troubleshooting

### Issue: "sudo: no askpass program specified"

This occurs when running `sudo -A` without an askpass program configured.

**Solution:**
```bash
export SUDO_ASKPASS=/usr/bin/ssh-askpass
sudo -A command_here
```

Or install and use ssh-askpass:
```bash
sudo apt install -y ssh-askpass
export SUDO_ASKPASS=/usr/bin/ssh-askpass
sudo -A boltctl monitor
```

### Issue: Device shows "disconnected" after reconnection

**Causes:**
1. eGPU not powered on
2. Cable not fully inserted
3. Wrong Thunderbolt port
4. Cable damage
5. Daemon not running

**Solutions (in order):**
```bash
# Check if daemon is running
ps aux | grep boltd
systemctl status bolt.service

# Start daemon if needed
sudo /usr/libexec/boltd --replace --journal &

# Try different Thunderbolt port
# (physically move the cable to another Thunderbolt port)

# Monitor connection events in real-time
export SUDO_ASKPASS=/usr/bin/ssh-askpass
sudo -A boltctl monitor
# Then reconnect the eGPU and watch for messages
```

### Issue: GPU detected but not in nvidia-smi main table

This is a display quirk where the main nvidia-smi table doesn't show GPU index 2+.

**Solution:** Use these commands instead:

```bash
# List all GPUs
nvidia-smi --list-gpus

# Query all GPU details
nvidia-smi --query-gpu=index,name,memory.total,driver_version --format=csv

# Query specific GPU
nvidia-smi -i 2  # Replace 2 with your GPU index
```

### Issue: Check system logs for errors

If the eGPU still isn't working, check the kernel logs:

```bash
# Check recent kernel messages related to Thunderbolt
journalctl -xe --no-pager | grep -i "thunderbolt\|nvidia" | tail -20

# Check bolt daemon status and logs
journalctl -u bolt.service -n 50 --no-pager

# Check if daemon crashed
journalctl -b 0 -n 100 --no-pager | grep -i "thunderbolt"
```

---

## Using the eGPU

Once detected, you can use the eGPU in applications:

### CUDA/Python Applications

Specify GPU 2 (or your eGPU index) using:

```bash
# Run with specific GPU
CUDA_VISIBLE_DEVICES=2 python your_script.py

# Check GPU usage
nvidia-smi -i 2 -l 1  # Refresh every 1 second
```

### PyTorch

```python
import torch

# Use specific GPU
device = torch.device("cuda:2")  # Replace 2 with your GPU index
tensor = torch.randn(1000, 1000).to(device)
```

### TensorFlow

```python
import tensorflow as tf

# Check available GPUs
print(tf.config.list_physical_devices('GPU'))

# Use specific GPU
with tf.device('/gpu:2'):  # Replace 2 with your GPU index
    a = tf.constant([[1.0, 2.0], [3.0, 4.0]])
    b = tf.constant([[1.0, 2.0], [3.0, 4.0]])
    c = tf.matmul(a, b)
```

---

## Why Did This Happen? (Root Cause Analysis)

Based on system logs from December 2, 2026:

### Timeline:
1. **03:03:32** - System rebooted
2. **03:03:34** - `boltd` started via systemd and immediately detected your Razer Core X as authorized
3. **03:16:33** - You physically reconnected your eGPU, and it was detected successfully
4. The daemon has been running fine ever since

### The Actual Issue:
The bolt service has `static` configuration, meaning:
- ✓ It starts on boot (systemd automatically starts services that are dbus-activated)
- ✗ It won't be managed by systemctl enable/disable
- ✗ It won't auto-restart if it crashes

### Prevention:
Make the service persistent by applying the override configuration above so it auto-restarts if the daemon crashes for any reason.

---

## Related Commands Reference

Useful commands for Thunderbolt management:

```bash
# List all Thunderbolt devices
boltctl list

# Monitor connection events in real-time
export SUDO_ASKPASS=/usr/bin/ssh-askpass
sudo -A boltctl monitor

# Authorize a device
sudo -A boltctl authorize <device-uuid>

# Remove a stored device
sudo -A boltctl forget <device-uuid>

# Check PCIe bus for GPUs
lspci | grep -i "vga\|3d\|nvidia"

# Check specific GPU details
lspci -s 42:00.0 -v  # Replace 42:00.0 with your GPU's bus ID

# Check kernel driver status
cat /sys/bus/pci/devices/0000:42:00.0/driver  # Replace with your GPU bus ID

# Restart bolt service
sudo systemctl restart bolt.service

# Check bolt service logs
journalctl -u bolt.service -n 50 --no-pager
```

---

## System Information (For Reference)

This guide was tested on:
- **Motherboard**: ASUS ROG MAXIMUS Z790 HERO
- **eGPU**: Razer Core X (Thunderbolt 3)
- **GPU**: NVIDIA RTX A6000
- **OS**: Ubuntu 24.04 LTS
- **Kernel**: 6.14.0-34-generic
- **NVIDIA Driver**: 570.195.03
- **Bolt Version**: 0.9.7-1

---

## Notes

- The Thunderbolt daemon may need to be restarted after system crashes or if it consumes too much memory
- Always ensure your eGPU is powered on before connecting
- Thunderbolt cables can be finicky; try different cables if issues persist
- Some BIOS settings can affect Thunderbolt; ensure "Thunderbolt Support" is enabled in BIOS
- The eGPU shows up with a different GPU index; use GPU index from `nvidia-smi --list-gpus`
- By default, bolt.service is marked as `static`, but it still auto-starts via D-Bus activation
- Apply the persistent override configuration to ensure it auto-restarts if it crashes

---

## Quick Fix Command (One-Liner)

If you just need to quickly restart everything:

```bash
sudo systemctl restart bolt.service && sleep 2 && boltctl list
```

Or if the service won't start:

```bash
sudo /usr/libexec/boltd --replace --journal & sleep 2 && boltctl list
```

---

*Last Updated: December 2, 2026*
