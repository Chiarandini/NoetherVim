vim.bo.tabstop=4
vim.bo.shiftwidth=4
vim.bo.expandtab=true
vim.bo.textwidth=79
vim.bo.autoindent=true

-- Neovim's own ftplugin/python.vim, which runs after this, asks has("python3")
-- to choose an 'omnifunc' that the language server then replaces. The answer
-- starts every Python on PATH in turn and waits, a second or more in the first
-- Python file. "No" is the answer for that one script: after/ftplugin/python.lua
-- takes it back, and a plugin that needs the provider still finds it. With
-- `g:python3_host_prog` set there is nothing to search for.
if vim.g.loaded_python3_provider == nil and not vim.g.python3_host_prog then
	vim.g.loaded_python3_provider = 0
	vim.g.noethervim_python3_unasked = true
end
