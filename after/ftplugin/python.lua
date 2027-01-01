-- The other half of ftplugin/python.lua: whether there is a Python provider is
-- an open question again.
if vim.g.noethervim_python3_unasked then
	vim.g.noethervim_python3_unasked = nil
	vim.g.loaded_python3_provider = nil
end
