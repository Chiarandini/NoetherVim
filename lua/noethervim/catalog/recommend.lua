--- The one-time notice a bundle asks for with `---@recommended ft=<ft>`: on
--- the first buffer of that filetype in an install without the bundle, say
--- what it adds and offer the change to init.lua that enables it. Nothing is
--- enabled without that diff's go-ahead.
---
--- Each bundle is offered once, ever: shown is recorded in
--- stdpath("state")/noethervim/recommended, outside your config. Headless
--- sessions never show it, and `bundle_offers = false` in lua/config.lua
--- turns all of them off.
---
--- A programming language is offered together with the bundles that run,
--- test and debug it (`@companion languages` in their headers): apart, each
--- does less than one expects of it.

local M = {}

local state_file = vim.fn.stdpath("state") .. "/noethervim/recommended"

---@return table<string, true> bundle keys ("languages.latex") already offered
local function offered()
  local out = {}
  if vim.fn.filereadable(state_file) == 1 then
    for _, key in ipairs(vim.fn.readfile(state_file)) do out[key] = true end
  end
  return out
end

---@param key string
local function mark(key)
  local keys = vim.tbl_keys(offered())
  table.insert(keys, key)
  table.sort(keys)
  require("noethervim.util").write_state(state_file, keys)
end

--- Bundles not enabled and not yet offered, by the filetypes they ask for.
--- Read from the bundle headers once, the first time a filetype is opened.
---@type table<string, noethervim.BundleMeta[]>?
local by_ft

local function scan()
  by_ft = {}
  local catalog = require("noethervim.catalog.meta")
  local bundles = catalog.dir()
  if not bundles then return end
  local enabled, done = catalog.enabled(), offered()
  for _, meta in ipairs(catalog.scan(bundles)) do
    local key = meta.category .. "." .. meta.name
    if meta.recommended and not enabled[key] and not done[key] then
      for _, ft in ipairs(meta.recommended) do
        by_ft[ft] = by_ft[ft] or {}
        table.insert(by_ft[ft], meta)
      end
    end
  end
end

---@param meta noethervim.BundleMeta
local function show(meta)
  local notice = require("noethervim.util.notice")
  local key = meta.category .. "." .. meta.name
  mark(key)
  local width = math.min(72, vim.o.columns - 8)
  local function enable(keys) return function() require("noethervim.catalog.toggle").enable_all(keys) end end
  local once = "This shows once. `bundle_offers = false` in lua/config.lua turns such offers off."

  local language = require("noethervim.language")
  local lang = language.get(vim.bo.filetype)
  local enabled = require("noethervim.catalog.meta").enabled()
  local companions = lang and vim.tbl_filter(function(k) return not enabled[k] end, language.companions()) or {}
  if not lang or #companions == 0 then
    local lines = { ("The %s bundle is not enabled. It adds:"):format(meta.name), "" }
    vim.list_extend(lines, notice.wrap(meta.about or meta.desc or "", width))
    vim.list_extend(lines, { "", "<CR>   show the change to init.lua that enables it",
      "<Esc>  close; :NoetherVim bundles lists every bundle", "" })
    vim.list_extend(lines, notice.wrap(once, width))
    return notice.float({ lines = lines, width = width,
      keys = { { "<CR>", enable({ key }), desc = "review and enable the bundle" } } })
  end

  local names = vim.tbl_map(function(k) return k:match("[^.]+$") end, companions)
  local lines = { ("%s has a bundle, which is off. It adds:"):format(lang.name), "" }
  vim.list_extend(lines, notice.wrap(meta.about or meta.desc or "", width))
  table.insert(lines, "")
  vim.list_extend(lines, notice.wrap(("Running, testing and debugging from the editor are bundles too, for every language: %s.")
    :format(table.concat(names, ", ")), width))
  if (lang.repl or {})[vim.bo.filetype] then
    vim.list_extend(lines, notice.wrap("The repl bundle is apart: it is for trying out lines one at a time, which not every "
      .. "language can.", width))
  end
  local first = lang.toolchain()
  if first.state == "missing" then
    table.insert(lines, "")
    vim.list_extend(lines, notice.wrap(("First, though: %s. %s"):format(first.text, first.link or ""), width))
  end
  vim.list_extend(lines, { "",
    "<CR>   turn all of it on: shows the change to your init.lua first",
    ("o      only the %s bundle"):format(meta.name),
    ("<Esc>  not now; %scl turns them on one by one"):format(vim.fn.keytrans(require("noethervim.util").search_leader)), "" })
  vim.list_extend(lines, notice.wrap(once, width))
  notice.float({
    lines = lines,
    width = width,
    keys = {
      { "<CR>", enable(vim.list_extend({ key }, companions)), desc = "review and enable the language, run, test and debug" },
      { "o", enable({ key }), desc = "review and enable the language's bundle" },
    },
  })
end

--- Name the language card, once per language: on the first file after its
--- bundle is on, when the question is what one can do now.
---@param ft string
local function name_card(ft)
  local language, notice = require("noethervim.language"), require("noethervim.util.notice")
  local lang = language.get(ft)
  if not lang then return end
  local _, on = language.bundle(ft)
  local key = "language-card:" .. lang.name
  if not on or notice.seen(key) then return end
  notice.mark(key)
  vim.notify((":NoetherVim language shows how to run, test and debug this file, and what is still missing for %s.")
    :format(lang.name), vim.log.levels.INFO, { title = "NoetherVim" })
end

--- Offer the first not-yet-offered bundle that recommends itself for `ft`.
---@param ft string
function M.check(ft)
  if not by_ft then scan() end
  local list = by_ft and by_ft[ft]
  local meta = list and table.remove(list, 1)
  if meta then show(meta) else name_card(ft) end
end

--- Watch for the first buffer of a filetype a missing bundle asks for.
function M.setup()
  if require("noethervim.config").get().bundle_offers == false then return end
  local checked = {} ---@type table<string, true>
  vim.api.nvim_create_autocmd("FileType", {
    group    = vim.api.nvim_create_augroup("noethervim.recommend", { clear = true }),
    callback = function(ev)
      local ft = ev.match
      if checked[ft] or vim.bo[ev.buf].buftype ~= "" then return end
      checked[ft] = true
      -- After the buffer is on screen: the scan reads every bundle header.
      vim.schedule(function() M.check(ft) end)
    end,
  })
end

return M
