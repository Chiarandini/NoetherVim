#!/usr/bin/env bash
# The precedence sentinels: a user's settings win over NoetherVim's, at
# startup and after plugins load, and a start says nothing it should not.
#
#   tests/sentinel/run.sh [--nvim <binary>] [--bundles] [--fresh] [--keep]
#
# Starts NoetherVim from this checkout, headless, with the user config in
# tests/sentinel/config, and checks effective values only (maparg, options,
# commands), so the mechanism behind them stays free to change. --bundles
# also starts it once with every bundle in init.lua.example on.
#
# One line per check, `ID  pass|FAIL|xfail|XPASS  what`. xfail is a known
# defect, listed in KNOWN (probe.lua); one that starts passing (XPASS) fails
# the run until its line there is deleted.
#
# Nothing of yours is read or written: all four XDG directories are the
# suite's. Plugins install once per Neovim version into $SENTINEL_CACHE
# (default ~/.cache/noethervim-sentinel); --fresh wipes that first. Mason
# tools and parsers are never fetched.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
nvim_bin="nvim"
bundles=0
fresh=0
keep=0
while [ $# -gt 0 ]; do
	case "$1" in
		--nvim) nvim_bin="$2"; shift ;;
		--bundles) bundles=1 ;;
		--fresh) fresh=1 ;;
		--keep) keep=1 ;;
		-h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed -e '/^set -/d' -e 's/^# \{0,1\}//'; exit 0 ;;
		*) echo "unknown argument: $1 (see --help)" >&2; exit 2 ;;
	esac
	shift
done
nvim_bin="$(type -P "$nvim_bin")" || { echo "no such nvim" >&2; exit 2; }

version="$("$nvim_bin" --version | sed -n '1s/^NVIM //p')"
cache="${SENTINEL_CACHE:-$HOME/.cache/noethervim-sentinel}/$version"
[ "$fresh" -eq 1 ] && rm -rf "$cache"
root="$(mktemp -d "${TMPDIR:-/tmp}/noethervim-sentinel.XXXXXX")"
root="$(cd "$root" && pwd -P)"
mkdir -p "$cache" "$root/work"
finish() { if [ "$keep" -eq 1 ]; then echo "kept: $root"; else rm -rf "$root"; fi; }
trap finish EXIT

export NVIM_APPNAME=sentinel XDG_DATA_HOME="$cache/data"
# VIMRUNTIME too: one of another version's would run --nvim on its files.
unset NOETHERVIM_NO_USER VIMINIT NVIM VIMRUNTIME

# Each start has config, state and cache directories of its own, so that they
# can run side by side; the installed plugins are shared.
use() { # <case set>
	export XDG_CONFIG_HOME="$root/$1/config" XDG_STATE_HOME="$root/$1/state" XDG_CACHE_HOME="$root/$1/cache"
	config="$XDG_CONFIG_HOME/sentinel"
	mkdir -p "$config"
}
# init.lua is the shipped template, loading this checkout, downloads off.
write_init() { # [every bundle: 1]
	{
		printf 'vim.g.noethervim_dev = "%s"\nvim.g.noethervim_auto_install = false\n' "$repo"
		if [ "${1:-0}" = 1 ]; then
			sed 's|-- \({ import = "noethervim\.bundles\.\)|\1|' "$repo/init.lua.example"
		else
			cat "$repo/init.lua.example"
		fi
	} > "$config/init.lua"
}
launch() { "$nvim_bin" --headless "$@" 2>&1; }

# A git repository, so that gitsigns attaches.
work="$root/work"
printf 'local M = {}\nfunction M.f(x)\n  if x then\n    return 1\n  end\nend\nreturn M\n' > "$work/a.lua"
cp "$work/a.lua" "$work/b.lua"
printf '# Title\n\nText.\n' > "$work/note.md"
git -C "$work" init -q
git -C "$work" add -A
git -C "$work" -c user.name=sentinel -c user.email=sentinel@localhost -c commit.gpgsign=false commit -qm start

probe() { # <case set> [file]
	use "$1"
	export SENTINEL_CASES="$1" SENTINEL_RESULTS="$root/$1/results"
	shift
	(cd "$work" && launch "$@" "+luafile $here/probe.lua") > "$root/$SENTINEL_CASES/output"
	# The probe writes `done` last, so one that stopped early is a failure.
	if ! grep -qs "^done $SENTINEL_CASES\$" "$SENTINEL_RESULTS"; then
		echo "RUN-$SENTINEL_CASES  FAIL  the probe did not finish: $(tail -5 "$root/$SENTINEL_CASES/output" | tr '\n' ' ')" >> "$SENTINEL_RESULTS"
	fi
}

sets=(start user nouser)
[ "$bundles" -eq 1 ] && sets+=(bundles)
for set in "${sets[@]}"; do use "$set"; write_init; done
for set in user nouser; do use "$set"; cp -R "$here/config/." "$config/"; done
[ "$bundles" -eq 1 ] && { use bundles; write_init 1; }

# One install before the rest, from the last set: with --bundles, that is
# the one with every plugin the others need. `pkg` because lazy.nvim keeps the
# rocks a plugin needs in its state directory, which is new on every run.
use "${sets[${#sets[@]}-1]}"
NOETHERVIM_NO_USER=1 launch "+Lazy! install" "+Lazy! pkg" "+qa!" > "$root/install.log" || {
	tail -40 "$root/install.log"
	echo "summary: $version: install failed"
	exit 1
}

probe start &
probe user a.lua &
(export NOETHERVIM_NO_USER=1; probe nouser a.lua) &
[ "$bundles" -eq 1 ] && probe bundles &
wait

results="$root/results"
for set in "${sets[@]}"; do cat "$root/$set/results"; done | grep -v '^done ' > "$results"
cat "$results"
# An install that failed quietly shows up above as a plugin's complaint.
grep -q 'BUNDLES .*FAIL' "$results" && grep -iE 'error|failed' "$root/install.log" | head -20
count() { grep -cE "^[A-Za-z0-9-]+ +$1 " "$results"; }
bad=$(( $(count FAIL) + $(count XPASS) ))
echo "summary: $version: $(count pass) pass, $(count xfail) known, $bad failing"
[ "$bad" -eq 0 ]
