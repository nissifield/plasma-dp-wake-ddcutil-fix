#!/usr/bin/env bash
# Roll back the user-level PowerDevil no-ddcutil systemd drop-in.
set -euo pipefail

dest_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/plasma-powerdevil.service.d"
dest="$dest_dir/no-ddcutil.conf"

rm -f "$dest"
rmdir --ignore-fail-on-non-empty "$dest_dir" 2>/dev/null || true

systemctl --user daemon-reload
systemctl --user restart plasma-powerdevil.service
systemctl --user is-active --quiet plasma-powerdevil.service

echo "Removed $dest and restarted plasma-powerdevil.service"
