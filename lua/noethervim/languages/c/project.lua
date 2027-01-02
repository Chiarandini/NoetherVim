--- What NoetherVim knows of C and C++ projects: what builds one, and how a
--- file by itself is compiled.

local project = require("noethervim.project")
local cmake, meson = require("noethervim.languages.c.cmake"), require("noethervim.languages.c.meson")
local esc = vim.fn.shellescape

local M = {}

local function mtime(path)
  local stat = path and vim.uv.fs_stat(path)
  return stat and stat.mtime.sec + stat.mtime.nsec / 1e9 or 0
end

-- ── Make ─────────────────────────────────────────────────────────────

local MAKE = { "GNUmakefile", "Makefile", "makefile" }

---@param ctx noethervim.RunContext
---@param takes string
local function args(ctx, takes)
  local given = ctx.given(takes)
  return given ~= "" and " " .. given or ""
end

--- The program a Makefile built. It does not say where, so: the compiled
--- program in the project that was written last.
---@param root string
---@return string? program, string? err
function M.newest_program(root)
  local newest, at
  for name, kind in vim.fs.dir(root, { depth = 3, skip = function(dir) return not dir:find("^%.") and dir ~= "node_modules" end }) do
    local path = root .. "/" .. name
    if kind == "file" and vim.fn.executable(path) == 1 and (not at or mtime(path) > at) then
      local fd = io.open(path, "rb")
      local magic = fd and fd:read(4) or ""
      if fd then fd:close() end
      -- ELF, and Mach-O in its two forms. Scripts are executable as well.
      if magic == "\127ELF" or magic == "\207\250\237\254" or magic == "\202\254\186\190" then
        newest, at = path, mtime(path)
      end
    end
  end
  if newest then return newest end
  return nil, "`make` built no program below " .. vim.fn.fnamemodify(root, ":~") .. "."
end

---@type noethervim.BuildSystem
M.make = { name = "Make", exe = "make", link = "https://www.gnu.org/software/make/" }

function M.make.root(path) return (project.up(path, MAKE)) end

function M.make.project(ctx)
  local root, name = assert(project.up(ctx.path, MAKE))
  local text = "\n" .. (project.read(root .. "/" .. name) or "")
  -- The file is a program with a target of its own name: a test, a tool.
  local own = vim.fs.basename(ctx.path):gsub("%.[^.]+$", "")
  if ctx.text():find("%f[%w]main%s*%(") and text:find("\n" .. vim.pesc(own) .. "%s*:[^=]") and own ~= "main" then
    local build, program = "make " .. esc(own), root .. "/" .. own
    return { cmd = build .. " && " .. esc("./" .. own) .. args(ctx, own), cwd = root, build = build, program = program, takes = own }
  end
  if text:find("\nrun%s*:[^=]") or text:find("\nrun%s*:$") then
    local given = ctx.given("make run")
    return { cmd = "make && make run" .. (given ~= "" and " ARGS=" .. esc(given) or ""), cwd = root, takes = "make run",
      build = "make", program = function() return M.newest_program(root) end }
  else
    return { cmd = "make", cwd = root, takes = false, build = "make", program = function() return M.newest_program(root) end,
      note = "Built only: add a `run:` target to the Makefile to run the program." }
  end
end

--- The target that runs the tests, when the Makefile has one.
function M.make.tests(ctx)
  local root, name = assert(project.up(ctx.path, MAKE))
  local text = "\n" .. (project.read(root .. "/" .. name) or "") .. "\n"
  for _, target in ipairs({ "test", "check" }) do
    if text:find("\n" .. target .. "%s*::?[^=]") then
      return { cmd = "make " .. target, cwd = root, says = "make " .. target }
    end
  end
  return nil
end

-- ── Whichever it is ──────────────────────────────────────────────────

--- What builds a C or C++ project.
---@class noethervim.BuildSystem
---@field name string
---@field exe string
---@field link string  where to get it
---@field MISSING? string  what to say when it is not installed
---@field root fun(path: string): string?  the project's top directory
---@field title? fun(root: string): string
---@field build_dir? fun(root: string): string, boolean, string[]  where it is built, whether that is set up, and the command that does it
---@field setup? fun(root: string, done: fun(err?: string))
---@field project fun(ctx: noethervim.RunContext): noethervim.RunPlan
---@field tests fun(ctx: noethervim.RunContext): noethervim.RunPlan?

--- What builds the project `path` is in, and its top directory. Of several
--- the first counts: a Makefile beside the others usually starts them.
---@param path string
---@return noethervim.BuildSystem? system, string? root
function M.system(path)
  for _, system in ipairs({ cmake, meson, M.make }) do
    local root = system.root(path)
    if root then return system, root end
  end
end

--- The project `path` is in.
---@param path string
---@return string?
function M.root(path)
  local system, root = M.system(path)
  if system and system ~= M.make then return root end
  return (project.up(path, { MAKE[1], MAKE[2], MAKE[3], "compile_commands.json", "compile_flags.txt" }))
end

-- ── One file ─────────────────────────────────────────────────────────

--- The sources beside `path` it needs: for each `#include "x.h"`, the x.c
--- next to it, and what that one needs in turn. A file with a main() of its
--- own is another program, and is left out.
---@param path string
---@return string[]
local function partners(path)
  local found, seen, queue = {}, { [path] = true }, { path }
  while #queue > 0 do
    local from = table.remove(queue)
    local dir = vim.fs.dirname(from)
    for header in (project.read(from) or ""):gmatch('#%s*include%s*"([^"]+)%.[hH][px+]*"') do
      for _, ext in ipairs({ ".c", ".cpp", ".cc", ".cxx" }) do
        local source = vim.fs.normalize(dir .. "/" .. header .. ext)
        if not seen[source] and project.exists(source) then
          seen[source] = true
          if not (project.read(source) or ""):find("%f[%w]main%s*%(") then
            found[#found + 1] = source
            queue[#queue + 1] = source
          end
        end
      end
    end
  end
  return found
end

--- The compile command for a file outside any project, and the program it
--- makes. The debugger builds with it too.
---@param path string
---@param ft string
---@return string cmd, string program, string cwd, string[] others  the sources compiled along with it
function M.compile(path, ft)
  local program = require("noethervim.run.plan").scratch(path)
  local cpp = ft == "cpp"
  -- The standard clangd assumes when nothing tells it, so that the editor
  -- and the compiler agree about the file.
  local flags = cpp and "-std=c++17 -g -Wall" or "-g -Wall"
  local cwd = vim.fs.dirname(path)
  local given = project.up(path, { "compile_flags.txt" })
  if given then
    cwd = given
    flags = "-g"
    for line in ((project.read(given .. "/compile_flags.txt") or "") .. "\n"):gmatch("(.-)\r?\n") do
      if vim.trim(line) ~= "" then flags = flags .. " " .. esc(vim.trim(line)) end
    end
  end
  local compiler = cpp and (vim.env.CXX or "c++") or (vim.env.CC or "cc")
  -- Only C on Linux needs -lm named, and naming it costs nothing elsewhere.
  local others = partners(path)
  local sources = table.concat(vim.tbl_map(esc, { path, unpack(others) }), " ")
  return ("%s %s %s -o %s%s"):format(compiler, flags, sources, esc(program), cpp and "" or " -lm"), program, cwd, others
end

return M
