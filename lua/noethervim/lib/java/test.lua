--- neotest-java, with two things done before its tests run: JUnit's runner
--- fetched, without which it stops with a traceback, and the code compiled.
--- It asks the language server to compile and does not wait, so a test could
--- pass on the code of a moment ago, or on code that does not compile.

local M = {}

local function say(text)
  vim.notify(require("noethervim.util").shown(text), vim.log.levels.WARN, { title = "Tests" })
end

--- The language server of the project `path` is in.
---@param path string
---@return vim.lsp.Client?
local function server(path)
  local workspace = require("noethervim.languages.java.project").workspace(path)
  for _, client in ipairs(vim.lsp.get_clients({ name = "jdtls" })) do
    if client.config.root_dir == workspace then return client end
  end
end

--- Compile what changed, and answer whether the module of `path` has no
--- errors. From one of neotest's tasks.
---@param path string
---@param roots string[]  the modules whose tests run
---@return boolean
local function compiled(path, roots)
  local nio, java = require("nio"), require("noethervim.languages.java.project")
  local client = server(path)
  if not client then return true end -- the plugin starts one, or says why not
  -- After `mvn clean` the server still thinks that it is up to date: only
  -- being asked for everything makes the classes come back.
  local all = false
  for _, root in ipairs(roots) do
    local out = root .. (vim.uv.fs_stat(root .. "/pom.xml") and "/target/test-classes" or "/bin/test")
    local class = path:match("/src/test/java/(.+)%.java$")
    all = all or class and vim.uv.fs_stat(out .. "/" .. class .. ".class") == nil
      or #vim.fs.find(function(name) return name:find("%.class$") ~= nil end, { path = out, type = "file" }) == 0
  end
  local built = nio.control.future()
  ---@diagnostic disable-next-line: param-type-mismatch  the server's own method
  client:request("java/buildWorkspace", all, function(_, status) built.set(status or 1) end)
  local WITH_ERROR = 2
  if built.wait() ~= WITH_ERROR then return true end

  -- The errors themselves come as diagnostics, for files that are not open
  -- too. Another module's are not this one's business; the build's own are: a
  -- build the server could not read has no classes to run.
  nio.sleep(200)
  nio.scheduler()
  local module, items = (java.root(path) or path) .. "/", {}
  local build = java.workspace(path)
  for _, d in ipairs(vim.diagnostic.get(nil, { severity = vim.diagnostic.severity.ERROR })) do
    local file = vim.fs.normalize(vim.api.nvim_buf_get_name(d.bufnr))
    if d.source == "Java" and (vim.startswith(file, module) or file == build or vim.fs.dirname(file) == build) then
      items[#items + 1] = d
    end
  end
  if #items == 0 then return true end
  vim.fn.setqflist({}, " ", { title = "Compiling for the tests", items = vim.diagnostic.toqflist(items) })
  vim.cmd("botright copen | wincmd p")
  say("Build failed, no tests ran. Press `]q` / `[q` to navigate errors.")
  return false
end

--- The modules the tests of `tree` are in.
---@param tree table neotest's
---@return string[] roots
local function modules(tree)
  local java, roots = require("noethervim.languages.java.project"), {}
  for _, position in tree:iter() do
    if position.type == "file" then
      local root = java.root(position.path)
      if root and not vim.tbl_contains(roots, root) then roots[#roots + 1] = root end
    end
  end
  return roots
end

--- All the tests of a build with modules: those of each module in turn, as
--- one run. The plugin takes the directory it is given for one module, and
--- the language server knows none at the top.
---@param adapter table
local function by_module(adapter)
  local build_spec, results = adapter.build_spec, adapter.results
  adapter.build_spec = function(args)
    local position = args.tree:data()
    local roots = position.type == "dir" and modules(args.tree) or {}
    if #roots == 0 or (#roots == 1 and not args.tree:get_key(roots[1])) or vim.deep_equal(roots, { position.path }) then
      return build_spec(args)
    end
    local parts, commands = {}, {}
    for _, root in ipairs(roots) do
      local tree = args.tree:get_key(root)
      local spec = tree and build_spec(vim.tbl_extend("force", args, { tree = tree, strategy = "integrated" }))
      if spec then
        parts[#parts + 1] = { spec = spec, tree = tree }
        commands[#commands + 1] = ("(cd %s && %s)"):format(vim.fn.shellescape(spec.cwd),
          table.concat(vim.tbl_map(vim.fn.shellescape, spec.command), " "))
      end
    end
    return { command = { "sh", "-c", table.concat(commands, "; ") }, cwd = position.path, context = { modules = parts } }
  end
  adapter.results = function(spec, result, tree)
    if not (spec.context and spec.context.modules) then return results(spec, result, tree) end
    local all = {}
    for _, part in ipairs(spec.context.modules) do
      all = vim.tbl_extend("force", all, results(part.spec, result, part.tree))
    end
    return all
  end
end

---@return table adapter
function M.adapter()
  -- The plugin asks the first server it finds, for every project: with two
  -- open, the tests of the second never ended.
  local stock = require("neotest-java.core.spec_builder.compiler").client_provider
  local function provider(dir) return server(vim.fs.normalize(dir:to_string())) or stock(dir) end
  local adapter = require("neotest-java")({}, { client_provider = provider,
    lsp_compiler = require("neotest-java.core.spec_builder.compiler.lsp_compiler")({ client_provider = provider }) })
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
    local root = require("noethervim.languages.java.project").root(path)
    local rel = root and vim.fs.relpath(root, path)
    if not rel or ("/" .. rel):find("/main/", 1, true) then return false end
    local class = vim.fs.basename(path):gsub("%.java$", "")
    return vim.iter(adapter.config.test_classname_patterns):any(function(pattern) return class:match(pattern) ~= nil end)
  end

  -- The whole build, as `<Leader>ta` runs it. The plugin answers with the
  -- module, and neotest then keeps one list of the whole and one of each
  -- module, with the results in only one of them.
  --
  -- And only where Java is built. The plugin takes any repository for its
  -- own, and neotest then asks no other adapter: the tests of a Python
  -- repository without a pyproject.toml were not found.
  local root, java = adapter.root, require("noethervim.languages.java.project")
  adapter.root = function(dir)
    local found = root(dir)
    if not found or not (java.root(dir) or java.below(found)) then return nil end
    return java.workspace(dir) or found
  end

  by_module(adapter)
  return require("noethervim.lib.shared.tests").before(adapter, function(args)
    return runner() and compiled(args.tree:data().path, modules(args.tree))
  end)
end

return M
