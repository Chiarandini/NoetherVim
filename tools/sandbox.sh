#!/usr/bin/env bash
# Launch a throwaway NoetherVim that loads this checkout, with the bundles
# you name switched on and the tools you name missing from PATH: what a new
# user without those tools sees, without touching your own config.
# NoetherVim's own files are read-only in it, as in an installed copy.
#
#   tools/sandbox.sh --bundle languages.latex --hide latexmk
#
# It runs under its own NVIM_APPNAME (nvsandbox), so its config, plugins and
# state sit in their own XDG directories. The first launch installs the
# plugins, as a new user's does; later launches reuse them. --fresh wipes
# all four directories first, back to that first launch.
#
# init.lua is written again on every launch, from init.lua.example plus the
# bundles named, so the flags are the configuration. lua/ is left
# alone: ~/.config/nvsandbox/lua/config.lua is the place to try a
# setting, such as `tool_warnings = { latexmk = false }`.
#
# A hidden tool is hidden by PATH. Neovim, and everything it starts, gets a
# PATH of one directory holding a link to every executable on yours except
# the ones named, so a shell started inside sees the same. On macOS,
# NoetherVim puts Homebrew's directories back on PATH while it starts
# (options.lua, for Neovim launched from the Dock), so a hook then takes out
# any PATH entry that holds a hidden tool again.
#
# Usage:
#   tools/sandbox.sh [--bundle <category.name>]... [--hide <exe>]...
#                    [--fresh] [-- <nvim arguments>]
#   NVSANDBOX_APPNAME=other tools/sandbox.sh ...   # a second sandbox
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
template="$repo/init.lua.example"
appname="${NVSANDBOX_APPNAME:-nvsandbox}"

bundles=()
hidden=""
fresh=0
nvim_args=()

need_value() {
	if [ $# -lt 2 ] || [ "${2#-}" != "$2" ]; then
		echo "$1 needs a value" >&2
		exit 2
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
		--bundle) need_value "$@"; bundles+=("$2"); shift ;;
		--hide)   need_value "$@"; hidden="$hidden|$2"; shift ;;
		--fresh)  fresh=1 ;;
		-h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed -e '/^set -/d' -e 's/^# \{0,1\}//'; exit 0 ;;
		--) shift; nvim_args=("$@"); break ;;
		*) echo "unknown argument: $1 (see --help)" >&2; exit 2 ;;
	esac
	shift
done

# Same guard as fresh-install.sh: this deletes without asking, which is
# only acceptable for a name that is nobody's real editor.
if [ "$appname" = "nvim" ]; then
	echo "Refusing to use NVIM_APPNAME=nvim, which is the default config." >&2
	exit 1
fi

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/$appname"
data_dir="${XDG_DATA_HOME:-$HOME/.local/share}/$appname"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/$appname"
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/$appname"

if [ "$fresh" -eq 1 ]; then
	for dir in "$config_dir" "$data_dir" "$state_dir" "$cache_dir"; do
		[ -d "$dir" ] && { echo "rm -rf $dir"; rm -rf "$dir"; }
	done
fi

# ── init.lua: the template, loading this checkout, with the bundles on ──
grep -qF 'vim.g.noethervim_dev' "$template" || {
	echo "init.lua.example no longer reads vim.g.noethervim_dev;" >&2
	echo "tools/sandbox.sh needs updating." >&2
	exit 1
}
mkdir -p "$config_dir"
init="$config_dir/init.lua"
{
	head -n 1 "$template"
	printf 'vim.g.noethervim_dev = "%s"\nvim.g.noethervim_sandbox = true\n' "$repo"
	tail -n +2 "$template"
} > "$init.new"
for bundle in ${bundles[@]+"${bundles[@]}"}; do
	line="{ import = \"noethervim.bundles.$bundle\" }"
	grep -qF -- "-- $line" "$init.new" || {
		echo "init.lua.example has no commented-out line for bundle $bundle" >&2
		rm -f "$init.new"
		exit 1
	}
	sed "s|-- $line|$line|" "$init.new" > "$init.tmp" && mv "$init.tmp" "$init.new"
done
mv "$init.new" "$init"

# ── PATH: every executable on yours, except the hidden ones ─────────────
if [ -n "$hidden" ]; then
	bin="${TMPDIR:-/tmp}/$appname-bin"
	rm -rf "$bin"
	mkdir -p "$bin"
	IFS=: read -r -a path_dirs <<< "$PATH"
	for dir in "${path_dirs[@]}"; do
		[ -d "$dir" ] || continue
		links=()
		for file in "$dir"/*; do
			name="${file##*/}"
			case "$hidden|" in *"|$name|"*) continue ;; esac
			# The first directory on PATH wins, as it does for the shell.
			[ -L "$bin/$name" ] && continue
			if [ -f "$file" ] && [ -x "$file" ]; then links+=("$file"); fi
		done
		[ ${#links[@]} -gt 0 ] && ln -s "${links[@]}" "$bin/"
	done
	export PATH="$bin"

	# Again and again, not once: NoetherVim adds Homebrew back while it
	# starts, and a plugin loaded later may add more (Mason its bin/). Each
	# pass runs before the missing-tool check can look, which happens at
	# VeryLazy and on FileType.
	hook="$bin.lua"
	{
		echo "-- Written by tools/sandbox.sh: keep the hidden tools hidden."
		printf 'local hidden = {'
		for name in ${hidden//|/ }; do printf ' "%s",' "$name"; done
		echo ' }'
		cat <<-'LUA'
			local function hide()
			  local keep = {}
			  for dir in vim.env.PATH:gmatch("[^:]+") do
			    local holds = false
			    for _, name in ipairs(hidden) do
			      if vim.uv.fs_stat(dir .. "/" .. name) then holds = true end
			    end
			    if not holds then keep[#keep + 1] = dir end
			  end
			  vim.env.PATH = table.concat(keep, ":")
			end
			local group = vim.api.nvim_create_augroup("sandbox_hide", { clear = true })
			vim.api.nvim_create_autocmd({ "VimEnter", "FileType" }, { group = group, callback = hide })
			vim.api.nvim_create_autocmd("User", { group = group, pattern = "VeryLazy", callback = hide })
		LUA
	} > "$hook"
	nvim_args=(--cmd "luafile $hook" ${nvim_args[@]+"${nvim_args[@]}"})
	echo "Hidden from PATH:${hidden//|/ }"
fi

echo "Bundles on: ${bundles[*]:-none}   (NVIM_APPNAME=$appname)"
NVIM_APPNAME="$appname" exec nvim ${nvim_args[@]+"${nvim_args[@]}"}
