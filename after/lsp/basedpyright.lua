if require("noethervim.config").lsp_off("basedpyright") then return {} end

return {
	settings = {
		-- `basedpyright`, not pyright's `python`: nvim-lspconfig fills the
		-- first, and the server then ignores `python.analysis` altogether.
		basedpyright = {
			analysis = {
				-- The server's own default, "recommended", reports every value
				-- whose type it cannot infer, which in unannotated code is most
				-- of them. A project's [tool.basedpyright] or
				-- pyrightconfig.json replaces this entirely.
				typeCheckingMode = "standard",
			},
		},
	},
}
