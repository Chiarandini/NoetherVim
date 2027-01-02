# Configuration

How to turn features on, add plugins, and override what NoetherVim sets.
`:help noethervim-user-config` is the full reference.

## Enabling bundles

Open `~/.config/nvim/init.lua` and uncomment the bundles you want in the `spec` table. Each import path is `noethervim.bundles.<category>.<name>`:

```lua
-- inside require("lazy").setup({ spec = { ... } })
{ import = "noethervim.bundles.languages.latex" },
{ import = "noethervim.bundles.tools.debug" },
{ import = "noethervim.bundles.tools.git" },
```

All bundles are opt-in - the core is fully functional with none enabled. See [the bundle reference](https://nathanaelsrawley.com/noethervim/guides/bundles/) for the full list.

> [!TIP]
> Don't want to edit `init.lua` by hand? Open `:NoetherVim bundles` (`<Space>cb`), highlight a bundle, and press `<C-y>` to enable or `<C-x>` to disable. A diff prompt shows the exact change before anything is written; `y` or `<CR>` accepts it. `<C-o>` seeds a file for overriding the bundle's own settings.

## Adding your own plugins

Drop plugin specs in `~/.config/nvim/lua/plugins/`. Any `.lua` file there is auto-imported by lazy.nvim. To override an existing plugin's settings, use the same repository string (for `which-key.nvim` and `vim-abolish`, which NoetherVim ships as forks, that bare name) - lazy.nvim deep-merges `opts` automatically:

```lua
-- ~/.config/nvim/lua/plugins/snacks.lua
return {
    { "folke/snacks.nvim",
      opts = { picker = { layout = { preset = "vertical" } } },
    },
}
```

For array-valued opts (`ensure_installed`, `formatters_by_ft`, etc.), the function-form `opts`, and adding extra `keys`/`cmd`/`event` triggers, see `:help noethervim-user-plugins`.

### When an override is not enough

A bundle is one file, and you can run your own copy of it. Copy it from
`lua/noethervim/bundles/` to `lua/plugins/`, keep its first line
(`---@bundle <name>`), and comment the original out in `init.lua`. NoetherVim
counts yours as the bundle from then on.

Do this last. Your copy gets no fixes and no new keys, and it still calls
NoetherVim's own modules, which can move in any release.
`:checkhealth noethervim` says so when one it uses is gone. An `opts` override
has neither problem.

Plugins deliberately left out of the distribution (AI completion, translation, AI code actions, lighter jump motions) have copy-paste specs and the reasoning behind each omission in [the recipes](user-config-examples.md). For scaffolding your own files, run `:NoetherVim templates` inside Neovim.

## Overriding options, keymaps, and more

NoetherVim runs these files from `~/.config/nvim/lua/` once every plugin it starts is set up, so a value in them wins. Create any you need:

| File | What it overrides |
|---|---|
| `options.lua` | `vim.o` / `vim.g` settings |
| `keymaps.lua` | Keymaps (add, change, or remove) |
| `autocmds.lua` | Autocommands |
| `highlights.lua` | Highlight groups (runs after colorscheme) |
| `config.lua` | Config data table: colorscheme, statusline, completion, filetype profiles, key sets (`:help noethervim-user-config-data`) |

Language server settings go in Neovim's own `after/lsp/<server>.lua`, which is merged over NoetherVim's settings for that server.

How a language runs, tests and debugs its projects can be changed in `lua/languages/<filetype>.lua`, which is also where a language NoetherVim does not know is described. See [A language of your own](languages/your-own.md).

Template files are provided in `templates/` in the installed distro - copy the ones you want and uncomment the relevant lines. The fastest way to grab one is `:NoetherVim templates` (`<Space>ct`): pick a template and press `<C-y>` to write it into `lua/`. A diff prompt shows the change first, `y` or `<CR>` accepts, and the new file opens for editing.

Your config ends up laid out like this:

```
~/.config/nvim/
├── init.lua                ← lazy.setup() entry - enable bundles here
├── after/
│   └── lsp/                ← per-server LSP settings
└── lua/
    ├── plugins/            ← your plugins and opts overrides on distro plugins
    ├── languages/          ← how a language runs, tests and debugs (optional)
    ├── options.lua         ← vim.o / vim.g overrides
    ├── keymaps.lua         ← keymap overrides and additions
    ├── autocmds.lua        ← autocommand additions
    ├── highlights.lua      ← highlight overrides (runs after colorscheme)
    └── config.lua          ← data table (colorscheme, statusline, profiles, key sets)
```

To check that an override took effect, run `:NoetherVim diff keymaps`, `diff options` or `diff autocmds`.
