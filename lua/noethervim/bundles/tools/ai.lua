---@bundle ai
---@desc chat and inline edits against an LLM
---@about CodeCompanion, defaulting to Anthropic and also supporting OpenAI,
---       Gemini and Ollama. Keys are read from lua/secrets.lua first, then
---       from the matching environment variable.
---@requires exe=curl label="curl" why="all provider requests go through it"
---          install="preinstalled on macOS and most Linux distributions"
---@requires env=ANTHROPIC_API_KEY label="A provider API key"
---          why="CodeCompanion cannot talk to a model without one"
---          install="Anthropic by default; OPENAI_API_KEY, GEMINI_API_KEY and Ollama also work"
---          optional=true
-- NoetherVim bundle: AI (CodeCompanion)
-- Enable with: { import = "noethervim.bundles.tools.ai" }
--
-- Provides CodeCompanion.nvim for AI-assisted coding. Supports multiple
-- providers: Anthropic (default), OpenAI, Gemini, Ollama, and more.
--
-- API key resolution order:
--   1. lua/secrets.lua: return { anthropic = { api_key = "..." } }
--   2. Environment variable ($ANTHROPIC_API_KEY, $OPENAI_API_KEY, etc.)
--
-- To switch provider, override in lua/plugins/:
--   { "olimorris/codecompanion.nvim", opts = {
--       adapter = "openai",   -- or "gemini", "ollama", "copilot", etc.
--   } }
--
-- Key bindings:
--   <leader>ai  -- open a chat

-- The adapters that need a key, with the environment variable each reads.
local KEYS = {
	anthropic = "ANTHROPIC_API_KEY",
	openai    = "OPENAI_API_KEY",
	gemini    = "GEMINI_API_KEY",
	deepseek  = "DEEPSEEK_API_KEY",
	mistral   = "MISTRAL_API_KEY",
	xai       = "XAI_API_KEY",
}

local COMMANDS = { "CodeCompanion", "CodeCompanionChat", "CodeCompanionActions" }

return {
	{
		"olimorris/codecompanion.nvim",
		-- Releases: the main branch renames options without notice.
		version = "*",
		specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("codecompanion.nvim", {
			{ "<leader>ai", "<cmd>CodeCompanionChat<cr>", desc = "[ai] chat" },
		}) } },
		cmd = COMMANDS,
		-- `adapter` is this bundle's own: what chat, inline and :CodeCompanionCmd
		-- use where `interactions` does not say.
		opts = { adapter = "anthropic" },
		config = function(_, opts)
			local default = opts.adapter
			opts.adapter = nil
			-- `strategies` is CodeCompanion's old name for `interactions`, and
			-- replaces the whole table when both are there.
			opts.interactions = vim.tbl_deep_extend("force", opts.interactions or {}, opts.strategies or {})
			opts.strategies = nil
			for _, name in ipairs({ "chat", "inline", "cmd" }) do
				opts.interactions[name] = opts.interactions[name] or {}
				opts.interactions[name].adapter = opts.interactions[name].adapter or default
			end
			opts.adapters = opts.adapters or {}
			opts.adapters.http = opts.adapters.http or {}

			-- A key from lua/secrets.lua goes to the adapter here; one in the
			-- environment, the adapter reads by itself.
			local ok, secrets = pcall(require, "secrets")
			local function key_of(name)
				return ok and type(secrets) == "table" and (secrets[name] or {}).api_key or nil
			end
			for name in pairs(KEYS) do
				if key_of(name) and not opts.adapters.http[name] then
					opts.adapters.http[name] = function()
						return require("codecompanion.adapters").extend(name, { env = { api_key = key_of(name) } })
					end
				end
			end

			local chat = opts.interactions.chat.adapter
			local name = type(chat) == "table" and chat.name or chat
			local env = KEYS[name]
			if env and not opts.adapters.http[name] and not os.getenv(env) then
				-- Without a key CodeCompanion is not set up and defines no
				-- commands; these say what is missing instead.
				local msg = ("AI bundle: set %s or add %s to lua/secrets.lua, then restart Neovim"):format(env, name)
				for _, cmd in ipairs(COMMANDS) do
					vim.api.nvim_create_user_command(cmd, function()
						vim.notify(msg, vim.log.levels.WARN)
					end, { nargs = "*", range = true, bang = true })
				end
				return
			end
			require("codecompanion").setup(opts)
		end,
	},
}
