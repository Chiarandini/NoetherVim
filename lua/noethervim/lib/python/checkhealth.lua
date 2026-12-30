--- The python bundle's check for :checkhealth noethervim: open buffers with
--- imports missing for want of a virtual environment.
---@param h table vim.health
return function(h)
  if not require("lazy.core.config").plugins["venv-selector.nvim"] then return end
  h.start("Python environment (languages.python bundle)")
  local env = require("noethervim.lib.python.env")
  local found = false
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local modules = vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "python"
      and env.missing(buf)
    if modules then
      found = true
      h.warn(("%s: the language server cannot find %s, and no virtual environment is in use")
        :format(vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":~"), table.concat(modules, ", ")),
        { "If they are installed in an environment, pick it with :VenvSelect in that buffer." })
    end
  end
  if not found then
    h.ok("No open Python file has imports missing for want of an environment")
  end
end
