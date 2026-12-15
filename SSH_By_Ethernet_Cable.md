When connecting two devices directly via an Ethernet cable, you don't have a router dynamically assigning IP addresses via DHCP. Configure a **dedicated static IP subnet** on the Ethernet interfaces of both machines.

By leaving the **Gateway blank** on the Ethernet connection, your client machine can continue using Wi-Fi for internet access while routing SSH traffic through the direct cable link.

The examples below use these addresses:

| Device | Ethernet IP address | Subnet mask |
| --- | --- | --- |
| Host Linux device (Jetson) | `192.168.50.2` | `255.255.255.0` (`/24`) |
| Client computer | `192.168.50.1` | `255.255.255.0` (`/24`) |

Use a subnet that does not overlap your Wi-Fi, VPN, or other networks. If you change it, update all examples, including the hosts file entries.

---

## 1. Configure the Host Linux Device

1. Open a terminal on the host Linux device.
2. Identify your Ethernet interface name (e.g., `eth0` or `enp3s0`):

```bash
ip link
```

3. Set up a static IP using NetworkManager (`nmcli`). Replace `enP2p1s0` with your actual interface name:

```bash
sudo nmcli con add type ethernet ifname enP2p1s0 con-name DirectEthernet ip4 192.168.50.2/24 ipv4.never-default yes
sudo nmcli con up DirectEthernet
```

4. Verify OpenSSH server is installed, then enable and start it:

```bash
sudo systemctl enable --now ssh
```

## 2. Configure the Client Computer

Assign `192.168.50.1/24` to your client's Ethernet port, with no default gateway.

### Linux Client (`nmcli`)

Replace `enP2p1s0` with the client's Ethernet interface name:

```bash
sudo nmcli con add type ethernet ifname enP2p1s0 con-name DirectToHost ip4 192.168.50.1/24 ipv4.never-default yes
sudo nmcli con up DirectToHost
```

### macOS Client

Go to **System Settings > Network > Ethernet > Details... > TCP/IP**. Set **Configure IPv4** to **Manually**, IP Address to `192.168.50.1`, Subnet Mask to `255.255.255.0`, and leave **Router blank**.

### Windows Client: Set a Static IP Address

1. Press **Win + R**, enter `ncpa.cpl`, and press **Enter** to open Network Connections.
2. Right-click the Ethernet adapter connected to the Jetson and select **Properties**.
3. Select **Internet Protocol Version 4 (TCP/IPv4)**, then **Properties**.
4. Select **Use the following IP address** and enter:

   | Setting | Value |
   | --- | --- |
   | IP address | `192.168.50.1` |
   | Subnet mask | `255.255.255.0` |
   | Default gateway | Leave blank |
   | Preferred / Alternate DNS server | Leave blank for this direct link |

5. Click **OK** and close the adapter properties.
6. Open PowerShell or Command Prompt and run `ipconfig` to confirm the Ethernet address.

Keep Wi-Fi connected for internet access. When reusing this adapter on a network with DHCP, return its IPv4 settings to **Obtain an IP address automatically** and **Obtain DNS server address automatically**.

See Microsoft's [TCP/IP settings instructions](https://support.microsoft.com/en-us/windows/experience/connectivity-networking/essential-network-settings-and-tasks-in-windows) for additional Windows configuration options.

## 3. Verify the Link and Connect via SSH

1. Connect the Ethernet cable directly between both RJ45 ports (modern network cards generally support Auto-MDIX).
2. Ping the host from your client machine:

```bash
ping 192.168.50.2
```

3. Connect via SSH, replacing `username` with your Linux account name:

```bash
ssh username@192.168.50.2
```

## 4. Windows: Map Application Names in the Hosts File

If an application is configured to use names such as `midnightgenerator.local` or `midnightchats.local`, map those exact names to the IP address of the device running the application. For applications running on the Jetson over the direct Ethernet link in this guide, use `192.168.50.2`. For access over Wi-Fi, use the host device's Wi-Fi address as described below.

1. Open **Notepad** using **Run as administrator**.
2. Choose **File > Open**, browse to `C:\Windows\System32\drivers\etc`, select **All files**, and open `hosts`. Back up the existing file before editing it.
3. Preserve existing entries and add:

```text
192.168.50.2 midnightgenerator.local
192.168.50.2 midnightchats.local
```

4. Save as `hosts`, without a `.txt` extension.
5. In an administrator PowerShell or Command Prompt window, refresh cached name resolution:

```powershell
ipconfig /flushdns
ping midnightgenerator.local
ping midnightchats.local
```

Check that ping displays `192.168.50.2` for each name. A timeout can still occur if the host blocks ping; it does not by itself mean the name mapping failed.

These entries affect only this Windows computer. Use each application's configured hostname, protocol, and port when connecting; for example, `http://midnightgenerator.local:8080` only applies if that application serves HTTP on port `8080`. Hosts entries contain IP addresses and names, without URL schemes, paths, or ports. Both names can share an IP when both applications run on the same device; use separate IPs if they run on different devices.

The hosts file resolves names; the application or reverse proxy must also listen on the Ethernet address (or all interfaces), accept the configured hostname, and allow the required port through the host firewall. HTTPS also requires a certificate valid for that hostname. Using a `.local` name here does not require configuring mDNS, although applications using their own resolver may behave differently.

Remove or update these entries if the host IP changes. Microsoft's [hosts file guide](https://support.microsoft.com/en-us/windows/experience/how-to-reset-the-hosts-file-back-to-the-default) explains the file's purpose and location; the [ipconfig reference](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/ipconfig) documents cache management.

### Access a Locally Hosted Website over Wi-Fi

When connecting to the website over Wi-Fi, set the Windows hosts entries to the **host device's Wi-Fi IPv4 address**. The direct Ethernet address `192.168.50.2` routes traffic through the cable; it does not select the host's Wi-Fi connection. Use the address of the device running the website, not the Windows client's own address.

1. Connect both devices to the same Wi-Fi network, with communication between devices allowed.
2. On the Linux host, find its Wi-Fi interface and IPv4 address:

```bash
nmcli device status
ip -4 addr show wlan0
```

Replace `wlan0` with the Wi-Fi interface shown by `nmcli`. Read the address after `inet`, omitting the subnet suffix (such as `/24`).

3. If the host's Wi-Fi address is, for example, `192.168.1.80`, replace the earlier entries in the Windows hosts file with:

```text
192.168.1.80 midnightgenerator.local
192.168.1.80 midnightchats.local
```

Use the host's actual Wi-Fi address. Keep only one active mapping per name; replace or comment out the Ethernet mappings instead of adding duplicate entries.

4. Save the file, run `ipconfig /flushdns` on Windows, and check that `ping midnightgenerator.local` displays the Wi-Fi address. Open the website using its configured name, protocol, and port.

The application or reverse proxy must listen on the host's Wi-Fi address or all interfaces, and the host firewall must allow the website's port. A server listening only on `127.0.0.1` is not accessible from the Windows computer. If DHCP changes the host's Wi-Fi address, update the entries; a DHCP reservation on the router can keep that address consistent. Restore the Ethernet mappings when you want these names to use the direct cable again.

## 5. Remove Saved Connections with `nmcli`

On either Linux machine using NetworkManager, list saved connection profiles:

```bash
nmcli -f NAME,UUID,TYPE,DEVICE connection show
```

Delete the profile you no longer need by name, for example on the host:

```bash
sudo nmcli connection delete id "DirectEthernet"
```

On the Linux client, the example profile is named `DirectToHost` instead. If names are duplicated, copy the intended profile's UUID from the list and use it explicitly (replace the placeholder):

```bash
sudo nmcli connection delete uuid "<connection-uuid>"
```

Deleting an active profile disconnects it and removes its saved configuration. If your SSH session uses that connection, perform this step from a local terminal or another working connection. Verify removal by running `nmcli connection show` again. This removes a NetworkManager profile, not the physical Ethernet adapter; other saved profiles may still activate on that adapter.

To disconnect temporarily while keeping the profile, use:

```bash
sudo nmcli connection down id "DirectEthernet"
```

See the [NetworkManager nmcli reference](https://www.networkmanager.dev/docs/api/latest/nmcli.html) for connection deletion and activation commands.

---

### Pro-Tip: Adding an SSH Config Alias

To avoid typing the IP every time, append an alias entry to your client's `~/.ssh/config` file (`%USERPROFILE%\.ssh\config` on Windows with OpenSSH):

```text
Host host-direct
    HostName 192.168.50.2
    User username
```

Replace `username` with your Linux account name. Then connect by running:

```bash
ssh host-direct
```
