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

## If the drop-in is already active

**The fault returned on our reference setup.** The monitor needed a power cycle even with PowerDevil DDC probing disabled, DDC/CI disallowed on the external output and a one-hour display timeout while locked. Treat the installer as a DDC workaround.

For failures after a long idle period, see [prevent automatic display sleep on AC](fedora-45-follow-up.md#prevent-automatic-display-sleep-on-ac). This optional workaround keeps the screen powered while plugged in, including at the lock screen. It increases power use. We verified the setting and rollback procedure. Physical reliability remains under test.

## Observations from the original failure

Inspecting `journalctl --user -u plasma-powerdevil.service` and kernel DRM/Thunderbolt logs during a sleep/wake failure showed:

1. **DP-AUX / DDC/CI bus stalls during sleep and replug:** When the display dims or enters DPMS sleep, PowerDevil's `libddcutil` integration sends DDC/CI brightness commands over the DisplayPort AUX I2C bus (`/dev/i2c-*`), failing retries with `-3007` (`DDCRC_RETRIES`). After unplugging and replugging the Thunderbolt dock, DRM re-detects the DisplayPort connector, but DP-AUX immediately fails with `EREMOTEIO(-121)` (`ddc working: false`) until the link bounces again.
2. **External-only layout.** With the laptop panel disabled, the external monitor is the only visible output. A placeholder-screen message can accompany an output change. That message alone cannot identify a DDC failure.
3. **Other factors to isolate.** High refresh rates, monitor deep sleep and dock power management can affect link recovery. The configured mode and controller model alone do not establish the negotiated link speed, compression or the cause of a failed wake.

## Disable PowerDevil DDC probing (Rung 1A)

Disable PowerDevil's `libddcutil` DDC/CI probing via a user systemd drop-in (`POWERDEVIL_NO_DDCUTIL=1`). This skips [PowerDevil’s DDC detector](https://github.com/KDE/powerdevil/blob/v6.8.4/daemon/controllers/ddcutildetector.cpp#L84-L114). It leaves the internal backlight, monitor buttons and display sleep settings alone. Other programs can still use DDC/CI.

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

*(Optional)* In **KDE System Settings → Display & Monitor**, also turn off **Control hardware brightness via DDC/CI** for the external display to disallow hardware brightness control on that output. See the [command-line steps](fedora-45-follow-up.md#external-monitor).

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
- Check the current service invocation for `ddca_start_watch_displays`, `libddcutil watch thread` or repeated DDC errors. A `Starting libddcutil` banner alone does not establish that a display watcher started.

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
   If the problem appears while locked on AC power, [check the separate locked display timeout](fedora-45-follow-up.md#locked-display-on-ac). A longer timeout only delays the transition. For a controlled trial, [disable automatic display sleep on AC](fedora-45-follow-up.md#prevent-automatic-display-sleep-on-ac). Keep the screen lock enabled.
2. **Rung 2 — Refresh rate, monitor OSD, and dock isolation (user/hardware):**
   - Try a lower refresh rate listed for the current resolution, such as `120 Hz` or `100 Hz`. Record the original mode first. A lower rate reduces bandwidth demand.
   - Check the monitor OSD for **DisplayPort Version**, **Auto Source Switch**, and **Eco / Deep Sleep** options.
   - When the monitor is dark, test pressing the monitor's physical power/joystick button to distinguish monitor DP deep-sleep lockup from a host DPMS/compositor stall.
   - Test a direct USB-C-to-DisplayPort cable bypassing the Thunderbolt dock to isolate dock DP tunneling.
3. **Rung 3 — Kernel DRM diagnostics & Thunderbolt runtime PM (root required, owner-run):**
   - Capture a live repro with `drm.debug=0x1e` (temporary boot parameter or `/sys/module/drm/parameters/debug`) and inspect `journalctl -b 0 -k` for `i915` HPD / DP link-training failures.
   - Test keeping the Thunderbolt host controller and dock active (`power/control=on` via a targeted udev rule in `/etc/udev/rules.d/`) if runtime suspend interferes with HPD/AUX wake.

## Diagnostic Commands (Read-Only)

Use these commands locally. Redact hostnames, user paths, serial numbers and device identifiers before sharing results.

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
