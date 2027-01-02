-- A language NoetherVim has no bundle for: how to run, test and debug Zig.
--
-- The name of the file is the filetype (`:set filetype?`). Copy it for
-- another language, and keep what you need: only `name` and `install` have to
-- be there. For a language NoetherVim has, write only what you change.
-- Experimental: the fields may still change.
--
-- The language server, the formatter and the highlighting are plugins' work.
-- For Zig, put this in lua/plugins/zig.lua:
--
--   return {
--     { "neovim/nvim-lspconfig", opts = { servers = { "zls" }, ensure_installed = { "zls" } } },
--     { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "zig" } } },
--     { "stevearc/conform.nvim", opts = { formatters_by_ft = { zig = { "zigfmt" } } } },
--   }
--
-- See https://github.com/Chiarandini/NoetherVim/blob/main/docs/languages/your-own.md

---@type noethervim.LanguageFile
return {
  name = "Zig",
  install = { exe = "zig", version = "zig version", link = "https://ziglang.org/learn/getting-started/" },

  -- The file at the top of a project, and the command that makes one.
  root = { "build.zig" },
  start = "zig init",

  -- <Leader>rf. `{program}` is a place in the cache. nil: what `project` runs.
  file = function(ctx)
    if ctx.root then return nil end
    return { build = "zig build-exe {file} -femit-bin={program}" }
  end,

  -- <Leader>rp. `build` and `program` are for <F5>. The program has the name
  -- build.zig gives it, and a library has no program.
  project = function(ctx)
    local text = table.concat(vim.fn.readfile(ctx.root .. "/build.zig"), "\n")
    local name = text:match('addExecutable%(.-%.name = "([^"]+)"')
    if not name then return { cmd = "zig build", note = "Built only: build.zig makes no program." } end
    return { cmd = "zig build run -- {args}", build = "zig build", program = "zig-out/bin/" .. name }
  end,

  -- <Leader>ta.
  tests = function(ctx)
    return ctx.root and "zig build test" or "zig test {file}"
  end,

  -- The lines of a failed run that name a place, for :cc and ]q.
  errors = "%f:%l:%c: %trror: %m,%f:%l:%c: 0x%*[0-9a-f] in %m",

  -- <F5>, for a language compiled to native programs.
  debugger = "codelldb",

  learn = {
    { "Ziglings, small exercises", "https://ziglings.org/" },
    { "The language reference", "https://ziglang.org/documentation/master/" },
  },
}
