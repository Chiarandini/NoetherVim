--- neotest-java, with two things done before its tests run: JUnit's runner
--- fetched, without which it stops with a traceback, and the code compiled.
--- It asks the language server to compile and does not wait, so a test could
--- pass on the code of a moment ago, or on code that does not compile.

local M = {}

local function say(text)
  vim.notify(text, vim.log.levels.WARN, { title = "Tests" })
end

--- Compile what changed, and answer whether the module of `path` has no
--- errors. From one of neotest's tasks.
---@param path string
---@return boolean
local function compiled(path)
  local nio, java = require("nio"), require("noethervim.language.java")
  local workspace = java.workspace(path)
  local client ---@type vim.lsp.Client?
  for _, c in ipairs(vim.lsp.get_clients({ name = "jdtls" })) do
    if c.config.root_dir == workspace then client = c end
  end
  if not client then return true end -- the plugin starts one, or says why not
  -- After `mvn clean` the server still thinks that it is up to date: only
  -- being asked for everything makes the classes come back.
  local root = java.root(path)
  local all = false
  if root then
    local out = root .. (vim.uv.fs_stat(root .. "/pom.xml") and "/target/test-classes" or "/bin/test")
    local class = path:match("/src/test/java/(.+)%.java$")
    all = class and vim.uv.fs_stat(out .. "/" .. class .. ".class") == nil
      or #vim.fs.find(function(name) return name:find("%.class$") ~= nil end, { path = out, type = "file" }) == 0
  end
  local built = nio.control.future()
  ---@diagnostic disable-next-line: param-type-mismatch  the server's own method
  client:request("java/buildWorkspace", all, function(_, status) built.set(status or 1) end)
  local WITH_ERROR = 2
  if built.wait() ~= WITH_ERROR then return true end

  -- The errors themselves come as diagnostics, for files that are not open
  -- too. Another module's are not this one's business.
  nio.sleep(200)
  nio.scheduler()
  local module, items = (java.root(path) or path) .. "/", {}
  for _, d in ipairs(vim.diagnostic.get(nil, { severity = vim.diagnostic.severity.ERROR })) do
    if d.source == "Java" and vim.startswith(vim.api.nvim_buf_get_name(d.bufnr), module) then items[#items + 1] = d end
  end
  if #items == 0 then return true end
  vim.fn.setqflist({}, " ", { title = "Compiling for the tests", items = vim.diagnostic.toqflist(items) })
  vim.cmd("botright copen | wincmd p")
  say("No tests ran: the code does not compile. Its errors are in the list below; ]q goes to the next.")
  return false
end

---@return table adapter
function M.adapter()
  local adapter = require("neotest-java")({})
  local asking ---@type table?

  --- The runner is there, or is now: asked for once, also when neotest
  --- wants it for several files at the same time.
  local function runner()
    local nio = require("nio")
    nio.scheduler()
    local config = adapter.config
    local jar = config.junit_jar:to_string()
    local dir = vim.fs.dirname(jar)
    if vim.uv.fs_stat(jar) or #vim.fn.glob(dir .. "/junit-platform-console-standalone-*.jar", true, true) > 0 then
      return true
    end
    if asking then return asking.wait() end
    asking = nio.control.future()
    vim.ui.select({ "Download it", "Not now" }, {
      prompt = "Java tests run through JUnit's console runner, a one-time download (about 3 MB)",
    }, function(choice)
      if choice ~= "Download it" then return asking.set(false) end
      -- The plugin's own setup: its address, its checksum, its messages.
      local select = vim.ui.select
      ---@diagnostic disable-next-line: duplicate-set-field
      vim.ui.select = function(items, _, answer) answer(items[1]) end
      local ok, err = pcall(adapter.install)
      vim.ui.select = select
      if not ok then say("The download failed: " .. tostring(err)) end
      asking.set(vim.uv.fs_stat(jar) ~= nil)
    end)
    local answer = asking.wait()
    asking = nil
    return answer
  end

  -- By the project the file is in. The plugin asks which project the working
  -- directory is in, and from a directory above it finds no test at all.
  adapter.is_test_file = function(path)
    if not vim.endswith(path, ".java") then return false end
    local root = require("noethervim.language.java").root(path)
    local rel = root and vim.fs.relpath(root, path)
    if not rel or ("/" .. rel):find("/main/", 1, true) then return false end
    local class = vim.fs.basename(path):gsub("%.java$", "")
    return vim.iter(adapter.config.test_classname_patterns):any(function(pattern) return class:match(pattern) ~= nil end)
  end

  return require("noethervim.language.tests").before(adapter, function(args)
    return runner() and compiled(args.tree:data().path)
  end)
end

return M
