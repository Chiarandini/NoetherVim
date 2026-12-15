local kind_icons = {
	Method = "m",
	nvim_lsp = "λ",
	Constructor = "",
	Field = "",
	Interface = "",
	Module = "",
	Property = "",
	Unit = "",
	Constant = "",
	Value = "",
	Enum = "",
	Keyword = "",
	Snippet = "",
	Color = "",
	-- Snippet = "󰌢",
	Reference = "",
	EnumMember = "",
	Struct = "", -- 
	Event = "",
	Operator = "",
	Text = "",
	TypeParameter = "",
	Function = "", -- 󰡱
	Variable = "󰀫",
	File = "",
	Folder = "",
	Class = "󰋜",
}
local M = {
	kind_icons = kind_icons,
	-- NOTE: These are duplicated here so that I don't double name variable in the future
	method        = "m",
	nvim_lsp      = "λ",
	constructor   = "",
	field         = "",
	interface     = "",
	module        = "",
	property      = "",
	unit          = "",
	constant      = "",
	value         = "",
	enum          = "",
	keyword       = "",
	snippet       = "",
	-- Snippet    = "󰌢",
	reference     = "",
	enumMember    = "",
	struct        = "", -- 
	event         = "",
	operator      = "",
	text          = "",
	typeParameter = "",
	Function      = "", -- 󰡱
	variable      = "󰀫",
	file          = "",
	folder        = "",
	class         = "󰋜",

	-- whichkey
	toggle_on   = "",
	toggle_off  = "",
	setting     = "",
	options_on  = "",
	options_off = "",
	search      = "󰍉",
	search_file = "󰷊",
	grep        = "󱎸",
	git         = "",
	find        = "󰠮",
	config      = "",
	documents   = "󰈙",
	diagnostics = "",
	vim         = "",
	lazy        = "󰒲",
	wiki        = "󰖬",
	session     = "󱅰",
	debug       = "",
	color       = "",
	wrench      = "",
	toc         = "󰉸",

	-- DAP signcolumn glyphs (consumed by bundles/tools/debug.lua)
	dap_breakpoint           = "●",
	dap_breakpoint_condition = "󰋗",
	dap_breakpoint_rejected  = "󰅙",
	dap_log_point            = "◉",
	dap_stopped              = "󰜴",

	-- special symbols
	plus   = "",
	window = "",
	tab = "󰓩",
	fish = '󰈺', -- using for harpoon

	-- <leader> + action
	action    = "",
	box       = "󰘷",
	format    = "󰉼",
	undo      = "",
	replace   = "",
	spotify   = "",
	zenMode   = "",

	-- telescope
	table_of_content = '󰉸',
	latex            = '',
	mason            = '󰣪',

	-- diagnostic icons
	error    = "",
    warning  = "",
    info     = "",
    loup     = "",
    question = "",
    timeout  = "󱡥",
	flag     = '⚑',
	bulb     = '',
	x        = '✘',
	triangle = '▲',
	landplot = '󱪳',


    question_shard = "", -- from Noice
	clock = '󰥔',
	refactor = '',
	run = '',
	table = '󰓫',
	power_plug = '󰚥',
	bars = '',

	-- for the line count on a closed fold (autocmds.lua). Plain Unicode
	-- rather than a Nerd Font glyph, which draws wider than its one cell.
	downleftarrow = '↙',

	-- for the snippet jump indicator
	arrowleft = '',
	arrowright = '',

	-- for showing a file is unsaved
	pencil = '',

	-- for the statusline's filetype-profile marker; `pencil` above is its
	-- writing counterpart. U+F121 (nf-fa-code).
	code = '',

	-- for showing a file is readonly
	lock = '',

	-- checkmark
	checkmark = '',

	map = "󰇧"
}

return M
