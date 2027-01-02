# Contributing to NoetherVim

How the code is laid out, how to add to it, and what each check catches.
`:help noethervim` covers what a user sees, and `:help noethervim-api` lists the
names users may rely on. File headers carry the detail and the reasons; this
page says which one to read.

For a bug, a pull request is welcome as it is. For a new bundle, a new default
key or a change to core, open an issue first: those reach every user.

## Running a checkout

```bash
tools/sandbox.sh --bundle languages.latex --hide latexmk   # with a bundle on and a tool missing
tools/fresh-install.sh --local                             # a first launch, from nothing
git config core.hooksPath tools/hooks                      # once per clone: checks before a push
```

Both scripts run this checkout under an `NVIM_APPNAME` of their own and leave
your configuration alone; `--help` or the file's header has the rest. To use a
checkout in your own setup, set `vim.g.noethervim_dev` (see
`init.lua.example`).

## Where things are

| Path | What is in it |
|---|---|
| `init.lua.example` | what a user copies: lazy.nvim, the core import, every bundle commented out |
| `lua/noethervim/init.lua` | `setup()`, in the order things run |
| `lua/noethervim/core/<category>/` | one file per plugin or subject that is always on |
| `lua/noethervim/bundles/<category>/` | one file per opt-in bundle |
| `lua/noethervim/lib/<unit>/` | code that belongs to one core or bundle file and is too long for it |
| `after/lsp/<server>.lua` | language server settings |
| `ftplugin/`, `queries/`, `spell/` | Neovim's own directories |
| `keymaps.lua`, `options.lua`, `autocmds.lua`, `commands.lua` | NoetherVim's defaults, sourced by `setup()` (in `lua/noethervim/`, as are the rest below) |
| `keymaps/`, `toggles/` | the machinery that maps keys and option toggles |
| `default/` | writes made after startup that give way to the user's |
| `config/`, `user_layer.lua` | the only code that reads `lua/config.lua` and runs the user's files |
| `profiles/`, `statusline/`, `theme/`, `pick/`, `gutter.lua`, `run.lua` | features other files contribute to |
| `snippets/` | NoetherVim as the host of [snipdex.nvim](https://github.com/Chiarandini/snipdex.nvim), which does the managing |
| `catalog/`, `inspect/`, `health/`, `guide.lua` | bundle metadata, `:NoetherVim`, `:checkhealth`, the keymap guide |
| `types.lua` | types of `lua/config.lua`, rows and fragments |
| `templates/` | what `:NoetherVim templates` writes into a user's config |
| `tutor/` | the lessons; `answers.lua` holds the checked answers |
| `docs/`, `docs-site/` | the guides, and the site built from them |
| `dev-docs/` | design documents: why larger parts are built the way they are |
| `tests/`, `tools/` | below |

## How the parts fit

**The user's files win.** NoetherVim's defaults run first and the user's files
last (`:help noethervim-load-order`). A plugin that loads later writes through
`noethervim.default`, which skips a value the user set. It can tell because
NoetherVim's files are run with `:source` and Neovim records which script set
each value; the header of `default/init.lua` explains. So `options.lua`,
`keymaps.lua` and the others in that list are never `require`d.

**A unit is one file.** A file under `core/` or `bundles/` returns lazy.nvim
specs and keeps everything about its subject. It never requires another unit.
Core names no bundle.

**Units contribute through one fragment.** What a unit adds to NoetherVim goes
in its plugin's spec, on a fragment of NoetherVim's own:

```lua
{
  "monaqa/dial.nvim",
  specs = { { "NoetherVim", optional = true,
    opts = require("noethervim.keymaps.rows").contribute("dial.nvim", {
      { "<C-a>", increment, desc = "increment", set = "remaps" },
    }, {
      g = { some_plugin_setting = 1 },
    }) } },
}
```

The first table holds *rows*, the keys. The second holds the other sections:
`g` (plugin globals), `startup`, `gutter`, `segments`, `busy`, `engines` and
`route`. `noethervim.HostOpts` and `noethervim.Row` in `types.lua` describe
them all. If the plugin is disabled, everything it contributed goes with it.

## Adding a key

Write a row, with a `desc`. Do not use `vim.keymap.set` or lazy.nvim's `keys`:
lazy maps those again when the plugin loads, over the user's mapping. The
header of `keymaps/rows.lua` says when a row steps aside, and the row fields
cover filetype, profile, language server and treesitter keys.

- Follow the prefixes (`:help noethervim-keymaps`). `<LocalLeader>` keys are
  for one filetype and get `ft`.
- A key that changes what one of Vim's own does needs a strong reason. It gets
  `set = "remaps"` and an entry in `:help noethervim-shadowed`.
- Keep a bundled plugin's stock keys unless there is a reason to move them.
- Check that the key is not a prefix of another, which makes it wait.

## Adding a bundle

1. Write `bundles/<category>/<name>.lua`. The name must be unique across core
   and bundles. Start with the header tags: `---@bundle`, `---@desc` (one
   line), `---@about`, and `---@requires` for each outside tool, or `none`. The
   header of `catalog/meta.lua` has the format. Below them list the commands,
   the keys and an override example.
2. Put settings in `opts`, so a user's `opts` merge over them. If you need a
   `config`, pass it `opts`.
3. Use `mason_install` for tools Mason has. An adapter for the `test` or
   `debug` bundle goes on an `optional = true` spec for that plugin.
4. Add the import to `init.lua.example`, commented out, and an entry to the
   list in `:help noethervim-bundles`.
5. Run `nvim --headless -l tools/gen-docs.lua`, which writes the site's page
   and the README's table.
6. Start with the bundle on and with it off. Neither may print anything.

`bundles/navigation/harpoon.lua` is a short example, `bundles/languages/go.lua`
one with tests and a debugger.

## Adding a language

What a language runs, tests and builds is in
`lua/noethervim/languages/<filetype>.lua`: the format of
[a language of your own](docs/languages/your-own.md), with more fields
(`noethervim.LanguageFile` in `language/init.lua`). A filetype described with
another returns that one's name. Modules shared with the bundle go in a
directory beside it, as in `languages/python/project.lua`. The bundle has the
server, the adapters and the keys. `tests/language/run.lua` has a case for every
kind of project. [dev-docs/languages.md](dev-docs/languages.md) describes the
design.

## Adding an option

First see whether a Vim option or the plugin's `opts` already does it;
`lua/config.lua` is only for choices NoetherVim's own code makes. Then add the
key in four places: `SCHEMA` in `config/validate.lua`, the type in `types.lua`,
`templates/config.example.lua`, and `:help noethervim-user-config-data`.

## Checks

| Command | What it catches |
|---|---|
| `tests/sentinel/run.sh --bundles` | a user's setting overwritten, or a message at startup |
| `nvim --headless -l tools/lint-layers.lua` | a unit requiring another, code reading the user's files directly, raw `keys`, and the other rules in its header |
| `nvim --headless -l tools/check-surface.lua --docs` | the manual or a guide using a name `:help noethervim-api` does not list |
| `nvim --headless -l tools/gen-docs.lua` | generated docs out of date (it changes files), a bundle missing from the manual |
| `nvim --headless -l tools/gen-tutor-json.lua --check` | a lesson's answers on the wrong lines; without `--check` it rewrites them |
| `lua-language-server --check` | type errors; `tools/hooks/pre-push` has the arguments |
| `tests/capability.sh go` | a language bundle whose server, formatter, tests or debugger does not work |
| `tests/snippets_live.sh` | the snippet picker, in a real terminal |

GitHub runs the first six on a push (`check.yml`, `docs.yml`). The language
bundles run weekly and when one changes (`capability.yml`). `install.yml`
follows the README on a bare Ubuntu, and is started by hand.

## Documentation

Each fact has one home. The README covers installing, updating and removing.
`doc/noethervim.txt` covers behaviour. A bundle's header covers the bundle. The
lessons teach a path through a subject, and the guides in `docs/` link instead
of repeating. Never edit a generated file: `docs-site/src/content/` (except
`index.mdx`), the README between its `GENERATED` markers, `tutor/*.json`.

A change a user can notice gets an entry in `NEWS.md` that says what to do
about it. `:help noethervim-api` says what counts as breaking.

A comment says why the code is as it is now. Mention how it used to be only
when that explains why the obvious alternative fails.

## Principles

These have held since the start:

- The user's configuration is never touched, and always wins.
- Core works with no bundle enabled, and a disabled bundle leaves nothing.
- The source is documentation: users read it from inside the editor.
- Neovim's own mechanism first (`after/lsp/`, `ftplugin/`, `:source`).

One was given up. NoetherVim began with no layer of its own over lazy.nvim, so
keys were plain `keys` entries. Those are mapped again each time a plugin
loads, which overwrote users' keys, and nothing could say who had set one. Rows
and fragments replaced them. Before adding another mechanism, check that one of
these cannot do the job.
