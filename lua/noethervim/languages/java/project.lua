--- What NoetherVim knows of Java projects: Maven's and Gradle's modules, the
--- classes with a main method, which Java. The language server, the tests and
--- the debugger ask here as running does.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

local M = {}

local GRADLE = { "build.gradle", "build.gradle.kts" }
local BUILD = { "pom.xml", GRADLE[1], GRADLE[2] }

--- The module the file is in; its wrapper may be further up.
function M.root(path) return (project.up(path, BUILD)) end

--- Whether there is a build in `dir` or a little below it, as in a
--- repository of several.
---@param dir string
---@return boolean
function M.below(dir)
  local hidden = function(name) return not (name:find("^%.") or name:find("/%.") or name:find("node_modules", 1, true)) end
  for name, kind in vim.fs.dir(dir, { depth = 3, skip = hidden }) do
    if kind == "file" and vim.tbl_contains(BUILD, vim.fs.basename(name)) then return true end
  end
  return false
end

--- The whole build the file is in, of which M.root is one module: what the
--- language server opens.
---@return string?
function M.workspace(path)
  if path == "" then return nil end
  path = vim.fs.abspath(path)
  local top = project.climb(path, { "settings.gradle", "settings.gradle.kts" })()
  if top then return top end
  local root = M.root(path)
  -- A parent pom sits right above its modules.
  while root and project.exists(root, "pom.xml") do
    local above = vim.fs.dirname(root)
    if above == root or not project.exists(above, "pom.xml") then break end
    root = above
  end
  return root or (project.up(path, { ".git" }))
end

--- The Maven build that `root` is one module of: the directory above whose
--- pom.xml lists modules, and the module's path from there.
---@param root string
---@return string? top, string? module
function M.reactor(root)
  local top = M.workspace(root)
  if not top or top == root or not (project.read(top .. "/pom.xml") or ""):find("<module>", 1, true) then return nil end
  return top, vim.fs.relpath(top, root)
end

--- The modules of the build at `top`, this deep: a module may list its own.
---@param top string
---@param found? string[]
---@return string[] dirs
function M.modules(top, found)
  found = found or {}
  for name in (project.read(top .. "/pom.xml") or ""):gmatch("<module>%s*([^<%s]+)%s*</module>") do
    local dir = vim.fs.normalize(top .. "/" .. name)
    if project.exists(dir, "pom.xml") and not vim.tbl_contains(found, dir) then
      found[#found + 1] = dir
      M.modules(dir, found)
    end
  end
  return found
end

--- The running language servers, by client id. Kept by the java bundle.
---@type table<integer, { started: integer, ready: boolean }>
M.servers = {}

function M.has_main(text) return text:find("void%s+main%s*%(") ~= nil end

--- The class a file declares, as Java names it.
function M.class_of(path, text)
  local package = ("\n" .. text):match("\n%s*package%s+([%w_.]+)%s*;")
  return (package and package .. "." or "") .. vim.fn.fnamemodify(path, ":t:r")
end

--- A build tool: the project's wrapper, else the one installed.
---@return string? cmd, string? error
function M.tool(path, wrapper, bin, link)
  local dir = project.up(path, { wrapper })
  if dir then
    local file = dir .. "/" .. wrapper
    return (vim.fn.executable(file) == 1 and "" or "sh ") .. esc(file)
  end
  if vim.fn.executable(bin) == 1 then return bin end
  return nil, ("This project needs `%s`, which is not installed, and has no %s: %s")
    :format(bin, wrapper, link)
end

--- Every class with a main method in the module at `root`.
function M.mains(root)
  local found = {}
  for name, kind in vim.fs.dir(root .. "/src/main/java", { depth = 20 }) do
    if kind == "file" and name:find("%.java$") then
      local path = root .. "/src/main/java/" .. name
      local text = project.read(path) or ""
      if M.has_main(text) then found[#found + 1] = M.class_of(path, text) end
    end
  end
  table.sort(found)
  return found
end

local function applies(root)
  local text = project.read(root .. "/build.gradle.kts") or project.read(root .. "/build.gradle") or ""
  return text:find("org.springframework.boot", 1, true) ~= nil or text:find("%f[%w]application%f[%W]") ~= nil
end

--- The Gradle module whose program to run from the one at `root`: itself, or
--- for a library the only module of the build that has one.
---@param root string
---@return string
function M.gradle_program(root)
  if applies(root) then return root end
  local top = project.up(root, { "settings.gradle", "settings.gradle.kts" })
  if not top then return root end
  local settings = project.read(top .. "/settings.gradle.kts") or project.read(top .. "/settings.gradle") or ""
  local found = {}
  for line in settings:gmatch("include[%s%(]+([^\n%)]+)") do
    for name in line:gmatch("[\"']([^\"']+)[\"']") do
      local dir = top .. "/" .. name:gsub("^:", ""):gsub(":", "/")
      if applies(dir) then found[#found + 1] = dir end
    end
  end
  return #found == 1 and found[1] or root
end

--- The directory a program of the project runs in, as <Leader>rf runs it.
---@param path string
---@return string?
function M.cwd(path)
  local root = M.root(path)
  if not root then return nil end
  local pom = project.read(root .. "/pom.xml")
  if not pom then return M.gradle_program(root) end
  return not pom:find("spring-boot-maven-plugin", 1, true) and M.reactor(root) or root
end

--- What jdtls needs: 1.63 bundles an Eclipse JDT compiled for Java 25, while
--- its launcher still only checks for 21. On 21 it starts and never comes up.
M.JDK = 25

--- The Java that jdtls's launcher picks.
---@return string
function M.exe()
  return vim.env.JAVA_HOME and vim.fs.joinpath(vim.env.JAVA_HOME, "bin", "java") or "java"
end

--- The major version in what `java -version` prints, which for Java 8 is
--- "1.8.0_x".
---@param out string
---@return integer?
function M.major(out)
  return tonumber(out:match('"1%.(%d+)') or out:match('"(%d+)') or out:match("^%a+ 1%.(%d+)") or out:match("^%a+ (%d+)"))
end

--- Why the language server could not read the build at `top`, in its words:
--- it then knows no project, and nothing that goes through it works.
---@param top string
---@return string?
function M.unread(top)
  local why
  for _, d in ipairs(vim.diagnostic.get(nil, { severity = vim.diagnostic.severity.ERROR })) do
    -- Said of the directory, and not of a file in it.
    if d.source == "Java" and vim.fs.normalize(vim.api.nvim_buf_get_name(d.bufnr)):gsub("/$", "") == top then
      local line = d.message:match("[^\n]+")
      if line:find("^Can't use Java") then return (line:gsub(" to import.*$", "")) end
      why = why or line
    end
  end
  return why
end

return M
