--- Which formatter a web file gets: the project's own where it has chosen
--- one, by its configuration file, and prettier otherwise.

local M = {}

local CHOICES = {
  { "biome", { "biome.json", "biome.jsonc", ".biome.json", ".biome.jsonc" } },
  { "deno_fmt", { "deno.json", "deno.jsonc" } },
  { "oxfmt", { ".oxfmtrc.json", ".oxfmtrc.jsonc" } },
}

--- A conform `formatters_by_ft` entry.
---@param default string[]|fun(buf: integer): string[]
---@return fun(buf: integer): string[]
function M.by_project(default)
  return function(buf)
    local path = vim.api.nvim_buf_get_name(buf)
    local up = require("noethervim.project").up
    -- The nearest configuration wins, whichever tool's it is.
    local best, found
    for _, choice in ipairs(CHOICES) do
      local dir = path ~= "" and up(path, choice[2])
      if dir and (not best or #dir > #best) then best, found = dir, choice[1] end
    end
    if found then return { found } end
    if type(default) == "function" then return default(buf) end
    return default
  end
end

return M
