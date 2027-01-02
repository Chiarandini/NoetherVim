---@type noethervim.LanguageFile
return {
  name = "Lua",
  install = { exe = "lua", link = "https://www.lua.org/download.html" },
  file = function(ctx) return vim.fn.shellescape(ctx.tool("lua")) .. " {file}" end,
}
