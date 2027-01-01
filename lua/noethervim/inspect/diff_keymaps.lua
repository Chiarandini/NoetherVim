--- `:NoetherVim diff keymaps`: the picker over every keymap NoetherVim or you
--- are responsible for. What is in it is noethervim.inspect.keys's to say, and
--- where a key is defined noethervim.inspect.source's; this file only shows it.
---@diagnostic disable: undefined-doc-name

local Snacks = require("snacks")
local hint_footer = require("noethervim.inspect.ui").hint_footer
local keymap_source = require("noethervim.inspect.source")

local M = {}

---@class noethervim.inspect.DiffKeymapOpts
---@field thirdparty? boolean  Also list keymaps owned by third-party
---                            plugins (marks.nvim, mini.ai, ...). Off by
---                            default; toggled from inside the picker.

--- What changed comes first.
local ORDER = { USER = 1, OVERRIDE = 2, REPLACED = 3, DELETED = 4, CORE = 5, PLUGIN = 6 }
local HL = {
  USER     = "DiagnosticOk",
  OVERRIDE = "DiagnosticWarn",
  REPLACED = "DiagnosticInfo",
  DELETED  = "DiagnosticError",
  CORE     = "Comment",
  PLUGIN   = "NonText",
}

--- The lhs as the picker shows it: a literal space would be invisible.
---@param lhs string
local function shown(lhs) return (lhs:gsub(" ", "␣"):gsub("<lt>", "<")) end

---@class noethervim.inspect.KeyRow: noethervim.KeyItem
---@field tag string
---@field label string  the origin column
---@field before string what the key did before, as the row shows it
---@field text string   what the picker matches against

---@param opts? noethervim.inspect.DiffKeymapOpts
function M.diff_keymaps(opts)
  local thirdparty = opts and opts.thirdparty or false
  -- The picker runs over the buffer it was opened from, whose own mappings
  -- are in the list.
  local source_buf = vim.api.nvim_get_current_buf()
  local items = require("noethervim.inspect.keys").collect(source_buf, { plugins = thirdparty }) ---@type noethervim.inspect.KeyRow[]

  --- Pad to a display width. `%-Ns` counts bytes, and both the `␣` that
  --- stands in for a literal space in the lhs column and the truncation
  --- ellipsis below are three bytes wide but one column -- byte padding
  --- leaves every leader-prefixed row short.
  local function pad(s, w)
    return s .. string.rep(" ", math.max(0, w - vim.fn.strdisplaywidth(s)))
  end

  -- The origin column names the bundle or plugin a key came from. "core" and
  -- "user" render blank: the first is the overwhelming majority, and the tag
  -- says the second.
  local ORIGIN_MAX = 12
  local origin_w = 0
  for _, item in ipairs(items) do
    item.tag = "[" .. item.status .. "]"
    if item.origin == "core" or item.origin == "user" then
      item.label = ""
    else
      -- A few names overflow (named-sessions); a bounded column beats a wide
      -- gutter that is blank on almost every row.
      item.label = #item.origin > ORIGIN_MAX
        and (item.origin:sub(1, ORIGIN_MAX - 1) .. "…") or item.origin
      origin_w = math.max(origin_w, vim.fn.strdisplaywidth(item.label))
    end
    item.before = item.was and item.was ~= "" and ("  was: " .. item.was) or ""
    -- `text` drives the picker's fuzzy matching, so the origin goes in:
    -- typing "latex" narrows to the latex bundle's keys. Its spaces are `␣`
    -- throughout, which is what the Space key types.
    item.text = (table.concat({
      item.tag, item.mode, shown(item.lhs), item.desc, item.origin,
      item.buflocal and "buffer" or "", item.before,
    }, " "):gsub(" +", "␣"))
  end
  -- `origin_w == 0` collapses the column entirely, which is the whole
  -- picture on an install with no bundles enabled.

  table.sort(items, function(a, b)
    if a.status ~= b.status then return ORDER[a.status] < ORDER[b.status] end
    if a.mode ~= b.mode then return a.mode < b.mode end
    return a.lhs < b.lhs
  end)

  ---@return noethervim.KeymapJumpOpts
  local function jump_opts(item)
    return { plugin = item.status == "PLUGIN", buf = item.buflocal and source_buf or nil }
  end

  -- A quickfix entry for one item, or nil when no file defines it. A deleted
  -- key is the line of yours that deletes it, when one can be found.
  local function resolve_qf_entry(item)
    local site = item.status == "DELETED" and keymap_source.deletion(item)
      or keymap_source.locate(item.mode, item.lhs, jump_opts(item))
    if not (site and site.file) then return nil end
    local text = string.format("%-11s [%s] %s %s%s", item.tag, item.mode, pad(shown(item.lhs), 16),
      item.label ~= "" and (item.label .. "  ") or "", item.desc)
    return { filename = site.file, lnum = site.line or 1, col = 1,
      text = text .. (site.line and "" or "  (line not found)") }
  end

  local function send_to_qf(picker)
    local sel = picker:selected()
    local picked = #sel > 0 and sel or picker:items()
    picker:close()
    local qf = {}
    for _, item in ipairs(picked) do
      local e = resolve_qf_entry(item)
      if e then qf[#qf + 1] = e end
    end
    if #qf == 0 then
      return vim.notify("NoetherVim: no keymap sources could be located", vim.log.levels.WARN)
    end
    vim.fn.setqflist({}, " ", { title = "NoetherVim Keymaps", items = qf })
    vim.cmd("botright copen")
  end

  Snacks.picker({
    title  = "NoetherVim Keymap Comparison" .. (thirdparty and " + plugins" or ""),
    items  = items,
    layout = { preset = "select", preview = "main" },
    win = { input = {
      -- Least important first: hint_footer drops from the front. `<c-x>`
      -- outranks `<cr>`/`<c-q>` because it is the one key here a user
      -- cannot guess, and the label stays a constant `plugins` rather
      -- than flipping `+`/`-` so the footer does not reshuffle on toggle
      -- -- the title carries the state.
      footer     = hint_footer({
        { "<cr>", "source" }, { "<c-q>", "qf" },
        { "<c-o>", "original" }, { "<c-x>", "plugins" },
      }),
      footer_pos = "center",
      keys = {
        -- Space inserts ␣ so the search matches the visible display; before
        -- what was typed since (`i`), or fast typing put it after that.
        ["<Space>"] = {
          function() vim.api.nvim_feedkeys("␣", "ni", true) end,
          mode = { "i" }, nowait = true, desc = "insert ␣",
        },
        ["<C-o>"] = { "original", mode = { "i", "n" },
                      desc = "open NoetherVim's definition of a changed key" },
        ["<C-x>"] = { "toggle_thirdparty", mode = { "i", "n" },
                      desc = "third-party plugin keys" },
      },
    } },
    format = function(item)
      local ret = {} ---@type snacks.picker.Highlight[]
      ret[#ret + 1] = { string.format("%-11s", item.tag), HL[item.status] }
      ret[#ret + 1] = { string.format(" [%s] ", item.mode), "Special" }
      -- Replace literal spaces with ␣ so SearchLeader prefixes are visible
      ret[#ret + 1] = { pad(shown(item.lhs), 16) .. " ", "SnacksPickerFile" }
      if origin_w > 0 then
        ret[#ret + 1] = { pad(item.label, origin_w) .. " ",
                          item.status == "PLUGIN" and "NonText" or "Special" }
      end
      ret[#ret + 1] = { item.desc, "Comment" }
      if item.before ~= "" then ret[#ret + 1] = { item.before, "DiagnosticInfo" } end
      if item.buflocal then
        ret[#ret + 1] = { "  (buffer)", "NonText" }
      end
      return ret
    end,
    actions = {
      -- Override snacks' default qflist action (bound to <C-q>) to
      -- find each keymap's file and line as confirm does, rather than the
      -- default, which only reads `item.file`/`item.pos` (these items have neither).
      qflist = send_to_qf,
      original = function(picker, item)
        if not item then return end
        picker:close()
        keymap_source.jump_original(item)
      end,
      -- Reopen rather than re-filter: the third-party set changes which
      -- items exist, not just which are shown, and rebuilding is cheap.
      toggle_thirdparty = function(picker)
        picker:close()
        M.diff_keymaps({ thirdparty = not thirdparty })
      end,
    },
    confirm = function(picker, item)
      picker:close()
      if not item then return end -- nothing matched
      -- A deleted key lands on the line of yours that deletes it, when one
      -- can be found; NoetherVim's definition otherwise.
      local site = item.status == "DELETED" and keymap_source.deletion(item)
      if site then
        vim.cmd("edit " .. vim.fn.fnameescape(site.file))
        vim.api.nvim_win_set_cursor(0, { site.line, 0 })
        return
      end
      keymap_source.jump(item.mode, item.lhs, jump_opts(item))
    end,
  })
end

return M
