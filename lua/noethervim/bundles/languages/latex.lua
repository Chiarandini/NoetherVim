---@bundle latex
---@desc LaTeX compilation, PDF viewing and math editing
---@about VimTeX for compilation, PDF viewing and inverse search, with texlab
---       as the language server. On top of that: snippets, textobjects and a
---       math spell dictionary from noethervim-tex, label and heading
---       pickers, BibTeX citations, and clipboard image paste. Set
---       vim.g.vimtex_view_method to choose a PDF viewer.
---@requires exe=latexmk label="latexmk" ft=tex,plaintex
---          why="compiling documents through VimTeX"
---          install="ships with TeX Live and MacTeX"
---@requires exe=pdflatex label="pdflatex"
---          why="the engine latexmk drives by default"
---          install="ships with TeX Live and MacTeX" optional=true
---@requires exe=pngpaste label="pngpaste"
---          why="pasting images from the clipboard on macOS"
---          install="brew install pngpaste" optional=true
---@recommended ft=tex
-- NoetherVim bundle: LaTeX
-- Enable with: { import = "noethervim.bundles.languages.latex" }
--
-- Provides:
--   • vimtex:                    LaTeX compilation, PDF viewing, inverse search
--   • texlab:                    LaTeX LSP (Mason-installed only when this bundle is enabled)
--   • img-clip.nvim:             drag-and-drop / clipboard image paste (<localleader>P)
--   • snacks-bibtex:             BibTeX citation picker (<c-s-c> in insert mode)
--   • noethervim-tex:            LuaSnip snippets, blink.cmp sources, structure
--                                motions, theorem-tag colouring,
--                                PDF-follows-cursor (<LocalLeader>lf)
--   • snacks-latex-labels:       label/heading jump (<localleader>w, <localleader>vul/vuh)
--   • smart-enter.nvim:          <S-CR> continues environments (\\ rows, &= in align, \item)
--   the PDF as a file:          yP copies it, Oil's gP opens one from a
--                               directory, :PDF opens this document's in the
--                               system viewer. <LocalLeader>lv is the other
--                               half, the live view, and it is what syncs.
--   <c-w>sp:                    toggle PDF size in statusline
--   <c-w>s<c-p>:                PDF mode: PDF size on, git and LSP blocks off;
--                               press again for the standard bar
--   gd / <C-]>:                 jump to the label under the cursor (\cref, \ref,
--                               \eqref, ...) via the label cache; <C-]> pushes the
--                               tag stack so <C-t> returns. Works across subfiles
--                               and nested sub-books.
--   label completion docs:      hovering a label completion shows its
--                               part/chapter/section and LaTeX source.
--   subfile compilation:        subfile projects compile the current subfile by
--                               default; :VimtexToggleMain switches to the full
--                               project (g:vimtex_subfile_start_local = 1).
--   For Zotero citations, enable the separate writing/zotero bundle.
--
-- PDF viewer: NOT set by the distro -- set vim.g.vimtex_view_method in lua/user/options.lua:
--   vim.g.vimtex_view_method = 'skim'   -- or 'zathura', 'sioyek', etc.


local SearchLeader = require("noethervim.util").search_leader

return {

  -- ── smart-enter.nvim: LaTeX environment continuation ──────────────────────
  -- The plugin and its global <S-CR> come from core (core/editing/smart-enter.lua).
  -- This only adds the LaTeX rules, merged into core's opts by lazy:
  -- "\\" in math rows, "\\" then "&= " in align, "\item " in lists.
  {
    "Chiarandini/smart-enter.nvim",
    opts = {
      filetypes = {
        tex = { preset = "latex" },
      },
    },
  },

  -- ── texlab LSP (Mason install scoped to this bundle) ──────────────────────
  -- texlab's settings are in after/lsp/texlab.lua, and texlab is in core's
  -- enable list (core/coding/lsp.lua), idle until its binary is installed.
  { "neovim/nvim-lspconfig",
    opts = function(_, opts)
      opts.ensure_installed = opts.ensure_installed or {}
      vim.list_extend(opts.ensure_installed, { "texlab" })
    end,
  },

  -- ── bibclean (Mason install scoped to this bundle) ────────────────────────
  -- Core claims `bib` in `formatters_by_ft` and leaves the binary to whoever
  -- owns the subject, which is this bundle: a `.bib` file is not something a
  -- user without LaTeX opens, so core fetching its formatter on every install
  -- was a cost nobody else could spend.
  --
  -- `opts`, never `config` -- lazy keeps only the last config function, so
  -- defining one here would replace core's and take its formatter list with
  -- it. Same reason the treesitter block below says so.
  { "stevearc/conform.nvim",
    opts = function(_, opts)
      -- latexindent ships with TeX Live, which this bundle already requires,
      -- so the filetype is claimed without adding a Mason install. bibclean is
      -- the exception: core claims `bib` and leaves the binary to whoever
      -- actually opens a .bib file.
      opts.formatters_by_ft = opts.formatters_by_ft or {}
      opts.formatters_by_ft.tex = { "latexindent" }
      opts.mason_install = opts.mason_install or {}
      vim.list_extend(opts.mason_install, { "bibclean" })
    end,
  },

  -- ── treesitter: latex parser ──────────────────────────────────────────────
  -- `opts` only, merged by lazy. NEVER define `config` here -- lazy overwrites
  -- the core treesitter config function, breaking ensure_installed /
  -- auto_install.
  --
  -- Theorem-tag colouring used to live here and now belongs to noethervim-tex
  -- (`theorem_highlight`), which already owns the latex queries and can offer
  -- it to readers who use the plugin without this distribution.
  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      ensure_installed = { "latex" },
    },
  },

  -- ── vimtex ────────────────────────────────────────────────────────────────
  -- lazy = false: required for inverse search -- vimtex must be loaded at startup
  -- so that headless nvim can respond to InverseSearch from the PDF viewer.
  {
    "lervag/vimtex",
    -- Releases, not master: master raises VimTeX's Neovim floor ahead of
    -- them (0.12.4, a day after v2.18 required 0.10), and below it every
    -- .tex buffer opens on an error.
    version = "*",
    lazy = false,
    -- Its keys, the LaTeX globals (set before vimtex loads), and the compile
    -- state and PDF size in the statusline.
    specs = {
      { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("vimtex", {
        -- yP: copy compiled PDF to clipboard
        { "yP", function()
            require("noethervim.lib.latex.copy_pdf").copy_pdf_to_clipboard()
            vim.notify("yanked pdf")
          end, ft = "tex", desc = "yank PDF to clipboard" },
        { "<localleader>vw", "<Cmd>VimtexCountWords<CR>", ft = "tex", silent = true,
          desc = "vimtex word count" },
        -- The PDF size; the pdf preset (`<C-w>s<C-p>`) shows it too.
        { "<c-w>sp", function()
            require("noethervim.statusline").toggle("latex.pdfsize")
            vim.cmd.redrawstatus()
          end, desc = "statusline pdf-size toggle" },
      }, {
        g = { tex_conceal = "abdgm", tex_flavor = "latex" },
        -- lib/latex/status.lua loads on the first draw, not while specs are read.
        segments = {
          ["latex.compile"] = {
            place    = { side = "right", after = "latex.pdfsize" },
            provider = function(ctx) return require("noethervim.lib.latex.status").compile(ctx) end,
          },
          -- Hidden until `<C-w>sp` or the pdf preset shows it.
          ["latex.pdfsize"] = {
            place    = { side = "right" },
            hl       = "Comment",
            cond     = function(ctx) return require("noethervim.lib.latex.status").pdf_filetype(ctx) end,
            provider = function(ctx) return require("noethervim.lib.latex.status").pdfsize(ctx) end,
          },
        },
      }) },
    },
    config = function()
      -- ':' is part of LaTeX label names (th:foo, pr:bar, …), so word motions
      -- should step over one whole label: `w`, `e`, `b`, `iw` and `*` all
      -- treat "th:foo" as a single word here.
      --
      -- This is not what keeps the completion menu open after ':'. blink
      -- swaps 'iskeyword' for a hardcoded charset while it decides what
      -- counts as a keyword, so a buffer's setting cannot reach it; the
      -- vimtex provider advertises ':' as a trigger character instead (the
      -- blink.cmp spec below).
      vim.api.nvim_create_autocmd("FileType", {
        pattern  = "tex",
        callback = function() vim.opt_local.iskeyword:append(":") end,
      })

      -- Neovim answers "what is tex's 'commentstring'?" (asked by gc in a
      -- tex buffer, through vim.filetype.get_option) by setting the
      -- filetype on a hidden scratch buffer. VimTeX then initializes there
      -- and, with no file to go on, searches the directories above for a
      -- main file, running kpsewhich for every \input it meets: several
      -- seconds of a frozen editor on the first comment toggle. Point that
      -- buffer at a one-line main file so the search never starts.
      vim.api.nvim_create_autocmd("User", {
        pattern  = "VimtexEventInitPre",
        callback = function()
          if vim.fn.win_gettype() ~= "autocmd" or vim.api.nvim_buf_get_name(0) ~= ""
              or vim.bo.buftype ~= "nofile" then
            return
          end
          local main = vim.fn.stdpath("cache") .. "/noethervim/vimtex-probe.tex"
          if vim.fn.filereadable(main) == 0 then
            vim.fn.mkdir(vim.fs.dirname(main), "p")
            vim.fn.writefile({ "\\documentclass{article}" }, main)
          end
          vim.b.vimtex_main = main
        end,
      })

      -- VimTeX settings. Lua rather than a vimscript blob, and only the
      -- values that differ from VimTeX's own defaults -- the block this
      -- replaces restated several of them, which reads as a decision and is
      -- not one.
      --
      -- Deleted as no-ops, each checked against vimtex/autoload/options.vim:
      --   vimtex_fold_enabled = 0      already VimTeX's default
      --   tex_conceal_frac = 1         no such option exists, in VimTeX or Vim
      --   the latexmk aux_dir/out_dir/callback/executable/hooks/options keys,
      --                                all identical to VimTeX's defaults
      vim.g.vimtex_format_enabled = 1          -- VimTeX default 0; gq reflows prose
      vim.g.tex_indent_brace = 0               -- built-in tex indent, not VimTeX

      -- Warnings do not steal focus by opening the quickfix window; they are
      -- still listed, and `<LocalLeader>le` opens the list on demand.
      vim.g.vimtex_quickfix_open_on_warning = 0

      -- Filters for messages that are noise in every document -- a package
      -- announcing a known-harmless interaction, or a hook warning you cannot
      -- act on.
      --
      -- `Underfull \\hbox` and `Overfull \\hbox` were in this list and have
      -- been removed. They are not noise: they are the compiler reporting a
      -- line it could not set within the margins, which is a real typesetting
      -- defect and one of the few things LaTeX will tell you about your
      -- output rather than your source. Filtering them meant a document could
      -- be visibly wrong with a clean quickfix list.
      vim.g.vimtex_quickfix_ignore_filters = {
        [[LaTeX Warning: .\+ float specifier changed to]],
        [[LaTeX hooks Warning]],
        [[Package siunitx Warning: Detected the "physics" package:]],
        [[Package hyperref Warning: Token not allowed in a PDF string]],
      }

      -- `_ = -lualatex` compiles everything with LuaLaTeX rather than letting
      -- VimTeX pick from the document. LuaLaTeX handles fontspec and unicode
      -- maths that pdflatex cannot, and is slower for documents that need
      -- neither. Override it in `lua/user/options.lua`, which runs after
      -- this.
      --
      -- The compile keys are VimTeX's own: `<LocalLeader>ll` starts latexmk
      -- watching the project and pressing it again stops it,
      -- `<LocalLeader>lk` stops it too, and `<LocalLeader>lS` builds once.
      -- This bundle used to set `continuous = 0` and rebuild on save from an
      -- autocmd once a first build had run. That was the watcher again, minus
      -- `.bib` and other non-buffer changes, and it cost `<LocalLeader>ll`
      -- its off switch, which every VimTeX user reaches for. To build only on
      -- request, set `vim.g.vimtex_compiler_latexmk = { continuous = 0 }`.
      vim.g.vimtex_compiler_latexmk_engines = { ["_"] = "-lualatex" }
      -- Subfile projects (subfiles.cls) start in local mode: compiling from
      -- a chapter builds that chapter's standalone PDF, not the whole book.
      -- :VimtexToggleMain switches the buffer to the full project (and back).
      vim.g.vimtex_subfile_start_local = 1

      -- No b:undo_ftplugin in a buffer VimTeX started. VimTeX sets a buffer
      -- up once and relies on b:did_ftplugin to know it has. Vim clears that
      -- flag on every FileType of a buffer with b:undo_ftplugin, including
      -- the one that `:edit` and a reload from disk fire with the filetype
      -- unchanged. VimTeX then sets the buffer up again and runs its
      -- VimtexEventInit* hooks again. For a file opened through a symlinked
      -- directory it also moves the buffer to a new project state, and a
      -- latexmk already running stays with the old one: `<LocalLeader>ll`
      -- starts a second, and `:VimtexStop` finds nothing to stop.
      -- NoetherVim's keys and :PDF leave on the FileType that changes the
      -- filetype instead (util.keep_undo_back). VimTeX's own keys stay then,
      -- as they do without NoetherVim. lervag/vimtex#3334 asks VimTeX to
      -- make setting up a buffer twice harmless.
      require("noethervim.util").keep_undo_back(function(buf) return vim.b[buf].vimtex_id ~= nil end)

      -- ── VimTeX compile lifecycle hooks (deferred until a tex file opens) ──
      -- vimtex itself loads at startup (lazy = false) for inverse-search
      -- support, but the lifecycle plumbing here (vimtex_status, the User
      -- VimtexEvent* listeners) only matters once you actually open a .tex
      -- file. Deferring saves ~12ms off `nvim .` startup because
      -- vimtex_status is a heavy module.
      vim.api.nvim_create_autocmd("FileType", {
        pattern = "tex",
        once    = true,
        callback = function()
          -- The heirline statusline listens for `b:vimtex.compiler.status`
          -- transitions, but vimtex doesn't emit BufEnter-style events on
          -- transition. Forwarding its User events into a redrawstatus +
          -- baseline cache update keeps the statusline crisp and lets the
          -- next compile show a rough completion percentage.
          local vstatus  = require("noethervim.lib.latex.status")
          local vt_group = vim.api.nvim_create_augroup("noethervim_vimtex_status", { clear = true })

          ---@type table<string, integer>  state.tex -> compile start (ms)
          local compile_start = {}

          local function current_state_pair()
            local pick = vstatus.pick(0)
            return pick and pick.state or nil
          end

          -- CompileStarted fires once, when latexmk starts. A watcher's
          -- rebuilds after a save fire only Compiling, so timing from
          -- CompileStarted alone reports every rebuild as 0.0s.
          vim.api.nvim_create_autocmd("User", {
            group   = vt_group,
            pattern = { "VimtexEventCompileStarted", "VimtexEventCompiling" },
            callback = function()
              local state = current_state_pair()
              if state and type(state.tex) == "string" then
                compile_start[state.tex] = vim.uv.now()
              end
              vstatus.invalidate()
              -- bang = refresh every window's statusline, not just the
              -- current one. vimtex emits these in the parent's buffer
              -- context; the user is often focused elsewhere (subfile
              -- buffer, PDF viewer split) when a compile lands.
              pcall(vim.cmd.redrawstatus, { bang = true })
            end,
          })

          vim.api.nvim_create_autocmd("User", {
            group   = vt_group,
            pattern = { "VimtexEventCompileStopped", "VimtexEventCompileFailed" },
            callback = function()
              vstatus.invalidate()
              -- bang = refresh every window's statusline, not just the
              -- current one. vimtex emits these in the parent's buffer
              -- context; the user is often focused elsewhere (subfile
              -- buffer, PDF viewer split) when a compile lands.
              pcall(vim.cmd.redrawstatus, { bang = true })
            end,
          })

          vim.api.nvim_create_autocmd("User", {
            group   = vt_group,
            pattern = "VimtexEventCompileSuccess",
            callback = function()
              local state = current_state_pair()
              if state and type(state.tex) == "string" then
                local started = compile_start[state.tex]
                local elapsed = started and (vim.uv.now() - started) or 0
                compile_start[state.tex] = nil
                vstatus.record_success(state, elapsed)

                -- Push the compile time through fidget if it's available
                -- (loaded on LspAttach -- texlab covers tex buffers). Fall
                -- back to vim.notify so the duration still surfaces when
                -- fidget hasn't loaded yet.
                local secs = string.format("%.1fs", elapsed / 1000)
                local name = vim.fn.fnamemodify(state.tex, ":t")
                local msg  = string.format("vimtex: %s compiled in %s", name, secs)
                -- group = "vimtex" makes fidget label the bubble "vimtex"
                -- instead of the default unnamed-group title "Notification".
                local ok, fidget = pcall(require, "fidget")
                if ok and type(fidget.notify) == "function" then
                  fidget.notify(msg, vim.log.levels.INFO, { group = "vimtex" })
                else
                  vim.notify(msg, vim.log.levels.INFO)
                end
              end
              vstatus.invalidate()
              -- bang = refresh every window's statusline, not just the
              -- current one. vimtex emits these in the parent's buffer
              -- context; the user is often focused elsewhere (subfile
              -- buffer, PDF viewer split) when a compile lands.
              pcall(vim.cmd.redrawstatus, { bang = true })
            end,
          })

          vim.api.nvim_create_autocmd("User", {
            group   = vt_group,
            pattern = "VimtexEventInitPost",
            callback = function() vstatus.invalidate() end,
          })

          -- Manually fire VimtexEventInitPost-equivalent: the current
          -- buffer just opened, so refresh the statusline once. Bang
          -- to match the event handlers above.
          vstatus.invalidate()
          pcall(vim.cmd.redrawstatus, { bang = true })
        end,
      })

      -- Buffer-local commands for tex files. The keys are `ft` rows in the
      -- specs above.
      vim.api.nvim_create_autocmd("FileType", {
        group    = vim.api.nvim_create_augroup("noethervim_latex_ftkeys", { clear = true }),
        pattern  = "tex",
        callback = function(ev)
          -- :PDF -- hand the compiled PDF to the system viewer.
          --
          -- There are two families here and this is the artifact one: `yP`
          -- copies the PDF, Oil's `gP` opens one from a directory, and this
          -- opens the current document's. They treat the PDF as a file and
          -- need no viewer configured. VimTeX's `<LocalLeader>lv` is the
          -- other family, the live view, and it is the one that syncs to the
          -- cursor.
          --
          -- The path comes from vimtex, which knows the main file and the
          -- out_dir. The basename this used to build (`%:t:r`) resolved
          -- against the cwd, so it missed whenever the cwd was not the
          -- document's directory, whenever out_dir was set, and for an
          -- \input child, which has no PDF of its own.
          --
          -- A :PDF of yours, from your ftplugin/tex.lua (which runs before
          -- this), stays.
          if not vim.api.nvim_buf_get_commands(ev.buf, {})["PDF"] then
            vim.api.nvim_buf_create_user_command(ev.buf, "PDF", function()
              local pdf
              if vim.fn.exists("b:vimtex") == 1 then
                local ok, out = pcall(vim.fn.eval, "b:vimtex.compiler.get_file('pdf')")
                if ok and type(out) == "string" and out ~= "" then pdf = out end
              end
              pdf = pdf or (vim.fn.expand("%:p:r") .. ".pdf")

              if vim.fn.filereadable(pdf) == 0 then
                -- :VimtexCompile toggles. With latexmk already running --
                -- mid-build, or watching after a build that failed -- it
                -- stops latexmk rather than building, so it is named only
                -- when nothing is running.
                local hint = ":VimtexCompile builds it"
                local running_ok, running = pcall(vim.fn.eval, "b:vimtex.compiler.is_running()")
                if running_ok and running == 1 then
                  local _, status = pcall(vim.fn.eval, "b:vimtex.compiler.status")
                  status = tonumber(status)
                  hint = status == 1 and "latexmk is building it now"
                    or status == 3 and "the last build failed; :VimtexErrors lists why"
                    or "latexmk is watching; saving the file rebuilds it"
                end
                vim.notify(("no compiled PDF at %s (%s)"):format(pdf, hint),
                  vim.log.levels.WARN)
                return
              end

              if vim.fn.has("macunix") == 1 then
                vim.fn.jobstart({ "open", pdf }, { detach = true })
              elseif vim.fn.has("win32") == 1 then
                vim.fn.jobstart({ "cmd.exe", "/c", "start", "", pdf }, { detach = true })
              else
                vim.fn.jobstart({ "xdg-open", pdf }, { detach = true })
              end
            end, { desc = "open compiled PDF in the system viewer" })
            -- Gone with the tex filetype, and only this :PDF. No single
            -- quotes: the code sits inside one.
            vim.b[ev.buf].noethervim_pdf_command = true
            require("noethervim.util").undo_ftplugin(ev.buf,
              "exe 'lua if vim.b.noethervim_pdf_command then"
                .. " pcall(vim.api.nvim_buf_del_user_command, 0, \"PDF\")"
                .. " vim.b.noethervim_pdf_command = nil end'")
          end

          -- ── Forward search is only as current as the last compile ──────
          -- SyncTeX maps source lines as they were when the PDF was built.
          -- Once latexmk is no longer watching the project -- it was stopped,
          -- or never started, or `continuous = 0` builds only on request --
          -- nothing rebuilds, so a PDF can sit hours behind the buffer; the
          -- viewer then lands where the cursor's line number used to be.
          -- That is silent, and it looks exactly like a broken viewer
          -- configuration.
          --
          -- Say so before syncing anyway, and name the key that fixes it.
          -- Resolved from the live keymap table rather than written as `\ll`,
          -- so a rebind is reflected.
          local function compile_key()
            local best
            local maps = vim.api.nvim_buf_get_keymap(ev.buf, "n")
            vim.list_extend(maps, vim.api.nvim_get_keymap("n"))
            for _, km in ipairs(maps) do
              if (km.rhs or ""):find("vimtex%-compile%)") then
                if not best or #km.lhs < #best then best = km.lhs end
              end
            end
            return best and vim.fn.keytrans(
              vim.api.nvim_replace_termcodes(best, true, true, true))
          end

          --- Why forward search may miss, or nil when it should be accurate,
          --- and whether a compile would fix it.
          ---
          --- The file to compare against is the SyncTeX map rather than the
          --- PDF. They come apart: a run can refresh the PDF and leave the
          --- `.synctex.gz` from an earlier one, and forward search reads the
          --- map. Fall back to the PDF only when there is no map to check.
          ---@return string|nil reason
          ---@return boolean compile_fixes
          local function sync_drift()
            -- latexmk builds the file on disk, watching or not, so unsaved
            -- edits are behind any PDF. Saving fixes this, not compiling.
            if vim.bo[ev.buf].modified then
              return "this buffer has unsaved changes", false
            end

            -- While latexmk runs -- watching the project, or partway through
            -- a build -- it is about to make all of this current, since a
            -- save reaches the PDF within seconds. Saying the PDF is behind
            -- in that window is how a warning becomes noise: the normal
            -- editing loop passes through it on every save. A build that
            -- failed is already reported, by the statusline and the
            -- quickfix list, and `<LocalLeader>ll` here would stop the
            -- watcher rather than rebuild.
            local running_ok, running = pcall(vim.fn.eval, "b:vimtex.compiler.is_running()")
            if running_ok and running == 1 then return nil, false end

            local function output(ext)
              local ok, path = pcall(vim.fn.eval,
                ("b:vimtex.compiler.get_file('%s')"):format(ext))
              if not ok or type(path) ~= "string" or path == "" then return nil end
              local stat = vim.uv.fs_stat(path)
              return stat and { path = path, mtime = stat.mtime.sec } or nil
            end

            local map = output("synctex.gz")
            local built = map or output("pdf")
            -- Nothing compiled at all is vimtex's message to give, not ours.
            if not built then return nil, false end

            local src = vim.api.nvim_buf_get_name(ev.buf)
            local edited = src ~= "" and vim.uv.fs_stat(src) or nil
            if not edited or edited.mtime.sec <= built.mtime then return nil, false end

            local mins = math.floor((edited.mtime.sec - built.mtime) / 60)
            local age = mins < 1 and "less than a minute"
              or mins < 60 and (mins .. (mins == 1 and " minute" or " minutes"))
              or (math.floor(mins / 60) .. (mins < 120 and " hour" or " hours"))
            return (map and "the SyncTeX data is " or "the PDF is ")
              .. age .. " behind this file", true
          end

          -- Overriding the command covers the key too: vimtex defines
          -- `<plug>(vimtex-view)` as `:VimtexView<cr>`, and the command is
          -- resolved when the mapping runs.
          --
          -- `:silent VimtexView` is a caller syncing on its own schedule, as
          -- noethervim-tex's follow mode does on every cursor movement. It
          -- gets no warning: unsaved changes would repeat one per line moved.
          vim.api.nvim_buf_create_user_command(ev.buf, "VimtexView", function(a)
            local drift, compile_fixes
            if not (a.smods.silent or a.smods.emsg_silent) then
              drift, compile_fixes = sync_drift()
            end
            if drift then
              local key = compile_fixes and compile_key()
              vim.notify(
                ("forward search may be off: %s%s"):format(
                  drift, key and (" (" .. key .. " rebuilds it)") or ""),
                vim.log.levels.WARN, { title = "vimtex" })
            end
            vim.fn["vimtex#view#view"](a.args or "")
          end, {
            nargs = "?",
            complete = "file",
            desc = "view the PDF, saying so when it is behind the buffer",
          })
        end,
      })
    end,
  },


  -- ── img-clip.nvim ─────────────────────────────────────────────────────────
  -- Drag-and-drop or clipboard image paste into LaTeX and Markdown.
  -- The markdown bundle also declares this plugin for ft=markdown -- lazy merges both.
  {
    "HakonHarnes/img-clip.nvim",
    ft   = { "tex", "markdown" },
    specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("img-clip.nvim", {
      { "<localleader>P", "<cmd>PasteImage<cr>",
        desc = "paste image from clipboard",
        ft   = { "tex", "markdown" } },
    }) } },
    opts = {
      default = {
        dir_path               = "images",
        extension              = "png",
        file_name              = "%Y-%m-%d-%H-%M-%S",
        use_absolute_path      = false,
        relative_to_current_file = false,
        template               = "$FILE_PATH",
        url_encode_path        = false,
        relative_template_path = true,
        use_cursor_in_template = true,
        insert_mode_after_paste = true,
        prompt_for_file_name   = true,
        show_dir_path_in_prompt = false,
        max_base64_size        = 10,
        embed_image_as_base64  = false,
        process_cmd            = "",
        copy_images            = false,
        download_images        = true,
        drag_and_drop          = { enabled = true, insert_mode = false },
      },
      filetypes = {
        markdown = {
          url_encode_path = true,
          template        = "![$CURSOR]($FILE_PATH)",
          download_images = false,
        },
        html = {
          template = '<img src="$FILE_PATH" alt="$CURSOR">',
        },
        tex = {
          relative_template_path = true,
          template = [[
\begin{figure}[H]
  \centering
  \includegraphics[width=0.8\textwidth]{$FILE_PATH}
  \caption{$CURSOR}
  \label{fig:$LABEL}
\end{figure}
          ]],
        },
      },
    },
  },

  -- ── snacks-bibtex ─────────────────────────────────────────────────────────
  -- BibTeX citation picker on snacks.picker. <c-s-c> in insert mode;
  -- context-aware .bib discovery scans the current buffer's bibliography
  -- directives before falling back to the cwd.
  {
    "Chiarandini/snacks-bibtex.nvim",
    dependencies = { "folke/snacks.nvim" },
    cmd  = "SnacksBibtex",
    ft   = { "tex", "plaintex", "markdown", "quarto", "typst", "org", "rmd" },
    specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("snacks-bibtex.nvim", {
      require("noethervim.pick").row("<c-s-c>", "citations", { mode = "i", desc = "insert a citation" }),
    }, {
      engines = { bibtex = { citations = function() vim.cmd("SnacksBibtex") end } },
      route = { citations = "bibtex" },
    }) } },
    opts = {
      search_keys       = { "author", "year", "title" },
      citation_format   = "{{author}} ({{year}}), {{title}}.",
      context           = true,
      context_fallback  = true,
    },
    config = function(_, opts)
      require("snacks_bibtex").setup(opts)
    end,
  },

  -- ── noethervim-tex ────────────────────────────────────────────────────────
  -- Spell-file shipping (en.utf-8.add math vocab + accents.utf-8.add for
  -- LaTeX-accented proper nouns) is handled inside noethervim-tex's own
  -- plugin/noethervim_tex.lua at plugin load -- this bundle no longer
  -- needs to mkspell or append to spellfile. The accent spell-check
  -- diagnostics layer also lives there; configure via opts.accent_spell.
  {
    "Chiarandini/NoetherVim-tex",
    event = "VeryLazy",
    -- And on the first tex buffer, which opens before VeryLazy when you
    -- start with `nvim paper.tex`: its query adds `@item.outer`, and the
    -- treesitter unit maps `]i` / `>I` only where that capture exists.
    ft = "tex",
    dependencies = { "L3MON4D3/LuaSnip" },
    specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("NoetherVim-tex", {
      -- Accent spell-check. zg / zw / z= understand LaTeX accent macros:
      -- on  K\"ahler  they operate on the decoded form  Kähler  and
      -- re-encode after a suggestion is picked. With no accent token under
      -- the cursor they fall through to Vim's own zg / zw via  :normal! ,
      -- so plain words work as before.
      { "zg", "<Plug>(noethervim-tex-accent-add)", ft = "tex", silent = true,
        desc = "spell: add (latex-aware)", set = "remaps" },
      { "zw", "<Plug>(noethervim-tex-accent-mark-wrong)", ft = "tex", silent = true,
        desc = "spell: mark wrong (latex-aware)", set = "remaps" },
      -- z= : on an accent token, the latex-aware picker that re-encodes the
      -- chosen suggestion; on a plain word, which-key's spelling popup, the
      -- global z= this buffer key would otherwise shadow.
      { "z=", function()
          local accent = require("noethervim-tex.accent_spell")
          if accent.token_under_cursor() then
            accent.suggest()
          else
            require("which-key").show({ keys = "z=" })
          end
        end, ft = "tex", silent = true,
        desc = "spell: suggest (which-key / latex-aware)", set = "remaps" },
      -- PDF-follows-cursor, off until asked for per buffer. `<localleader>lf`
      -- sits in vimtex's own `<localleader>l` command namespace, next to `ll`
      -- compile and `lv` view, because that is what it is: a third thing to
      -- do with the viewer. The plugin owns the toggle and its message as
      -- :VimtexFollowToggle; this only gives it a key.
      { "<localleader>lf", "<cmd>VimtexFollowToggle<cr>", ft = { "tex", "plaintex" },
        desc = "[l]atex PDF [f]ollow toggle" },
    }) } },
    opts = {
      -- Snippet sets beyond the ones that work in any LaTeX document start
      -- off: `conventions` is the theorem family in the two-argument
      -- `\begin{defn}{Name}{label}` form, which needs declarations your
      -- preamble may not have, and `acronyms` is prose shorthand (wlog,
      -- tfae, ...) that is one writer's vocabulary rather than a default.
      -- Switch them on in the snippet picker's collections view
      -- (SearchLeader+cs, then <A-c>). NoetherVim's snippet manager loads
      -- NoetherVim-tex's snippets, so the old `snippets = { conventions,
      -- acronyms }` option here is no longer read; a value you set is moved
      -- into snippet-policy.json once.
      -- See https://nathanaelsrawley.com/noethervim/guides/latex-setup/
      --
      -- Preamble fragments and templates (`@`, :NoetherTexFragment,
      -- :NoetherTexNew). A relative folder is the project's, found by walking
      -- up from the document and referenced with \input; an absolute one is
      -- your library, whose fragments are copied into the project ("vendor")
      -- or pasted between marker lines ("inline").
      -- preamble            = { folders = { "preamble", vim.fn.stdpath("config") .. "/preamble/" },
      --                         mode = "vendor", vars = { author = "A. Name" } },
      -- extra_snippet_paths = {},
      -- textobjects         = true,
      -- accent_spell        = { enabled = true, severity = vim.diagnostic.severity.INFO },
      -- follow              = { event = "moved", debounce = 150 },  -- false to skip entirely
    },
    config = function(_, opts)
      -- With the user layer off, only a project's own preamble folder:
      -- the default also reads the library in your config directory.
      if require("noethervim.config").user_off() then
        opts.preamble = vim.tbl_extend("force", opts.preamble or {}, { folders = { "preamble" } })
      end
      require("noethervim-tex").setup(opts)
    end,
  },

  -- Register the preambles blink.cmp source (provided by noethervim-tex)
  -- and enrich vimtex's label completions with documentation: hovering a
  -- label item in \cref{...} / \ref{...} shows the part/chapter/section it
  -- lives under and its LaTeX source (theorem statement, titled box, ...)
  -- in the documentation window. Labels missing from the cache resolve to
  -- no documentation -- exactly the previous behaviour.
  {
    "saghen/blink.cmp",
    opts = {
      sources = {
        per_filetype = {
          tex = { "lsp", "snippets", "vimtex", "figures", "preambles" },
        },
        providers = {
          preambles = {
            name   = "preambles",
            module = "noethervim-tex.sources.preambles",
          },
          -- Completes figure filenames inside \incfig{}, \includegraphics{}
          -- and \import{}{}. The list previously named a provider "images"
          -- that was never defined, so the entry did nothing.
          figures = {
            name   = "figures",
            module = "noethervim-tex.sources.figures",
          },
          -- VimTeX's own completion, through blink's built-in complete_func
          -- source: it calls vim.bo.omnifunc (vimtex#complete#omnifunc)
          -- directly, no blink.compat shim. `:` is advertised as a trigger
          -- character so typing `th:` in \cref{th:...} starts a fresh context
          -- instead of hiding the menu: blink's keyword test ignores
          -- 'iskeyword', and `:` is not a keyword character to it.
          vimtex = {
            name         = "vimtex",
            module       = "blink.cmp.sources.complete_func",
            score_offset = 5,
            max_items    = 20,
            opts = {
              complete_func = function() return vim.bo.omnifunc end,
            },
            override = {
              get_trigger_characters = function(_self)
                return { ":" }
              end,
              resolve = function(_source, item, callback)
                local labels = require("noethervim.lib.latex.labels")
                local label  = item.textEdit and item.textEdit.newText or item.label
                local entry  = label and labels.find_entry(label)
                local doc    = entry and labels.documentation(entry)
                callback(doc and { documentation = { kind = "markdown", value = doc } } or nil)
              end,
            },
          },
        },
      },
    },
  },

  -- ── Oil: open .tex (gt) / .pdf (gP) in current dir ──────────────────────
  -- LaTeX-specific Oil keymaps -- open the .tex (gt) or .pdf (gP) file in the
  -- current Oil directory, or show a picker if there are multiple.
  --
  -- `gt` is oil-extras' entry picker narrowed to .tex, so it inherits that
  -- picker's two keys: <CR> opens the file exactly as <CR> on the Oil line
  -- would, <S-CR> only lands the Oil cursor on it. Opening goes through
  -- oil.select(), which is what keeps the float case -- close the float,
  -- edit in the window behind it -- out of this file.
  {
    "stevearc/oil.nvim",
    opts = {
      keymaps = {
        ["gt"] = {
          desc = "open .tex file in current dir",
          callback = function()
            local dir = require("oil").get_current_dir()
            if not dir then return end
            require("oil_extras.pick").pick({
              filter      = function(entry) return entry.name:match("%.tex$") ~= nil end,
              title       = "Select .tex file",
              empty       = "No .tex files in " .. dir,
              auto_select = true,
            })
          end,
        },
        -- gP: twin of gt, but for the compiled PDF. Hands the file to the
        -- system viewer (Skim, per the user's VimTeX setup) via the same
        -- detached `open`/`xdg-open` idiom as :PDF above. Unlike gt we stay
        -- in nvim, so Oil is left open -- no float-close, no :edit.
        ["gP"] = {
          desc = "open .pdf file in current dir",
          callback = function()
            local dir = require("oil").get_current_dir()
            if not dir then return end
            local files = vim.fn.glob(dir .. "*.pdf", false, true)
            if #files == 0 then
              vim.notify("No .pdf files in " .. dir, vim.log.levels.WARN)
              return
            end
            local function open_pdf(path)
              if vim.fn.has("macunix") == 1 then
                vim.fn.jobstart({ "open", path }, { detach = true })
              elseif vim.fn.has("win32") == 1 then
                vim.fn.jobstart({ "cmd.exe", "/c", "start", "", path }, { detach = true })
              else
                vim.fn.jobstart({ "xdg-open", path }, { detach = true })
              end
            end
            if #files == 1 then
              open_pdf(files[1])
            else
              vim.ui.select(files, {
                prompt = "Select .pdf file:",
                format_item = function(f) return vim.fn.fnamemodify(f, ":t") end,
              }, function(choice)
                if choice then open_pdf(choice) end
              end)
            end
          end,
        },
      },
    },
  },

  -- ── snacks-latex-labels ───────────────────────────────────────────────────
  -- All business logic (label cache, project scanner, latex helpers) lives
  -- in latex-nav-core -- telescope-latex-references is no longer a dependency.
  -- The plugin owns its own user commands (`:SnacksLatexLabels`,
  -- `:SnacksLatexLabelsExport`, `:LatexLabels {update|inspect|wipe}`); see the
  -- upstream readme for the full surface.
  {
    "Chiarandini/snacks-latex-labels.nvim",
    dependencies = {
      "folke/snacks.nvim",
      "Chiarandini/latex-nav-core.nvim",
    },
    ft   = "tex",
    cmd  = { "LatexLabels", "SnacksLatexLabels", "SnacksLatexLabelsExport" },
    specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("snacks-latex-labels.nvim", {
      require("noethervim.pick").row(SearchLeader .. "w", "labels", { desc = "labels" }),
      require("noethervim.pick").row("<localleader>w", "labels", { ft = "tex", desc = "latex labels" }),
      { "<localleader>vul", "<cmd>LatexLabels update<cr>",    ft = "tex", desc = "update latex labels" },
      { "<localleader>vuh", "<cmd>CachedHeadings update<cr>", ft = "tex", desc = "update headings cache",
        owner = "snacks-cached-headings.nvim" },
      -- gd: the label under the cursor via the label cache, else the
      -- language server's definition. A buffer key from an `ft` row stays
      -- when texlab attaches; the generic LSP gd does not replace it.
      { "gd", function()
          local labels = require("noethervim.lib.latex.labels")
          local label = labels.label_at_cursor()
          if not label then vim.lsp.buf.definition(); return end
          local entry = labels.find_entry(label)
          if not entry then
            -- Nowhere to jump -- label not yet written or indexed.
            vim.notify("[gd] '" .. label .. "' not found in any cache -- run :LatexLabels update", vim.log.levels.WARN)
            return
          end
          local cur = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(0), ":p")
          if cur ~= entry.filename then
            vim.cmd("edit " .. vim.fn.fnameescape(entry.filename))
          end
          vim.api.nvim_win_set_cursor(0, { entry.line, 0 })
          vim.cmd("normal! zz")
        end, ft = "tex", desc = "goto label definition (LaTeX)" },
    }, {
      engines = { ["latex-labels"] = { labels = function() vim.cmd("SnacksLatexLabels") end } },
      route = { labels = "latex-labels" },
    }) } },
    opts = {
      cache_strategy    = "global",
      recursive         = true,
      auto_update       = true,
      notify_on_update  = true,
      enable_smart_jump = true,
      smart_jump_window = 200,
      root_file         = "",
      subfile_toggle_key = "<C-g>",
      transformations = {
        thm = "th:", prop = "pr:", defn = "df:", lem = "lm:",
        cor = "co:", example = "ex:", exercise = "x:", titledBox = "box:",
      },
      copy_transform = {
        ["df:"] = "\\cref{%s}", ["lm:"] = "\\cref{%s}",
        ["th:"] = "\\cref{%s}", ["co:"] = "\\cref{%s}",
        ["pr:"] = "\\cref{%s}", ["box:"] = "\\cref{%s}",
        -- cleveref names the counter itself: \cref{eq:foo} renders as
        -- "eq. (1)", parentheses included, so \eqref would be redundant.
        ["ex:"] = "example~\\ref{%s}", ["eq:"] = "\\cref{%s}",
      },
      patterns = {
        { pattern = "\\begin{(%w+)}{(.-)}{(.-)}", type = "environment" },
        { pattern = "\\label{(.-)}", type = "standard" },
      },
    },
    config = function(_, opts)
      require("snacks_latex_labels").setup(opts)

      -- ── <C-]>: goto label definition ─────────────────────────────────────
      -- Label extraction and cache lookup live in noethervim.lib.latex.labels.
      -- 'tagfunc' routes <C-]>, <C-w>] and :tag through the same lookup as gd
      -- while pushing the tag stack, so <C-t> jumps back. Both search the
      -- current project's cache first (subfile chains resolve to their
      -- top-level root), then every other cached project.
      local function setup_nav(bufnr)
        vim.bo[bufnr].tagfunc = "v:lua.require'noethervim.lib.latex.labels'.tagfunc"
      end

      -- Wire navigation for buffers opened after this plugin loads.
      vim.api.nvim_create_autocmd("FileType", {
        pattern  = "tex",
        callback = function(args) setup_nav(args.buf) end,
      })
      -- The FileType event already fired for the buffer that triggered this
      -- plugin load, so wire it up for the current buffer immediately too.
      local ft = vim.bo.filetype
      if ft == "tex" then
        setup_nav(vim.api.nvim_get_current_buf())
      end
    end,
  },

}
