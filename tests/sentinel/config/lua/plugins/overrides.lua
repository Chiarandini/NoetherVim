vim.g.sentinel_spec = true

return {
  {
    "stevearc/oil.nvim",
    opts = { view_options = { show_hidden = true } },
    keys = {
      { "<C-w><C-o>", false },
      { "ZW", "<cmd>Oil<cr>", desc = "MINE" },
      { "<leader>zo", "<cmd>Oil<cr>", desc = "lazy" },
    },
  },
  { "neovim/nvim-lspconfig", opts = { diagnostic = { virtual_text = { prefix = "MINE" } } } },
}
