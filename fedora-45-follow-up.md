# DisplayPort wake follow-up on Fedora 45

29 December 2026 · KDE Plasma 6.8.4 on Wayland · Linux 7.3.11 · libddcutil 3.0.2

The PowerDevil drop-in was already working. The external display still allowed DDC/CI and the lock screen used a much shorter display sleep timer than the desktop. We changed both user settings and verified the running configuration. A physical wake after extended display sleep remains unverified.

## Evidence before the changes

- PowerDevil was active with `POWERDEVIL_NO_DDCUTIL=1` in its running process. This boot's PowerDevil log contained a library startup message but no display-watch startup or DDC retry signatures.
- The external monitor was the only active display. During a locked session, several Plasma clients reported a temporary lack of outputs twice, five seconds apart. The kernel log showed no corresponding Thunderbolt disconnect. Several clients can report the same event.
- These observations do not establish whether the monitor, dock, compositor or another component caused a failed wake.

## External monitor

Run `kscreen-doctor -o` in the desktop session. Identify the connected, enabled external monitor and record the original DDC/CI setting. Substitute its connector name for `DP-1`. Skip the change if it is already disallowed. Avoid editing saved KWin profiles by connector name. This laptop had several saved profiles for the same port.

```sh
kscreen-doctor output.DP-1.ddcCi.disallow
kscreen-doctor -o
kscreen-doctor --dpms show
```

[KScreen 6.8.4 accepts allow and disallow](https://github.com/KDE/libkscreen/blob/v6.8.4/src/doctor/doctor.cpp#L494-L505). Use the monitor buttons for hardware brightness. Plasma may offer software dimming instead.

**Observed result.** KScreen reported `DDC/CI: disallowed` and KWin saved that change for one profile. The monitor remained on at 3440 × 1440 and 165 Hz. KScreen also began reporting a brightness value of 100%. The laptop panel stayed disabled. Layout, scale and refresh rate were unchanged.

To restore the previously allowed setting on the same monitor, run `kscreen-doctor output.DP-1.ddcCi.allow`.

## Locked display on AC

This is an optional mitigation for a display that sleeps too soon after locking. It can increase power use and delays the next sleep transition. It does not repair a failed DisplayPort link.

Read both settings first. Record any existing override so you can restore it.

```sh
kreadconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutSec --default unset
kreadconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutWhenLockedSec --default unset
```

Here the normal timeout was 3600 seconds. The locked timeout was unset, so Plasma used its [60-second default](https://github.com/KDE/powerdevil/blob/v6.8.4/PowerDevilProfileSettings.kcfg#L64-L66). PowerDevil 6.8.4 [uses the normal display timeout for a negative locked timeout](https://github.com/KDE/powerdevil/blob/v6.8.4/daemon/actions/bundled/dpms.cpp#L172-L174).

```sh
kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutWhenLockedSec -- -1
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement refreshStatus
```

**Observed result.** PowerDevil [reloaded the profile](https://github.com/KDE/powerdevil/blob/v6.8.4/daemon/powerdevilcore.cpp#L276-L284) and reported AC as active. Reading the settings again returned `3600` and `-1`. Only the locked AC display timeout changed in `powerdevilrc`. Automatic locking, authentication, suspend and battery settings were left alone.

For a previously unset key, undo the override as follows. If the key had a value, replace `--delete` with `--` followed by the old value.

```sh
kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayIdleTimeoutWhenLockedSec --delete
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement refreshStatus
```

The write and delete commands restored a temporary copy of the original configuration byte for byte. Both changes above are independent of `install.sh` and `uninstall.sh`.

## What remains to test

With someone at the laptop and a way to recover the display, lock the session on AC, wait for actual display sleep and wake it using the keyboard. Confirm that the monitor shows the lock screen and returns to the original mode after unlocking. Repeat after a longer idle period. A lit lock screen before the timeout or an “on” status in software cannot confirm physical wake.

If it fails again, note the time, check for matching DRM and Thunderbolt events, and test one variable at a time. Both 120 Hz and approximately 100 Hz were available at the same resolution here. Neither was applied.
