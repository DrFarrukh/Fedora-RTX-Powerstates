# Fedora RTX AC/Battery Power Policy

A small systemd daemon for NVIDIA laptop GPUs on Fedora/Linux.

It keeps the NVIDIA GPU **awake on AC power** to avoid immediate runtime power-down transitions after GPU workloads, while allowing the GPU to enter **runtime suspend / D3cold on battery** for better battery life.

This was built for a Lenovo LOQ with an NVIDIA RTX 5050 Laptop GPU. The script auto-detects the first NVIDIA display controller and its sibling NVIDIA HDMI/DP audio function.

## Policy

| Power source | NVIDIA PCI runtime PM | `nvidia-powerd` | Display refresh mode |
|---|---|---|---|
| AC | `power/control=on` | started | fixed 144 Hz (VRR off) |
| Battery | `power/control=auto` | stopped | fixed 60 Hz (VRR off) |

The display mode is applied via `gdctl` inside the user's GNOME/Wayland session (see *Display refresh-rate policy* below). Set `MODE_AC`/`MODE_BATTERY` to empty to disable this.

A power-source change must remain stable for **30 continuous seconds** before the policy is applied. This debounce avoids rapid D0 ↔ D3 transitions if the charger briefly disconnects/reconnects.

The daemon **does not** unbind the GPU, unload NVIDIA modules, or kill active CUDA jobs.

## Requirements

- Fedora or another systemd-based Linux distribution
- Proprietary NVIDIA driver
- NVIDIA Runtime D3 support enabled
- `/sys/class/power_supply/` exposing a power supply of type `Mains`

Check NVIDIA Runtime D3:

```bash
cat /proc/driver/nvidia/gpus/*/power
```

A supported configuration may show:

```text
Runtime D3 status: Enabled (fine-grained)
```

## Install

```bash
chmod +x install.sh uninstall.sh status.sh rtx-power-daemon
./install.sh
```

## Verify

Watch policy events:

```bash
sudo journalctl -f -t rtx-power
```

Check the current state:

```bash
./status.sh
```

Expected after AC has been stable for 30 seconds:

```text
control: on
runtime: active
state:   D0
nvidia-powerd: active
```

Expected after battery has been stable for 30 seconds and the GPU is idle:

```text
control: auto
runtime: suspended
state:   D3cold
nvidia-powerd: inactive
```

Do not repeatedly run `nvidia-smi` while testing battery runtime suspend because querying the NVIDIA driver may wake the GPU.

## Change the debounce time

The default is 30 seconds. Add an environment variable to the service:

```ini
[Service]
Environment=DEBOUNCE=45
```

Then:

```bash
sudo systemctl daemon-reload
sudo systemctl restart rtx-power-daemon
```

The polling interval defaults to 2 seconds and can similarly be set with:

```ini
Environment=INTERVAL=2
```

## Display refresh-rate policy

On AC/battery transitions the daemon can also switch the built-in panel's mode: **fixed 144 Hz on AC** and **fixed 60 Hz on battery** (no VRR in either state). This is what actually saves panel power on battery.

Because `gdctl` must reach the logged-in GNOME/Wayland session, the daemon (running as root) invokes it through `runuser` with the user's session bus:

```bash
runuser -u "$SESSION_USER" -- env \
    DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$SESSION_UID/bus" \
    XDG_RUNTIME_DIR="/run/user/$SESSION_UID" \
    gdctl set --logical-monitor --primary --monitor "$CONNECTOR" --mode "$mode"
```

Configure via environment variables:

| Variable | Default | Meaning |
|---|---|---|
| `SESSION_USER` | current user | Login user owning the Wayland session |
| `SESSION_UID` | `1000` | UID (for `/run/user/<uid>/bus`) |
| `CONNECTOR` | `eDP-1` | Output connector (see `gdctl show`) |
| `MODE_AC` | `1920x1080@144.002` | Fixed AC mode (no `+vrr`) |
| `MODE_BATTERY` | `1920x1080@60.001` | Fixed battery mode |

Example service override:

```ini
[Service]
Environment=SESSION_USER=qureshi
Environment=SESSION_UID=1000
Environment=CONNECTOR=eDP-1
Environment=MODE_AC=1920x1080@144.002
Environment=MODE_BATTERY=1920x1080@60.001
```

List valid modes with `gdctl show`; the current one is shown under *Current mode*. Note `--mode` must be used with `--logical-monitor`, and the logical monitor needs `--primary`.

If the session bus or GNOME DisplayConfig is not yet available (e.g. daemon starts before login), GPU power policy still applies immediately after the debounce while the display switch logs once and retries every `INTERVAL` seconds until it succeeds after login.

## Uninstall

```bash
./uninstall.sh
```

## Troubleshooting & Known Issues

### 1. Kernel 7.3+ breaks NVIDIA Runtime D3 (`Disabled by default` / `Not supported`)

**Symptoms:**
- On battery, `rtx-power-daemon` sets `control: auto`, but the GPU stays stuck in `D0` (`active`) instead of entering `D3cold`.
- `cat /proc/driver/nvidia/gpus/*/power` reports `Runtime D3 status: Disabled by default` or `Not supported`.

**Cause:**
- A regression in Linux kernel `7.3.x` with NVIDIA drivers (NVIDIA Bug #7039712, observed on Fedora 45 with `kernel-7.3.4` and both `615.x` and `620.x` drivers) prevents NVIDIA from reading PCIe config space during probe, disabling Runtime D3.

**Solution:**
- Boot and pin a `7.2.x` kernel (e.g., `7.2.11-300.fc45.x86_64`) until the kernel/NVIDIA fix lands, ensuring the NVIDIA kmod is built for it:

```bash
sudo dnf install kernel-devel-7.2.11-300.fc45.x86_64
sudo akmods --kernels 7.2.11-300.fc45.x86_64 --force
sudo grubby --set-default /boot/vmlinuz-7.2.11-300.fc45.x86_64
```

Reboot and verify `cat /proc/driver/nvidia/gpus/*/power` reports `Runtime D3 status: Enabled (fine-grained)`.

To keep `dnf5` and GNOME Software (`libpk_backend_dnf5`) from upgrading the kernel or NVIDIA driver while still allowing normal system updates, add a drop-in lock file:

```bash
sudo tee /etc/dnf/libdnf5.conf.d/99-lock-kernel-nvidia.conf <<'EOF'
[main]
installonly_limit=5
excludepkgs=kernel*
  akmod-nvidia
  kmod-nvidia*
  nvidia-modprobe
  nvidia-persistenced
  nvidia-settings
  xorg-x11-drv-nvidia*
EOF
sudo systemctl restart packagekit dnf5daemon-server
```

Delete `/etc/dnf/libdnf5.conf.d/99-lock-kernel-nvidia.conf` once a fixed driver/kernel combination is available.

---

### 2. Lenovo LOQ (`83JE` / BIOS `R3CN44WW`): GPU detaches on `D3cold` or S3 sleep wake (and failed sleep/shutdown hangs)

**Symptoms:**
- After waking from `D3cold` or S3 sleep, `nvidia-smi` fails with `No devices were found` and the sibling HDMI audio device (`0000:01:00.1`) disappears from `lspci` and `./status.sh`.
- `journalctl -k` shows:

```text
nvidia 0000:01:00.0: Enabling HDA controller
snd_hda_intel 0000:01:00.1: GPU sound probed, but not operational: please add a quirk to driver_denylist
[drm] [nvidia-drm] [GPU ID 0x00000100] Removing device
[drm] [nvidia-drm] [GPU ID 0x00000100] Unloading driver
NVRM: Attempting to remove device 0000:01:00.0 with non-zero usage count!
```

- `rtx-power-daemon` hangs in uninterruptible sleep (`D` state) when writing `power/control`.
- Subsequent **Suspend** or **Shutdown** attempts can hang indefinitely (which can leave the laptop awake and running hot in a bag after clicking Sleep).

**Cause:**
- The Lenovo LOQ BIOS advertises hotplug (`HotPlug+ Surprise+`) on the soldered dGPU's PCIe root port (`0000:00:01.0`) and triggers an ACPI bus-check event whenever the GPU powers back on from `D3cold` or S3 sleep.
- The kernel's `acpiphp` (`kacpi_hotplug`) thread sees the waking GPU briefly unresponsive, assumes it was physically hot-unplugged, removes `0000:01:00.1`, and calls `nv_pci_remove()` on `0000:01:00.0`. Because the desktop compositor still holds a GPU handle, `nv_pci_remove()` deadlocks while holding the kernel PCI device lock.

**Solution:**
Disable ACPI PCI hotplug (`acpiphp.disable=1`) and unbind native `pciehp` from the internal dGPU root port (`0000:00:01.0:pcie004`) at boot. This keeps full `D3cold` battery savings while preventing false hot-unplugs:

```bash
# 1. Disable ACPI PCI hotplug (kacpi_hotplug / acpiphp)
sudo grubby --update-kernel=ALL --args="acpiphp.disable=1"

# 2. Unbind native pciehp from the soldered dGPU root port (adjust PCI address if yours differs)
sudo tee /etc/systemd/system/loq-disable-dgpu-pciehp.service <<'EOF'
[Unit]
Description=Unbind pciehp from internal LOQ dGPU root port
Before=display-manager.service rtx-power-daemon.service

[Service]
Type=oneshot
ExecStart=-/bin/sh -c 'echo 0000:00:01.0:pcie004 > /sys/bus/pci_express/drivers/pciehp/unbind'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable loq-disable-dgpu-pciehp.service
```

Reboot and verify both protections are active:

```bash
cat /sys/module/acpiphp/parameters/disable   # should print: Y
ls /sys/bus/pci_express/drivers/pciehp/      # should NOT list 0000:00:01.0:pcie004
```

*(Note: If the GPU is already wedged in the current boot before applying this fix, `sudo reboot` may stall during shutdown; run `sync` first and force-power-off if it hangs. If another hardware/BIOS revision still glitches on `D3cold` even with hotplug disabled, setting `d3cold_allowed=0` on the GPU falls back to `D3hot`.)*

---

### 3. Other quick checks

- **Shadowing udev rules:** Make sure `/etc/udev/rules.d/80-nvidia-pm.rules` does not exist with custom rules shadowing `/usr/lib/udev/rules.d/80-nvidia-pm.rules`.
- **High idle power on AC:** Check `nvidia-settings` → PowerMizer is set to **Auto** (not *Prefer Maximum Performance*).

## Notes

This project intentionally does **not** change Lenovo/Fn+Q platform power profiles. Performance/Balanced/Power-Saver remain independent.

It also does not disable PCIe ASPM system-wide. The policy only changes runtime PM for the NVIDIA GPU and its NVIDIA audio function.

Use at your own risk on hardware other than the machine you have tested.
