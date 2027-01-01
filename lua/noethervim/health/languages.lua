--- The toolchain of each language whose bundle is on.

local h = vim.health

local M = {}

function M.check()
  local language = require("noethervim.language")
  local all = language.all()
  local names = vim.tbl_filter(function(name) return language.on(all[name].fts[1]) end, vim.tbl_keys(all))
  local unused = {}
  for _, ft in ipairs(require("noethervim.config").languages()) do
    local why = language.ours(ft) and "NoetherVim has this language. `run` in lua/config.lua changes its commands"
      or select(2, require("noethervim.language.user").get(ft))
    if why then unused[#unused + 1] = ("lua/languages/%s.lua is not used: %s."):format(ft, why) end
  end
  if #names + #unused == 0 then return end
  table.sort(names)
  h.start("Languages")
  for _, text in ipairs(unused) do h.warn(text) end
  for _, name in ipairs(names) do
    local check = all[name].toolchain()
    local line = ("%s: %s"):format(name, check.text)
    if check.state == "ok" then h.ok(line) else h.warn(line, check.link and { check.link } or nil) end
  end
  h.info("For one file, and what is missing for it: :NoetherVim language")
end

return M
