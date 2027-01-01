--- Java: Maven, Gradle, or one file through the source launcher.

local project = require("noethervim.project")
local esc = vim.fn.shellescape

---@class noethervim.language.java: noethervim.Language
local M = { name = "Java", fts = { "java" } }

local GRADLE = { "build.gradle", "build.gradle.kts" }
local BUILD = { "pom.xml", GRADLE[1], GRADLE[2] }

M.errors = [[[ERROR] %f:[%l\,%c] %m,%f:%l: error: %m,%*\sat %.%#(%f:%l)]]

M.error_says = 'Exception in thread "[^"]+" ([^\n]+)'

M.install = { text = "A JDK", link = "https://adoptium.net/installation/" }

--- The module the file is in; its wrapper may be further up.
function M.root(path) return (project.up(path, BUILD)) end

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

M.top = M.workspace

--- The Maven build that `root` is one module of: the directory above whose
--- pom.xml lists modules, and the module's path from there.
---@param root string
---@return string? top, string? module
local function reactor(root)
  local top = M.workspace(root)
  if not top or top == root or not (project.read(top .. "/pom.xml") or ""):find("<module>", 1, true) then return nil end
  return top, vim.fs.relpath(top, root)
end

--- The modules of the build at `top`, this deep: a module may list its own.
---@param top string
---@param found? string[]
---@return string[] dirs
local function modules(top, found)
  found = found or {}
  for name in (project.read(top .. "/pom.xml") or ""):gmatch("<module>%s*([^<%s]+)%s*</module>") do
    local dir = vim.fs.normalize(top .. "/" .. name)
    if project.exists(dir, "pom.xml") and not vim.tbl_contains(found, dir) then
      found[#found + 1] = dir
      modules(dir, found)
    end
  end
  return found
end

--- The running language servers, by client id. Kept by the java bundle.
---@type table<integer, { started: integer, ready: boolean }>
M.servers = {}

--- Testing and debugging both go through the language server.
function M.ready(kind, ctx)
  if vim.fn.executable("java") ~= 1 then return "There is no JDK on PATH: " .. M.install.link end
  if kind == "test" and not M.root(ctx.path) then
    return "Java tests need a Maven or Gradle project."
  end
  local client = vim.lsp.get_clients({ name = "jdtls", bufnr = vim.fn.bufnr(ctx.path) })[1]
  if not client then
    return ("%s Java needs its language server, which is not running yet. Try again in a moment, or run "
      .. "`:checkhealth noethervim`."):format(kind == "test" and "Testing" or "Debugging"), nil, vim.fn.executable("jdtls") == 1
  end
  -- Two minutes: a server that never says it is done is not waited for.
  local server = M.servers[client.id]
  if server and not server.ready and vim.uv.now() - server.started < 120000 then
    return "The Java language server is still starting. Try again in a moment.", nil, true
  end
  if kind == "debug" then
    local jars = vim.tbl_get(client.config, "init_options", "bundles") or {}
    for _, jar in ipairs(jars) do
      if jar:find("com.microsoft.java.debug.plugin", 1, true) then return nil end
    end
    return "The Java debugger is being installed (`:Mason` shows progress). Try again in a moment.", nil, true
  end
end

local function has_main(text) return text:find("void%s+main%s*%(") ~= nil end

--- The class a file declares, as Java names it.
function M.class_of(path, text)
  local package = ("\n" .. text):match("\n%s*package%s+([%w_.]+)%s*;")
  return (package and package .. "." or "") .. vim.fn.fnamemodify(path, ":t:r")
end

--- A build tool: the project's wrapper, else the one installed.
---@return string? cmd, string? error
local function tool(path, wrapper, bin, link)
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
local function mains(root)
  local found = {}
  for name, kind in vim.fs.dir(root .. "/src/main/java", { depth = 20 }) do
    if kind == "file" and name:find("%.java$") then
      local path = root .. "/src/main/java/" .. name
      local text = project.read(path) or ""
      if has_main(text) then found[#found + 1] = M.class_of(path, text) end
    end
  end
  table.sort(found)
  return found
end

local function maven(ctx, root, class, done)
  -- Spring Boot finds the class itself; its arguments are that program's.
  local takes = class
  if class == "spring-boot" then
    local found = mains(root)
    takes = #found == 1 and found[1] or class
  end
  local given = ctx.given(takes)
  local mvn, err = tool(root, "mvnw", "mvn", "https://maven.apache.org/install.html")
  if not mvn then return done({ error = err }) end
  local top, module = reactor(root)
  if top and module and class ~= "spring-boot" then
    -- A module by itself does not find the ones it needs unless they were
    -- installed, and `exec:java` with them runs in each. So Maven compiles
    -- and says where everything is, and Java starts from the build's top.
    return done({ cmd = ("%s -q -pl %s -am compile dependency:build-classpath -Dmdep.outputFile=target/classpath && java -cp %s %s%s")
      :format(mvn, esc(module), ('"%s/target/classes:$(cat %s)"'):format(module, esc(module .. "/target/classpath")), class,
        given ~= "" and " " .. given or ""), cwd = top, takes = takes })
  end
  if class == "spring-boot" then
    return done({ cmd = mvn .. " -q spring-boot:run"
      .. (given ~= "" and " -Dspring-boot.run.arguments=" .. esc(given) or ""), cwd = root, takes = takes })
  end
  done({ cmd = mvn .. " -q compile exec:java -Dexec.mainClass=" .. class
    .. (given ~= "" and " -Dexec.args=" .. esc(given) or ""), cwd = root, takes = takes })
end

--- Gradle's name for the module at `root`: `:app`, or "" for the top one.
local function gradle_path(root)
  local top = project.up(root, { "settings.gradle", "settings.gradle.kts" })
  local rel = top and vim.fs.relpath(top, root) or "."
  return rel == "." and "" or ":" .. rel:gsub("/", ":")
end

local function gradle(ctx, root, class, done)
  local cmd, err = tool(root, "gradlew", "gradle", "https://gradle.org/install/")
  if not cmd then return done({ error = err }) end
  local path = gradle_path(root)
  local text = project.read(root .. "/build.gradle.kts") or project.read(root .. "/build.gradle") or ""
  -- The class it names, or the only one there is.
  local found = not class and mains(root) or {}
  local takes = class or vim.iter(found):find(function(name) return text:find('["\']' .. vim.pesc(name) .. '["\']') ~= nil end)
    or #found == 1 and found[1] or nil
  local given = ctx.given(takes)
  -- --console=plain: the progress bar would draw over the program's output.
  cmd = cmd .. " -q --console=plain " .. path .. ":"
  if class then
    -- Gradle runs the one class its build file names. Any other is compiled
    -- by it and started directly.
    if not text:find('"' .. vim.pesc(class) .. '"') and not text:find("'" .. vim.pesc(class) .. "'") then
      return done({ cmd = ("%sclasses && java -cp build/classes/java/main:build/resources/main %s%s"):format(cmd, class,
          given ~= "" and " " .. given or ""), cwd = root, takes = takes,
        note = "This is not the main class in Gradle's build file, so it runs without the project's libraries." })
    end
  end
  local task = text:find("org.springframework.boot", 1, true) and "bootRun"
    or (text:find("%f[%w]application%f[%W]") and "run")
  if not task then
    return done({ error = "Running this module needs Gradle's `application` plugin: "
      .. "https://docs.gradle.org/current/userguide/application_plugin.html" })
  end
  done({ cmd = cmd .. task .. (given ~= "" and " --args=" .. esc(given) or ""), cwd = root, takes = takes })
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
  return not pom:find("spring-boot-maven-plugin", 1, true) and reactor(root) or root
end

function M.file(ctx, done)
  local text = ctx.text()
  local root = M.root(ctx.path)
  -- The source launcher honours the file's own `package`, which `java -cp`
  -- after javac does not.
  if not root then
    return done({ cmd = "java " .. esc(ctx.path) .. (ctx.args ~= "" and " " .. ctx.args or ""), takes = ctx.itself })
  end
  -- Maven and Gradle would say so in words of their own.
  if vim.fn.executable("java") ~= 1 and not (vim.env.JAVA_HOME and vim.uv.fs_stat(vim.env.JAVA_HOME)) then
    return done({ error = "There is no JDK on PATH: " .. M.install.link })
  end
  local class, pom = M.class_of(ctx.path, text), project.exists(root, "pom.xml")
  if ctx.path:find("/src/test/", 1, true) then
    local cmd, err
    if pom then
      cmd, err = tool(root, "mvnw", "mvn", "https://maven.apache.org/install.html")
      local top, module = reactor(root)
      if cmd and top and module then
        return done({ cwd = top, cmd = ("%s -q -pl %s -am test -Dtest=%s -Dsurefire.failIfNoSpecifiedTests=false")
          :format(cmd, esc(module), class) })
      end
      cmd = cmd and cmd .. " -q test -Dtest=" .. class
    else
      cmd, err = tool(root, "gradlew", "gradle", "https://gradle.org/install/")
      cmd = cmd and ("%s --console=plain %s:test --tests %s"):format(cmd, gradle_path(root), class)
    end
    return done(cmd and { cmd = cmd, cwd = root } or { error = err })
  end
  if not has_main(text) then
    return done({ error = "This class has no main method. `<Leader>rp` runs the project." })
  end
  return (pom and maven or gradle)(ctx, root, class, done)
end

function M.project(ctx, done)
  local root = M.root(ctx.path)
  if not root then return done({ error = "No Java project here (looked for pom.xml and build.gradle)." }) end
  if not project.exists(root, "pom.xml") then return gradle(ctx, M.gradle_program(root), nil, done) end
  local pom = project.read(root .. "/pom.xml") or ""
  if pom:find("spring-boot-maven-plugin", 1, true) then return maven(ctx, root, "spring-boot", done) end
  local named = pom:match("<mainClass>%s*([%w_.$]+)%s*</mainClass>")
    or pom:match("<exec.mainClass>%s*([%w_.$]+)%s*</exec.mainClass>")
  if named then return maven(ctx, root, named, done) end
  local text = ctx.text()
  if has_main(text) and not ctx.path:find("/src/test/", 1, true) then
    return maven(ctx, root, M.class_of(ctx.path, text), done)
  end
  local items = {}
  local function add(dir)
    for _, class in ipairs(mains(dir)) do
      maven(ctx, dir, class, function(plan) items[#items + 1] = { label = class, plan = plan } end)
    end
  end
  add(root)
  -- A library: what the other modules can run.
  local top = reactor(root)
  if #items == 0 then vim.iter(modules(top or root)):each(add) end
  if #items == 0 then
    return done({ error = ("No class in src/main/java of this %s has a main method."):format(top and "build" or "module") })
  end
  if #items == 1 then return done(items[1].plan) end
  done({ choose = { prompt = "Run which class?", items = items } })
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

function M.toolchain()
  local java = require("noethervim.language").version({ M.exe(), "-version" })
  if not java then
    return { id = "toolchain", state = "missing", text = "There is no JDK", absent = true, link = M.install.link }
  end
  local version = java:match('"([^"]+)"') or java
  local major = M.major(java)
  -- What the language server runs on, whatever the project is written for.
  if major and major < M.JDK then
    return { id = "toolchain", state = "missing", text = ("Java %s. The language server needs Java %d or newer"):format(version, M.JDK), link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = "Java " .. version }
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

function M.place(path)
  local root = M.root(path)
  if not root then
    return { id = "project", state = "note", outside = true, text = "no project: this file runs by itself, without tests or libraries", link = M.start().link }
  end
  local maven = project.exists(root, "pom.xml")
  local _, err = tool(root, maven and "mvnw" or "gradlew", maven and "mvn" or "gradle",
    maven and "https://maven.apache.org/install.html" or "https://gradle.org/install/")
  if err then return { id = "project", state = "missing", text = err, link = err:match("https://%S+"), cwd = root } end
  local top = M.workspace(path) --[[@as string]]
  local unread = M.unread(top)
  if unread then
    return { id = "project", state = "missing", cwd = top, text = ("%s (%s): jdtls could not read the build. %s"):format(
      vim.fs.basename(root), maven and "Maven" or "Gradle", unread) }
  end
  --- Its name for itself: Maven's, or for the top of a Gradle build the one in the settings.
  local function name(dir)
    local pom = (project.read(dir .. "/pom.xml") or ""):gsub("<parent>.-</parent>", ""):gsub("<dependencies>.-</dependencies>", "")
    local settings = project.read(dir .. "/settings.gradle.kts") or project.read(dir .. "/settings.gradle") or ""
    return pom:match("<artifactId>%s*([^<%s]+)") or settings:match("rootProject%.name%s*=%s*[\"']([^\"']+)") or vim.fs.basename(dir)
  end
  local whole = top ~= root and (reactor(root) or not maven) and name(top) or nil
  return { id = "project", state = "ok", cwd = top,
    text = ("%s (%s)"):format(project.described(name(root), whole, "build"), maven and "Maven" or "Gradle") }
end

function M.test_file(ctx)
  local path, n = ctx.path:gsub("/src/main/java/", "/src/test/java/")
  if n == 0 then return nil end
  local class = vim.fs.basename(ctx.path):gsub("%.java$", "")
  local package = ("\n" .. ctx.text()):match("\n%s*package%s+([%w_.]+)%s*;")
  local lines = package and { ("package %s;"):format(package), "" } or {}
  return { path = (path:gsub("%.java$", "Test.java")), lines = vim.list_extend(lines, {
    "import static org.junit.jupiter.api.Assertions.assertEquals;", "", "import org.junit.jupiter.api.Test;", "",
    ("class %sTest {"):format(class), "  @Test", "  void works() {", "    assertEquals(2, 1 + 1);", "  }", "}" }) }
end

function M.code_file(ctx)
  local path, n = ctx.path:gsub("/src/test/java/", "/src/main/java/")
  if n == 0 then return nil end
  for _, ending in ipairs({ "Tests?%.java$", "IT%.java$" }) do
    local code = path:gsub(ending, ".java")
    if code ~= path and vim.uv.fs_stat(code) then return code end
  end
  return false
end

function M.library(path)
  local maven = project.exists(M.root(path) --[[@as string]], "pom.xml")
  return { does = "Find a library", link = "https://central.sonatype.com",
    what = ("central.sonatype.com   (then add it to %s, and run :JdtUpdateConfig)"):format(maven and "pom.xml" or "the build file") }
end

function M.start()
  if vim.fn.executable("gradle") ~= 1 and vim.fn.executable("mvn") == 1 then
    return { new = "mvn archetype:generate -DgroupId=com.example -DartifactId=hello "
      .. "-DarchetypeArtifactId=maven-archetype-quickstart -DarchetypeVersion=1.5 -DinteractiveMode=false && cd hello",
      open = "src/main/java/com/example/App.java",
      link = "https://maven.apache.org/guides/getting-started/maven-in-five-minutes.html",
      says = "how to make one: Maven in five minutes" }
  end
  return { new = vim.fn.executable("gradle") == 1
      and "mkdir hello && cd hello && gradle init --type java-application --package com.example --use-defaults" or nil,
    open = "app/src/main/java/com/example/App.java", link = "https://docs.gradle.org/current/userguide/build_init_plugin.html",
    says = "how to make one: gradle init" }
end

M.commands = { { ":JdtCompile", "compile, and list the errors" }, { ":JdtUpdateConfig", "read the build file again" },
  { ":JdtJshell", "a shell with the project's classes" } }

M.learn = { { "Learn Java", "https://dev.java/learn/" },
  { "Getting started with Maven", "https://maven.apache.org/guides/getting-started/" } }

return M
