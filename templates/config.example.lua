-- noethervim-template-version: 2
-- Personal configuration for NoetherVim.
-- The fastest way to install this template is `:NoetherVim templates` (or
-- SearchLeader+ct, default <Space>ct): pick `lua/config.lua` and
-- press <C-y> to write it. You can also copy it manually if you prefer.
-- lua/config.lua lives in your config, not in the distribution:
-- `git pull` and `:Lazy update` never touch it.
--
-- Any key left nil (or absent) falls back to the distro default.
--
-- This file covers what the distribution itself lets you change. Other
-- settings have their own home:
--   lua/options.lua        anything with a vim.o / vim.opt equivalent
--   lua/plugins/           anything a plugin exposes through `opts`
--   init.lua (vim.g.*)     leaders and the auto-install opt-out, which have
--                          to be set before plugins load
--
-- The `---@type` annotation below tells lua-language-server (via
-- lazydev.nvim, which ships with the distro) what the returned table
-- accepts. With it in place, the completion popup shows per-field docs
-- when you type a key, hover (`K`) shows the type + description, and
-- typos like `toggle_feedbck` get flagged by the LSP.

---@type noethervim.UserConfig
return {

    -- ── Colorscheme ───────────────────────────────────────────────────────────
    -- Colorscheme applied during setup(). Defaults to "gruvbox", the only
    -- scheme the distro ships; enable the ui.colorscheme bundle for
    -- nine more. Alternatively, install your preferred colorscheme under lua/plugins/
    -- Setting one that is not installed warns on startup and falls
    -- back to gruvbox rather than leaving you on Neovim's built-in default.
    -- Completion inside the quotes lists every scheme currently installed,
    -- so it grows when you enable the bundle. `edge_style` below completes
    -- the same way.
    -- colorscheme = "gruvbox",

    -- Picking a scheme with SearchLeader+C, or any `:colorscheme`, persists
    -- across restarts, until you change `colorscheme` above: the later choice
    -- wins. `:checkhealth noethervim` says which of the two is in force. Set this
    -- to false to make `colorscheme` authoritative and drop the saved pick.
    -- colorscheme_persistence = false,


    -- ── Statusline ────────────────────────────────────────────────────────────
    -- To replace the statusline, tabline and winbar (lualine, mini.statusline,
    -- ...), switch heirline off in lua/plugins/:
    --     { "rebelot/heirline.nvim", enabled = false }
    -- Segments from bundles (VimTeX's compile state, ...) still answer
    -- require("noethervim.statusline").text(id) for whatever replaces it.
    -- statusline = {
    --     -- How heirline draws the bars.
    --     style = {
    --         -- Shape of the colored mode block at the left of the statusline
    --         -- (and, for "slant"/"pointy"/"bubbly", an opening endcap on the
    --         -- right ruler block). Default "round"; "bubbly" rounds both
    --         -- edges; "straight" disables endcaps.
    --         edge_style = "round",  -- completes; slant has four directions
    --
    --         -- Override entries in the statusline colour table. A `mode_`
    --         -- key moves one mode indicator; a role name (green, orange,
    --         -- text_gray, profile_code, ...) moves everything with that role.
    --         colors = { mode_n = "#458588" },
    --
    --         -- The bar shifts to a blue background in insert mode. Set false
    --         -- to keep one background in every mode; the mode block at the
    --         -- left still changes colour.
    --         mode_background = true,
    --
    --         -- Glyph shown on a tabpage that contains an unsaved buffer.
    --         -- Default " ●". Common alternatives: " [+]" (vim default),
    --         -- " *", " ◉".
    --         tab_modified_indicator = " ●",
    --
    --         -- What clicking the git branch/status block does. The default
    --         -- opens lazygit when it is on PATH, and snacks' git-status
    --         -- picker otherwise -- lazygit is optional, not a prerequisite.
    --         git_click = function() vim.cmd("Git") end,
    --     },
    --
    --     -- Show or hide a block or segment by id: diagnostics, busy,
    --     -- filename, lsp, git, profile, and the bundles' (latex.compile,
    --     -- latex.pdfsize, dap), which can also be moved. `profile = true` starts the filetype-profile
    --     -- marker (writing or code); click it to see what the profile set.
    --     layout = { profile = true, dap = { after = "git" } },
    --
    --     -- Segments of your own, by id. See :help noethervim-statusline-segments.
    --     segments = {
    --         clock = { provider = function() return os.date("%H:%M") end, hl = "Comment", refresh = 1000 },
    --     },
    --
    --     -- Leave one bar to Neovim: statusline, tabline or winbar.
    --     bars = { tabline = false },
    -- },


    -- ── Completion ────────────────────────────────────────────────────────────
    -- Tab key philosophy. Three built-in styles -- "snippet" is the default.
    -- completion = { style = "supertab" },
    --
    -- ┌───────────────────────────┬───────────────┬───────────────────┬───────────────┐
    -- │ Scenario                  │ snippet       │ supertab          │ navigate      │
    -- ├───────────────────────────┼───────────────┼───────────────────┼───────────────┤
    -- │ Menu: select next         │ C-n           │ C-n               │ Tab / C-n     │
    -- │ Menu: select prev         │ C-p           │ C-p               │ S-Tab / C-p   │
    -- │ Menu: accept selection    │ C-y           │ Tab (also adds    │ C-y or <CR>   │
    -- │                           │               │  trailing space)  │               │
    -- │ Menu: cancel / hide       │ C-e or <Esc>  │ C-e or <Esc>      │ C-e or <Esc>  │
    -- │ Snippet: expand at cursor │ Tab           │ Tab (always wins  │ Tab (after    │
    -- │                           │               │  over menu)       │  menu nav)    │
    -- │ Snippet: jump fwd         │ Tab           │ Tab               │ Tab           │
    -- │ Snippet: jump back        │ S-Tab         │ S-Tab             │ S-Tab         │
    -- │ Snippet: cancel jumps     │ <Esc>         │ <Esc>             │ <Esc>         │
    -- │ Cmdline: next match       │ Tab (selects  │ Tab               │ Tab           │
    -- │                           │  + inserts)   │                   │               │
    -- │ Cmdline: prev match       │ S-Tab         │ S-Tab             │ S-Tab         │
    -- └───────────────────────────┴───────────────┴───────────────────┴───────────────┘
    --
    -- Notes on each style:
    --   "snippet"   Tab is reserved for LuaSnip; menu nav is C-n/C-p, accept is
    --               C-y. Snippet expansion and menu navigation never fight.
    --               Pick this if you live in snippets and prefer muscle memory
    --               that matches plain vim's "completion is C-n / C-y".
    --   "supertab"  Tab does the obvious thing in IDE muscle memory: snippets
    --               win when expandable, otherwise accept the menu item with
    --               trailing space. Best for users coming from VSCode.
    --   "navigate"  Tab cycles the menu (= C-n) without accepting -- the classic
    --               nvim-cmp default. Best for users migrating from older
    --               cmp setups.
    --
    -- AI completion (Copilot / Codeium / supermaven) is NOT bundled -- each
    -- needs an account or API key, so the distro does not pick one for you.
    -- When you add one, put its accept action first in blink.cmp's list for
    -- Tab, in lua/plugins/; a Tab mapping in lua/keymaps.lua loses to the menu
    -- under "supertab" and "navigate". docs/user-config-examples.md has the
    -- whole spec for Copilot.
    --
    -- Bracket insertion after accept is owned by blink (completion.accept.auto_brackets,
    -- already on); the standalone autopair plugin (nvim-autopairs) handles
    -- bracket pairing while you type and is configured separately.
    --
    -- To remap individual completion keys (C-y, C-n/C-p, C-Space, etc.) drop a
    -- spec into lua/plugins/ that overrides blink.cmp's `opts.keymap`.
    -- See :help noethervim-completion-custom for ready-to-copy snippets.

    -- ── Filetype profiles ─────────────────────────────────────────────────────
    -- A value you set for a buffer always beats the profiles: after/ftplugin,
    -- a FileType autocmd, a modeline, :setlocal, ]os. So does a global
    -- spell, conceallevel or list in lua/options.lua; prose wraps
    -- whatever your global wrap says. `profiles = false` turns both off.
    -- profiles = {
    --     -- Move a filetype to "writing" or "code", or leave it alone with
    --     -- false. Writing (wrap, linebreak, spell, conceallevel=2,
    --     -- formatoptions+t, a marker on wrapped lines) covers tex, markdown,
    --     -- norg, text, gitcommit, gitsendemail, mail, rst and typst. Code is
    --     -- every other filetype but structured text (json, yaml, toml) and
    --     -- special buffers (help, qf, oil, terminal, dap-ui, ...).
    --     classes = { vimwiki = "writing", quarto = "writing", csv = false },
    --
    --     -- Spellcheck in code buffers, scoped to comments and strings via
    --     -- treesitter @spell captures (identifiers are NOT spellchecked).
    --     -- `[os` / `]os` still toggle per buffer. For CamelCase splitting,
    --     -- add vim.opt.spelloptions:append("camel") to lua/options.lua.
    --     spell_in_code = true,
    --
    --     -- Where completion waits for C-Space (or an LSP trigger character
    --     -- such as '\' in LaTeX) instead of opening as you type.
    --     -- true adds a filetype, false removes one (tex waits by default);
    --     -- size_kb makes any larger file wait.
    --     conservative = { tex = false, markdown = true, size_kb = 500 },
    -- },

    -- Filetypes where a bare `q` closes the window: true adds one, false
    -- removes one of the defaults (help, man, lazy, mason, checkhealth,
    -- undotree, diff, ...). Editable filetypes are left out by default: `q`
    -- there would shadow macro recording. `oil` is the common addition.
    -- q_close = { oil = true },

    -- With no pair around the cursor, `cs` and `ds` take the nearest one
    -- within this many lines, and otherwise do nothing, so a mistyped
    -- `cs[` cannot rewrite brackets a screen away. Quotes stay on the
    -- cursor line. Default: 15.
    -- surround = { reach = 15 },

    -- The dashboard menu shows each entry's key and name. true puts a Nerd
    -- Font icon before each, a bundle's entries included; a table does too,
    -- with your own icons by entry key, e.g. { f = "F", q = "Q" }.
    -- Default: false.
    -- dashboard = { icons = true },


    -- ── Toggle feedback ───────────────────────────────────────────────────────
    -- Channel for the confirmation message shown when a bracket-prefix toggle
    -- (`[ow`, `]os`, etc.) fires.
    --   "notify" (default) -- vim.notify, rendered as a snacks toast
    --   "echo"             -- nvim_echo, classic one-line cmdline message
    --                         (still kept in `:messages`)
    --   "off"              -- silent
    -- toggle_feedback = "echo",


    -- ── Missing tools ─────────────────────────────────────────────────────────
    -- A bundle you enabled that needs a tool you have not installed says so,
    -- once a session: latexmk on the first tex file, gh or tmux when Neovim
    -- starts with no file to open. `false` silences that warning; a table
    -- silences only the tools it names, by the name the warning gives them.
    -- :checkhealth noethervim reports missing tools either way.
    -- tool_warnings = { latexmk = false },

    -- ── Offers ────────────────────────────────────────────────────────────────
    -- The first file of a language whose bundle is off opens a window that
    -- offers it, once per bundle. `false` keeps them all away;
    -- :NoetherVim language and :NoetherVim bundles are there either way.
    -- bundle_offers = false,


    -- ── Key sets ──────────────────────────────────────────────────────────────
    -- Switch off a whole set of NoetherVim's keys. `remaps` is every key that
    -- changes what one of Vim's or Neovim's own keys does (j, k, s, ;, n,
    -- ...): with it off, those keys do what Vim does and the additions stay.
    -- `lsp` is the keys mapped when a language server attaches (gd, gD,
    -- <F2>, ...). `textobjects` is the treesitter text objects and swaps
    -- (af, ac, >A, ]i, ...). A single key is lua/keymaps.lua's job.
    -- keymaps = { remaps = false },


    -- ── Language servers ──────────────────────────────────────────────────────
    -- NoetherVim's settings for a server live in its after/lsp/<name>.lua, and
    -- yours in your own after/lsp/<name>.lua merge over them. `false` drops
    -- NoetherVim's for that server, leaving lspconfig's and yours. To stop a
    -- server, use vim.lsp.enable(name, false) in lua/options.lua.
    -- lsp = { lua_ls = false },


    -- ── Running code ──────────────────────────────────────────────────────────
    -- Your own command for <Leader>rp (the project) or <Leader>rf (a file of
    -- it), by the project's directory. {file}, {dir} and {args} are filled in.
    -- For every project of a language, write lua/languages/<filetype>.lua
    -- (:help noethervim-own-language). Both keys save first, and <Leader>rf
    -- moves the cursor into the output so that a program can be answered.
    -- run = {
    --     project = { ["~/code/site"] = "make serve" },
    --     focus   = { file = false },
    --     save    = false,
    -- },


    -- ── Pickers ───────────────────────────────────────────────────────────────
    -- The keys that find files, grep and the like open a picker verb (files,
    -- grep, grep_word, recent, buffers, resume, headings, labels, citations).
    -- `route` names the engine serving one; `engines` adds your own, each a
    -- table of functions by verb that get `opts.cwd` and return false to let
    -- snacks serve the call. See :help noethervim-pick.
    -- pick = { route = { files = "fff", grep = "fff" } },


    -- ── Snippets ──────────────────────────────────────────────────────────────
    -- Switch snippets in the snippet picker (SearchLeader+cs): <C-x> off,
    -- <C-y> on, <A-c> for whole collections. Your choices live in
    -- snippet-policy.json beside lazy-lock.json and travel with your config.
    --
    -- Here only NoetherVim's defaults for plugins' snippets: off in the
    -- filetypes NoetherVim curates (tex), autosnippets held back. `tiers`
    -- counts a collection as NoetherVim's own, so neither default applies.
    -- snippets = {
    --     tiers = { ["luasnip-latex-snippets.nvim"] = "curated" },
    --     third_party = { autosnippets = false, on_curated_filetypes = false },
    -- },

}
