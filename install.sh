#!/usr/bin/env bash
# Link this plugin into the Omarchy shell and wire its Hyprland config hook.
set -euo pipefail

source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
plugin_id="luizg.input-manager"
plugins_dir="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"
link="$plugins_dir/$plugin_id"

mkdir -p "$plugins_dir"
ln -sfn "$source_dir" "$link"
echo "linked $link -> $source_dir"

omarchy-shell shell rescanPlugins >/dev/null
sleep 1
omarchy plugin enable "$plugin_id"

echo
echo "Done. Look for the 󰌌 button on the right of the bar."
echo "If it does not appear, run: omarchy restart shell"
