local function mine(mode, lhs) vim.keymap.set(mode, lhs, "<Nop>", { desc = "MINE" }) end

mine("n", "j")
mine("n", "<leader>s")
mine("n", "]h")
mine("n", "<CR>")
mine({ "n", "x", "o" }, "]i")
mine("x", "<Tab>")
mine("x", "af")
-- For the keymap picker (KEYS-*).
mine("n", "ZS")
vim.schedule(function() vim.keymap.set("n", "ZA", function() end, { desc = "MINE" }) end)
vim.keymap.set("n", "<leader>zr", vim.lsp.buf.rename, { desc = "MINE" })
mine("n", "<leader>zo")
mine("n", "<leader>tt")
mine("n", "<leader>d")
-- Guarded, so that a key which does not exist yet fails one check only.
pcall(vim.keymap.del, "n", "<C-w>u")
vim.g.sentinel_end = true
