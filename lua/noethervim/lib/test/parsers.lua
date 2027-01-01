--- neotest reads the test files in a second Neovim that loads no plugins, so
--- it does not know which parser is for which filetype where the two names
--- differ: no test in a .tsx or .jsx file was found.

local M = {}

--- Call before neotest's setup.
function M.setup()
  local subprocess = require("neotest.lib").subprocess
  local init = subprocess.init
  subprocess.init = function(...)
    init(...)
    if not subprocess.enabled() then return end
    local seen = {}
    for _, path in ipairs(vim.api.nvim_get_runtime_file("parser/*", true)) do
      local lang = vim.fs.basename(path):match("^([%w_]+)%.")
      if lang and not seen[lang] then
        seen[lang] = true
        local fts = vim.treesitter.language.get_filetypes(lang)
        if #fts > 1 then subprocess.call("vim.treesitter.language.register", { lang, fts }) end
      end
    end
  end
end

return M
