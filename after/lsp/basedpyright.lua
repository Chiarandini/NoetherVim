if require("noethervim.config").lsp_off("basedpyright") then return {} end

return {
	-- The project's own interpreter from the start, so that an environment
	-- outside `.venv`, the one name the server looks for, is found too. One
	-- that appears later is told to it by the python bundle.
	before_init = function(_, config)
		if not config.root_dir then return end
		local python = require("noethervim.languages.python.project").find(config.root_dir)
		if not python.env then return end
		config.settings = config.settings or {}
		config.settings.python = vim.tbl_extend("keep", config.settings.python or {}, { pythonPath = python.exe })
	end,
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
