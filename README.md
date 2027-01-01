# NoetherVim

A Neovim distribution with a minimal abstraction layer, where LaTeX gets the same first-class treatment as LSP and treesitter.

![Dashboard, file picker, a LaTeX buffer, the which-key prefix panel, the keymap diff, and the label picker](docs/assets/hero.gif)

Everything you'd expect is configured out of the box: completion (blink.cmp), diagnostics, formatters, treesitter, and aggressive lazy-loading for a fast startup. Debugging, testing, git UIs and language-specific tooling are opt-in bundles.

The distro is opinionated, but anything and everything can be overridden from your own config directory; in fact the distro's architecture prioritizes easy overriding (see [Configuration](docs/configuration.md)).

It is named after [Emmy Noether](https://en.wikipedia.org/wiki/Emmy_Noether), whose name also happens to contain *nvim* - *noether**Vim***.

The documentation lives at **[nathanaelsrawley.com/noethervim](https://nathanaelsrawley.com/noethervim/)** - the same guides as `docs/`, plus the full `:help noethervim` reference rendered as a searchable page. This README covers installing, updating and removing NoetherVim; everything about using the editor is there or in `:help`.


> [!NOTE]
> NoetherVim is in **alpha**. The core is stable for daily use, but what counts as a "default" vs. an "overridable" option is still being refined. These choices grew out of my Neovim use and represent my best idea of good, agnostic defaults. If you think there are better choices, [open an issue](https://github.com/Chiarandini/NoetherVim/issues) and we can address it there.
>
> **Breaking changes during alpha do not ship with deprecation shims.** Renames, command consolidations, and option-key changes land directly, and [NEWS.md](NEWS.md) says what to do about each. From the beta on, the public names in `:help noethervim-api` change only after a release that warns first. Default keys are not frozen; the same section says what is promised about them.


## Why another distribution?

There are many stable and mature Neovim distributions available:
[LazyVim](https://www.lazyvim.org/), [AstroNvim](https://docs.astronvim.com/),
[NvChad](https://nvchad.com/) and [LunarVim](https://www.lunarvim.org/) are all
actively maintained, and
[kickstart.nvim](https://github.com/nvim-lua/kickstart.nvim) is the standard
launch-pad. **If you want a distribution without strong preferences about
keymaps or workflows, LazyVim is probably the right pick.** It shares the same
"use Neovim primitives, no DSL" principle and has the biggest community.

NoetherVim exists for the cases where I wanted a different set of opinions:

- **Keybindings follow Vim's native prefix conventions, plus one addition.**
`<C-w>` for window manipulation, `[`/`]` for directional navigation, `[o`/`]o`
for option toggles, `g` for goto and LSP actions. `<Leader>` and
`<LocalLeader>` stay separated (global vs. filetype-specific, per `:help
maplocalleader`), so Vim-flavoured muscle memory transfers intact. The one
addition is a search leader, defaulting to `<Space>`, which owns every fuzzy
picker. See [Keybinding philosophy](docs/keybindings.md).

- **The source is the documentation.** `:NoetherVim files` and `:NoetherVim
grep` open the distro's own source code read-only in the editor, and every plugin
spec and bundle leads with a header comment describing what it configures.
`<CR>` on a row of the keymap guide jumps to the line that defined it.

- **Overriding is scaffolded and checked.** `:NoetherVim templates` writes
starting points into `lua/`, and `:NoetherVim override` seeds one with the
upstream spec's repo strings as commented stubs. `diff keymaps`, `diff options`
and `diff autocmds` mark which entries a user config has changed, and
`:checkhealth noethervim` flags any override whose upstream file has moved on.

- **Vim's own patterns, extended.** Vim's `ZZ` and `ZQ` grow into a
full `Z` grid across quit, write, and buffer-delete. `<Esc>` leaves a mode, and
now also clears search highlight, hover floats and stale notifications. Arrow
keys duplicate `hjkl`, so they resize the window instead. `<C-]>` and the tag
stack jump LaTeX labels across subfiles.

- **LaTeX, BibTeX and VimTeX are first-class.** The distro ships custom
Snacks-based label and heading pickers, snippets, BibTeX and Zotero
citation tooling, and adds 1000+ mathematical terms and names to the spell
dictionary. See the [onboarding guide for
mathematicians](docs/onboarding/mathematicians.md).

- **Bundles cover non-coding work.** `writing/` (obsidian, neorg, markdown),
`practice/` (training, hardtime, presentation) and `terminal/` (tmux,
remote-dev) are first-class categories alongside `languages/` and `tools/`.

Neovim 0.12 ships a built-in package manager (`vim.pack`), but NoetherVim
stays on lazy.nvim because the override model (deep-merged `opts`,
auto-imported bundle directories, lazy-loading via `event`/`keys`/`cmd`/`ft`)
depends on its spec system; `vim.pack` is a plain installer and doesn't
provide that layer yet.

There is a personal reason too. After ten years of Vim and Neovim my dotfiles
had grown to roughly 10k lines, so this is partly a project to turn that
personal setup into something other people can use.

## Requirements

- Neovim >= 0.12
- A [Nerd Font](https://www.nerdfonts.com/) for icons along with a compatible terminal.
- `git`, `curl`, [`ripgrep`](https://github.com/BurntSushi/ripgrep) and
  [`fd`](https://github.com/sharkdp/fd)
- a C compiler, `make`, and the
  [tree-sitter CLI](https://github.com/tree-sitter/tree-sitter/releases) 0.26.1
  or newer, which build the treesitter parsers and LuaSnip's regex support
- `unzip`, and for two of the tools core installs, Node.js with npm
  (`prettierd`) and Python 3 with its `venv` module (`basedpyright`)

NoetherVim is developed and used daily on macOS. Linux is supported: the
language bundles are tested on Ubuntu, LaTeX there is not. WSL and native
Windows are untested. The clipboard keys need a clipboard tool on Linux;
`:checkhealth vim.provider` says whether Neovim found one.

<details>
<summary>Platform install commands</summary>

**macOS**
```bash
xcode-select --install   # git, make and a C compiler; skip if you have them
brew install neovim ripgrep fd tree-sitter-cli node
```

**Ubuntu / Debian**
> `apt install neovim` ships an outdated version on most releases.
> Use the [Neovim PPA](https://github.com/neovim/neovim/blob/master/INSTALL.md#ubuntu),
> an [AppImage](https://github.com/neovim/neovim/releases), or
> [bob](https://github.com/MordechaiHadad/bob) to get Neovim >= 0.12.
```bash
sudo apt install -y git curl unzip build-essential ripgrep fd-find python3-venv nodejs npm
```
> The tree-sitter CLI is not packaged, or too old. Its own build needs Ubuntu
> 24.04, Debian 13 or newer (`arm64` in place of `x64` on ARM); on an older
> release, `cargo install tree-sitter-cli`.
```bash
curl -fLo /tmp/tree-sitter.zip https://github.com/tree-sitter/tree-sitter/releases/latest/download/tree-sitter-cli-linux-x64.zip
sudo unzip -o /tmp/tree-sitter.zip -d /usr/local/bin
```

**Arch**
```bash
sudo pacman -S neovim git curl unzip base-devel ripgrep fd tree-sitter-cli nodejs npm
```

**Fedora**
```bash
sudo dnf install neovim git curl unzip gcc gcc-c++ make ripgrep fd-find tree-sitter-cli nodejs npm
```

</details>

Some bundles need tools you install yourself. [The bundle
reference](https://nathanaelsrawley.com/noethervim/guides/bundles/) lists
them, and `:checkhealth noethervim` checks those of the bundles you enabled. A
bundle you enabled that cannot work without a missing tool also says so, once
a session, where it matters: `latexmk` on the first `.tex` file, `gh` when
Neovim starts with no file to open. `tool_warnings` in `lua/config.lua`
silences it.

## Installation

> [!IMPORTANT]
> The command below replaces `~/.config/nvim/init.lua`. If you have a Neovim config, move it
> out of the way first (a directory you do not have gives an error you can ignore):
> ```bash
> mv ~/.config/nvim ~/.config/nvim.bak
> mv ~/.local/share/nvim ~/.local/share/nvim.bak
> mv ~/.local/state/nvim ~/.local/state/nvim.bak
> mv ~/.cache/nvim ~/.cache/nvim.bak
> ```
> See [migrating from an existing config](#migrating-from-an-existing-config) for granular
> migration options.

Copy the starter config and open Neovim:

```bash
mkdir -p ~/.config/nvim
curl -fLo ~/.config/nvim/init.lua https://raw.githubusercontent.com/Chiarandini/NoetherVim/main/init.lua.example
nvim
```
This copies NoetherVim's `init.lua` template, which auto-installs lazy.nvim + NoetherVim and the core
plugins, and has all bundles commented out. On first launch, lazy.nvim bootstraps itself, pulls all
plugins, and runs `noethervim.setup()`. If you know what you're doing you can write the `init.lua`
file yourself - this documentation will assume you used the init.lua template provided by
NoetherVim.

> [!TIP]
> **Want to try NoetherVim without replacing your config?** Neovim's `NVIM_APPNAME` feature lets you run multiple configs side by side:
> ```bash
> mkdir -p ~/.config/noethervim
> curl -fLo ~/.config/noethervim/init.lua \
>   https://raw.githubusercontent.com/Chiarandini/NoetherVim/main/init.lua.example
> NVIM_APPNAME=noethervim nvim
> ```
> Your existing `~/.config/nvim/` stays untouched. Add `alias nv='NVIM_APPNAME=noethervim nvim'` (where `nv` can be replaced by any name you want) to your shell profile for convenience.

### Updating

Run `:Lazy update` inside Neovim. This updates the distro and all plugins. During the alpha,
changes land without deprecation periods; [NEWS.md](NEWS.md) lists each one with what to change.

**To undo an update**, put back the `lazy-lock.json` you had before it (keep that file and `init.lua`
in version control, or copy them first), start Neovim, run `:Lazy restore` and restart. If the update
had added or removed plugins, put the old `lazy-lock.json` back once more and restore again:
lazy.nvim rewrites the file from the plugins it knew in that session.

### Migrating from an existing config

Once you're running, you can bring over your personal settings:
- **Plugins**: add lazy.nvim specs to `lua/plugins/` (see [Configuration](docs/configuration.md))
- **Options/keymaps/autocmds**: check what the distro defaults to before re-adding (type
  `:NoetherVim diff {keymaps/options}` to check out the distro's keymaps)
- **LSP configs**: put a server's settings in `after/lsp/<server>.lua`, returning a table; they merge
  over NoetherVim's (`:help noethervim-user-lsp`)

### Uninstalling

Quick crash course: the following are important files/locations for any Neovim setup

| Path | Contents |
|---|---|
| `~/.config/nvim/init.lua` | Neovim's entry point that bootstraps your personal config |
| `~/.config/nvim/lua/` | Your plugin specs, option/keymap/autocmd overrides |
| `~/.config/nvim/lazy-lock.json` | Your pinned plugin versions |
| the rest of `~/.config/nvim/` | Also yours: spelling words (`spell/`), snippets (`LuaSnip/`, `snippet-policy.json`), `after/` |
| `~/.local/state/nvim/` | Shada (command/search history, marks, registers), undo history, sessions, views |

Everything else under `~/.local/share/nvim/` and `~/.cache/nvim/` is installed or generated by the distro and can be regenerated by relaunching Neovim.

**To reset the distribution and keep personal data, run**
```bash
rm -rf ~/.local/share/nvim ~/.cache/nvim
```
This wipes installed plugins (lazy.nvim, NoetherVim, everything else), Mason-managed LSP servers and formatters, and all caches. Your `init.lua`, `lua/`, and editing state (history, undo, sessions) stay intact. Next launch re-bootstraps and reinstalls everything from scratch.


**To reset the distribution and editing state**
```bash
rm -rf ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim
```
Same as above but also drops shada, undo history, sessions, and views. Config is still preserved.


**To fully uninstall**
```bash
rm -rf ~/.config/nvim ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim
```
Removes the config, data, state, and cache directories. Restore your backup if you made one.


> [!TIP]
> If you installed with `NVIM_APPNAME=noethervim`, substitute `noethervim` for `nvim` in every path above.

## Next steps

Open `nvim` and you get a dashboard. Press `f` to find a file, or press any
prefix key, such as `<Space>`, and wait: which-key lists what follows it.

**[Your first session](docs/onboarding/first-session.md)** is a 20-30 minute
walkthrough that ends with a configuration file of your own, one bundle
enabled, and a clean health check. `:Tutor noethervim` covers the same ground
and more as interactive lessons. **Coming in primarily for LaTeX?** Continue
with the [onboarding guide for mathematicians](docs/onboarding/mathematicians.md).

| For | See |
|---|---|
| Every active key, and where it was defined | `<Space>?` |
| Problems with your setup | `:checkhealth noethervim` |
| Every `:NoetherVim` subcommand | `:NoetherVim` |
| Enabling bundles, adding plugins, overriding defaults | [Configuration](docs/configuration.md) |
| Running, testing and debugging code, per language | [Programming languages](docs/languages/README.md) |
| What each key prefix is for | [Keybinding philosophy](docs/keybindings.md) |
| The full reference | `:help noethervim`, or [on the web](https://nathanaelsrawley.com/noethervim/reference/) |

## Bundles

Bundles are optional feature groups, enabled from `:NoetherVim bundles` or in `init.lua` (see [Enabling bundles](docs/configuration.md#enabling-bundles)). The core is fully functional with none enabled. Full descriptions and per-bundle requirements live in [the bundle reference](https://nathanaelsrawley.com/noethervim/guides/bundles/).

<!-- BEGIN GENERATED: bundle-table -->
| Category | Bundles |
|---|---|
| Programming languages | [`c-cpp`](https://nathanaelsrawley.com/noethervim/guides/bundles/#c-cpp), [`go`](https://nathanaelsrawley.com/noethervim/guides/bundles/#go), [`java`](https://nathanaelsrawley.com/noethervim/guides/bundles/#java), [`latex`](https://nathanaelsrawley.com/noethervim/guides/bundles/#latex), [`python`](https://nathanaelsrawley.com/noethervim/guides/bundles/#python), [`rust`](https://nathanaelsrawley.com/noethervim/guides/bundles/#rust), [`web-dev`](https://nathanaelsrawley.com/noethervim/guides/bundles/#web-dev) |
| Tools | [`ai`](https://nathanaelsrawley.com/noethervim/guides/bundles/#ai), [`database`](https://nathanaelsrawley.com/noethervim/guides/bundles/#database), [`debug`](https://nathanaelsrawley.com/noethervim/guides/bundles/#debug), [`git`](https://nathanaelsrawley.com/noethervim/guides/bundles/#git), [`http`](https://nathanaelsrawley.com/noethervim/guides/bundles/#http), [`named-sessions`](https://nathanaelsrawley.com/noethervim/guides/bundles/#named-sessions), [`nvim-dev`](https://nathanaelsrawley.com/noethervim/guides/bundles/#nvim-dev), [`octo`](https://nathanaelsrawley.com/noethervim/guides/bundles/#octo), [`repl`](https://nathanaelsrawley.com/noethervim/guides/bundles/#repl), [`task-runner`](https://nathanaelsrawley.com/noethervim/guides/bundles/#task-runner), [`test`](https://nathanaelsrawley.com/noethervim/guides/bundles/#test), [`trouble`](https://nathanaelsrawley.com/noethervim/guides/bundles/#trouble) |
| Editing | [`comment-box`](https://nathanaelsrawley.com/noethervim/guides/bundles/#comment-box) |
| Navigation | [`argmark`](https://nathanaelsrawley.com/noethervim/guides/bundles/#argmark), [`fff`](https://nathanaelsrawley.com/noethervim/guides/bundles/#fff), [`flash`](https://nathanaelsrawley.com/noethervim/guides/bundles/#flash), [`harpoon`](https://nathanaelsrawley.com/noethervim/guides/bundles/#harpoon), [`projects`](https://nathanaelsrawley.com/noethervim/guides/bundles/#projects), [`yanky`](https://nathanaelsrawley.com/noethervim/guides/bundles/#yanky) |
| Writing & notes | [`markdown`](https://nathanaelsrawley.com/noethervim/guides/bundles/#markdown), [`neorg`](https://nathanaelsrawley.com/noethervim/guides/bundles/#neorg), [`obsidian`](https://nathanaelsrawley.com/noethervim/guides/bundles/#obsidian), [`wrapsearch`](https://nathanaelsrawley.com/noethervim/guides/bundles/#wrapsearch), [`zotero`](https://nathanaelsrawley.com/noethervim/guides/bundles/#zotero) |
| Terminal & environment | [`better-term`](https://nathanaelsrawley.com/noethervim/guides/bundles/#better-term), [`remote-dev`](https://nathanaelsrawley.com/noethervim/guides/bundles/#remote-dev), [`tmux`](https://nathanaelsrawley.com/noethervim/guides/bundles/#tmux) |
| UI & appearance | [`colorscheme`](https://nathanaelsrawley.com/noethervim/guides/bundles/#colorscheme), [`eye-candy`](https://nathanaelsrawley.com/noethervim/guides/bundles/#eye-candy), [`helpview`](https://nathanaelsrawley.com/noethervim/guides/bundles/#helpview), [`minimap`](https://nathanaelsrawley.com/noethervim/guides/bundles/#minimap), [`tableaux`](https://nathanaelsrawley.com/noethervim/guides/bundles/#tableaux) |
| Practice & utilities | [`hardtime`](https://nathanaelsrawley.com/noethervim/guides/bundles/#hardtime), [`presentation`](https://nathanaelsrawley.com/noethervim/guides/bundles/#presentation), [`training`](https://nathanaelsrawley.com/noethervim/guides/bundles/#training) |
<!-- END GENERATED: bundle-table -->

## Maintainers

[@Chiarandini](https://github.com/Chiarandini)

## Contributing

Issues and pull requests are welcome:
[open an issue](https://github.com/Chiarandini/NoetherVim/issues).

Because the distribution is in alpha, the most useful contribution right now
is a report of a default that got in your way, along with what you expected
instead. `:NoetherVim diff keymaps` and `diff options` show exactly what you
had to change, which makes for a precise report.

## License

[MIT](LICENSE) © 2024-2026 Chiarandini
