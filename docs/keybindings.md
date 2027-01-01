# Keybinding philosophy

Each prefix owns one kind of action, so you learn the prefixes rather than the
keys. `:Tutor noethervim-02-namespaces` drills them inside the editor, and
`:help noethervim-keymaps` is the full reference.

## The prefixes

| Prefix | Purpose |
|---|---|
| `<Space>` (configurable) | Fuzzy navigation and search; set `vim.g.mapsearchleader` to change |
| `<Leader>` (`\`) | Global actions (format, open tools) |
| `<LocalLeader>` (`,`) | Filetype-specific actions (compile LaTeX, run script) |
| `<C-w>` | All window navigation and manipulation |
| `[` / `]` | Previous / next (diagnostics, hunks, buffers, …) |
| `[o` / `]o` | Toggle options on / off (wrap, spell, …) |

`q` closes non-editing windows (help, quickfix, notify, man, …)

## Finding a key

Press any prefix key and wait for which-key to show what follows it. `<Space>?` lists the active keys by prefix, and `<CR>` on a row jumps to where the key was defined.

`<Space>ck`, or `:NoetherVim diff keymaps`, searches every keymap in the distribution and your own files by description, and marks the ones you have overridden. Keymaps contributed by a bundle are labelled with the bundle's name, so typing `latex` narrows the list to the latex bundle. To search every active mapping, including Neovim's own and those added by plugins, use `<Space>fk`.

![Searching every distro keymap by description](assets/diff-keymaps.gif)

The prefix table is the scheme. For the individual bindings that displaced a Vim
default, why each trade was made, and a copy-paste snippet for taking any of
them into a config that is not this one, see [notable
keybindings](notable-keybindings.md).
