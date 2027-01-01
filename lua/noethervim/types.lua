--- LuaCATS type declarations for NoetherVim's public API.
---
--- This file has no runtime effect -- it exists so that `lua-language-server`
--- (via `.luarc.json` or `lazydev.nvim`) can offer completion and type
--- diagnostics on the single user-facing surface:
---
---     The data table returned from `lua/config.lua`.
---
--- Internal types live next to the modules that use them, with `---@private`
--- annotations on internal helpers.
---
--- FORMATTING RULE, load-bearing: each `@field`'s entire description must sit
--- on the same physical line as the tag. lua-language-server binds a `---`
--- continuation line to the NEXT tag rather than the one above it, so a
--- wrapped description silently becomes the following field's documentation
--- and every field ends up describing its neighbour. Text on preceding lines
--- fails the same way. Do not reflow this file for line length; keep the
--- prose tight instead.
---
--- Stability: `:help noethervim-api` says which names are promised, and how
--- one changes.

---@class noethervim.Row
---@field [1] string lhs
---@field [2] string|fun():any|false rhs; false removes the row with the same identity
---@field owner? string lazy.nvim name of the plugin the row belongs to; skipped when that plugin is absent or its keys hold { lhs, false }
---@field mode? string|string[] default "n"
---@field desc? string shown by which-key, :NoetherVim where and the keymap guide
---@field set? string|string[] key set ("remaps", "lsp", ...), or sets, that `keymaps` in lua/config.lua can switch off; off when any is
---@field ft? string|string[] buffer-local in these filetypes, mapped on FileType; a mapping your config made wins
---@field lsp? string|true LSP method the attached server must support, or true; buffer-local on LspAttach
---@field profile? "writing"|"code" buffer-local where the buffer has this profile, mapped on FileType
---@field ts? string|string[] treesitter textobjects capture ("@function.outer"), or captures; buffer-local on FileType where the buffer's language, or one injected into it, defines one
---@field verb? string the picker verb the row opens, for `:NoetherVim where` (noethervim.pick.row sets it)
---@field expr? boolean passed to vim.keymap.set
---@field silent? boolean passed to vim.keymap.set
---@field remap? boolean passed to vim.keymap.set
---@field nowait? boolean passed to vim.keymap.set
---@field _source? string `file:line` of the declaration, for rows mapped from core files

---@class noethervim.ProfilesConfig
---@field classes? table<string, "writing"|"code"|false> Per filetype: the profile it gets, or `false` for none.
---@field spell_in_code? boolean If true, the code profile enables spellcheck, scoped to comments and strings via treesitter `@spell` captures so identifiers are not flagged. Default: false.
---@field conservative? noethervim.ConservativeConfig Where completion waits to be asked instead of opening as you type.

---@alias noethervim.ConservativeConfig table<string, boolean|integer> `[ft] = true` makes completion wait to be asked in that filetype, `false` stops it (tex waits by default); `size_kb` (default 500) makes it wait in any file larger than that.

---@class noethervim.CompletionConfig
---@field style? "snippet"|"supertab"|"navigate" Tab-key philosophy for the completion menu. `"snippet"` reserves Tab for LuaSnip, `"supertab"` accepts the menu item, `"navigate"` cycles the menu without accepting. Default: `"snippet"`.

---@class noethervim.HostOpts
---@field rows? noethervim.Row[] distro mappings, appended by each spec through rows.contribute()
---@field g? table<string, any> plugin globals set at startup when still nil
---@field startup? table<string, fun()|false> registrations that must exist from startup, run in id order
---@field gutter? table<string, fun(ctx: noethervim.GutterClick)|false> what clicking a sign does, keyed by a Lua pattern matched against the sign name
---@field segments? table<string, noethervim.Segment|false> statusline segments by id (noethervim.statusline)
---@field busy? table<string, noethervim.Busy|false> what fills the statusline's busy slot, by id
---@field engines? table<string, table<string, fun(opts: table): boolean?>> picker engines by name, each a table of functions by verb (noethervim.pick)
---@field route? table<string, string> picker verb to the engine that serves it by default
---@field interpreters? table<string, fun(path: string): string?> by language, the interpreter a plugin's own picker chose for a file (noethervim.project)

---@class noethervim.StatuslineConfig
---
--- The `statusline` table in lua/config.lua.
---
---@field style? noethervim.StatuslineStyle How heirline draws the bars. Inert with heirline switched off.
---@field segments? table<string, noethervim.Segment|false> Segments of yours by id, or in place of a unit's with the same id.
---@field layout? table<string, boolean|{ side?: "left"|"right", after?: string }> Per block or segment id: `true` shows it from the start, `false` hides it, a table moves it (a segment; core blocks keep their places).
---@field bars? { statusline?: boolean, tabline?: boolean, winbar?: boolean } `false` leaves that bar to Neovim (or to another plugin).

---@class noethervim.StatuslineStyle
---@field colors? table<string, string> Heirline color-table overrides. Keys are the roles and `mode_` names listed in `:help noethervim-statusline-colors` (`green`, `mode_n`, ...); values are hex strings.
---@field edge_style? "round"|"slant"|"slant_left"|"slant_in"|"slant_out"|"pointy"|"straight"|"bubbly" Shape of the colored mode block at the left of the statusline, and (for "bubbly", "slant", "pointy") an opening endcap on the right ruler block. Default "round"; "bubbly" rounds both edges; "straight" disables endcaps entirely.
---@field tab_modified_indicator? string Glyph shown on a tab containing unsaved changes. Default `" ●"`. Common alternatives: `" [+]"` (vim default), `" *"`, `" ◉"`. A leading space separates it from the tab's filename.
---@field mode_background? boolean If false, the statusline keeps one background in every mode instead of shifting to blue in insert. The mode chip still changes colour. Default: true.
---@field git_click? fun() Called when the git block is clicked. The default opens lazygit when it is on PATH and falls back to snacks' git-status picker otherwise.

---@class noethervim.Segment
---@field provider fun(ctx: noethervim.SegmentCtx): string|{ [1]: string, [2]: (string|table)? }[]|nil Text, or chunks of text each with a highlight group name or a `{ fg = ... }` table; nil or "" shows nothing.
---@field cond? fun(ctx: noethervim.SegmentCtx): boolean Shown only where this returns true.
---@field click? fun(ctx: noethervim.SegmentCtx, button: string) Called on a click, with "l", "m" or "r".
---@field hl? string|table Highlight for a provider that returns plain text.
---@field place? { side?: "left"|"right", after?: string } Where heirline puts it: after a block or segment id, else at the start of its side (default "right").
---@field refresh? integer Redraw the statusline every this many milliseconds while the segment shows, for text that changes on its own (a clock). At least 100.

---@class noethervim.SegmentCtx
---@field win integer
---@field buf integer

---@alias noethervim.Busy fun(): true|{ icon?: string, label?: string, hl?: table, click?: fun() }|nil

---@class noethervim.SnippetsConfig
---
--- How NoetherVim's defaults treat snippet collections it does not ship.
--- Single snippets, files and collections are switched in the snippet picker
--- (SearchLeader+cs), which keeps your choices in snippet-policy.json beside
--- lazy-lock.json. Changes here apply after a restart.
---
---@field tiers? table<string, "curated"> Count a collection as NoetherVim's: `{ ["luasnip-latex-snippets.nvim"] = "curated" }`. It then ranks with NoetherVim's by its own priorities, and NoetherVim's plugin defaults (off in tex, autosnippets held back) no longer apply to it. The key is the collection's name as the collections view (<A-c>) shows it.
---@field third_party? { autosnippets?: boolean, on_curated_filetypes?: boolean } NoetherVim's defaults for every other collection: `autosnippets = true` lets a plugin's autosnippets fire without switching them on; `on_curated_filetypes = true` keeps plugins' snippets on in the filetypes NoetherVim curates (tex). Both default false.

---@class noethervim.DisabledSnippet
---
--- DEPRECATED: `snippets_disabled` is read once more, converted into
--- snippet-policy.json, and then no longer read. One snippet you never
--- wanted offered, or every snippet in one file.
---
---@field ft? string Filetype the snippet is registered under, as shown in the snippet picker's second column. `"all"` means every buffer type. Left out, every filetype the file serves.
---@field trigger? string The trigger, exactly as defined. Triggers repeat on purpose, so this alone names nothing; the owner and file finish the job. Left out, the entry names every snippet in the file; given, every snippet with that trigger there, unless `nth` picks one.
---@field owner string Who ships the file: a plugin name as lazy.nvim knows it, or `"config"` for a file in your own `LuaSnip/` tree.
---@field file string Path to the defining file inside that owner, never absolute, so the entry survives being copied to a machine that puts plugins elsewhere.
---@field nth? integer Which one, where the file has the trigger more than once (`iff` for prose and for maths): `2` is the second the file writes. Without it, the entry names them all.
---@field line? integer Older entries say which one by the line it starts on instead; that still works while the line is exact, but goes stale whenever the plugin adds lines above it. Prefer `nth`.

---@class noethervim.PickConfig
---@field route? table<string, string> Verb to the engine that serves it: `{ files = "fff" }`. A verb with no route here keeps its bundle's, else snacks.
---@field engines? table<string, table<string, fun(opts: table): boolean?>> Engines of yours by name, each a table of functions by verb. A function gets the verb's opts (`cwd` always set) and returns `false` to hand the call to snacks.

---@class noethervim.SurroundConfig
---@field reach? integer How many lines from the cursor `cs` and `ds` look for a pair when none is around it. A pair around the cursor always counts; quotes stay on the cursor line. `0` keeps them to the cursor line. Default: 15.

---@class noethervim.DashboardConfig
---@field icons? boolean|table<string, string> The icon before each dashboard entry. `true` shows NoetherVim's (Nerd Font glyphs, a bundle's entries included); a table shows them too, with yours in place by entry key: `{ f = "F", s = "S" }`. Default: false, no icons.

---@class noethervim.RunConfig
---
--- What the run keys do (|noethervim-running|).
---
---@field save? boolean Write the file, and the project's other changed files, before running. Default: true.
---@field focus? boolean|{ file?: boolean, project?: boolean } Whether a run moves the cursor into its output. Default: `<Leader>rf` does, `<Leader>rp` does not.
---@field configure? boolean Whether opening a CMake or Meson project that was never configured does it, which clangd needs to find the headers: `true` without asking, `false` never. Default: you are shown the command and asked.
---@field file? table<string, string|fun(ctx: noethervim.RunContext): string|noethervim.RunPlan|nil> Your command for `<Leader>rf`, `<Leader>rc` and `<Leader>rT`, by filetype or by project directory (a key with a `/`). `{file}`, `{dir}` and `{args}` are filled in; without `{file}` the file is added at the end.
---@field project? table<string, string|fun(ctx: noethervim.RunContext): string|noethervim.RunPlan|nil> The same for `<Leader>rp`: `{ ["~/code/site"] = "make serve" }`.

---@class noethervim.UserConfig
---
--- The data table returned from `lua/config.lua`: everything
--- NoetherVim itself lets you change about its behaviour.
---
--- Every field is optional. Missing keys fall back to distro defaults.
---
---@field colorscheme? string Colorscheme applied at startup, unless a scheme picked interactively with SearchLeader+C has been restored over it. Defaults to `"gruvbox"`, the shipped theme; the dashboard and statusline fallback colours are chosen to match it. A name that is not installed warns and falls back to gruvbox.
---@field colorscheme_persistence? boolean If true, restore the last interactively picked colorscheme on startup, in preference to `colorscheme`. Set false to make `colorscheme` authoritative. Default: true.
---@field statusline? noethervim.StatuslineConfig The statusline: segments and their layout by id, the bars drawn, and heirline's look.
---@field completion? noethervim.CompletionConfig How the completion menu takes Tab.
---@field surround? noethervim.SurroundConfig Which pair `cs` and `ds` act on when none is around the cursor.
---@field dashboard? noethervim.DashboardConfig Whether the startup dashboard's entries show icons, and which.
---@field q_close? table<string, boolean> Filetypes where a bare `q` closes the window: `true` adds one, `false` removes one of the defaults. Editable filetypes (`oil`, `markdown`, ...) are left out by default because `q` there shadows macro recording.
---@field profiles? false|noethervim.ProfilesConfig `false` turns the writing and code profiles off. `classes` moves a filetype to "writing" or "code", or leaves it alone with `false`; `spell_in_code` and `conservative` tune the profiles.
---@field lsp? table<string, false> `[name] = false` drops NoetherVim's settings for that server (after/lsp/<name>.lua); lspconfig's and yours remain.
---@field toggle_feedback? "notify"|"echo"|"off" Channel for the confirmation message emitted when a bracket-prefix toggle (`[ox` / `]ox`) fires. `"notify"` (default) routes through `vim.notify`, which snacks renders as a toast; `"echo"` uses `nvim_echo` for the classic cmdline message; `"off"` suppresses it.
---@field tool_warnings? boolean|table<string, boolean> The warning when a bundle you enabled needs a tool that is not installed, once a session where the tool matters: on the first file of its filetype, or at a start with no file for a tool the whole session uses. `false` silences it; `{ latexmk = false }` silences one tool, named as the warning names it. Optional tools are never warned about, and `:checkhealth noethervim` reports missing tools either way. Default: true.
---@field bundle_offers? boolean The window that offers a bundle on the first file it is for, once per bundle, and the line that names `:NoetherVim language`. `false` turns both off. Default: true.
---@field snippets? noethervim.SnippetsConfig How NoetherVim's snippet defaults treat collections it does not ship. Single choices are made in the snippet picker (SearchLeader+cs) and kept in snippet-policy.json.
---@field snippets_disabled? noethervim.DisabledSnippet[] Deprecated. Converted into snippet-policy.json on the first start after upgrading, then no longer read; it can be deleted then.
---@field run? noethervim.RunConfig How the run keys run: your own commands, saving first, and where the cursor goes.
---@field pick? noethervim.PickConfig Which engine opens each picker verb (files, grep, ...), and engines of your own. See |noethervim-pick|.
---@field keymaps? { remaps?: boolean, lsp?: boolean, textobjects?: boolean } Key sets to switch off. `remaps = false` keeps every key whose Vim meaning NoetherVim changes (`;`, `s`, `n`, ... as Vim has it, while keeping NoetherVim's added keys; `lsp = false` skips the keys mapped when a language server attaches; `textobjects = false` skips the treesitter text objects, swaps and `]i` / `[i`.

return {}
