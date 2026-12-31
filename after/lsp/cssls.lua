if require("noethervim.config").lsp_off("cssls") then return {} end

return {
	-- No definitions from the CSS server, so `gd` stays Neovim's own search.
	on_init = function(client)
		client.server_capabilities.definitionProvider = false
	end,
}
