---@bundle obsidian
---@desc work in an Obsidian vault from the editor
---@about obsidian.nvim over an existing Obsidian vault: follow and create
---       links, search notes, and manage frontmatter. Name the vault in
---       obsidian.nvim's `workspaces`. Enable the markdown bundle alongside
---       it for rendering, preview, tables, math and image paste.
---@requires note="a vault path"
---          why="obsidian.nvim has nothing to open without one"
---          install="set workspaces in obsidian.nvim's opts; see :help noethervim-obsidian"
-- NoetherVim bundle: Obsidian
-- Enable with: { import = "noethervim.bundles.writing.obsidian" }
--
-- Provides: obsidian.nvim -- Obsidian vault integration.
-- Recommended: also enable the markdown bundle for rendering, preview,
--              tables, math, and image paste.
--
-- Vault path: obsidian.nvim's own `workspaces` option:
--   -- lua/plugins/obsidian.lua
--   return { "obsidian-nvim/obsidian.nvim",
--            opts = { workspaces = { { name = "vault", path = "~/Documents/MyVault/" } } } }
--
-- Key bindings, in markdown buffers:
--   <leader>ol       -- pick a link in this note
--   SearchLeader oq  -- switch to another note
-- In a vault's notes obsidian.nvim adds its own: <CR> (follow, toggle),
-- <C-a> / <C-x>, and ]o / [o for the next and previous link. Those two are
-- also how the option toggles start, so type a toggle (]ow) without a pause
-- there. `vim.g.obsidian_default_keymap = false` turns all of them off.
local SearchLeader = require("noethervim.util").search_leader

return {

  -- ── obsidian.nvim ─────────────────────────────────────────────────────────
  {
    "obsidian-nvim/obsidian.nvim",
    version = "*",
    specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("obsidian.nvim", {
      { "<leader>ol", "<cmd>Obsidian links<cr>", ft = "markdown", desc = "links in this note" },
      { SearchLeader .. "oq", "<cmd>Obsidian quick_switch<cr>", ft = "markdown", desc = "obsidian quick switch" },
    }) }, { "which-key.nvim", optional = true, opts = require("noethervim.util").labels({
      { SearchLeader .. "o", icon = { icon = require("noethervim.util").icons.landplot, color = "blue" }, group = "Obsidian" },
      { "<leader>o", icon = { icon = require("noethervim.util").icons.landplot, color = "blue" }, group = "Obsidian" },
     }) } },
    ft = "markdown",
    config = function(_, opts)
      if not opts.workspaces then
        vim.notify(
          "Obsidian bundle: name your vault in obsidian.nvim's `workspaces` "
            .. "(see :help noethervim-obsidian)",
          vim.log.levels.WARN
        )
        return
      end

      -- Your opts for obsidian.nvim win over these.
      require("obsidian").setup(vim.tbl_deep_extend("keep", opts, {
        legacy_commands = false,
        -- Completion is provided automatically via obsidian.nvim's built-in
        -- obsidian-ls LSP server (picked up through blink.cmp's lsp source);
        -- the old `nvim_cmp`/`blink` toggles are deprecated (removed in 4.0).
        completion = { create_new = true },
        picker = {
          name = "snacks.picker",
          note_mappings  = { new = "<c-n>", insert_link = "<C-l>" },
          tag_mappings   = { tag_note = "<C-x>", insert_tag = "<C-l>" },
        },
        note_id_func = function(title)
          if title ~= nil then
            return title:gsub(" ", "_"):lower()
          end
          local suffix = ""
          for _ = 1, 4 do
            suffix = suffix .. string.char(math.random(65, 90))
          end
          return tostring(os.time()) .. "-" .. suffix
        end,
        templates = {
          folder = "templates",
          date_format = "%Y-%m-%d-%a",
          time_format = "%H:%M",
        },
        -- The states a checkbox cycles through. Two, so that <CR> also undoes
        -- a check; `checkbox = { order = { " ", "x", ">", "~", "!" } }` in
        -- your opts adds more.
        checkbox = { order = { " ", "x" } },
        ui = {
          enable = false,
          ignore_conceal_warn = false,
          update_debounce = 200,
          max_file_length = 5000,
          bullets             = { char = "•",  hl_group = "ObsidianBullet"        },
          external_link_icon  = { char = "",   hl_group = "ObsidianExtLinkIcon"   },
          reference_text      = { hl_group = "ObsidianRefText"                    },
          highlight_text      = { hl_group = "ObsidianHighlightText"              },
          tags                = { hl_group = "ObsidianTag"                        },
          block_ids           = { hl_group = "ObsidianBlockID"                    },
          hl_groups = {
            ObsidianTodo          = { bold = true, fg = "#f78c6c" },
            ObsidianDone          = { bold = true, fg = "#89ddff" },
            ObsidianRightArrow    = { bold = true, fg = "#f78c6c" },
            ObsidianTilde         = { bold = true, fg = "#ff5370" },
            ObsidianImportant     = { bold = true, fg = "#d73128" },
            ObsidianBullet        = { bold = true, fg = "#89ddff" },
            ObsidianRefText       = { underline = true, fg = "#c792ea" },
            ObsidianExtLinkIcon   = { fg = "#c792ea" },
            ObsidianTag           = { italic = true, fg = "#89ddff" },
            ObsidianBlockID       = { italic = true, fg = "#89ddff" },
            ObsidianHighlightText = { bg = "#75662e" },
          },
        },
      }))
    end,
  },
}
