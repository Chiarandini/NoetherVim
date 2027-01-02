# News

Breaking and behavior changes, newest first, each with what to do about it.
During the alpha, changes land without deprecation periods; this file is
where they are listed. Entries before 2026-12-19 write `lua/user/<file>`:
read that as `lua/<file>`.

## 2027-01-01

- **A language without a bundle can be described in `lua/languages/<filetype>.lua`**
  (experimental): how to run, test and debug it. `:NoetherVim templates` has
  one for Zig, and `docs/languages/your-own.md` lists the fields. For a
  language NoetherVim has, the same file holds only what you change.
  `:NoetherVim language` begins `lua/plugins/<filetype>.lua` for the language
  server and the formatter.
- **A project with two build systems uses one of them for everything:** CMake
  before Meson before Make.
- **Tests that are plain programs in a CMake project run with `<Leader>ta`
  only.** `<Leader>tt` ran all of them as well, and now says so.
- **`<CR>` toggles a checkbox in markdown.** On a list item such as
  `- [ ] eggs` it checks the box or clears it, from anywhere on the line; on
  every other line it is Vim's `<CR>`. `<C-a>` toggles one too, and a whole
  selection of them. A `<CR>` of your own stays. To have Vim's back,
  add `{ "<CR>", false }` to dial.nvim's `keys` in `lua/plugins/`.
- **`<C-a>` and `<C-x>` change heading levels in markdown**, as they were meant
  to: on `# Title`, `<C-a>` makes it `## Title`. Numbers, dates and the rest
  work there as before. A `markdown` group in dial.nvim's `opts.groups` is now
  used. Nothing to do.
- **`obsidian`: `<CR>` only checks a box or clears it.** It went through five
  states, so clearing a box took four more presses. To have them back, set
  `checkbox = { order = { " ", "x", ">", "~", "!" } }` in obsidian.nvim's
  `opts`.

## 2026-12-31

- **`:NoetherVim language` says what your file's language has, and what it
  lacks.** The compiler, the project, the language server, the formatter,
  running, tests and debugging each have a mark, and their keys below them.
  The buttons among them open a page, type a command for you, turn on a bundle
  or begin the file's tests. `SearchLeader+cl` opens it, and there `K` shows
  the whole command a key runs.
  Each language also has a page in
  [docs/languages](docs/languages/README.md).
- **`SearchLeader+t` finds tests in files of code** when the test bundle is on,
  the failed ones first. In LaTeX, Markdown and Org it still lists the
  headings. `<Leader>tg` goes to the tests of a file and back.
- **The debugger in the statusline answers to a click** with what you can do
  now: continue, go to the stopped line, stop.
- **Every language bundle is offered, once,** on the first file of its
  language, together with the bundles that run, test and debug code. To have no
  such windows, set `bundle_offers = false` in `lua/config.lua`.
- **`<Leader>rf` and `<Leader>rp` run what the project uses.** Python runs with
  the project's `.venv`, or through uv, poetry or pipenv; C and C++ through
  CMake; Java through Maven or Gradle. They save your files first, and move the
  cursor into the output so that the program can ask you something;
  `<Esc><Esc><C-w>p` goes back, and `<C-w><C-r>` brings a closed output back. To
  run what is on disk, or to stay in the code, set `run = { save = false }` or
  `run = { focus = false }` in `lua/config.lua`. `<Leader>ra` is new: the
  arguments the program is given.
- **The tools of a bundle install on the start after you enable it**, the
  formatters and debuggers too. They used to wait until you first formatted or
  debugged.
- **A choice is asked for once.** Which program of a project runs, and what
  `<F5>` starts, are remembered until you quit Neovim. `<Leader>rw` and
  `<Leader>dD` ask again.
- **`require("noethervim.run").languages` is gone.** What you put there is
  ignored, with a message. Move it to `lua/languages/<filetype>.lua`, with `{file}` where
  the file goes: `return { file = "luajit {file}" }` in `lua.lua`. A language
  NoetherVim does not have needs `name` and `install` too, and a function is
  given other arguments; see
  [the fields](docs/languages/your-own.md#the-fields). For one project
  only, there is `run = { project = { ["~/code/site"] = "make serve" } }` in
  `lua/config.lua`. Its `context()` is gone too. `command()` stays, and answers
  with what the run keys run.
- **If you run a copy of the `task-runner` or `java` bundle, copy it again.**
  One made before this version fails when you run a file or open a `.java` file.
- **`<Leader>rc` and `<Leader>rT` do not read code_runner.nvim's `filetype`.** A
  command you set there is used by `:RunCode` only; move it to
  `lua/languages/<filetype>.lua`.
- **A project's `.venv` wins over the environment active in your shell**, for
  running, tests, debugging and the language server alike. `:VenvSelect` wins
  over both, and is remembered.
- **Python is formatted by ruff**, unless the project configures black
  (`[tool.black]` in `pyproject.toml`). To have black everywhere, in
  `lua/plugins/`:

  ```lua
  { "stevearc/conform.nvim", opts = { formatters_by_ft = { python = { "black" } } } }
  ```
- **`<F5>` starts the program `<Leader>rf` runs, built first,** in every
  language. The entries have new names: "This program" or "This file" is the
  first. Where the build fails you get its errors, not the last build. The
  panels stay when the program ends by itself, and `<C-w><C-d>` closes them;
  `<S-F5>` ends the program and closes them too. In a
  file that is no program itself, `<F5>` starts the program it belongs to.
- **`<Leader>dq` ends a JavaScript session whole,** the browser included. It
  used to leave the browser open.
- **Tests save and build first, and say what stands in the way:** no pytest in
  the environment, no module, a runner that is not installed. `<Leader>ta` runs
  the tests of the file's project, not of the directory Neovim started in.
- **Projects of several packages work as one:** Cargo and uv workspaces, Go
  modules, Maven and Gradle builds, CMake projects, npm and pnpm workspaces.
  `<Leader>ta` runs the tests of every package, and `<F5>` in a library starts
  a program that uses it. Rust, Go, Maven and uv programs run from the top
  directory: a relative path in their arguments begins there.
- **Tests that were not found or wrongly failed now count:** those in `.tsx`
  and `.jsx` files, `test.each` of Vitest and Jest, and GoogleTest's `TEST_P`.
- **The Python REPL of the repl bundle is the project's**, so `import` finds its
  packages. It was `python3` from your shell.
- **A language server that is not installed is named once,** with the command for
  it, and is quiet after that.
- **A failed run says what went wrong and where**, and `:cc` goes there. This
  replaces the quickfix list with the places the program named.
- **Tests say how they ended,** and `<Leader>to` opens the subtest that failed.
  A Vitest or Jest test you debug has no time limit.
- **Values beside the code while debugging are at the end of the line.** To have
  them inside it, `virt_text_pos = "inline"` in the `opts` of
  `theHamsta/nvim-dap-virtual-text`.
- **Java works on a new setup.** Its language server could not be installed, and
  breakpoints and tests were ignored until the second session. Its tests are
  also found when Neovim was started in a folder above the project. It needs a JDK 25
  or newer, whatever your project targets.
- **rustaceanvim is at version 9.** If you configure it through
  `vim.g.rustaceanvim`, see
  [its changelog](https://github.com/mrcjkb/rustaceanvim/blob/master/CHANGELOG.md).
- **A `.rs` file in no Cargo project has a rust-analyzer of its own.** It no
  longer fills the screen with `cargo check` errors. `:RustLsp` is there for
  files in a project only.
- **A project on TypeScript 7 or later uses TypeScript's own language server**
  (`tsc`), and `ts_ls` serves the rest. If you configure `ts_ls` through
  `vim.lsp.config`, such a project needs the same for `tsc`.
- **The web bundle uses the project's own tools:** Biome, Deno or oxfmt format,
  and Biome or oxlint lint, where the project has them. HTML has its language
  server, and `<F5>` can debug the page in a browser.
- **A run, test or debug key whose bundle is off says so.** Vim used to run the
  rest of the key: `<Leader>rf` replaced a character and `<Leader>dd` deleted
  the line. A `<Leader>t`, `<Leader>d` or `<Leader>r` you map in `after/plugin/`
  now waits for a second key; map it in `lua/keymaps.lua` instead.
- **`<C-y>` in the completion menu takes the first entry when none is
  selected.** It used to type the character above the cursor.
- **LaTeX documents start from templates with `<localleader>pn`.** Five ship
  with NoetherVim-tex (`paper`, `homework`, `notes`, `book`, `slides`), so an
  empty `.tex` file now shows a line naming the key even if you have no
  templates. `<localleader>ps` makes a template of the current document,
  `<localleader>pt` edits or starts one, and `<localleader>pf` inserts a
  preamble fragment. To see only your own templates, set
  `preamble = { builtin_templates = false }` in NoetherVim-tex's `opts`; to
  drop the line, `hint = false`. If you mapped `<localleader>p` yourself in
  `.tex` buffers, it now waits for a second key.
- **`SearchLeader+ck` tells the truth about keys that change late.** A key you
  replaced from a plugin's `config`, `vim.schedule` or a lazy.nvim `keys` entry
  is now `[OVERRIDE]`, not `[CORE]` or `[USER]`; one you switched off with
  `{ lhs, false }` is listed as `[DELETED]`, and `<CR>` opens the line that
  does it. A key a plugin took is `[REPLACED]`, and the plugin keys `<C-x>`
  shows are `[PLUGIN]`. A changed key's row also says what it did before, and
  `<C-o>` opens NoetherVim's definition. Searches match descriptions across
  spaces. It also works under `NOETHERVIM_NO_USER`. Nothing to do.
- **The `@` menu of preamble fragments no longer waits for texlab.** While
  texlab was busy the menu came two seconds late, or never if you kept typing.

## 2026-12-30

- **The statusline toggles moved from `<C-w>s` to `<C-w>B`** (B for bar):
  `<C-w>Bg` for git, `<C-w>B<C-p>` for the PDF mode, and so on. `<C-w>s`
  splits the window again without a wait. To keep the old keys, in
  `lua/keymaps.lua`:

  ```lua
  for _, k in ipairs({ "g", "l", "f", "P", "p", "<C-p>", "<C-s>" }) do
    vim.keymap.set("n", "<C-w>s" .. k, "<C-w>B" .. k, { remap = true })
  end
  ```
- **A bar at the top of a window says what you can do there.** It is over a
  bundle's source (enable, disable, override), NoetherVim's other files and
  templates, a file that changed or went missing on disk, and a diff. `<CR>`
  in one of NoetherVim's own files opens the same choices as a menu, and
  clicking the padlock says why a buffer is locked. To have no bar, set
  `statusline = { bars = { winbar = false } }` in `lua/config.lua`. See
  `:help noethervim-winbar`.
- **A file deleted from disk no longer keeps Neovim busy.** While one was open,
  every file was checked again ten times a second, and a y/n question, such
  as `:w` over a file that changed on disk, repeated down the screen. Moving
  the mouse repeated it too.
- **Tabs that do not fit are a click away.** `‹2`, `3›` and a button with the
  number of tabs each open a menu of them. SearchLeader+`fT` is a picker over
  every tab.
- **The clipboard keys use the `+` register** (`<Leader>y`, `<Leader>p`,
  Visual `Y` and `P`, Insert `<C-v>`, command-line `<C-y>`). On Linux they
  used `*`, the primary selection, so what you copied in a browser was not
  what they pasted. On macOS and Windows the two are the same.
- **Your mappings, commands and settings win in more places.** A key of yours
  on `<Leader>s`, `<C-w>u`, `ii`, `ai`, `[i`, `]i`, Visual `<Tab>` or one of
  the git keys, a command named `:Redir`, `:Reset`, `:DiffOrig` or
  `:Search`, `opts.diagnostic`, picker layouts and `theme.tweak()` after a
  colorscheme change were all overwritten. The git keys are now global
  mappings, which do nothing in a file git does not track.
- **A key that a plugin you added maps by itself no longer hides
  NoetherVim's key for a buffer** (a text object, a language server's `gd`).
  Telling such plugins from NoetherVim's own never worked, and cost `ii` and
  `ai` in every buffer after the first. Put the key in the plugin's `keys` or
  in `lua/keymaps.lua`, and it wins.
- **Typing over a snippet placeholder is only typing.** `p`, `n`, `j`, `K`,
  `Y`, `;`, `<` and `<Leader>` keys ran their Visual-mode mapping instead.
- **The file browser no longer empties or replaces a file.** Creating,
  renaming or copying onto a name that exists now leaves that file alone.
- **The `refactoring` bundle is gone.** refactoring.nvim's version 2 left
  three of its five keys dead, and on Neovim 0.12 it no longer loaded. Remove
  `{ import = "noethervim.bundles.tools.refactoring" }` from init.lua. Many
  language servers extract and inline by themselves: select the code and
  press `<F1>` for what yours offers.
- **`ZR` is Neovim's again.** NoetherVim no longer maps it to delete unnamed
  scratch buffers: Neovim 0.13 restarts itself with `ZR` (`:help ZR`), and
  the empty scratch buffers `|`, `_` and `+` open already go away with their
  window.

- **`:help noethervim-api` says what an update may change**: which names keep
  working, which may move, and what holds for default keys.
  `require("noethervim.util").icons` is now among those that may move.
- **A misspelled key set is reported.** `keymaps = { remap = false }` in
  `lua/config.lua` (it is `remaps`) was ignored without a word; startup and
  `:checkhealth noethervim` now name it.
- **which-key.nvim and vim-abolish, which NoetherVim ships as forks, are held
  at one commit.** A spec of yours that names `folke/which-key.nvim` used to
  break the install. It now works and keeps the fork's code; add
  `commit = false` to it for upstream's.
- **The recipe that gives Tab to an AI plugin has changed.** The old one, a
  mapping in `lua/keymaps.lua`, lost to the completion menu with
  `completion.style` set to `"supertab"` or `"navigate"`. The new one works
  with all three: see the Copilot entry in `docs/user-config-examples.md`.
- **`nvim file` starts the file's language server.** One that Mason installed
  was found only by files opened later, or after `:edit`, and never with
  `vim.g.noethervim_auto_install = false`.
- **Lists of things to install add up.** `ensure_installed` for language
  servers and `mason_install` for formatters and linters, given as a table in
  `lua/plugins/`, used to replace NoetherVim's list and your bundles'; now
  yours is added to them. To install fewer, use the function form:
  `opts = function(_, opts) opts.ensure_installed = { "gopls" } end`.
- **`latex`: your VimTeX settings win.** Six `vim.g.vimtex_*` and
  `tex_indent_brace` settings were written over yours. `yP` and `:PDF` find
  the PDF of the main file, also with an output directory.
- **`ai`: `<Leader>ai` opens a chat**, not `<Leader>ac`, which is `argmark`'s.
  The adapter you choose now reaches CodeCompanion's current option names, a
  missing key matters only for the adapter you use, and `cc` on the command
  line is no longer an abbreviation. The bundle follows CodeCompanion's
  releases instead of its main branch.
- **`tmux`: `<C-\>` goes back to the last window or pane**, and the keys no
  longer act inside a Neovim terminal, where they typed a command into the
  program. only-tmux.nvim, which renamed tmux windows, is gone; to keep it,
  add `karshPrime/only-tmux.nvim` in `lua/plugins/`.
- **`better-term`: `<LocalLeader>t` is a Normal-mode key.** In a terminal it
  held back every `,` you typed.
- **`minimap` is off until `<C-w>m`.** To start with it, set
  `opts = { auto_enable = true }, lazy = false` for neominimap.nvim.
- **`obsidian`: `<Leader>ol` and SearchLeader+`oq` are ordinary keys**, yours
  to replace, and Insert `<C-s>` is no longer taken. obsidian.nvim's own
  keys stay.
- **`java`: a project's jdtls workspace has a new name**, so jdtls indexes
  each project once more. Two projects in directories of the same name shared
  one. A jdtls on `PATH` is used where Mason has none.
- **Files left in `lua/user/` are named at startup.** Nothing has read them
  since 2026-12-19, and nothing said so.
- **Changing `colorscheme` in `lua/config.lua` beats an earlier pick.** The
  scheme last chosen with SearchLeader+C or `:colorscheme` used to win until
  the next pick, whatever the file said.
- **`go`: updating go.nvim no longer reinstalls its 21 tools.** It installs
  each when a command first needs it; `:GoInstallBinaries` fetches them all.
- **`<CR>` in the keymap guide and in `:NoetherVim diff keymaps` opens the
  line that defines the key**, at once, where it could take seconds or stop
  at a file that only mentions it. A plugin's own key opens the spec that
  installs the plugin; files of yours open to be edited.
- **`:NoetherVim where` names the line of every NoetherVim key**, says when a
  key of NoetherVim's was deleted, and names Neovim's own mappings as such.
- **`:NoetherVim bundles` finds a bundle whose name has a hyphen**
  (`web-dev`, `c-cpp`): it added a second import line for one that was only
  commented out, and could not switch one off.
- **Gone from `:NoetherVim`:** `debug-keymaps` (`where` and `diff keymaps`
  answer it) and `snippets off` (`snippets changed`).
- **`web-dev`: project-wide TypeScript diagnostics come with this bundle.**
  With `ts_ls` installed some other way, they no longer appear on their own.
- **Snippets need snipdex.nvim's current version**: run `:Lazy update` if a
  message at startup says so. When LuaSnip changes under it and the snippet
  manager turns itself off, the collections you switched off now stay off.
- **To undo an update**, see "Updating" in the README.

## 2026-12-27

- **Python type checking is quieter by default.** basedpyright runs in its
  `standard` mode rather than `recommended`, which warned about every value
  it could not infer a type for. A project's `[tool.basedpyright]` table or
  `pyrightconfig.json` still decides for that project. To have the old
  default back everywhere, set `typeCheckingMode = "recommended"` in your own
  `after/lsp/basedpyright.lua` (`:help noethervim-user-lsp`).
- **`:VenvSelect` lists environments in `~/.venvs`**, next to the places it
  already searched.
- **`no venv` in the statusline** (python bundle) says why installed
  packages are reported missing: the language server is not using your
  environment. Click it for the modules and `:VenvSelect`; it goes once an
  environment is in use. `statusline = { layout = { ["python.env"] = false } }`
  in `lua/config.lua` hides it, and `:checkhealth noethervim` says the same.

## 2026-12-19

- **Your files move from `lua/user/` up to `lua/`.** NoetherVim is a
  plugin with its own checkout, so your config directory is all yours and
  needs no subfolder: it reads `lua/config.lua`, sources `lua/options.lua`,
  `keymaps.lua`, `autocmds.lua` and `highlights.lua`, and init.lua imports
  your specs from `lua/plugins/`. Nothing reads `lua/user/` any more. To
  move, run `mv lua/user/* lua/ && rmdir lua/user` in your config
  directory, then, in init.lua, change every `lua/user/plugins` to
  `lua/plugins` and `import = "user.plugins"` to
  `import = "plugins"` (init.lua.example, template version 5). A
  `require("user.foo")` of your own becomes `require("foo")`. Your
  `lua/config.lua` is read by its path rather than required, so a plugin
  shipping a top-level `config` module cannot stand in for it. Errors in
  it are now reported as `config.<field>` rather than `user.config.<field>`.
  The templates moved from `templates/user/` to `templates/`, and the
  template picker names each by where it goes (`lua/config.lua`).
  SearchLeader+cc now opens your whole config directory; SearchLeader+cu
  still opens `lua/`.
- **Snippets have one manager, and your choices one file.** Which
  snippets are on is decided by snipdex, a plugin NoetherVim now installs,
  and every switch in the snippet picker (SearchLeader+cs) is written to
  `snippet-policy.json` in your config directory, one line per choice, so
  it travels with your config. The first start converts what you had,
  once: `snippets_disabled` in your config file, the choices the
  picker kept per machine, and NoetherVim-tex's `snippets = { conventions,
  acronyms }` option. A notice says what moved; delete `snippets_disabled`
  and that option afterwards, since neither is read again. The picker's
  `<C-o>` (copy a config entry) is gone, and so are switches that lasted
  only a session. `:help noethervim-snippet-model`.
- **A plugin's snippets work by installing it.** friendly-snippets, or any
  plugin that ships snippets, is found and loaded with no loader call of
  yours. Two defaults apply to them: off in tex, where NoetherVim-tex's
  are, and their autosnippets held back everywhere, since those fire as
  you type. The collections view (`<A-c>` in the picker) switches either
  for one plugin; `snippets = { third_party = { ... } }` in
  `lua/config.lua` switches the defaults off. A `from_vscode.lazy_load()`
  you added for friendly-snippets can go.
- **Your snippets win on Tab, whatever priority a plugin sets.** A snippet
  of yours with an explicit `priority` below 1000 used to lose to
  NoetherVim's and to plugins'; it now wins. NoetherVim's win over
  plugins'. A plugin snippet that can never win leaves the completion
  menu. `:checkhealth noethervim` lists your snippets with a low priority.
- **A copy of a plugin's snippet goes into `LuaSnip/<ft>/<plugin>.lua`**,
  one file per plugin, rather than into your file for that filetype. Its
  `replaces(...)` records the original's hash, so an update to the
  original is noticed: the copy reads `expired`, `<A-d>` shows both,
  `<A-a>` accepts the new version. Copies you made before keep working
  and read `untracked` until `<A-a>` records a hash.
- **The snippet picker has two columns:** state (what Tab and the menu do:
  `on`, `off`, `hidden`, `shadowed`, `replaced`) and reason (who decided:
  `you`, `file`, `coll`, `default`, `held`, ...). `:help
  noethervim-snippet-disable`.

## 2026-12-16

- **`:edit` no longer makes VimTeX set a tex buffer up again.** Since
  2026-12-11, `:edit` on a tex file, or a reload after the file changed on
  disk, ran VimTeX's setup and its `VimtexEventInit*` hooks again. For a
  file opened through a symlinked directory (a cloud drive linked into your
  home directory is one), the buffer also lost track of latexmk: one
  already running was left behind, `<LocalLeader>ll` started a second one,
  and `:VimtexStop` found nothing to stop. The price: a tex or bib buffer
  set to another filetype keeps VimTeX's keys (`ac`, `]]`, its insert-mode
  maps) again, as it does without NoetherVim. NoetherVim's own keys and
  `:PDF` still go.

## 2026-12-15

- **Folding is Neovim's own; nvim-ufo is gone.** Folds come from the
  tree-sitter tree, or from the language server while one that can fold is
  attached, and Neovim keeps them up to date as you edit. ufo rebuilt every
  fold after each save and each exit from Insert mode, and for an instant
  had them all closed: a plugin that reacted to that moment (nvim-scrollbar
  does) made the window scroll, so a view scrolled past the end of the file
  with `<C-e>` snapped back. A closed fold still shows the number of lines
  it hides. `zr`, `zm`, `zR`, `zM` and `L` are Vim's own again, so `L` no
  longer peeks into a closed fold; `zo` opens it. A filetype with neither a
  parser nor a folding server has no folds, where ufo folded it by indent;
  `:help noethervim-folds` shows how to have that back. A spec for
  `kevinhwang91/nvim-ufo` in `lua/user/plugins/` now installs ufo on its
  own, and fails without promise-async: delete it, or, to have ufo back, add
  `dependencies = "kevinhwang91/promise-async"` to it.
  `:Lazy clean` removes ufo and promise-async.

## 2026-12-12

- **The writing profile's keys are NoetherVim keys like any other.**
  `<C-l>`, `zg` and `zG` in writing buffers leave with the filetype (a tex
  buffer set to markdown used to end up without them), a mapping your
  config made wins over them, `:NoetherVim where zg` names the line that
  maps them, and `zg` / `zG` are in the `remaps` set, so
  `keymaps = { remaps = false }` leaves Vim's own.
- **A language server's keys follow the servers.** A server's key that a
  filetype's own key had taken comes back when that filetype goes, and the
  keys go when the last server that supports them detaches, where they
  used to stay behind.
- **VimTeX's keys leave with the tex filetype.** A tex or bib buffer set
  to another filetype kept VimTeX's keys (`ac`, `]]`, its insert-mode
  maps), which kept that filetype's own keys and the code text objects off
  them, and NoetherVim's `:PDF`. Set back to tex, it gets them all again.
- **The code text objects select the way Vim's own do.** When nothing
  holds the cursor, `daf` takes a function later on the cursor's line but
  never one on a later line, where it used to look as far down the file as
  it took. A count takes the count-th object out (`d2af` deletes the
  function around the one you are in), and so does the same key again in
  Visual mode. In a markdown file the code in a fence has its own objects.
  With nothing to select the operator is cancelled, as with `ci(`: `cif`
  no longer starts Insert mode, and a macro stops there. `dic` keeps a
  comment's `# `. Selecting and swapping come from a new plugin,
  textobjects-extras.nvim (`:help textobjects-extras`).
- **The code text objects are NoetherVim keys like any other.** The
  nvim-treesitter spec's `opts.textobjects` is gone, and NoetherVim warns
  while one is set. Turn one off on its plugin's spec,
  `{ "Chiarandini/textobjects-extras.nvim", keys = { { "ac", false } } }`
  (`]i` / `[i` on nvim-treesitter-textobjects'), or all of them with
  `keymaps = { textobjects = false }` in `lua/user/config.lua`; how they
  select (`lookahead`, `selection_modes`) is textobjects-extras' own
  `opts`. `:NoetherVim where af` names the line that maps one, or says the
  buffer's languages have no such object. In LaTeX, `aC` / `iC` select a
  section.
- **`{ "<lhs>", false }` without `mode` removes a NoetherVim key in every
  mode** it is mapped in. It used to mean Normal mode only, as lazy.nvim
  reads it, so it could not reach a key mapped only in other modes, such
  as a text object.
- **A global mapping of yours wins over NoetherVim's keys in a buffer.**
  The keys NoetherVim maps for a filetype (NoetherVim-tex's `zg`), a
  language server (`gd`, `<F2>`), the writing profile (`zg`, `<C-l>`) and
  the code text objects used to hide a global mapping of yours on the same
  key in their buffers, a global key of NoetherVim's that you mapped over
  included. Yours means made by your config: a file of yours, a
  Lua function written there, or a plugin spec's `keys`. A string mapping
  made from `init.lua` itself cannot be told from one a plugin makes while
  it starts, so map such a key in `lua/user/keymaps.lua`. A global mapping
  that a plugin you added makes counts as yours too, when NoetherVim can
  tell it is that plugin's: one to a Lua function, or one made by the
  plugin's own Vimscript. A string mapping a Lua plugin makes while it
  starts (mini.nvim's modules map so) carries `init.lua`'s id and nothing
  else, so it gives way to these keys, as one of a plugin NoetherVim brings
  (snacks' `ii`) does. The writing profile's keys now also leave a key
  another plugin mapped in the buffer.
- **`g]<Space>` / `g[<Space>`:** Neovim's `]<Space>` / `[<Space>` for the
  screen line. In a wrapped paragraph they split the line where the
  cursor's screen line ends or starts and put the blank lines between. See
  `:help noethervim-display-blank`. A mapping on `g]<Space>` makes Vim wait
  after a typed `g]`, so with `keymaps = { remaps = false }` both are off.
- **`>>` and `<<` only indent again.** They tried to swap the function
  parameter under the cursor first, and on a parameter did both: indented
  the line and swapped the wrong pair. They also dropped counts, so `3>>`
  indented one line. Swapping parameters is now `>A` / `<A`, which stays
  inside one parameter list (the old swap could trade a function's last
  parameter with the first one of the next function).
- **The LaTeX item keys are tex-only:** `]i` / `[i` jump between
  `\item`s and `>I` / `<I` swap them, in tex buffers only. `>i` / `<i`
  are gone, so `>ip`, `<i{` and `>iw` indent again in every buffer, and
  elsewhere `]i` / `[i` are snacks' scope jumps again.
- **Code text objects exist only where the buffer's language has them,**
  so `af` in markdown is mini.ai's function call, and `das` in a text file
  deletes a sentence again. That includes a markdown file's code fences,
  where treesitter's objects used to reach. `as`, `[M` and `]z` are Vim's
  again. See `:help noethervim-textobjects`.
- **A selection keeps to its own lines:** `daf` no longer takes the line
  after the function, `daC` takes the whole class instead of one column,
  `dac` on a trailing comment no longer joins the next line onto it, `cir`
  keeps the space after `return`, and `daM` leaves no empty line behind.
- **`an` / `in` are Neovim's:** in Visual mode they grow and shrink the
  selection by syntax node. mini.ai's "next" modifier is off, since its
  default search already finds the next match; set
  `mappings = { around_next = "an", inside_next = "in" }` in mini.ai's
  spec to bring it back.
- **A new file gets treesitter:** `nvim new.py` used to start with no
  highlighting and no text objects until the file was saved and reopened.
- **Changing a buffer's filetype** removes the old filetype's treesitter
  colours and NoetherVim keys: a tex buffer set to python kept `zg` and
  `<LocalLeader>vw`, and a python buffer set to tex kept python colours.
- **`highlight.disable` adds to NoetherVim's list** (`latex`, `bibtex`)
  instead of replacing it.

## 2026-12-11

- **VimTeX's text objects work in LaTeX buffers again:** `ac` / `ic`
  select a command such as `\textbf{...}`, and `[M` jumps to the
  previous `\end{...}`. NoetherVim's treesitter text objects had taken
  those keys in tex buffers, where they matched nothing. A treesitter
  text object or motion now also leaves alone any key a filetype plugin
  or your own ftplugin mapped in that buffer, and is removed when a
  buffer's filetype changes, so `:set ft=tex` gets VimTeX's keys too.
- **`textobjects.select.disable` adds to NoetherVim's list** (`latex`,
  `bibtex`) instead of replacing it. To replace it, set it from an
  `opts` function.
- **`<LocalLeader>ll` is VimTeX's again:** it starts latexmk watching
  the project, so each save rebuilds the PDF, and pressing it again
  stops it. It used to build once and then rebuild on every save from
  then on, with no way to stop that from `<LocalLeader>ll`.
  `:VimtexStop` and `:VimtexStopAll` are VimTeX's own again too. To
  build only when asked, set
  `vim.g.vimtex_compiler_latexmk = { continuous = 0 }` in
  `lua/user/options.lua`.
- **A plugin's snippet file can no longer be edited by accident:** a
  snippet file a plugin installed through lazy.nvim opens read-only and
  not modifiable, from the snippet pickers, `:e` or `gf` alike, where
  `:w!` used to write it and `:e` opened it writable. The first one you
  open says what to do instead, once. A `dev = true` checkout keeps
  `:w!`.
- **Changing a plugin's snippet:** `<C-e>` in the snippet picker, or
  `<LocalLeader>ce` on it in its file, copies it into your own snippet
  file wrapped in `replaces(...)`, which keeps the original off for as
  long as the copy exists. See `:help noethervim-snippet-edit`.
- **Snippets switch off by file:** `<A-x>` and `<A-y>` in the snippet
  picker act on every snippet in the file, and a `snippets_disabled`
  entry without `trigger` does the same from `lua/user/config.lua`.
- **`:LuaSnipEdit` lists your files first,** and marks each plugin's
  `(read-only)`. In a snippet file, `<LocalLeader>cs` opens the snippet
  picker on that file.
- **A missing tool is named where it matters:** when a bundle you enabled
  needs a tool that is not installed, a warning says so once a session,
  with what it is for and how to install it: `latexmk` on the first tex
  file, `gh` or `tmux` when Neovim starts with no file to open. Tools a
  bundle marks optional are left out. To silence it, set
  `tool_warnings = { latexmk = false }` in `lua/user/config.lua` for one
  tool, or `tool_warnings = false` for all.

## 2026-11-30

- **The dashboard menu has no icons:** each entry shows its key and
  name. `dashboard = { icons = true }` in `lua/user/config.lua` brings
  NoetherVim's back, and `icons = { f = "F", q = "Q" }` shows them with
  yours in place for those entries.

## 2026-11-16

- **`cs` and `ds` stay near the cursor:** with no pair around the cursor
  they take the nearest one within 15 lines, and otherwise do nothing,
  where a mistyped `cs[` used to rewrite brackets anywhere in the buffer.
  Quotes stay on the cursor line. A pair around the cursor still counts,
  and deep inside a long block it is now the block's own rather than a
  nested pair. Change the distance with
  `surround = { reach = 30 }` in `lua/user/config.lua`.

## 2026-11-05

- **Zen mode is snacks.nvim's,** in place of zen-mode.nvim and
  twilight.nvim: twilight, unmaintained since October 2025, broke zen
  mode in any buffer without a treesitter parser on Neovim 0.12.
  `<leader>z` and `:ZenMode` work as before. Options set for either
  plugin in `lua/user/plugins/` now go to snacks:
  `opts = { zen = { ... }, dim = { ... } }` (`:h snacks-zen`). Without
  such a spec, `:Lazy clean` removes the two plugins.

## 2026-11-02

- **`vim.g.noethervim_auto_install = false` also stops treesitter parser
  installs,** both the parsers core and your bundles list and the one for
  each filetype you open. Install them with `:TSInstall`;
  `:checkhealth noethervim` lists the ones missing.
- **The java bundle needs a JDK 25:** jdtls 1.63 and later bundle an Eclipse
  compiler built for Java 25, and on an older JDK the language server starts
  and never comes up. The first Java buffer says so when the JDK is older,
  and `:checkhealth noethervim` names the one it found.
- **NoetherVim's own files open read-only,** however they are opened, unless
  you load a checkout with `vim.g.noethervim_dev`: lazy.nvim manages the
  installed copy, and an edit there is lost on the next `:Lazy update` or
  stops it. `gf` or `<C-]>` on an `import` string in `init.lua` opens that
  bundle's file.

## 2026-11-01

- **`init.lua` imports `noethervim.core`:** in the NoetherVim spec, change
  `import = "noethervim.plugins"` to `import = "noethervim.core"`. Until
  then lazy.nvim reports `No specs found for module "noethervim.plugins"`
  and none of NoetherVim's plugins load. The
  `config = function() require("noethervim").setup() end` line can go too,
  and so can `matchit`, `matchparen` and `netrwPlugin` in
  `disabled_plugins`: vim-matchup and oil switch those off, and back on
  when you disable them. `init.lua.example` (template v4) has the new
  shape; `:checkhealth noethervim` names whatever is left.
- **NoetherVim's spec files moved to `lua/noethervim/core/<category>/`.**
  An override created with `:NoetherVim override` before the move is
  reported by `:checkhealth noethervim` as overriding a file that no
  longer exists; run `:NoetherVim override` from the file's new place to
  clear it. `require("noethervim.plugins.statusline.context")` is now
  `require("noethervim.lib.statusline.context")`.
- **argmark and mini.sessions are bundles:** the arglist keys
  (SearchLeader ae, `<Leader>aa`, `ax`, `a<Leader>`, `ac`, `aX`, `aA`) come
  with `navigation.argmark`; `:SaveSession` and the dashboard's Sessions key
  with `tools.named-sessions`. Import either to keep it. Restoring the last
  session of a directory (the dashboard's Restore Session) stays in core.
- **`navigation.editing-extras` is `editing.comment-box`:** change the
  import in `init.lua`.
- **trouble.nvim is the `tools.trouble` bundle:** core's `<C-w>Q` lists
  every diagnostic in the quickfix list, where `]q`, `[q`, `]Q` and `[Q`
  are Neovim's own and walk it. Import the bundle for Trouble's panel on
  `<C-w>Q` and for `]q` following it while it is open.
- **`<RightMouse>` comes with nvzone/menu:** disabling it gives the key back
  to Neovim's own popup menu; a second right-click no longer stacks a second
  menu. `<Esc>` no longer dismisses nvim-notify toasts or refreshes DAP
  virtual text; `:DapVirtualTextForceRefresh` does the latter.
- **A Neovim older than 0.12 is named at startup:** NoetherVim needs 0.12,
  and on an older one parts of it fail one by one with no common cause in
  sight. The README's Requirements section lists ways to install a current
  Neovim.

## 2026-10-30

- **`opts` on rustaceanvim, neominimap and fff merge with NoetherVim's,**
  as on any plugin; they used to raise an error (rustaceanvim, neominimap)
  or replace the bundle's settings (fff). A `vim.g.rustaceanvim` or
  `vim.g.neominimap` of yours, set above `lazy.setup()`, still replaces
  NoetherVim's (`:help noethervim-user-plugins-globals`).
- **Picker keys open a verb, which any engine can serve:** SearchLeader
  ff, fp, fo, fb, gg, gp, r, t and w, the dashboard's `f` and `o`, Oil's
  `gf`/`gG` and insert `<C-S-c>` open `files`, `grep`, `recent`,
  `buffers`, `resume`, `headings`, `labels` or `citations`. snacks serves
  them as before; `pick.route` in `lua/user/config.lua` hands one to
  another engine, `pick.engines` adds your own (`:help noethervim-pick`).
- **SearchLeader+gw greps the word under the cursor**, or the selection.
- **The navigation/fff bundle** opens fff for a project's files and grep,
  with `[oF`/`]oF` to switch back to snacks. If you route fff over
  NoetherVim's keys yourself, import the bundle instead.
- **block.nvim left the eye-candy bundle, and `[oB`/`]oB` with it:** on
  Neovim 0.12 it fails in any buffer without a tree-sitter parser, and it
  is no longer maintained. Nothing replaces it.
- **`profiles.conservative` is a filetype map, like `q_close`:** write
  `conservative = { tex = false, markdown = true, size_kb = 500 }`; `true`
  adds a filetype and `false` removes one; tex is the default.
- **A `lua/user/config.lua` key nothing reads warns at startup:** a typo or
  a renamed key is named when Neovim starts, not only by
  `:checkhealth noethervim`.
- **A TeX file offers the latex bundle once:** in an install without it, the
  first TeX buffer opens a window saying what the bundle adds; `<CR>` shows
  the `init.lua` change that enables it, `<Esc>` closes it for good.
- **The statusline is built from segments, by id:** rename these keys in
  `statusline` in `lua/user/config.lua`.
  - `edge_style`, `colors`, `mode_background`, `tab_modified_indicator` and
    `git_click` move under `style`.
  - `filetype_profile = true` is now `layout = { profile = true }`; `layout`
    also hides or moves any block or segment by id.
  - `extra_right` is gone: declare a segment in `segments` instead
    (`:help noethervim-statusline-segments`).
  - `statusline_enabled = false` is gone: put
    `{ "rebelot/heirline.nvim", enabled = false }` in `lua/user/plugins/`;
    `bars = { tabline = false }` drops a single bar.
  - `require("noethervim.statusline").register_busy_override(fn)` is gone: a
    `busy` entry on NoetherVim's spec claims the slot
    (`:help noethervim-statusline-busy`).

  The VimTeX, PDF size and DAP readouts come with their bundles, and any
  statusline shows them with `require("noethervim.statusline").text(id)`.
- **A plugin's toggles and labels go with it:** `[oC`, `[oA`, `[oL`, `[oV`,
  `[oW`, `[oG`, `[oD` and `[o<C-t>` are declared in their plugin's spec, as
  are the which-key labels for `<leader>d`, `<leader>t`, `<leader>o` and the
  rest, so `{ "<plugin>", enabled = false }` removes them too. `[om` comes
  with the markdown bundle, `<leader>rT` with better-term. Without the latex
  bundle, tex buffers no longer complete image file names.

## 2026-10-29

- **`:help noethervim-api` lists the names a config may call:** public,
  provisional and contributor. Anything else under `lua/noethervim/` can
  change without a line here; in a checkout,
  `nvim -l tools/check-surface.lua` lists your config's uses outside it.
- **`:checkhealth neothervim` is gone:** a bare `:checkhealth` ran
  NoetherVim's checks twice through it. Use `:checkhealth noethervim`;
  `:NeotherVim` and `:help neothervim` stay.
- **Public names for the modules configs reach into:** rename these
  requires.
  - `noethervim.util.colorscheme` is `noethervim.theme`: `tweak()` and
    `apply()` as before, and `palette()` in place of
    `require("noethervim.util.palette").resolve()`.
  - `noethervim.util.run` is `noethervim.run`, and `noethervim.util.spell`
    is `noethervim.profiles.spell`.
  - `require("noethervim.toggles")._notify` is `.notify`.
  - `noethervim.util.filetypes` is private: `require("noethervim.profiles").classes()`
    maps each filetype with a class of its own to `"writing"`, `"code"` or
    `false`.
- **`lua/user/config.lua` groups its settings by concept:** rename these
  keys; `:checkhealth noethervim` names any key it no longer knows.
  - `completion_style = "x"` is now `completion = { style = "x" }`.
  - `spell_in_code`, `blink_conservative_filetypes` and
    `blink_conservative_size_kb` move under `profiles`:
    `profiles = { spell_in_code = true, conservative = { filetypes = ..., size_kb = ... } }`.
  - `writing_filetypes = { "x" }` is now `profiles = { classes = { x = "writing" } }`,
    and `non_code_filetypes = { "x" }` is `classes = { x = false }`.
  - `q_close_filetypes = { "x" }` is now `q_close = { x = true }`; `false`
    removes one of the defaults.
  - `obsidian_vault` is gone: name the vault in obsidian.nvim's `opts`,
    `workspaces = { { name = "vault", path = "..." } }`.
  - `drop = false` is gone: `{ "folke/drop.nvim", enabled = false }` in
    `lua/user/plugins/`.
  - `vim.g.noethervim_dashboard = false` is gone:
    `{ "folke/snacks.nvim", opts = { dashboard = { enabled = false } } }`.
- **`:NoetherVim files` names your counterpart:** a source file that a file
  of yours can change is followed by it (`→ lua/user/plugins/oil.lua`).
  `:NoetherVim diff` lists only those files.
- **The arglist keys say what they did:** `<Leader>aa`, `ax`, `aX`, `aA` and
  `ac` report the change and the arglist size, through `toggle_feedback`.
- **Your hook files run last:** `lua/user/{options,keymaps,autocmds,highlights}.lua`
  now run once every plugin NoetherVim starts is set up, so a value in them
  wins over those plugins too. A `vim.g` value a plugin reads the moment it
  loads at startup belongs at the top of `init.lua` instead.
- **`lua/user/lsp/` and `lua/user/overrides/` are no longer read:** move a
  server's settings to `after/lsp/<server>.lua` returning the settings
  table (it merges over NoetherVim's), and other code to `after/plugin/`.
  `:checkhealth noethervim` names the files still there.
- **Language servers are enabled at startup:** `vim.lsp.enable(name, false)`
  in `lua/user/options.lua` now sticks, and `lsp = { [name] = false }` in
  `lua/user/config.lua` drops NoetherVim's settings for a server.
- **`vim.g.noethervim_auto_install = false` also covers language servers:**
  the servers in lspconfig's `ensure_installed` are no longer fetched with it
  set; install them with `:Mason`.
- **`:NoetherVim override!` is gone:** `:NoetherVim override` opens the file
  of yours that changes the current one, adding a commented starting point
  once you accept it as a diff.
  `:NoetherVim diff` lists only what your own files changed.
- **Your buffer settings beat the filetype profiles:** a `spell`,
  `conceallevel`, `list`, `wrap` or `linebreak` you set for a buffer
  (`after/ftplugin/`, a `FileType` autocmd, a modeline, `:setlocal`, `]os`)
  is kept in every window showing it, across window switches. A global
  `spell`, `conceallevel` or `list` in `lua/user/options.lua` now holds in
  prose and code buffers too; prose still wraps whatever your global `wrap`
  says, so set `wrap` per filetype instead.
- **Profiles switch:** `profiles = false` in `lua/user/config.lua` turns the
  writing and code profiles off, and `profiles = { classes = { tex = false } }`
  drops one filetype. If you cleared the `noethervim_profiles` augroup to
  turn them off, use `profiles = false` instead.
- **The code profile no longer turns `wrap` off:** a code buffer starts from
  your global `wrap`, and `[ow` in a code buffer stays on for that buffer.
- **Your keys stick:** every NoetherVim key, a lazily loaded plugin's
  included (ufo's `L`, dial's `<C-a>`, the test and debug keys), is mapped
  once at startup, before `lua/user/keymaps.lua`, and never again. A
  `vim.keymap.set` or `vim.keymap.del` there now lasts for the session; a
  key you redeclared on a plugin's spec only to make it stick can move back
  to `lua/user/keymaps.lua`.
- **Key sets:** `keymaps = { remaps = false }` in `lua/user/config.lua`
  gives `j`, `s`, `;`, `n` and every other key NoetherVim changes back
  their Vim meaning, and keeps the keys it adds; `keymaps = { lsp = false }`
  skips the keys mapped when a language server attaches.
- **Plugins no longer map their own keys:** nvim-surround,
  vim-visual-multi, marks.nvim, nvim-autopairs, vim-abolish, vim-repeat and
  smart-enter.nvim make no mappings of their own; NoetherVim maps the same
  keys. If you set `vim.g.VM_maps` yourself, it now replaces NoetherVim's.
- **Comment.nvim removed:** commenting is Neovim's built-in `gc`/`gcc`;
  `<C-/>` and `<C-S-r>` work as before. Block comments on `gb` are gone, as
  are `gco`, `gcO` and `gcA` (a comment below, above, or at the end of the
  line); add Comment.nvim from `lua/user/plugins/` if you used them.
- **`yP` (copy the compiled PDF) is a TeX-buffer key** in the latex
  bundle, no longer mapped everywhere once a TeX file has been opened.
- **With the yanky bundle,** visual `p` keeps the register as it does
  without the bundle, and normal `<C-n>` is yanky's next-entry key; start a
  multi-cursor session from a selection with visual `<C-n>`.
- **Your settings survive plugin loads:** a plugin's configuration no longer
  overwrites an option, global mapping or command you set. `timeoutlen`
  survives which-key loading, `wildchar` blink.cmp, `winwidth` windows.nvim,
  a `<leader>j` of yours LuaSnip. Nothing to do; `:NoetherVim where <key>`
  shows a NoetherVim mapping that stepped aside for yours.
- **Options at the top of `init.lua` are kept:** NoetherVim's defaults no
  longer replace an option set before `lazy.setup()`.
- **`NOETHERVIM_NO_USER=1` hides your whole config:** besides `lua/user/`,
  Neovim no longer sources your `plugin/`, `after/` and `ftplugin/` files,
  and your LuaSnip snippets, preamble library and spellfile are not read.
- **Colorscheme pick moved** to `stdpath("state")/noethervim/colorscheme`:
  pick your scheme with SearchLeader+C once more after updating.
- **Deadcolumn state moved** to `stdpath("state")/noethervim/deadcolumn`: if
  you had the guide off, press `]oG` once more.
- **Bundle plugins take your `opts`:** `opts` from a spec of yours now reach
  render-markdown, markdown-table-mode, betterTerm, nvim-luapad,
  distant.nvim, nvim-dap-virtual-text, nvim-dap-python and obsidian.nvim.
  For obsidian.nvim, `workspaces` in its `opts` wins over `obsidian_vault`;
  for drop.nvim, `themes` in its `opts` is now kept.
