# DisplayPort wake follow-up on Fedora 45

29 December 2026 · KDE Plasma 6.8.4 on Wayland · Linux 7.3.11 · libddcutil 3.0.2

The PowerDevil drop-in was already active. We disabled DDC/CI for the external display and extended the locked timeout to match the desktop. **The monitor failed again.** See the [30 December update](#prevent-automatic-display-sleep-on-ac) for the next trial and rollback.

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

## Prevent automatic display sleep on AC

30 December 2026 · Fedora 45 · Plasma Wayland 6.8.4 · Intel i915 · CalDigit TS3 Plus · Samsung LC34G55T

The display remained dark until the owner disconnected and restored monitor power. Both DDC changes were still active. The normal AC timeout was 3600 seconds and the locked timeout inherited it. Plasma clients reported no outputs twice during a long locked session. KWin saved its output configuration during the second event. Several clients logged each event. The journal showed no matching Thunderbolt disconnect, system suspend, DDC retry or explicit i915 link error. The timestamps alone cannot distinguish the initial fault from a recovery attempt.

The owner reports that Windows wakes the display on the same setup. That helps narrow the investigation to differences between the two display paths. It does not tell us which of KWin, the Linux driver, dock negotiation or monitor behaviour is responsible.

### Trial

Use this only for failures associated with idle display sleep. It affects **all screens on AC**, including the laptop panel away from the dock. Expect increased power use and a lit lock screen. Automatic locking, battery settings, manual display-off commands and system suspend are separate. This change is independent of both repository scripts.

Read and save the original value first. If it is already false, skip the change. Run the commands as the logged-in desktop user.

```sh
kreadconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle --default unset
```

```sh
kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle --type bool false
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement refreshStatus
kreadconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle --default unset
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement currentProfile
kscreen-doctor --dpms show
```

Expect `false` and the `AC` profile while plugged in. [PowerDevil 6.8.4 skips the idle display timer when this switch is off](https://github.com/KDE/powerdevil/blob/v6.8.4/daemon/actions/bundled/dpms.cpp#L159-L229). On our system the profile refresh triggered a configuration read, only this key changed and all KScreen output settings stayed identical at 3440 × 1440, 165 Hz. Software reporting the display as on cannot confirm a visible picture.

### Undo the trial

If the original value was `unset`, remove just this override. If it was explicitly `true`, replace `--delete` with `--type bool true`. Leave a previously disabled setting alone.

```sh
kwriteconfig6 --file powerdevilrc --group AC --group Display --key TurnOffDisplayWhenIdle --delete
busctl --user call org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement org.kde.Solid.PowerManagement refreshStatus
```

We tested the round trip on temporary copies with the key absent, true and false. Each copy matched its starting contents byte for byte.

### What remains to test

With the trial active, leave the laptop plugged in and locked for longer than the previous one-hour timeout. Check that the monitor continues to show the lock screen and accepts input. This tests avoidance of idle sleep. A true wake test requires restoring automatic sleep first and having someone present with a way to recover the display.

If it goes dark again, record the time of the failure separately from any cable or power changes. Check whether the monitor can show its own on-screen menu before cycling power. Try one change at a time. The next candidate is 120 Hz at the same resolution with someone present. A separate test can bypass the dock with a direct USB-C to DisplayPort cable.
