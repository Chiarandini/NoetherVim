#!/usr/bin/env bash
# The live snippet harness (docs/design/snippets.md §21.4, L3): a real
# terminal Neovim with full NoetherVim from this checkout, snipdex, the
# fixture plugins and friendly-snippets (pinned), in a private tmux server.
# Keys go in as typed; assertions read state over RPC and the captured
# screen.
#
#   tests/snippets_live.sh [--fresh] [--nvim <binary>] [--keep] [story...]
#
# Plugins install once into $LIVE_DATA (default ~/.cache/snipdex-live) and
# are reused; --fresh wipes that first. Config, state and cache are fresh
# per story, under a directory in $TMPDIR, removed afterwards unless --keep.
# Needs: tmux, snipdex.nvim at $SNIPDEX_DIR (default ~/git/snipdex.nvim)
# with its tests/deps.sh run (friendly-snippets).
set -uo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
data="${LIVE_DATA:-$HOME/.cache/snipdex-live}"
nvim_bin=nvim
fresh=0
keep=0
stories=()
while [ $# -gt 0 ]; do
	case "$1" in
		--fresh) fresh=1 ;;
		--keep) keep=1 ;;
		--nvim) nvim_bin="$2"; shift ;;
		-h|--help) sed -n '2,/^set -/p' "${BASH_SOURCE[0]}" | sed -e '/^set -/d' -e 's/^# \{0,1\}//'; exit 0 ;;
		*) stories+=("$1") ;;
	esac
	shift
done
command -v tmux >/dev/null || { echo "tmux is needed" >&2; exit 2; }
[ "$fresh" -eq 1 ] && rm -rf "$data"
mkdir -p "$data"
root="$(mktemp -d "${TMPDIR:-/tmp}/snipdex-live.XXXXXX")"
export LIVE_ROOT="$root" LIVE_DATA="$data" LIVE_NVIM="$nvim_bin"
nvim --headless --clean -l "$repo/tests/live/run.lua" ${stories[@]+"${stories[@]}"}
status=$?
tmux -L snipdex-live kill-server 2>/dev/null || true
if [ "$keep" -eq 1 ]; then echo "kept: $root"; else rm -rf "$root"; fi
exit $status
