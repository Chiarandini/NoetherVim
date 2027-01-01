--- What tells clangd where a project's headers are: compile_commands.json,
--- from wherever the project is built, and a message where there is none yet.

local M = {}

local said = {} ---@type table<string, true>

--- The directory CMake or Meson builds `root` in, where clangd would not
--- look by itself: it tries each directory above a file, and its build/.
---@param root string
---@return string?
function M.elsewhere(root)
  local c, meson = require("noethervim.language.c"), require("noethervim.language.meson")
  local project, inside = require("noethervim.project"), root .. "/meson.build"
  for _, name in ipairs({ "compile_commands.json", "build/compile_commands.json", "compile_flags.txt", ".clangd" }) do
    if project.exists(root, name) then return nil end
  end
  local dir = c.cmake_root(inside) and c.build_dir(root) or meson.root(inside) and meson.build_dir(root)
  return dir and project.exists(dir, "compile_commands.json") and dir or nil
end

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
  if not root or said[root] or M.elsewhere(root) then return end
  said[root] = true
  local built = c.cmake_root(path) or require("noethervim.language.meson").root(path)
  local how = built and "`<Leader>rp` creates it." or "`bear -- make` creates it (https://github.com/rizsotto/Bear)."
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
  vim.lsp.config("clangd", {
    -- One server for each project, as each is built in a place of its own.
    root_dir = function(buf, on_dir)
      local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
      on_dir(require("noethervim.language.c").cmake_root(path) or require("noethervim.language.meson").root(path)
        or vim.fs.root(buf, vim.lsp.config.clangd.root_markers or { ".git" }))
    end,
    before_init = function(params, config)
      local dir = config.root_dir and M.elsewhere(config.root_dir)
      if not dir then return end
      local options = (params.initializationOptions or {}) --[[@as table]]
      options.compilationDatabasePath = options.compilationDatabasePath or dir
      params.initializationOptions = options
    end,
  })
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
