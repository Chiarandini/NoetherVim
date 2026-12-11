--- The one-time notice a bundle asks for with `---@recommended ft=<ft>`: on
--- the first buffer of that filetype in an install without the bundle, say
--- what it adds and offer the change to init.lua that enables it. Nothing is
--- enabled without that diff's go-ahead.
---
--- Each bundle is offered once, ever: shown is recorded in
--- stdpath("state")/noethervim/recommended, outside your config. Headless
--- sessions never show it.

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
  local width = math.min(68, vim.o.columns - 8)
  local lines = { ("The %s bundle is not enabled. It adds:"):format(meta.name), "" }
  vim.list_extend(lines, notice.wrap(meta.about or meta.desc or "", width))
  vim.list_extend(lines, {
    "",
    "<CR>   show the change to init.lua that enables it",
    "<Esc>  close; :NoetherVim bundles lists every bundle",
    "",
    "This shows once.",
  })
  notice.float({
    lines = lines,
    width = width,
    keys = { { "<CR>", function()
      require("noethervim.catalog.toggle").enable(meta.category, meta.name)
    end, desc = "review and enable the bundle" } },
  })
end

--- Offer the first not-yet-offered bundle that recommends itself for `ft`.
---@param ft string
function M.check(ft)
  if not by_ft then scan() end
  local list = by_ft and by_ft[ft]
  local meta = list and table.remove(list, 1)
  if meta then show(meta) end
end

--- Watch for the first buffer of a filetype a missing bundle asks for.
function M.setup()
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
