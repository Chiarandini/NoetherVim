--- :NoetherVim snippets: every loaded snippet, on or off, and where it
--- came from.
---@diagnostic disable: undefined-doc-name

local Snacks = require("snacks")
local ui = require("noethervim.inspect.ui")
local hint_footer = ui.hint_footer

local M = {}

--- Every loaded snippet, with what it is doing and where it came from.
---
--- Items carry a snippet id rather than the snippet itself. `picker:selected()`
--- returns `vim.deepcopy` of its items, and a LuaSnip snippet is a table of
--- functions and metatables: copying one is expensive, copying 126 of them is
--- worse, and switching off the copy would do nothing to the snippet the
--- reader is actually typing against.
---
--- `file` narrows the list to the snippets one file defines, in the order it
--- defines them, with the cursor on the last one starting at or above `line`:
--- <LocalLeader>cs in a snippet file opens it that way.
--- @param opts { only_off?: boolean, file?: string, line?: integer }|nil
function M.snippets(opts)
  opts = type(opts) == "table" and opts or {}
  local only_off = opts.only_off or false
  local ok, ls = pcall(require, "luasnip")
  if not ok then
    return vim.notify("NoetherVim: LuaSnip is not available", vim.log.levels.WARN)
  end
  local engine = require("noethervim.snippets.engine")
  local store  = require("noethervim.snippets.store")
  local snipid = require("noethervim.snippets.id")
  local files  = require("noethervim.snippets.files")

  local only_file = opts.file and files.canonical(opts.file)
  -- Snippets load per filetype, the first time it is used, so a file read
  -- before then has nothing loaded to list.
  if only_file then files.load_for(only_file) end

  -- What each snippet's records amount to, recomputed after every change so
  -- the marks stay true while the picker is open.
  local wants = {}
  local function reblame()
    wants = store.wanted()
  end
  reblame()

  -- `ls.get_snippets(nil, ...)` is keyed by filetype and covers every one that
  -- has loaded, which `ls.available()` does not: that is scoped to the current
  -- buffer, and a snippet you want to switch off is often in another filetype.
  local items = {}
  for _, kind in ipairs({ "snippets", "autosnippets" }) do
    for ft, list in pairs(ls.get_snippets(nil, { type = kind }) or {}) do
      for _, snip in ipairs(list) do
        -- Invalidated snippets are the husks a file reload leaves behind.
        -- Listing them would offer the reader a snippet that no longer fires.
        if not snip.invalidated then
          local idty = snipid.identity(snip, ft)
          local src  = ls.snippet_source.get(snip)
          local desc = snip.dscr and table.concat(snip.dscr, " ") or ""
          -- A pattern trigger is not a name. `([%s%a%(%)%[%]%{%}%$])00` says
          -- nothing; the snippet's own name does. Kept searchable by both.
          local pattern = engine.is_pattern_trigger(snip)
          local label   = snip.trigger
          if pattern then
            label = (snip.name and snip.name ~= "" and snip.name)
              or (desc ~= "" and desc)
              or snip.trigger
          end
          items[#items + 1] = {
            real     = src and src.file and files.canonical(src.file) or nil,
            label    = label,
            pattern  = pattern,
            text     = table.concat(
              { ft, label, snip.trigger, desc, idty and idty.file or "" }, " "),
            file     = src and src.file or nil,
            pos      = src and src.line and { src.line, 0 } or nil,
            snip_id  = snip.id,
            ft       = ft,
            trigger  = snip.trigger,
            auto     = kind == "autosnippets",
            desc     = desc,
            owner    = idty and idty.owner or nil,
            rel      = idty and idty.file or nil,
            nameable = idty ~= nil,
          }
        end
      end
    end
  end
  -- How many snippets share each trigger in each file, counted before any
  -- filter below hides some of them.
  local shared = {}
  local function shared_key(it)
    return table.concat({ it.ft, it.owner or "", it.rel or "", it.trigger }, "\0")
  end
  for _, it in ipairs(items) do shared[shared_key(it)] = (shared[shared_key(it)] or 0) + 1 end

  if only_file then
    items = vim.tbl_filter(function(item) return item.real == only_file end, items)
    if #items == 0 then
      return vim.notify("NoetherVim: no loaded snippets come from this file", vim.log.levels.WARN)
    end
  end
  if only_off then
    items = vim.tbl_filter(function(item)
      local snip = item.snip_id and ls.get_id_snippet(item.snip_id)
      return snip ~= nil and engine.state(snip) == "off"
    end, items)
    if #items == 0 then
      return vim.notify("NoetherVim: no snippets are switched off", vim.log.levels.INFO)
    end
  end
  if #items == 0 then
    return vim.notify("NoetherVim: no snippets are loaded for this buffer's filetype",
      vim.log.levels.WARN)
  end
  -- One file reads in the order it is written. Otherwise literal triggers
  -- come first within a filetype: sorted purely alphabetically the list opens
  -- on a wall of regex, since `(` sorts before every letter.
  table.sort(items, function(a, b)
    if only_file then return (a.pos and a.pos[1] or 0) < (b.pos and b.pos[1] or 0) end
    if a.ft ~= b.ft then return a.ft < b.ft end
    if a.pattern ~= b.pattern then return b.pattern end
    return a.label:lower() < b.label:lower()
  end)

  local function live(item)
    return item.snip_id and ls.get_id_snippet(item.snip_id) or nil
  end

  --- What to show in the left-hand column, and why it differs from default.
  local function mark(item)
    local snip = live(item)
    if not snip then return { "  gone    ", "Comment" } end
    local state = engine.state(snip)
    if state == "shipped_off" then
      return { "  hidden  ", "Comment" }
    end
    if state == "on" then
      return { "  on      ", "DiagnosticOk" }
    end
    local why = wants[snip]
    -- Off, but nothing remembers it: a snippet with no recorded source.
    if not why then return { "  session ", "DiagnosticHint" } end
    if why.source == "replaced" then return { "  replaced", "DiagnosticInfo" } end
    if why.scope == "file" then return { "  file    ", "DiagnosticWarn" } end
    if why.source == "config" then return { "  blocked ", "DiagnosticWarn" } end
    return { "  off     ", "DiagnosticWarn" }
  end

  --- Open a snippet where it is defined, by the rule every snippet file
  --- opens by (noethervim.snippets.files): yours editable, a plugin's
  --- installed copy read-only. Not `confirm_readonly`, which is for browsing
  --- distribution source and would open your own snippets read-only too.
  local function confirm_snippet(picker, item)
    picker:close()
    if not item or not item.file then
      return
    end
    files.open(item.file, item.pos and item.pos[1] or nil)
  end

  local function apply_to_selection(picker, want)
    local chosen = picker:selected({ fallback = true })
    local unnamed, replaced, gone = 0, {}, 0
    for _, item in ipairs(chosen) do
      local snip = live(item)
      if not snip then gone = gone + 1 end
      if snip then
        local named, why, copy = store.set(snip, item.ft, want)
        if why == "replaced" then
          replaced[#replaced + 1] = { trigger = item.trigger, copy = copy }
        elseif not named then
          unnamed = unnamed + 1
        end
      end
    end
    reblame()
    -- `force`, or `update()` leaves the list clean and render() returns early,
    -- so the marks would not change and the key would look like it did nothing.
    picker.list:update({ force = true })
    -- A replaced snippet stays off while your copy loads (noethervim.snippets
    -- .store says why); name where the copy is, since deleting it is the way.
    if #replaced == 1 then
      local at = replaced[1].copy and ls.snippet_source.get(replaced[1].copy)
      vim.notify(("`%s` is replaced by your copy%s, so it stays off.\n"
        .. "Delete the copy to bring this one back; <C-e> opens it.")
        :format(replaced[1].trigger, at and at.file
          and (" in %s:%d"):format(vim.fn.fnamemodify(at.file, ":t"), at.line or 0) or ""),
        vim.log.levels.WARN)
    elseif #replaced > 1 then
      vim.notify(("%d snippets are replaced by copies of yours, so they stay off: %s.\n"
        .. "Delete a copy to bring its original back; <C-e> on one opens its copy.")
        :format(#replaced, table.concat(vim.tbl_map(function(r)
          return "`" .. r.trigger .. "`" end, replaced), ", ")),
        vim.log.levels.WARN)
    end
    local changed = #chosen - unnamed - #replaced - gone
    if changed > 0 then
      vim.notify(("%d snippet%s switched %s"):format(
        changed, changed == 1 and "" or "s", want))
    end
    if unnamed > 0 then
      vim.notify(
        ("%d snippet%s switched %s for this session only: LuaSnip recorded no\n"
          .. "source for them, so there is no stable name to remember.")
          :format(unnamed, unnamed == 1 and "" or "s", want),
        vim.log.levels.WARN)
    end
  end

  --- Switch whole files: those of every selected snippet, each once.
  local function apply_to_files(picker, want)
    local done, names = {}, {}
    for _, item in ipairs(picker:selected({ fallback = true })) do
      if item.nameable then
        local key = table.concat({ item.ft, item.owner, item.rel }, "\0")
        if not done[key] then
          done[key] = true
          store.set_file(item.ft, item.owner, item.rel, want)
          names[#names + 1] = vim.fn.fnamemodify(item.rel, ":t")
        end
      end
    end
    reblame()
    picker.list:update({ force = true })
    if #names > 0 then
      vim.notify(("every snippet in %s switched %s"):format(table.concat(names, ", "), want))
    else
      vim.notify("NoetherVim: LuaSnip recorded no file for that snippet", vim.log.levels.WARN)
    end
  end

  local title = only_off and "NoetherVim Snippets (switched off)" or "NoetherVim Snippets"
  if only_file then title = title .. ": " .. vim.fn.fnamemodify(only_file, ":t") end

  Snacks.picker({
    title   = title,
    items   = items,
    preview = "file",
    confirm = confirm_snippet,
    -- Land on the snippet the reader was looking at in the file.
    on_show = function(picker)
      if not (only_file and opts.line) then return end
      local best
      for i, item in ipairs(items) do
        if item.pos and item.pos[1] <= opts.line then best = i end
      end
      if best then picker.list:view(best) end
    end,
    format  = function(item)
      local ret = {} ---@type snacks.picker.Highlight[]
      ret[#ret + 1] = mark(item)
      ret[#ret + 1] = { string.format(" %-10s", item.ft), "SnacksPickerLabel" }
      local label = item.label
      if #label > 22 then label = label:sub(1, 21) .. "…" end
      ret[#ret + 1] = { string.format("%-23s", label),
        item.pattern and "Special" or nil }
      ret[#ret + 1] = { item.auto and "auto " or "     ", "Comment" }
      if item.desc ~= "" then
        ret[#ret + 1] = { item.desc, "Comment" }
      else
        ret[#ret + 1] = { item.rel or "no source recorded", "NonText" }
      end
      return ret
    end,
    actions = {
      disable_snippet = function(picker) apply_to_selection(picker, "off") end,
      enable_snippet  = function(picker) apply_to_selection(picker, "on") end,
      disable_file    = function(picker) apply_to_files(picker, "off") end,
      enable_file     = function(picker) apply_to_files(picker, "on") end,
      -- Yours opens; a plugin's is copied into a file of yours, in place of
      -- the original (noethervim.snippets.copy).
      edit_snippet    = function(picker)
        local item = picker:current()
        local snip = item and live(item)
        picker:close()
        if snip then require("noethervim.snippets.copy").edit(snip, item.ft) end
      end,
      -- The durable list lives in the reader's own config, which nothing here
      -- rewrites, so the entry is handed over to paste rather than applied.
      only_off_toggle = function(picker)
        picker:close()
        M.snippets({ only_off = not only_off, file = opts.file, line = opts.line })
      end,
      copy_config_entry = function(picker)
        local lines = {}
        for _, item in ipairs(picker:selected({ fallback = true })) do
          if item.nameable then
            -- Where the file has the trigger more than once (`iff` for prose
            -- and maths), the entry says which with `nth`, or it would switch
            -- every one of them off.
            local snip = (shared[shared_key(item)] or 0) > 1 and live(item)
            local nth = snip and snipid.nth(snip, item.ft) or 0
            local line = nth > 0 and (", nth = %d"):format(nth) or ""
            lines[#lines + 1] = ("  { ft = %q, trigger = %q, owner = %q, file = %q%s },")
              :format(item.ft, item.trigger, item.owner, item.rel, line)
          end
        end
        if #lines == 0 then
          return vim.notify(
            "NoetherVim: no source recorded for that snippet, so it cannot be\n"
              .. "named in user/config.lua",
            vim.log.levels.WARN)
        end
        local text = table.concat(lines, "\n")
        vim.fn.setreg("+", text)
        vim.fn.setreg('"', text)
        vim.notify(("Copied %d entr%s for snippets_disabled in user/config.lua")
          :format(#lines, #lines == 1 and "y" or "ies"))
      end,
    },
    win = {
      input = {
        -- Least important first: a narrow window drops from the front. The
        -- file-wide <A-x>/<A-y> are left to <F1>, being the rarer pair.
        footer     = hint_footer({
          { "<cr>", "open" }, { "<a-o>", only_off and "all" or "only off" },
          { "<c-o>", "copy" }, { "<c-e>", "edit" }, { "<c-x>", "off" }, { "<c-y>", "on" },
        }),
        footer_pos = "center",
        keys = {
          ["<CR>"]  = { "confirm",           mode = { "i", "n" }, desc = "open the snippet's source" },
          ["<C-e>"] = { "edit_snippet",      mode = { "i", "n" }, desc = "edit: yours opens, a plugin's is copied to yours" },
          ["<C-x>"] = { "disable_snippet",   mode = { "i", "n" }, desc = "switch snippet off" },
          ["<C-y>"] = { "enable_snippet",    mode = { "i", "n" }, desc = "switch snippet on" },
          ["<A-x>"] = { "disable_file",      mode = { "i", "n" }, desc = "switch every snippet in its file off" },
          ["<A-y>"] = { "enable_file",       mode = { "i", "n" }, desc = "switch every snippet in its file on" },
          ["<C-o>"] = { "copy_config_entry", mode = { "i", "n" }, desc = "copy a user/config.lua entry" },
          ["<A-o>"] = { "only_off_toggle",   mode = { "i", "n" }, desc = "show only switched-off snippets" },
        },
      },
      list = {
        keys = {
          ["<CR>"]  = { "confirm",           desc = "open the snippet's source" },
          ["<C-e>"] = { "edit_snippet",      desc = "edit: yours opens, a plugin's is copied to yours" },
          ["<C-x>"] = { "disable_snippet",   desc = "switch snippet off" },
          ["<C-y>"] = { "enable_snippet",    desc = "switch snippet on" },
          ["<A-x>"] = { "disable_file",      desc = "switch every snippet in its file off" },
          ["<A-y>"] = { "enable_file",       desc = "switch every snippet in its file on" },
          ["<C-o>"] = { "copy_config_entry", desc = "copy a user/config.lua entry" },
          ["<A-o>"] = { "only_off_toggle",   desc = "show only switched-off snippets" },
        },
      },
    },
  })
end

return M
