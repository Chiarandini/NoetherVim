--- The toolchain of each language whose bundle is on.

local h = vim.health

local M = {}

function M.check()
  local language = require("noethervim.language")
  local all = language.all()
  local names = vim.tbl_filter(function(name)
    local _, on = language.bundle(all[name].fts[1])
    return on == true
  end, vim.tbl_keys(all))
  if #names == 0 then return end
  table.sort(names)
  h.start("Languages")
  for _, name in ipairs(names) do
    local check = all[name].toolchain()
    local line = ("%s: %s"):format(name, check.text)
    if check.state == "ok" then h.ok(line) else h.warn(line, check.link and { check.link } or nil) end
  end
  h.info("For one file, and what is missing for it: :NoetherVim language")
end

return M
