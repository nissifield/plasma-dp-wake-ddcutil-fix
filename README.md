# plasma-dp-wake-ddcutil-fix

User-level systemd drop-in and diagnostic guide for external DisplayPort monitors that fail to wake from display sleep on **KDE Plasma (Wayland)** when connected through a **Thunderbolt 3 / USB-C dock** — where disconnecting the dock wakes the laptop panel, but replugging the dock leaves the external monitor dark.

## Symptom

- External DisplayPort monitor enters display sleep (including via lockscreen idle timeout) and refuses to wake on keyboard/mouse input.
- Disconnecting the dock restores video on the internal laptop panel (`eDP-1`).
- Replugging the dock does not restore the external monitor (or requires multiple disconnect/reconnect cycles or a monitor power-cycle).

## Reference Environment

Observed on:
- **OS:** Fedora Linux 45 (KDE Plasma Desktop Edition), Wayland (`kwin_wayland`)
- **Desktop stack:** KDE Plasma 6.8.4 (`kwin`, `powerdevil`), `libddcutil` 3.0.2
- **Kernel / GPU:** Linux 7.3 (`i915`, Intel Iris Xe / Tiger Lake with Thunderbolt 4)
- **Dock:** Thunderbolt 3 dock (Intel JHL6540 Alpine Ridge, tunneling DisplayPort)
- **Monitor:** Ultrawide 3440x1440 @ 165 Hz DisplayPort monitor (e.g., Samsung Odyssey G5 `LC34G55T`) with internal panel disabled while docked

## Root-Cause Summary

Inspecting `journalctl --user -u plasma-powerdevil.service` and kernel DRM/Thunderbolt logs during a sleep/wake failure showed:

1. **DP-AUX / DDC/CI bus stalls during sleep and replug:** When the display dims or enters DPMS sleep, PowerDevil's `libddcutil` integration sends DDC/CI brightness commands over the DisplayPort AUX I2C bus (`/dev/i2c-*`), failing retries with `-3007` (`DDCRC_RETRIES`). After unplugging and replugging the Thunderbolt dock, DRM re-detects the DisplayPort connector, but DP-AUX immediately fails with `EREMOTEIO(-121)` (`ddc working: false`) until the link bounces again.
2. **External-only output topology amplifies the black screen:** When KWin's output configuration disables `eDP-1` whenever `DP-1` is present, KWin keeps the laptop panel off as long as DRM reports `DP-1` connected — even when the monitor's DP receiver/AUX channel is wedged — until the dock is physically unplugged (`There are no outputs - creating placeholder screen`).
3. **Compounding factors on Thunderbolt 3 docks + high-refresh ultrawides:**
   - Uncompressed `3440x1440@165Hz` (~21.1 Gbps at 8bpc RGB) exceeds native DP 1.2 HBR2 (`17.28 Gbps`, which Alpine Ridge Thunderbolt 3 controllers target), making post-DPMS link retraining sensitive to monitor deep-sleep and DP version negotiation.
   - DDC/CI enabled in both PowerDevil and KWin (`allowDdcCi: true`).
   - Thunderbolt router runtime PM (`power/control=auto`, `runtime_status=suspended`).

## Fix (Rung 1A — Lowest-Risk, Reversible, No Root)

Disable PowerDevil's `libddcutil` DDC/CI probing via a user systemd drop-in (`POWERDEVIL_NO_DDCUTIL=1`). This stops PowerDevil from polling/writing the DP-AUX I2C bus during sleep, wake, and hotplug while leaving internal laptop brightness, monitor OSD buttons, and display sleep intact.

### Quick Install

```sh
./install.sh
```

### Manual Install

```sh
mkdir -p ~/.config/systemd/user/plasma-powerdevil.service.d
cat <<'EOF' > ~/.config/systemd/user/plasma-powerdevil.service.d/no-ddcutil.conf
[Service]
Environment=POWERDEVIL_NO_DDCUTIL=1
EOF
systemctl --user daemon-reload
systemctl --user restart plasma-powerdevil.service
```

*(Optional)* In **KDE System Settings → Display & Monitor**, also turn off **Control hardware brightness via DDC/CI** for the external display so KWin does not send DDC/CI traffic either.

### Verify

```sh
systemctl --user is-active plasma-powerdevil.service
systemctl --user show -p DropInPaths,Environment --value plasma-powerdevil.service
journalctl --user -u plasma-powerdevil.service --since -2m --no-pager
```

Expected:
- `plasma-powerdevil.service` is `active`
- `DropInPaths` includes `~/.config/systemd/user/plasma-powerdevil.service.d/no-ddcutil.conf`
- `Environment` includes `POWERDEVIL_NO_DDCUTIL=1`
- Journal shows no `ddca_start_watch_displays` / `libddcutil watch thread` startup or `/dev/i2c-*` `EREMOTEIO` retries.

> **Testing status:** The drop-in, service reload, environment loading, and suppression of `libddcutil` display-watch polling have been verified on Fedora 45 / Plasma 6.8.4. Long-term real-world sleep/wake stability depends on the specific monitor firmware and dock chain; if your monitor still fails to wake, proceed through the escalation rungs below.

### Rollback

```sh
./uninstall.sh
```

Or manually:

```sh
rm -f ~/.config/systemd/user/plasma-powerdevil.service.d/no-ddcutil.conf
rmdir --ignore-fail-on-non-empty ~/.config/systemd/user/plasma-powerdevil.service.d
systemctl --user daemon-reload
systemctl --user restart plasma-powerdevil.service
```

## Escalation Guide (If Rung 1A Alone Does Not Cure Wake)

Apply one rung at a time and test sleep/wake between changes:

1. **Rung 1B — Lockscreen DPMS timeout (user-only):**
   If your monitor only hangs after locking on AC power, increase or disable the lockscreen turn-off-display timeout in KDE System Settings → Power Management (or `~/.config/powerdevilrc` / `~/.config/kscreenlockerrc`).
2. **Rung 2 — Refresh rate, monitor OSD, and dock isolation (user/hardware):**
   - Lower the external monitor refresh rate from `165 Hz` to `120 Hz` or `100 Hz` in KDE Display Settings (stays within DP 1.2 HBR2 bandwidth over Thunderbolt 3 Alpine Ridge).
   - Check the monitor OSD for **DisplayPort Version**, **Auto Source Switch**, and **Eco / Deep Sleep** options.
   - When the monitor is dark, test pressing the monitor's physical power/joystick button to distinguish monitor DP deep-sleep lockup from a host DPMS/compositor stall.
   - Test a direct USB-C-to-DisplayPort cable bypassing the Thunderbolt dock to isolate dock DP tunneling.
3. **Rung 3 — Kernel DRM diagnostics & Thunderbolt runtime PM (root required, owner-run):**
   - Capture a live repro with `drm.debug=0x1e` (temporary boot parameter or `/sys/module/drm/parameters/debug`) and inspect `journalctl -b 0 -k` for `i915` HPD / DP link-training failures.
   - Test keeping the Thunderbolt host controller and dock active (`power/control=on` via a targeted udev rule in `/etc/udev/rules.d/`) if runtime suspend interferes with HPD/AUX wake.

## Diagnostic Commands (Read-Only)

Useful read-only commands when filing an upstream bug or troubleshooting your own setup:

```sh
# Current DRM connectors and DPMS state
for c in /sys/class/drm/card*-*; do
  [ -d "$c" ] && printf "%-20s status=%-12s enabled=%-9s dpms=%s\n" \
    "$(basename "$c")" "$(cat "$c/status")" "$(cat "$c/enabled")" "$(cat "$c/dpms")"
done

# KDE Wayland output configuration
kscreen-doctor -o

# Recent PowerDevil DDC/CI & display-watch errors
journalctl --user -b 0 -u plasma-powerdevil.service --no-pager | grep -iE "ddc|ddca|EREMOTEIO|NULL_RESPONSE|failed"

# Thunderbolt authorization & runtime PM state
boltctl list
grep . /sys/bus/thunderbolt/devices/*/power/{control,runtime_status} 2>/dev/null
```

## License

MIT — see [LICENSE](LICENSE).
