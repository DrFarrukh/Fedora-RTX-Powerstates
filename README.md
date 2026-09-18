# Fedora RTX AC/Battery Power Policy

A small systemd daemon for NVIDIA laptop GPUs on Fedora/Linux.

It keeps the NVIDIA GPU **awake on AC power** to avoid immediate runtime power-down transitions after GPU workloads, while allowing the GPU to enter **runtime suspend / D3cold on battery** for better battery life.

This was built for a Lenovo LOQ with an NVIDIA RTX 5050 Laptop GPU. The script auto-detects the first NVIDIA display controller and its sibling NVIDIA HDMI/DP audio function.

## Policy

| Power source | NVIDIA PCI runtime PM | `nvidia-powerd` |
|---|---|---|
| AC | `power/control=on` | started |
| Battery | `power/control=auto` | stopped |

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

## Uninstall

```bash
./uninstall.sh
```

## Notes

This project intentionally does **not** change Lenovo/Fn+Q platform power profiles. Performance/Balanced/Power-Saver remain independent.

It also does not disable PCIe ASPM system-wide. The policy only changes runtime PM for the NVIDIA GPU and its NVIDIA audio function.

Use at your own risk on hardware other than the machine you have tested.
