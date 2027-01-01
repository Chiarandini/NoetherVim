--- A header clangd cannot find in a project that has not told it where
--- headers are: say so once for the project, with the way to tell it.

local M = {}

local said = {} ---@type table<string, true>

---@param buf integer
local function check(buf)
  local missing = false
  for _, d in ipairs(vim.diagnostic.get(buf)) do
    if d.code == "pp_file_not_found" then missing = true end
  end
  if not missing then return end
  local project, c = require("noethervim.project"), require("noethervim.language.c")
  local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
  -- clangd looks in each directory above the file, and in its build/.
  if project.up(path, { "compile_commands.json", "build/compile_commands.json", "compile_flags.txt", ".clangd" }) then
    return
  end
  local root = c.root(path)
  if not root or said[root] then return end
  said[root] = true
  local how
  if not c.cmake_root(path) and require("noethervim.language.meson").root(path) then
    how = "`<Leader>rp` creates it."
  elseif c.cmake_root(path) then
    local dir = c.build_dir(root)
    how = vim.fs.basename(dir) == "build" and "`<Leader>rp` creates it."
      or ("It is in %s. Link it: `ln -s %s/compile_commands.json .`"):format(
        vim.fn.fnamemodify(dir, ":~:."), vim.fs.relpath(root, dir) or dir)
  else
    how = "`bear -- make` creates it (https://github.com/rizsotto/Bear)."
  end
  vim.notify(require("noethervim.util").shown("Some errors here may be false: clangd needs compile_commands.json. " .. how))
end

--- Start clangd again for the project at `root`: it read its files with no
--- compile_commands.json or an older one, and would keep what it made of them
--- until each is opened again.
---@param root string
local function restart(root)
  for _, client in ipairs(vim.lsp.get_clients({ name = "clangd" })) do
    for buf in pairs(client.attached_buffers) do
      if vim.fs.relpath(root, vim.fs.normalize(vim.api.nvim_buf_get_name(buf))) then
        client:stop()
        -- Enabling a server again attaches it where it belongs.
        vim.wait(3000, function() return client:is_stopped() end, 20)
        if vim.lsp.is_enabled("clangd") then vim.lsp.enable("clangd") end
        break
      end
    end
  end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("noethervim.compile_commands", { clear = true })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "NoethervimCMakeConfigured",
    callback = function(ev) restart(ev.data.root) end,
  })
  vim.api.nvim_create_autocmd("DiagnosticChanged", {
    group = group,
    desc = "noethervim: say what clangd is missing when a header is not found",
    callback = function(ev)
      local ft = vim.bo[ev.buf].filetype
      if ft == "c" or ft == "cpp" then vim.schedule(function()
        if vim.api.nvim_buf_is_valid(ev.buf) then check(ev.buf) end
      end) end
    end,
  })
end

return M
