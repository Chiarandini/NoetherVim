# Snippet management: review ledger

This file is the review history of [`snippets.md`](snippets.md), moved out of the spec when the reviews closed (R5-U8). Section numbers (§) refer to the spec.

## Review ledger

Every review finding lands here: **fixed**, **rejected** (with the reason), **superseded** (made moot by another fix) or **deferred**. Reviewers are given this ledger and asked not to resubmit what it holds.

**Stopping rule:** a round that produces no verified factual error and no contradiction that would make two implementers build different things ends the reviews. The owner raised the cap from three to six rounds after round 3.

### Spikes (2026-12-15, before round 1)
S1, S2, S10 and S11 were verified. They exposed G12, moved the Tab wrapper to `matches`, and showed that §15.7 needs no change.

### Round 0: the first adversarial review (2026-12-15), all fixed

| Area | Fixes |
|---|---|
| **Claims** | loaders bypass `ls.add_snippets`; event timing; blink's cache (`show_condition`, `hidden`); `condition` not stored; menu order; explicit priorities; lazy events; `ls.setup()`; Neovim's Tab mapping; proxies parsing |
| **Contradictions** | protection at startup; `ft` and `all`; the gate; minimality; converter; JSON copies; NoetherVim-tex and `active()`; P4 |
| **Made explicit** | 12 decisions |
| **Restored** | 7 behaviours |
| **Cut** | 6 items |

### Round 1 (2026-12-15): source truth (R1-S), implementability (R1-I), user and simplicity (R1-U), all fixed

| Topic | Findings |
|---|---|
| Duplicates and the `originals` table | R1-S1, R1-I1 |
| Keyed bookkeeping | R1-S2, R1-I5 |
| Lua `ms()` sources | R1-S3 |
| G14 | R1-S4 |
| User-root options | R1-S5, R1-I6, R1-U5 |
| Filetype order | R1-S6 |
| S10's classifier | R1-S7 |
| Lazy events | R1-S8 |
| Resolution by key form | R1-I2 |
| Minimality | R1-I3. **Superseded in v5** by the action rule (R2-U1). |
| `nil` versus `false` | R1-I4 |
| `F` | R1-I7. **Refined in v5** (R2-I7, R2-S3). |
| Converter | R1-I8 |
| Encoding | R1-I9 |
| Symlink | R1-I10 |
| Ties | R1-I11 |
| Hidden | R1-I12, R1-U6 |
| `C.set` contract | R1-I13 |
| API with buffer | R1-I14 |
| Same identity twice | R1-I15 |
| Late roots | R1-I16 |
| Hashes | R1-I18 |
| Priority order, cache, cleanup | R1-I19 |
| Which buffer | R1-U1 |
| Runtime packs | R1-U2 |
| Gate UI | R1-U3 |
| NoetherVim-tex goldens | R1-U4 |
| One copy model | R1-U7 |
| Expired notice | R1-U8 |
| Two columns | R1-U9 |
| No fallbacks | R1-U10 |
| Cuts | R1-U11 |
| Unloaded rows | R1-U12 |
| Session | R1-U13. **Superseded in v5:** session is fallback only. |
| One front door | R1-U14 |
| Rendered rows | R1-U15 |
| `may lose` | R1-U16 |
| Low priorities | R1-U17 |
| Multi-select and quickfix | R1-U18 |

**Superseded in round 1:** R1-I17 (JSON copy filetypes), by R1-U7.

### Round 2 (2026-12-15): source truth (R2-S), implementability (R2-I), user and simplicity (R2-U)

Claims about other software were checked against the source before fixing:
- `ls.cleanup()` → `loader.cleanup()` (`init.lua:1158-1167`, `loaders/init.lua:129-133`);
- `invalidate()` writes `matches` (`snippet.lua:1365-1371`);
- `get_snippet_filetypes()` is the redirected list plus `all`, from an argument-less `ft_func` (`util.lua:296-306`).

**Fixed: source truth**

| Id | Finding | Where |
|---|---|---|
| R2-S1 | Cleanup drops collections | G15, §8.4, S42 |
| R2-S2 | Two meanings of "duplicate" | §5: "repeat" |
| R2-S3 | `F` against `E`, and the window context | §5 |
| R2-S4 | Re-added objects: priority and invalidated instances | §8.2; E12; I-READD |
| R2-S5 | Tail calls | §7.2; E36; S50 |
| R2-S6 | `_expandable` check | §8.2 attach checks; §21.6 |
| R2-S7 | Lua `ms()` keys | §7.2; E38; S54 |
| R2-S8 | `luasnip` fields in copies | §12.1; S53 |
| R2-S9 | Real paths | §7.1; E37 |

**Fixed: implementability**

| Id | Finding | Where |
|---|---|---|
| R2-I1, R2-I4, R2-I8, R2-I9 | The minimality rule replaced by the action rule | §9.3 |
| R2-I2 | Keyless adds | §8.2 |
| R2-I3 | Runtime collections pending | §9.6 |
| R2-I5 | Converter across machines | §17, `migrated` |
| R2-I6 | Promotion | §9.4, §10.1, §15.3; S37 rewritten |
| R2-I7 | "Applies" with `E` | §5, §12.2; S48 |
| R2-I10 | Instance handles | §5, §9.2 |
| R2-I11 | API | §14 |
| R2-I12 | Staleness outside lazy | §12.3; S55 |
| R2-I13 | Per-file identity; name clashes | §7.2, §12.1; S56 |

**Fixed: user and simplicity**

| Id | Finding | Where |
|---|---|---|
| R2-U1 | Round trip leaking into tex | §9.3; S06 |
| R2-U2 | The model | §15.8 |
| R2-U3 | Session key cut | §9.1, §9.5, §15.4 |
| R2-U4 | State column | §5 |
| R2-U5 | Picker scope keeps today's breadth | §15.4 |
| R2-U6 | Orphaned records actionable; unlink; new-collection notice | §9.6, §12.3, §15.3; S49, S51 |
| R2-U7 | Permanent shim | §12.1 |
| R2-U8 | D10, D11; D6 withdrawn | — |
| R2-U9 | Promotion leaves curated filetypes alone | §15.3 |
| R2-U10 | L3 kept for what needs a terminal | §21.1, §21.5 |

**Rejected:** none.

### Round 3 (2026-12-15): the final round under the cap

Claims checked against the source before fixing:
- `snip.filetype or ft` (`snippet_collection/init.lua:266`);
- blink's `execute` expanding without `matches`;
- `get_snippet_filetypes` from an argument-less `ft_func`.

**Fixed: source truth**

| Id | Finding | Where |
|---|---|---|
| R3-S1 | Real paths for late roots and call-stack frames | §7.1 |
| R3-S2 | A snippet's own `filetype` field | G16, §8.2; E41 |
| R3-S3 | lazy's loader as the caller | §7.2; E42; S50 |
| R3-S4 | Runtime collections after cleanup | §8.4; E45; S42 |
| R3-S5 | Menu accepts bypassing `matches` | G17, §11.1, §15.1; E29; S57 |

**Fixed: implementability**

| Id | Finding | Where |
|---|---|---|
| R3-I1 | Broad actions erased narrower choices; round-trip claim false | §9.3 "at S"; E43; S07, S58 |
| R3-I2 | Actions on unloaded collections; "for one filetype" | §9.3 (catalog), §15.4; E44; S08, S59 |
| R3-I3 | Contexts in the API; copy identity; file mode; row keys | §14, §15.4, §9.3; S54 |
| R3-I4 | Session fallback without an algorithm | Removed with the session layer (D12) |
| R3-I5 | `migrated` per record | §17 |
| R3-I6 | What actions judge against | §9.3 |
| R3-I7 | Notices: who deduplicates | §14 |
| R3-I8 | The `replaces` contract | §12.1, §14 |

**Fixed: user and simplicity**

| Id | Finding | Where |
|---|---|---|
| R3-U1 | The model could not predict reach; Off now copies `ft` like On | §15.8 sentences 2 and 4; D7 |
| R3-U2 | Collections view per-filetype display | §15.4 |
| R3-U3 | `<A-o>` defined | §15.4 |
| R3-U4 | Session fallback cut | D12 |
| R3-U5 | D11's alternative stated fairly | — |
| R3-U6 | Upgrade-day notices | §14, §16, §17 |

**Rejected:** none.

### Round 4 (2026-12-15): the cap raised to six rounds by the owner

Claims checked against the source before fixing:
- LuaSnip decides the kind from `snip.snippetType or opts.type` (`snippet_collection/init.lua:258-259`);
- friendly-snippets 7a1c9f7 has no `luasnip` fields;
- re-registration changes keys from the as-given path to the real path (round-4 probe `rereg.lua`).

**Fixed: implementability**

| Id | Finding | Where |
|---|---|---|
| R4-I1 | Members whose states differ, and whether narrower records count | §9.3 rewritten as an algorithm: `c.ft` plus `all`; broad state at `S`'s level or broader; S61 |
| R4-I2 | "For one filetype" and `ft` inside "at `S`" | §9.3 "Records at `S`"; §15.4 `<A-f>` |
| R4-I3 | The round-trip claim | §9.3 Properties |
| R4-I4 | Remove every matching record | §9.3 step 4 |
| R4-I5 | Where the `ft` comes from when the gate is what keeps it off | §9.3 "Broad state" |
| R4-I6 | Hidden snippets | §9.3 step 7 |
| R4-I7 | Multi-select | §9.3 Properties; S60 |

**Fixed: source truth**

| Id | Finding | Where |
|---|---|---|
| R4-S1 | Kind from `snippetType` | §8.2; E46; S63 |
| R4-S2 | Stories relied on friendly autosnippets that do not exist | S10, S34 and S38 moved to `fx-vscode` |
| R4-S3 | Re-registration duplicates | §8.2 key comparison, §8.4; E47; S64 |
| R4-S4 | Per-file symlinks | §7.1; E48; S65 |
| R4-S5 | The filter overclaimed | §11.1; health check |

**Fixed: user and simplicity**

| Id | Finding | Where |
|---|---|---|
| R4-U1 | Reach is now visible in every result and in the reason column | §9.3 step 8, §15.4, §15.8 sentence 4, D7 |
| R4-U2 | Held-back autosnippets and upgrade-day changes are announced | §14; S67 |
| R4-U3 | Three-state control (D3, pending the owner's confirmation); a file-level "on" passes the gate | §9.2, §15.4, D3, §15.8 sentence 5 |
| R4-U4 | Key presses are always answered | §9.3; S66 |
| R4-U5 | The alias level was cut | §5, §7.2, §9.2 |
| R4-U7 | Runtime snippets named by `{collection, name}` | §7.2; E50; S62 |
| R4-U8 | Collections-view keys | §15.4 |

**Rejected**
- **R4-U6:** defer `tiers` (D8) as mostly redundant. Rejected because the owner explicitly agreed D8. The point is passed on to the owner.

### Round 5 (2026-12-15)

Claims checked against the source before fixing:
- `Collection_mt.__index = Collection` and `Collection:load_file` (`from_lua.lua:193-194, 285`);
- `duplicate_expandable` copying `invalidated` and `hidden`;
- `TreeWatcher:stop`'s `ipairs`;
- from_vscode's parse options.

**Fixed: implementability**

| Id | Finding | Where |
|---|---|---|
| R5-I1 | Step 4 removed records that already said `want`, so "off" could switch things on elsewhere and multi-select depended on order | §9.3 steps 4–5; S68, S69 |
| R5-I2 | Reach words | §9.3 step 8 |
| R5-I3 | Whether group members pass the gate | §9.3 "Broad state" by selector type; §9.2 step 2; S70 |
| R5-I4 | `<C-a>` semantics | §9.3, §15.4 |
| R5-I5 | Unhiding unreachable or not round-trippable | Unhiding cut (R5-U5) |
| R5-I6 | Runtime members; the `{collection, name}` record form; S62 and S38 preconditions | §5, §9.3 |
| R5-I7 | S22 against S66 | §9.3, S22 |

**Fixed: source truth**

| Id | Finding | Where |
|---|---|---|
| R5-S1 | Duplicates born invalidated still expand | §8.2 dead-or-alive rule, P8; E54; S71; §19 |
| R5-S2 | Leaked `<ft>/` watchers after `stop()` | The stop-and-re-register design replaced by the `load_file` guard (§8.4, S12); stale repeats refused by §10.3; §19 |
| R5-S3 | JSON copies' parse options and long strings | §12.1; E55; S72 |
| R5-S4 | Symlinked `<ft>/` subdirectories | §7.1 root-prefix replacement; E56; S73 |
| R5-S5 | Runtime names per filetype; luasnip-latex-snippets details | §7.2 |

**Fixed: user and simplicity**

| Id | Finding | Where |
|---|---|---|
| R5-U1 | The file-level gate bypass from R4-U3 made `<A-x>`/`<A-y>` start autosnippets | Reverted: only your entry records pass the gate; §9.2 step 2, §9.3; S70 |
| R5-U2 | D7 explained through the reason column; model sentence 6 | D7; §15.8 |
| R5-U3 | Reasons defined; `auto` renamed `held` | §5 |
| R5-U4 | Collections-view keys (`<C-a>` from off, `<CR>`, `<A-f>`) | §15.4 |
| R5-U5 | Unhiding cut, keeping today's rule | §9.3, §11.1, P8 |
| R5-U6 | `hint` only for Lua records | §7.3, §9.3 |
| R5-U7 | Stale text | Phase 2, the cap, §9.5, `:Snipdex` specified in §14, stories sorted |
| R5-U8 | The ledger to move out when reviews close | To be done when the reviews close |

**Rejected:** none.

### Round 6 (2026-12-15): the final round under the raised cap

The source was read and the round-6 probes (`/tmp/rv6-src.laWw/probes/`, `/tmp/r6impl.2wAm/`) were run before fixing:
- `lua_collections` is empty at attach;
- the upvalue chain reaches `Collection`;
- syntax errors raise from `lazy_load` and `reload_file`;
- 59 friendly bodies end in `]` and break a naive long string;
- `ls` is not in the snippet environment.

The implementability reviewer simulated S05–S08, S10, S34, S36, S38, S58, S59, S61–S63 and S68–S70 through the round-5 algorithm and found them all consistent.

**Fixed: implementability**

| Id | Finding | Where |
|---|---|---|
| R6-I1 | The `Collection` class cannot be reached at attach | Upvalue chain; a failure switches off only the guard (§8.2, §8.4, S12) |
| R6-I2 | Superseded but live instances | Refused by both wrappers; add-sequence counter (§8.2, §10.3); E58 |
| R6-I3 | §7.1's two path rules | Roots and frames use `fs_realpath`; sources and keys use root-prefix replacement |
| R6-I4 | Rows through `filetype_extend` or compound filetypes | An action is judged exactly as its row is displayed (§9.3, §15.4); E60; S74 |
| R6-I5 | Three-state keys onto `C.set` | Mapping table (§15.4); S75, S76 |
| R6-I6 | Rows for repeats; collection-row state; "off as a whole" | §15.4, §8.3 |

**Fixed: source truth**

| Id | Finding | Where |
|---|---|---|
| R6-S1 | Same as R6-I1 | — |
| R6-S2 | Broken files raise | The guard runs the load in `pcall` and records `loaded_path_ft`; `reload_file` wrapped (§8.4); E57; S77 |
| R6-S3 | Long strings and bodies ending in `]` | §12.1; S72 |
| R6-S4 | `ls` missing in snippet files | `parse` and `ms` (§12.1) |
| R6-S5 | Saving through a per-file symlink with the autocmd provider | Documented; S65 |

**Fixed: user and simplicity**

| Id | Finding | Where |
|---|---|---|
| R6-U1 | Stale "runtime snippets unnamed" text | §1, §7.6, E1, S23, §21.3, §22 |
| R6-U2 | Old copies without a hash | `untracked` (§5, §12.3); E59; S78 |
| R6-U3 | Collections-view reason column; order of reasons | §5, §14, §15.4 |
| R6-U4 | `<C-a>`'s reach from off | §15.4; S75 |
| R6-U5 | Model sentence 3; `<A-y>` feedback | §15.8, §9.3 |
| R6-U6 | "Already here" says where it differs; no `all` in `<A-f>` | §9.3, §15.4 |

**Rejected:** none.

### Where the reviews stand

The reviews are **closed**: the cap of six rounds is reached.

| Round | Findings | Distinct high | Character |
|---|---|---|---|
| 1 | about 45 | many | mechanism errors |
| 2 | 32 | 3 | interactions |
| 3 | 19 | 1 | rule refinements and edges |
| 4 | 20 | 4 | rule edges; one regression of mine (R4-U3) |
| 5 | 19 | 4 | algorithm edges; two LuaSnip quirks in a workaround, now replaced |
| 6 | 17 | 3 | integration timing and definitions; the algorithm confirmed by simulation |

**The stopping rule was not formally met.** Round 6 still found real issues, but every one has been fixed. Round 6's fixes have not been reviewed. The load-bearing ones are each backed by a round-6 probe rather than by reasoning alone:
- the upvalue chain;
- the `pcall` guard keeping a collection;
- long strings for all 6,343 bodies;
- `parse` in the snippet environment.

Phase 0 turns those probes into tests. The rest are definitions, which Phase 1's L1 sequence tests check mechanically.

### The freeze review (2026-12-15)

The owner replaced the round cap with a reason to stop: stop planning when a review of the expensive-to-change surface finds nothing, and what remains is cheaper to find by building or using. The surface is:
- stored formats and their meaning;
- copy links;
- the manifest;
- identity;
- the converter;
- cross-repo contracts.

One agent reviewed only that surface. **Verdict:** no deeper problem; the design is a sound version 1 once these are fixed.

**Fixed**

| Id | Severity | Finding | Where |
|---|---|---|---|
| FR-1 | blocker | The policy file had no compatibility rules | §9.3 Compatibility; §9.7; E61; F-COMPAT |
| FR-2a | | Which rules are the format was not pinned | §9.7 |
| FR-2b | | The `ft` rule depended on how many filetypes one object is filed under | Applying filetype (§9.2); E62; F-APPLY |
| FR-2c | | Ambiguous names | §7.3 |
| FR-3 | | Copy hashes had no version tag and were sensitive to formatting | `snipdex1:` tag, token-level Lua normalisation, canonical JSON (§12.3); E63; F-HASH |
| FR-4 | | Collection ids and relative paths | id-less main manifest entry, manifest `name`, `file` relative to the collection root (§5, §6.3, §7.1); E64; F-IDS |
| FR-5 | | Manifest forward compatibility | §6.3 |
| FR-6 | | The converter dropping synced choices | Pending records left unconverted and unhashed; per-record toggle removal; `migrated` lifetime; path translation (§17); E65; F-CONV |
| FR-7 | | NoetherVim-tex's skip condition | `C.claims(dir)` (§14, §16) |
| FR-8 | | `@user` ids and label checks | §5, §6.4. `vim.fs.basename("~/my/snippets/")` is `""`, confirmed |
| FR-9 | | Copy headers needed snipdex | `pcall` header; `parse`/`ms` bound (§12.1); E66; F-NOSD |
| FR-10 | | `ms` without `common.name` | §7.2 |
| FR-11 | | One plugin with files and runtime adds | §5 |
| FR-12 | | Encoding details | §9.3 |

**Folded from the backlog**
- the install-name example (`luasnip-latex-snippets.nvim`);
- `pcall(require, "snipdex")` in NoetherVim-tex;
- hashes written in the same write as the records;
- manifest `path` rejects `..` and absolute paths;
- how `curated` patterns match (§9.7);
- `ft = "all"` invalid;
- `hint` never refreshed;
- NoetherVim-tex's manifest lands after the freeze.

**Backlog, not fixed** (cheap to change; Phase 5–6):
- an API for NoetherVim-tex to ask for its `deprecated` notice;
- `extra_snippet_paths` under `NOETHERVIM_NO_USER` (expected: the user layer is off);
- reading NoetherVim-tex's options hard-codes its lazy name.

### The freeze review, second pass (2026-12-15)

This pass checked the first pass's fixes on the expensive surface.
- **Sound:** FR-2b (the applying filetype), FR-2c, FR-8, FR-10 and FR-11.
- **Verdict:** "not ready yet, but close; nothing needs a redesign."
- **Checked against the source before fixing:**
  - NoetherVim-tex's `.stylua.toml` leaves `call_parentheses` at its default, and `math.lua:272` uses `{t '\\mapsto'}`;
  - LuaSnip's public `parser` and `multi_snippet` (`init.lua:1385-1387`).

**Fixed**

| Id | Finding | Where |
|---|---|---|
| SP-1 | The Lua hash scheme was under-specified and broke under stylua's call parentheses | Token rules pinned (§12.3); F-HASH gets golden vectors |
| SP-2 | `C.claims` was true for a plugin snipdex then skips | True only when it yields a collection; discovery synchronous (§14, §16); F-CLAIMS |
| SP-3 | No identity for files outside declared roots; the converter's pending list was narrower than §9.6 | New unnamed cause; pending lists aligned (§9.6, §17) |
| SP-4 | Encoding not fully pinned | Byte-order, ties, raw text for invalid content, `hint` and `_` order, hex case, normative layout, missing `version` (§9.3); F-ENC |
| SP-5 | Copy links had no forward-compatibility rule | The record rule applied to links (§12.1); F-LINK |
| SP-6 | `migrated` removal judged per machine | Never removed automatically (§17) |
| SP-7 | Manifest details | Duplicates, `"."`, `default`, missing `version`, pending on skip (§6.3) |
| SP-8 | JSON copy bindings | LuaSnip's public names (§12.1) |
| SP-9 | Converter owners `config` and `absolute`; install names; "now unnamed" | §17 |
| SP-10 | Identity details | Two format roots, id collisions, label derivation in §9.7 (§7.1, §9.7) |

**Backlog, not fixed:**
- the converter notice while entries are pending;
- duplicate basenames for extra roots, and NoetherVim-tex passing labels;
- `add_user_root` idempotence;
- a runtime record ambiguous in one filetype only;
- a scheme tag on `migrated` hashes, and how NoetherVim-tex's boolean options are encoded.

### Where planning stops

The owner's rule is to stop when a review of the expensive-to-change surface finds nothing, and what remains is cheaper to find by building or using.

The two narrow passes went from one blocker and eleven others to no blockers and ten precision items, and both found the design sound. **What remains is format precision, and it is cheaper to pin by implementation than by review:**
- golden byte-level F-tests in Phases 1–3;
- one last narrow review at the Phase 9 gate against the code as built.

Until a release there are no files in the wild, so a format correction costs code, not migrations (§9.7). Architecture, mechanism and semantics were reviewed through six rounds plus two passes, and no pass since round 2 found an architectural problem.

**Planning stops here.**
