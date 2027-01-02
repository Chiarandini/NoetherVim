-- Editing a language NoetherVim has no bundle for: Zig's server and formatter.
--
-- How to run, test and debug it is lua/languages/zig.lua, a template as well.
-- For another language, `:NoetherVim language` begins this file for you.

return {
  -- The language server. `:help lspconfig-all` describes them. Mason installs
  -- what is in `ensure_installed`; leave that out for one you install yourself.
  { "neovim/nvim-lspconfig", opts = { servers = { "zls" }, ensure_installed = { "zls" } } },

  -- The highlighting.
  { "nvim-treesitter/nvim-treesitter", opts = { ensure_installed = { "zig" } } },

  -- The formatter. `:help conform-formatters` lists them.
  { "stevearc/conform.nvim", opts = { formatters_by_ft = { zig = { "zigfmt" } } } },
}
