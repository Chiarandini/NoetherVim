if require("noethervim.config").lsp_off("gopls") then return {} end

-- gopls can do nothing without Go, which may have been removed, or not be on
-- the PATH Neovim was started with; finding the root asks it and ended in a
-- traceback. What to install is said once, by the bundle's `@requires`.
if vim.fn.executable("go") ~= 1 then return { root_dir = function() end } end

return {}
