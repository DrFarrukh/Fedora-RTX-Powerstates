#!/usr/bin/env bash
set -u

echo "=== Power source ==="
for p in /sys/class/power_supply/*; do
    [[ -r "$p/type" ]] || continue
    if [[ "$(cat "$p/type")" == "Mains" ]]; then
        echo "$(basename "$p"): $(cat "$p/online" 2>/dev/null || echo '?')"
    fi
done

echo
echo "=== NVIDIA PCI devices ==="
found=0
for dev in /sys/bus/pci/devices/*; do
    [[ -r "$dev/vendor" && -r "$dev/class" ]] || continue
    if [[ "$(cat "$dev/vendor")" == "0x10de" ]]; then
        class="$(cat "$dev/class")"
        if [[ "$class" == 0x0300* || "$class" == 0x0302* || "$class" == 0x0403* ]]; then
            found=1
            d="$(basename "$dev")"
            echo "--- $d ---"
            printf "control: "; cat "$dev/power/control" 2>/dev/null || echo "?"
            printf "runtime: "; cat "$dev/power/runtime_status" 2>/dev/null || echo "?"
            printf "state:   "; cat "$dev/power_state" 2>/dev/null || echo "?"
        fi
    fi
done
[[ "$found" -eq 1 ]] || echo "No NVIDIA display/audio PCI devices found."

echo
printf "nvidia-powerd: "
systemctl is-active nvidia-powerd 2>/dev/null || true
printf "rtx-power-daemon: "
systemctl is-active rtx-power-daemon 2>/dev/null || true
