-- NoetherVim plugin: conform.nvim (formatting)

return {
	-- ── conform.nvim: formatter stack ────────────────────────────────────
	-- Replaces none-ls.nvim + mason-null-ls.nvim + prettier.nvim.
	-- <Leader>ff calls conform, which falls back to the language server.
	{
		"stevearc/conform.nvim",
		event = { "BufWritePre" },
		cmd   = { "ConformInfo" },
		opts_extend = { "mason_install" },
		-- Everywhere, not only where a server is attached: many files have a
		-- formatter and no server. Still in the `lsp` set, which switches it off.
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("conform.nvim", {
			{ "<Leader>ff", function()
				local conform = require("conform")
				local tried = conform.format({ lsp_format = "fallback", bufnr = 0, quiet = false })
				-- conform speaks when a formatter it was given is missing, and says
				-- nothing when it was given none.
				if not tried and #conform.list_formatters_for_buffer(0) == 0 then
					vim.notify(("No formatter for %s: none is configured, and no language server here formats.")
						:format(vim.bo.filetype ~= "" and vim.bo.filetype or "this buffer"), vim.log.levels.WARN)
				end
			end, mode = { "n", "x" }, set = "lsp", silent = true, desc = "format buffer" },
		}) } },
		opts  = {
			formatters_by_ft = {
				lua             = { "stylua" },
				bib             = { "bibclean" },
				javascript      = { "prettierd" },
				javascriptreact = { "prettierd" },
				typescript      = { "prettierd" },
				typescriptreact = { "prettierd" },
				css             = { "prettierd" },
				html            = { "prettierd" },
				json            = { "prettierd" },
				yaml            = { "prettierd" },
				markdown        = { "prettierd" },
				sh              = { "shfmt" },
			},
			-- No format_on_save -- use <Leader>ff for explicit formatting.

			-- Mason packages backing the claims above. The rule is that
			-- whoever claims a filetype installs its formatter: core claims
			-- the ones every install meets regardless of language (Lua for the
			-- config itself, shell scripts, and the JSON / YAML / Markdown
			-- that prettierd covers), and a language bundle claims its own.
			-- `bib` is the one claim core makes without installing, because a
			-- .bib file is not something a user without LaTeX opens; the latex
			-- bundle adds `bibclean` to this list.
			--
			-- A list, not a second `config`: lazy keeps only the last config
			-- function it sees, so a bundle defining one would silently drop
			-- this whole block. Bundles append with
			-- `opts = function(_, opts) ... end`, the same way they extend
			-- `ensure_installed`.
			mason_install = { "stylua", "prettierd", "shfmt" },
		},
		config = function(_, opts)
			local tools = opts.mason_install or {}
			opts.mason_install = nil   -- conform would reject the unknown key
			-- A bundle whose formatter depends on the project gives the list it
			-- has otherwise, and a function beside it. The list stays one, which
			-- you can add to or replace; then yours is used as it is.
			for ft, rule in pairs(opts.by_project or {}) do
				if vim.deep_equal(opts.formatters_by_ft[ft], rule.list) then opts.formatters_by_ft[ft] = rule.pick end
			end
			opts.by_project = nil
			require("conform").setup(opts)
			require("noethervim.util.mason_install").ensure(tools)
		end,
	},
}
