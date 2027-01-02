--- Java: Maven, Gradle, or one file through the source launcher.

local project = require("noethervim.project")
local jvm = require("noethervim.languages.java.project")
local esc = vim.fn.shellescape

---@type noethervim.LanguageFile
local M = { name = "Java", root = { "pom.xml", "build.gradle", "build.gradle.kts" }, top = jvm.workspace }

M.errors = [[[ERROR] %f:[%l\,%c] %m,%f:%l: error: %m,%*\sat %.%#(%f:%l)]]

M.error_says = 'Exception in thread "[^"]+" ([^\n]+)'

M.install = { text = "A JDK", link = "https://adoptium.net/installation/" }

--- Testing and debugging both go through the language server.
function M.ready(kind, ctx)
  if vim.fn.executable("java") ~= 1 then return "There is no JDK on PATH: " .. M.install.link end
  if kind == "test" and not ctx.root then
    return "Java tests need a Maven or Gradle project."
  end
  local client = vim.lsp.get_clients({ name = "jdtls", bufnr = vim.fn.bufnr(ctx.path) })[1]
  if not client and vim.fn.executable("jdtls") ~= 1 and not require("noethervim.util.mason_install").installing("jdtls") then
    return ("%s Java needs its language server, jdtls, which is not installed: `:MasonInstall jdtls`"):format(
      kind == "test" and "Testing" or "Debugging")
  end
  if not client then
    return ("%s Java needs its language server, which is not running yet. Try again in a moment, or run "
      .. "`:checkhealth noethervim`."):format(kind == "test" and "Testing" or "Debugging"), nil, vim.fn.executable("jdtls") == 1
  end
  -- Two minutes: a server that never says it is done is not waited for.
  local server = jvm.servers[client.id]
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

--- It does not come through nvim-lspconfig, so the card cannot see that it is
--- not there.
function M.server()
  if vim.fn.executable("jdtls") == 1 then return nil end
  local soon = require("noethervim.util.mason_install").installing("jdtls")
  return { id = "server", state = soon and "waiting" or "missing",
    text = soon and "jdtls is being installed (:Mason)" or "jdtls is not installed (:Mason)" }
end

local function maven(ctx, root, class)
  -- Spring Boot finds the class itself; its arguments are that program's.
  local takes = class
  if class == "spring-boot" then
    local found = jvm.mains(root)
    takes = #found == 1 and found[1] or class
  end
  local given = ctx.given(takes)
  local mvn, err = jvm.tool(root, "mvnw", "mvn", "https://maven.apache.org/install.html")
  if not mvn then return { error = err } end
  local top, module = jvm.reactor(root)
  if top and module and class ~= "spring-boot" then
    -- A module by itself does not find the ones it needs unless they were
    -- installed, and `exec:java` with them runs in each. So Maven compiles
    -- and says where everything is, and Java starts from the build's top.
    return { cmd = ("%s -q -pl %s -am compile dependency:build-classpath -Dmdep.outputFile=target/classpath && java -cp %s %s%s")
      :format(mvn, esc(module), ('"%s/target/classes:$(cat %s)"'):format(module, esc(module .. "/target/classpath")), class,
        given ~= "" and " " .. given or ""), cwd = top, takes = takes }
  end
  if class == "spring-boot" then
    return { cmd = mvn .. " -q spring-boot:run"
      .. (given ~= "" and " -Dspring-boot.run.arguments=" .. esc(given) or ""), cwd = root, takes = takes }
  end
  return { cmd = mvn .. " -q compile exec:java -Dexec.mainClass=" .. class
    .. (given ~= "" and " -Dexec.args=" .. esc(given) or ""), cwd = root, takes = takes }
end

--- Gradle's name for the module at `root`: `:app`, or "" for the top one.
local function gradle_path(root)
  local top = project.up(root, { "settings.gradle", "settings.gradle.kts" })
  local rel = top and vim.fs.relpath(top, root) or "."
  return rel == "." and "" or ":" .. rel:gsub("/", ":")
end

local function gradle(ctx, root, class)
  local cmd, err = jvm.tool(root, "gradlew", "gradle", "https://gradle.org/install/")
  if not cmd then return { error = err } end
  local path = gradle_path(root)
  local text = project.read(root .. "/build.gradle.kts") or project.read(root .. "/build.gradle") or ""
  -- The class it names, or the only one there is.
  local found = not class and jvm.mains(root) or {}
  local takes = class or vim.iter(found):find(function(name) ---@cast name string
      return text:find('["\']' .. vim.pesc(name) .. '["\']') ~= nil end)
    or #found == 1 and found[1] or nil
  local given = ctx.given(takes)
  -- --console=plain: the progress bar would draw over the program's output.
  cmd = cmd .. " -q --console=plain " .. path .. ":"
  if class then
    -- Gradle runs the one class its build file names. Any other is compiled
    -- by it and started directly.
    if not text:find('"' .. vim.pesc(class) .. '"') and not text:find("'" .. vim.pesc(class) .. "'") then
      return { cmd = ("%sclasses && java -cp build/classes/java/main:build/resources/main %s%s"):format(cmd, class,
          given ~= "" and " " .. given or ""), cwd = root, takes = takes,
        note = "This is not the main class in Gradle's build file, so it runs without the project's libraries." }
    end
  end
  local task = text:find("org.springframework.boot", 1, true) and "bootRun"
    or (text:find("%f[%w]application%f[%W]") and "run")
  if not task then
    return { error = "Running this module needs Gradle's `application` plugin: "
      .. "https://docs.gradle.org/current/userguide/application_plugin.html" }
  end
  return { cmd = cmd .. task .. (given ~= "" and " --args=" .. esc(given) or ""), cwd = root, takes = takes }
end

function M.file(ctx)
  local text = ctx.text()
  local root = ctx.root
  -- The source launcher honours the file's own `package`, which `java -cp`
  -- after javac does not.
  if not root then
    return { cmd = "java " .. esc(ctx.path) .. (ctx.args ~= "" and " " .. ctx.args or ""), takes = ctx.itself }
  end
  -- Maven and Gradle would say so in words of their own.
  if vim.fn.executable("java") ~= 1 and not (vim.env.JAVA_HOME and vim.uv.fs_stat(vim.env.JAVA_HOME)) then
    return { error = "There is no JDK on PATH: " .. M.install.link }
  end
  local class, pom = jvm.class_of(ctx.path, text), project.exists(root, "pom.xml")
  if ctx.path:find("/src/test/", 1, true) then
    local cmd, err
    if pom then
      cmd, err = jvm.tool(root, "mvnw", "mvn", "https://maven.apache.org/install.html")
      local top, module = jvm.reactor(root)
      if cmd and top and module then
        return { cwd = top, cmd = ("%s -q -pl %s -am test -Dtest=%s -Dsurefire.failIfNoSpecifiedTests=false")
          :format(cmd, esc(module), class), takes = false }
      end
      cmd = cmd and cmd .. " -q test -Dtest=" .. class
    else
      cmd, err = jvm.tool(root, "gradlew", "gradle", "https://gradle.org/install/")
      cmd = cmd and ("%s --console=plain %s:test --tests %s"):format(cmd, gradle_path(root), class)
    end
    return cmd and { cmd = cmd, cwd = root, takes = false } or { error = err }
  end
  if not jvm.has_main(text) then
    return { error = "This class has no main method. `<Leader>rp` runs the project." }
  end
  return (pom and maven or gradle)(ctx, root, class)
end

function M.project(ctx)
  local root = ctx.root
  if not root then return { error = "No Java project here (looked for pom.xml and build.gradle)." } end
  if not project.exists(root, "pom.xml") then return gradle(ctx, jvm.gradle_program(root), nil) end
  local pom = project.read(root .. "/pom.xml") or ""
  if pom:find("spring-boot-maven-plugin", 1, true) then return maven(ctx, root, "spring-boot") end
  local named = pom:match("<mainClass>%s*([%w_.$]+)%s*</mainClass>")
    or pom:match("<exec.mainClass>%s*([%w_.$]+)%s*</exec.mainClass>")
  if named then return maven(ctx, root, named) end
  local text = ctx.text()
  if jvm.has_main(text) and not ctx.path:find("/src/test/", 1, true) then
    return maven(ctx, root, jvm.class_of(ctx.path, text))
  end
  local items = {}
  local function add(dir)
    for _, class in ipairs(jvm.mains(dir)) do
      items[#items + 1] = { label = class, plan = maven(ctx, dir, class) }
    end
  end
  add(root)
  -- A library: what the other modules can run.
  local top = jvm.reactor(root)
  if #items == 0 then vim.iter(jvm.modules(top or root)):each(add) end
  if #items == 0 then
    return { error = ("No class in src/main/java of this %s has a main method."):format(top and "build" or "module") }
  end
  if #items == 1 then return items[1].plan end
  return { choose = { prompt = "Run which class?", items = items } }
end

function M.toolchain()
  local java = require("noethervim.language").version({ jvm.exe(), "-version" })
  if not java then
    return { id = "toolchain", state = "missing", text = "There is no JDK", absent = true, link = M.install.link }
  end
  local version = java:match('"([^"]+)"') or java
  local major = jvm.major(java)
  -- What the language server runs on, whatever the project is written for.
  if major and major < jvm.JDK then
    return { id = "toolchain", state = "missing", text = ("Java %s. The language server needs Java %d or newer"):format(version, jvm.JDK), link = M.install.link }
  end
  return { id = "toolchain", state = "ok", text = "Java " .. version }
end

function M.place(path, root)
  if not root then
    return { id = "project", state = "note", outside = true, text = "no project: this file runs by itself, without tests or libraries", link = M.start().link }
  end
  local maven = project.exists(root, "pom.xml")
  local _, err = jvm.tool(root, maven and "mvnw" or "gradlew", maven and "mvn" or "gradle",
    maven and "https://maven.apache.org/install.html" or "https://gradle.org/install/")
  if err then return { id = "project", state = "missing", text = err, link = err:match("https://%S+"), cwd = root } end
  local top = jvm.workspace(path) --[[@as string]]
  local unread = jvm.unread(top)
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
  local whole = top ~= root and (jvm.reactor(root) or not maven) and name(top) or nil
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
  local maven = project.exists(jvm.root(path) --[[@as string]], "pom.xml")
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
