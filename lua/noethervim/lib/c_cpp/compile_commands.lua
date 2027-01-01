--- What tells clangd where a project's headers are: compile_commands.json,
--- from wherever the project is built, and a message where there is none yet.

local M = {}

local said = {} ---@type table<string, true>
local setting_up = {} ---@type table<string, true>  projects being configured because one of their files was opened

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
  if not root or said[root] or setting_up[root] or M.elsewhere(root) then return end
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

local tried = {} ---@type table<string, true>

--- Whether `root` is the work of whoever opened it, and not a library's
--- source: below a build directory, or where a package manager keeps them.
---@param root string
---@return boolean
function M.yours(root)
  if require("noethervim.project").up(vim.fs.dirname(root), { "CMakeCache.txt", "meson-info" }) then return false end
  for _, place in ipairs({ "/%.[^/]+/", "/node_modules/", "/site%-packages/", "/_deps/", "/subprojects/" }) do
    if (root .. "/"):find(place) then return false end
  end
  return vim.uv.fs_access(root, "W") == true
end

--- Whether to configure `root`, which runs commands of the project's: the
--- reader is shown the command and answers, for this project or for all.
---@param root string
---@param tool string
---@param command string
---@param go fun()
function M.ask(root, tool, command, go)
  local notice, set = require("noethervim.util.notice"), require("noethervim.run").config().configure
  if set == false or set == nil and notice.seen("configure-not:" .. root) then return end
  if set or notice.seen("configure-always") then return go() end
  local items = {
    { "Yes, run `" .. command:gsub(vim.pesc(root) .. "/", ""):gsub(vim.pesc(root), ".") .. "`", go },
    { "Always, for every project", function()
      notice.mark("configure-always")
      go()
    end },
    { "Not for this project", function() notice.mark("configure-not:" .. root) end },
  }
  vim.ui.select(items, { prompt = ("Set up with %s? clangd needs it to find headers"):format(tool),
    format_item = function(item) return item[1] end }, function(item)
    setting_up[root] = nil
    if item then item[2]() end
  end)
end

--- Set up the project of `buf` where it has never been, if the reader wants
--- it: until then clangd calls its headers missing. Asked once in a session.
---@param buf integer
local function configure(buf)
  local path = vim.fs.normalize(vim.api.nvim_buf_get_name(buf))
  local c, meson, exists = require("noethervim.language.c"), require("noethervim.language.meson"), require("noethervim.project").exists
  local cmake = c.cmake_root(path)
  local root = cmake or meson.root(path)
  if not root or tried[root] or vim.fn.executable(cmake and "cmake" or "meson") ~= 1 or not M.yours(root) then return end
  tried[root] = true
  local function ended(err)
    setting_up[root] = nil
    if err then vim.notify(require("noethervim.util").shown(err), vim.log.levels.WARN, { title = "C/C++" }) end
  end
  if cmake then
    local dir, command = c.build_dir(root)
    if exists(dir, "CMakeCache.txt") then return end
    setting_up[root] = true
    M.ask(root, "CMake", table.concat(command, " "), function()
      setting_up[root] = true
      c.executables(path, function(_, _, err) ended(err) end)
    end)
  elseif not select(2, meson.build_dir(root)) then
    setting_up[root] = true
    M.ask(root, "Meson", "meson setup build", function()
      setting_up[root] = true
      meson.setup(root, ended)
    end)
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
  if require("noethervim.run").config().configure ~= false then
    vim.api.nvim_create_autocmd("FileType", {
      group = group,
      pattern = { "c", "cpp" },
      desc = "noethervim: set up a CMake or Meson project that was never built",
      callback = function(ev)
        vim.schedule(function()
          -- A file somebody looks at, and not a picker's preview.
          if #vim.api.nvim_list_uis() > 0 and vim.api.nvim_buf_is_valid(ev.buf) and vim.bo[ev.buf].buftype == "" and vim.bo[ev.buf].buflisted
            and vim.api.nvim_buf_get_name(ev.buf) ~= "" and #vim.fn.win_findbuf(ev.buf) > 0 then configure(ev.buf) end
        end)
      end,
    })
  end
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
