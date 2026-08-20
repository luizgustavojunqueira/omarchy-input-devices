#!/usr/bin/env bash
# Install this working copy for development.
#
# NOT how anyone else installs this — users run `omarchy plugin add <git-url>`,
# which clones the repo into ~/.config/omarchy/plugins/<id>/. That path is the
# only supported one, and the validator refuses symlinks anywhere inside a
# plugin folder, so this script clones too rather than linking. The cost is that
# edits here do not reach the installed copy until you re-run it.
set -euo pipefail

source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
plugin_id="$(jq -r '.id' "$source_dir/manifest.json")"
plugins_dir="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins"
target="$plugins_dir/$plugin_id"

omarchy plugin validate "$source_dir"

mkdir -p "$plugins_dir"
rm -rf "$target"
git -C "$source_dir" rev-parse --git-dir >/dev/null 2>&1 ||
  { echo "dev-install: $source_dir is not a git repo" >&2; exit 1; }
git clone --quiet -- "$source_dir" "$target"
echo "cloned $plugin_id into $target"

omarchy-shell shell rescanPlugins >/dev/null
sleep 1
omarchy plugin enable "$plugin_id" || true

echo
echo "Done. Look for the 󰌌 button on the right of the bar."
echo "If it does not appear, run: omarchy restart shell"
