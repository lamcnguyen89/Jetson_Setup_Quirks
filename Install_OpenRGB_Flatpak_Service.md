# Installing OpenRGB and Creating a Startup Service

1. First, make sure you have Flatpak installed. And install OpenRGB

```bash
sudo apt install -y flatpak
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo   
flatpak install flathub org.openrgb.OpenRGB
flatpak run org.openrgb.OpenRGB   
```

2. Create the Udev Rules

```bash
sudo mkdir -p /etc/udev/rules.d
sudo sh -c 'flatpak run org.openrgb.OpenRGB --print-udev-rules > /etc/udev/rules.d/60-openrgb.rules'
sudo udevadm control --reload-rules && sudo udevadm trigger   
```

3. Create and save a profile and change the settings in the app suitable for your usecase

4. Create the service:

```bash
mkdir -p ~/.config/systemd/user
nano ~/.config/systemd/user/openrgb.service
```

5. Add to the service file:

```bash        
[Unit]
Description=OpenRGB (Flatpak)
After=graphical-session-pre.target
PartOf=graphical-session.target

[Service]
Type=simple
ExecStart=/usr/bin/flatpak run org.openrgb.OpenRGB --startminimized --profile <Profile Name Here>
Restart=on-failure
RestartSec=5

[Install]
WantedBy=graphical-session.target

```

Save it.

6. Reload the daemon:

```bash
systemctl --user daemon-reload
systemctl --user enable --now openrgb.service
```

7. Check status and logs:

```bash
systemctl --user status openrgb.service
journalctl --user -u openrgb.service -b
```

