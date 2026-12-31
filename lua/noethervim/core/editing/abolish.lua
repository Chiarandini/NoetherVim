-- NoetherVim plugin: Abolish
-- Smart find-and-replace with case preservation.
--
-- Pinned to the Chiarandini/vim-abolish fork, which adds an -expr={fn}
-- option (and corresponding g:abolish_default_expr) so Abolish-defined
-- abbreviations can be gated by a predicate at expansion time. NoetherVim
-- uses this to restrict typo correction to comments / @spell regions in
-- code buffers while keeping unconditional expansion in writing buffers.
--
-- The fork is upstream-compatible: with neither -expr= nor
-- g:abolish_default_expr set, behaviour is identical to tpope/vim-abolish.
-- Upstream PR: tpope/vim-abolish#126; once it is merged, the fork can go.
--
-- The commit is written in full because a short one resolves only where the
-- fork's branch was fetched. It applies under any owner: a spec of yours for
-- "tpope/vim-abolish" gets this commit too, unless it says `commit = false`.
--
-- Abolish provides:
--
--   :Subvert/{pattern}/{replacement}/g
--     Like :s but preserves the case shape of each match.
--     Example:  :Subvert/facilit{y,ies}/building{}/g
--       → facility  → building
--       → Facility  → Building
--       → FACILITY  → BUILDING
--
--   :Abolish {typo} {correction}
--     Auto-correct typos in insert mode (like :iabbrev but smarter).
--     Handles all case variants automatically:
--       :Abolish teh the   →  corrects teh, Teh, TEH
--
--    A particularly powerful feature is the ability to stack cases:
--       :Abolish neeed{ed} need{}
--         → neeed → need, neeeded → needed
--       :Abolish {,sub}lienear {}linear
--         → lienear → linear, sublienear → sublinear
--       :Abolish {conditi,approximati}no{,s} {}on{}
--         → conditino → condition, approximatinos → approximations
--       :Abolish {,un}nec{ce,ces,e}sar{y,ily} {}nec{es}sar{}
--         → one line catches necesary, unneccesary, necessarilly, …
--
--     Combined with automatic case handling, a single :Abolish line
--     can correct dozens of misspelling and case combinations at once.
--     Add your own in lua/plugins/ -- see templates/plugins/example.lua.
--
--   Context gating (NoetherVim default):
--     In code buffers, :Abolish expansions only fire when the cursor sits
--     inside a comment or @spell-captured region. Use [oA / ]oA to force
--     unconditional expansion in the current buffer. To opt a specific
--     :Abolish line out of gating, pass -expr= explicitly:
--       :Abolish -expr= teh the    " always expands
--
--   Coercion operators (cr<key>):
--     crs  →  snake_case
--     crm  →  MixedCase (PascalCase)
--     crc  →  camelCase
--     cru  →  UPPER_CASE
--     cr-  →  dash-case
--     cr.  →  dot.case
--     cr<space> → space case
--
-- Override via: { "vim-abolish", opts = { ... } }

return {
  "Chiarandini/vim-abolish",
  commit = "e79c5b2f5041bf458849af8cfd2968681bcb55bf",
  event = "VeryLazy",
  -- So `:Abolish` works before VeryLazy too: an ftplugin of yours can run
  -- `Abolish -buffer ...` for the session's first buffer.
  cmd = { "Abolish", "Subvert" },
  specs = { { "NoetherVim", optional = true, opts = require("noethervim.keymaps.rows").contribute("vim-abolish", vim.list_extend({
    { "cr", "<Plug>(abolish-coerce-word)", desc = "coerce the word's case (crs, crc, cru, ...)" },
  -- Corrections fire in writing buffers and in comments and @spell regions
  -- of code. [oA lets them fire anywhere in this buffer; ]oA gates them again.
  }, require("noethervim.toggles").rows("oA",
    function() vim.b.noethervim_abolish_force = true end,
    function() vim.b.noethervim_abolish_force = nil end,
    "abolish auto-correct in code")), {
    g = { abolish_default_expr = "NoetherAbolishSpell", abolish_no_mappings = 1 },
    -- The gate every :Abolish line is registered with; it has to exist
    -- whatever replaces this spec's config.
    startup = {
      ["abolish.spell-gate"] = function()
        vim.cmd([[
          function! NoetherAbolishSpell(typo, correction) abort
            return luaeval('require("noethervim.lib.abolish.ctx").in_spell_region()')
                  \ ? a:correction : a:typo
          endfunction
        ]])
      end,
    },
  }) } },
}
