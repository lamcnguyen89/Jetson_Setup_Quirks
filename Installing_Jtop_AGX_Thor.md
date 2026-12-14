# Installing jtop on the AGX Thor

[`jtop`](https://github.com/rbonghi/jetson_stats) monitors Jetson CPU, GPU, memory,
power, temperatures, fans, and power modes. Current upstream includes Thor support,
including NVML GPU monitoring and the `gpu-gpc-0` devfreq path. This installer uses
that source in a root-owned virtual environment on Ubuntu 24.04 / JetPack 7.x.

Keep these two files in the same directory on your Thor and run the installer there.

```bash
sudo bash setup_Jtop_thor.sh
```

- `setup_Jtop_thor.sh`
- `patch_thor_jp7_in_repo.sh`

The missing companion's exact filename is `patch_thor_jp7_in_repo.sh`.
The installer checks for it before installing packages. It resolves the companion
relative to its own location, so invoking the installer from another directory works.

The installer performs these steps.

1. Installs Git and Python venv support, then creates `/opt/jtop/venv`.
2. Clones upstream into `/opt/jtop/jetson_stats`, or fetches and resets an existing
   checkout to `origin/master`. **Rerunning discards tracked edits in that checkout.**
3. Runs the companion against the checkout before building the Python package.
4. Installs the checkout and `nvidia-ml-py` into the venv. `nvidia-ml-py` provides
   the `pynvml` Python module. NVIDIA's driver and NVML shared library must already
   be available through the JetPack installation.
5. Writes `/etc/systemd/system/jtop.service` to launch the venv's `jtop --force`,
   installs `/usr/local/bin/jtop` as a wrapper, creates the `jtop` group, and
   enables and restarts the service. A detected service failure exits with an error
   and prints diagnostics.

The recreated companion checks that upstream's GPU code includes NVML and Thor's
`gpu-gpc-0` path. An older checkout without these needs the upstream refresh performed
by the setup script. Metadata edits alone cannot implement Thor GPU monitoring.
It adds missing JetPack 7.0 mappings, the Thor module name, and Thor SoC entries.
It preserves existing upstream version and module descriptions.

It also corrects the old installer's `CUDA_TABLE` value from `13.0` to `11.0`.
That table stores **compute capability**, used for `CUDA_ARCH_BIN`. NVIDIA lists
Thor's T5000 and T4000 as compute capability 11.0 in its
[CUDA GPU table](https://developer.nvidia.com/cuda/gpus).
It updates the repository's service template to the venv path, since upstream's
package build may copy that template before the installer writes its final unit.
Changed files receive timestamped `.bak` backups. Repeated runs make no further
changes when the source is already compatible.

To apply the companion alone to an existing checkout, use the following command.
This only changes source files. Rerun the full installer to rebuild and restart jtop.

```bash
sudo bash patch_thor_jp7_in_repo.sh /opt/jtop/jetson_stats
```

Verify the installation and launch the dashboard.

```bash
systemctl status jtop.service --no-pager
journalctl -u jtop.service -n 50 --no-pager
sudo jtop
```

If the service runs but GPU data is missing, check the driver and Python NVML access.

```bash
nvidia-smi
sudo /opt/jtop/venv/bin/python -c 'import pynvml; pynvml.nvmlInit(); print(pynvml.nvmlDeviceGetCount()); pynvml.nvmlShutdown()'
```

The companion was recreated from the current upstream source and the setup script.
It is not a recovered copy of the original missing file. Local source and installer
checks do not establish that all telemetry and controls work on every Thor/JetPack
combination. The systemd and dashboard checks above still need to pass on your board.
