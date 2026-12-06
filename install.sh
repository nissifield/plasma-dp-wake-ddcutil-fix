#!/usr/bin/env bash
# Install the user-level systemd drop-in disabling PowerDevil DDC/CI probing.
# Runs unprivileged (no sudo). Safe to re-run.
set -euo pipefail

src="$(cd "$(dirname "$0")" && pwd)/systemd/plasma-powerdevil.service.d/no-ddcutil.conf"
dest_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/plasma-powerdevil.service.d"
dest="$dest_dir/no-ddcutil.conf"

if ! systemctl --user is-active --quiet plasma-powerdevil.service; then
  echo "error: plasma-powerdevil.service is not active on the user systemd bus" >&2
  exit 1
fi

mkdir -p "$dest_dir"
if [ -e "$dest" ]; then
  bak="${dest}.bak-$(date +%Y%m%d-%H%M%S)"
  cp -pn "$dest" "$bak"
  echo "Backed up existing drop-in to $bak"
fi

install -m 0644 "$src" "$dest"
systemctl --user daemon-reload
systemctl --user restart plasma-powerdevil.service

# Verify
grep -Fxq 'Environment=POWERDEVIL_NO_DDCUTIL=1' "$dest"
systemctl --user is-active --quiet plasma-powerdevil.service
systemctl --user show -p DropInPaths,Environment --value plasma-powerdevil.service | grep -Fq 'POWERDEVIL_NO_DDCUTIL=1'

echo "Installed and verified: $dest"
echo "plasma-powerdevil.service is active with POWERDEVIL_NO_DDCUTIL=1"
