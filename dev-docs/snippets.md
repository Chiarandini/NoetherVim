# Snippet management: design spec

Status: v11, built (Phases 0-7, 2026-12); daily use (Phase 8) and the Phase 9 gate, which freezes format version 1, are open. Six review rounds and two freeze passes applied; format version 1 is defined in §9.7, pinned by tests from Phase 1, and frozen at the Phase 9 gate. All owner decisions agreed. The review history is in snippets-review-ledger.md (§24). Spikes S1, S2, S10, S11 and S13's core were verified on 2026-12-15 (§22).
The new plugin: **snipdex.nvim** (D1), Lua module `snipdex`.

This document is the source of truth for how NoetherVim manages snippets. Where the code and this document disagree, one of them is a bug. Items marked **(spike S#)** are claims about other software still to be verified in Phase 0, before code depends on them (§22).

## Decisions for you

These are judgment calls the spec makes on your behalf. Reviews cannot settle them; read these first.

**Status (2026-12-15):** every decision is agreed: D1 (named `snipdex.nvim`), D2, D3 (three states), D4, D5, D7, D8, D9, D10, D11 and D12. D6 was withdrawn, merged into D11; numbers stay stable because the review ledger cites them.

| # | Decision | The spec's choice | Alternative | Where |
|---|---|---|---|---|
| D1 | The plugin's name | `snipdex.nvim` (decided) | — | header |
| D2 | What "plugin snippets off in tex" covers (while NoetherVim-tex, a curated collection, serves tex) | Every plugin snippet *for* tex anywhere (including markdown buffers that extend to tex), and every plugin snippet offered *in* a tex buffer, including friendly's generic `date`/`uuid` | Only plugin snippets registered for tex; generic `all` snippets stay | §9.2, §15.3 |
| D3 | How a collection's autosnippets are switched | One **three-state** control per collection: `off` · `on` (Tab snippets only) · `on+auto`. It follows from decision 4: a plugin collection is on by default while its autosnippets, which fire as you type, start held back, so "on without autosnippets" exists before you touch anything. Switching one snippet on yourself is enough for that one | Two separate switches (same model, two controls); or one plain on/off, which could never turn a plugin's autosnippets on | §9.2, §15.4 |
| D4 | How a JSON snippet is copied | Into your Lua file as `parse_snippet(...)` with the original body, like any Lua copy (one copy model) | A separate JSON copy file per plugin | §12 |
| D5 | Name and place of the policy file | `<config>/snippet-policy.json`, beside `lazy-lock.json` | elsewhere | §9.3 |
| D7 | How far `<C-x>`/`<C-y>` reach | A switch reaches as far as the reason it overrides, which the row's reason column shows. If the reason ends in `·tex` (yours, or NoetherVim's "plugins off in tex"), the switch is for tex only; otherwise it is for everywhere. File and collection switches look past your choices on single snippets, and name them. Every switch says how far it reached | Always only the row's filetype (then "everywhere" needs a second key); or always everywhere (then switching `date` off in tex would also remove it from markdown) | §9.3, §15.4 |
| D8 | Can a third-party collection count as NoetherVim's (for example luasnip-latex-snippets for tex)? | Yes, `snippets.tiers = { ["<collection>"] = "curated" }` (the id is the install name, e.g. `luasnip-latex-snippets.nvim`) in `config.lua`. It is then on in curated filetypes with its autosnippets, and ranked with NoetherVim's by its own priorities. It takes effect after a restart. | No | §9.4, §10.1 |
| D9 | NoetherVim-tex's own `snippets = { acronyms = true }` option | Deprecated under NoetherVim: the converter moves it into the policy file once; the collections view is the one front door | Keep both | §16, §17 |
| D10 | Where a copy goes | `LuaSnip/<ft>/<plugin>.lua`, one file per origin plugin, so a removed plugin breaks only that file | Today's: into your own `LuaSnip/<ft>.lua`, asking which file when you have several | §12.1 |
| D11 | What `config.lua` may say about snippets | Only `tiers` and `third_party`. Single choices live in the policy file, written by the picker: one front door | Also `off`/`on` lists at the defaults' layer, below the picker: the picker wins, health names conflicts, and per-machine logic (`hostname()`) stays possible | §9.1, §9.4 |
| D12 | What happens to a choice that cannot be saved (an unnamed snippet, `NOETHERVIM_NO_USER`, a damaged or unwritable policy file) | It is refused, and the result says why and what can be saved instead ("switch its file", "fix line 12 of snippet-policy.json") | Apply it for this session only | §9.3 |

---

## 0. Decisions taken (2026-12-15)

1. The mechanism moves to a **separate plugin**. NoetherVim keeps the policy and the interface.
2. **Machine-local persistence is dropped.** A choice is saved in the portable policy file, or refused with the reason (D12).
3. **Shadowed snippets leave the completion menu** automatically (§10).
4. **Third-party collections:**
   - they are discovered automatically;
   - their autosnippets are off by default;
   - they are off by default on filetypes NoetherVim curates.
5. Existing choices migrate through a **one-time converter** (§17).

## 1. Goals and non-goals

**Goals**
- One model for snippets from three origins: yours, NoetherVim's curated sets, and third-party plugins, including those that add snippets from code.
- Every snippet has a durable name, or the system says why it cannot have one.
- You can switch any snippet, file or collection on or off, and the choice travels with your dotfiles.
- You can change a foreign snippet without editing its plugin. You learn when the original changes or disappears. Deleting your copy restores it.
- Precedence on Tab is deterministic when triggers collide, and your snippets win.
- Installing a snippet plugin is the whole setup.
- Every behaviour in this spec is tested, including in a real terminal (§21).

**Non-goals for v1**
- A second engine. LuaSnip is the only engine; only the data model is engine-neutral.
- Snippets that language servers offer as completion items (E21).
- The snipmate, UltiSnips and yasnippet formats. A user collection in VS Code format. (Lua and VS Code JSON only.)
- Persistent choices for one machine only, and per-machine logic in `config.lua` (D11).
- Choices for this session only (D12).
- Editing a plugin's snippet files in place.
- Port implementations other than lazy.nvim. The interface is kept; vim.pack lands before publishing (Phase 9).
- Live sync of the policy file between running instances. It is re-read on focus and when the picker opens (§9.3). Snippet *files* still reach other instances on save (§8.3).
- Fallback machinery for the verified mechanism. If LuaSnip changes under it, snipdex stands down and says so (§8.2).

## 2. Why: gaps verified in the current system

These were verified on 2026-12-15 against LuaSnip 2.5.0 (642b0c5), blink.cmp 1.10.2, a friendly-snippets clone (7a1c9f7), NoetherVim-tex 97f7f7c and the current `lua/noethervim/snippets/`.

| # | Gap | Evidence |
|---|---|---|
| G1 | Installing friendly-snippets loads nothing. | blink loads it only in its `default` preset (`sources/snippets/default/registry.lua:31`). NoetherVim uses `luasnip`. |
| G2 | Multi-prefix VS Code entries (280 of 6,343, including markdown `b`, `i`, `l`) have no recorded source, so they cannot be named. Lua `ms()` records no source at all. | `from_vscode.lua` puts `_source` on the container; `snippet_collection.add_snippets` reads it from the children (`snippet_collection/init.lua:277`). `ms()` builds through `_S`; only `S` records a source (`multiSnippet.lua:83`, `snippet.lua:409-412`). |
| G3 | VS Code snippets have no line, so copying one fails with "LuaSnip did not record where this snippet is defined". | `from_vscode.lua:137`. |
| G4 | For a trigger that repeats inside a JSON file, `nth` follows LuaJIT's per-process hash order, so a saved record can name a different snippet after a restart. | `kivy.json`: over three runs, `orientation#1` named different snippets. |
| G5 | One file serves several filetypes, but records carry one. | friendly's `package.json`; `ft_of(global.json)` returned `global`. |
| G6 | A file registered for both `all` and a filetype appears twice in the menu. | In a markdown buffer: `all:date` and `markdown:date`. |
| G7 | Precedence between equal-priority snippets is accidental. Health's "the later one wins" is wrong. | `match_snippet` takes priority, then the filetype list's order (`all` last), then insertion order (`snippet_collection/init.lua:152-163`, `util.lua:296-306`). |
| G8 | Collections register inside plugin `setup()`, so NoetherVim-tex's snippets are invisible until a tex buffer loads it. | `noethervim-tex/init.lua:123`. |
| G9 | Health links LuaSnip PR #1451 for every snippet with no source. That PR fixes only nested Lua loads. | `health/snippets.lua:254`. |
| G10 | About 3,000 lines of snippet logic have no automated tests. | `tests/` holds only the capability harness. |
| G11 | Reading `snip.noethervim_disabled` on a lazily parsed VS Code snippet forces it to parse. | `snippetProxy.lua:88-103`. |
| G12 | A reused cached file (another filetype, a reload, after `ls.cleanup()`) adds *LuaSnip duplicates* that forward every field they lack to the original. Their `matches` runs the original's check. | `snippet_cache.lua` (`copy_filedata`), `duplicate.lua:35-41`; spike S1. |
| G13 | Every save re-adds a file under the same key. LuaSnip invalidates the previous instances only after inserting the new ones, and keeps them until more than 100 pile up. `invalidate()` writes `matches = no_match` on the instance. | `snippet_collection/init.lua:222, 284-289`; `snippet.lua:1365-1371`. |
| G14 | Deleting a Lua snippet file that LuaSnip registered but has not loaded yet raises on the next buffer of that filetype. | `from_lua.lua:101-104, 236`; `plugin/luasnip.lua:76-79`. |
| G15 | `ls.cleanup()` drops every collection, not just the snippets. | `init.lua:1158-1167` → `loaders/init.lua:129-133`. |
| G16 | A snippet's own `filetype` context field overrides the filetype it is added under. | `snippet_collection/init.lua:266` (`snip.filetype or ft`); round-3 probe. |
| G17 | blink's `execute` expands an accepted menu item even when `matches` refuses it. | `blink sources/snippets/luasnip.lua:201-216`. |

## 3. Principles

- **P1 Identity first.** Nothing is persisted that cannot be named stably. No name is derived from filetype, line, load order or hash order.
- **P2 Declared, not registered.** A collection is known from its plugin's directory, whether or not the plugin has loaded. Collections that add snippets from code are known from the first time they do.
- **P3 Mechanism apart from policy.** The plugin knows *how*; NoetherVim decides *what*.
- **P4 Writes you can predict.** The interface records choices in one portable policy file. It writes a snippet file only when you ask (copy, acknowledge, restore, unlink), always into the buffer, unsaved. It never touches `config.lua`.
- **P5 Copies say when they go stale**, and say it once, unprompted.
- **P6 Your snippets win on Tab**, by tier, never by load order.
- **P7 Test what a user observes:** buffer text, menu contents, picker rows, files on disk, the screen.
- **P8 Touch instances minimally.**
  - Snipdex writes at most these fields on an instance:
    - `priority`, `_source`, `show_condition`, `matches`;
    - `invalidated` and `hidden`, which it only ever resets to the original's values on a LuaSnip duplicate that inherited them (§8.2).
  - It reads only method names and LuaSnip context fields: through ordinary lookup for plain snippets, proxies and virtual snippets, and through the original for LuaSnip duplicates (§8.2).
  - All snipdex data lives in side tables keyed by the instance object.

## 4. Architecture

```
NoetherVim core unit  core/coding/snippets.lua
  LuaSnip engine settings and keys (unchanged), snipdex setup,
  NoetherVim defaults, Snacks picker, rows, health, docs
                │  public API only
                ▼
snipdex.nvim  (mechanism, no NoetherVim knowledge)
  setup() at startup:  file protection, catalog on demand
  attach() with LuaSnip:  intake hook → identity → policy → wrappers → copies
     │                                   │
  plugin-manager port                engine port
  (lazy in v1; vim.pack before publish)   (LuaSnip adapter)
                                         │
                                         ▼
                                   LuaSnip 2.x  ← upstream fixes (§19)

Content:
  your files (<config>/LuaSnip, including copies in LuaSnip/<ft>/<plugin>.lua)
  NoetherVim-tex (curated)
  friendly-snippets, luasnip-latex-snippets and other plugins
```

| Lives in | What |
|---|---|
| **snipdex.nvim** | Discovery, identity, the intake hook, the policy layers and their resolution, the policy file, wrappers, copies and staleness, file protection, the pattern-trigger predicate, a public API, the converter's core, its own test suite. |
| **NoetherVim** | LuaSnip engine settings and keys. The curated list and NoetherVim's default records. The Snacks picker on top of the API, rows, the health section, `:LuaSnipEdit`, notices (rendered from snipdex's notice events), docs and tutor, and the converter's NoetherVim inputs. |
| **NoetherVim-tex** | Its snippets, its manifest (§6.3), unique names. |
| **LuaSnip (upstream)** | Source recording, a stored `condition`, the missing-file error, #1451, and a proposed non-destructive enable/disable. |

**Boundary rules:**
- Snipdex never requires `noethervim.*`.
- NoetherVim's runtime reaches snipdex only through `snipdex`'s public API.
- `tools/lint-layers.lua` `R1_PLUGINS` replaces the `snippets/ → luasnip` entry with the modules that use snipdex.

## 5. Concepts

- **Collection.** A set of snippets from one origin. It has:
  - `id`:
    - `@user` for your config's root, and `@user/<label>` for an extra root of yours. The `@` cannot occur in a plugin name, so no plugin can collide with them;
    - `<plugin>` for a plugin's main collection: its conventional one, its runtime adds, or a manifest entry without `id`. All of these are one collection; a runtime entry is told apart by having no `file`;
    - `<plugin>/<id>` for a further collection declared in a manifest.

    `<plugin>` is the manifest's top-level `name` when it has one, and otherwise the install name. Install names are the plugin manager's: lazy.nvim and vim.pack both take the last part of the source, less `.git` (`lazy/core/plugin.lua:59-64`, `pack.lua:390-391`);
  - `tier`;
  - `root` (real path);
  - `format` (`lua`, `vscode` or `runtime`);
  - the files it serves, each with its filetypes;
  - a default state, a label, and how it was found.
- **Tier.** `user`, `curated` or `plugin`.
  - Curated is the host's decision. NoetherVim lists its own; you may promote one (D8).
  - Tiers are enforced as priority offsets (§10.1).
- **Instance.** A LuaSnip snippet object. Its kinds:
  - plain;
  - *proxy* (lazily parsed VS Code entry);
  - *virtual* (one alias of a multi-prefix entry or `ms()`);
  - *LuaSnip duplicate* (G12).

  One object can be filed under several filetypes, so its registered filetypes form a set.
- **Repeat.** Another instance of the same identity that applies in the same buffer, as in G6 or a collection registered twice. Only one repeat is offered (§10.3). This is a different thing from a LuaSnip duplicate.
- **Filetypes of a context.** A context is the origin buffer and window (or a picker row's filetype, §15.4). Both lists are computed in the context's window with `nvim_win_call`, because `ft_func` takes no buffer and reads the current window.
  - **`F`:** LuaSnip's `ft_func()`, before `filetype_extend` redirects, without `all`. It is used only for the `ft` qualifier.
  - **`E`:** `get_snippet_filetypes()`, the redirected list with `all` last. This is the list LuaSnip matches over. An instance *applies* when one of its registered filetypes is in `E`.
- **Selector.** What a policy record targets:
  - `{tier}`, `{collection}`, `{collection, file}`;
  - an *entry*: `{collection, file, name}` or `{collection, file, trigger, nth}`, or, for a runtime collection only, `{collection, name}` (§7.2). A multi-prefix entry or an `ms()` is one entry; its aliases are not separately selectable;
  - any of these plus the qualifier `ft`;
  - `kind = "auto"` (tier and collection targets only), which forms the autosnippet gate.
- **What the picker shows,** in two columns:
  - **State**, which is what Tab and the menu do: `on`, `off`, `hidden`, `shadowed`, `replaced`.
  - **Reason**, which says who decided, at what level, and for which filetype. A reason decided by a record for one filetype carries it: `you·tex`, `coll·tex`, `default·tex`.

    | Reason | Means |
    |---|---|
    | `you` | Your choice on this snippet |
    | `file` | Your choice on its file |
    | `coll` | Your choice on its collection |
    | `default` | NoetherVim's default or the author's (a manifest's default-off), with no choice of yours involved |
    | `held` | An autosnippet held back by its collection's autosnippet setting, `on` rather than `on+auto` |
    | `unnamed` | Cannot be switched on its own (§7.6) |
    | `expired`, `orphaned`, `identical`, `untracked` | On copies (§12.3) |
    | `may lose` | §10.2 |

    A row with no reason is on because nothing says otherwise. The deciding reason comes first, then any notes: `coll·tex, may lose`; `you, expired`; `default·tex, shadowed by b`.

## 6. Discovery

### 6.1 Plugin-manager port
- `list() → { name, dir, installed, dev }[]` and `installed_root()`. All directories are resolved to real paths.
- **v1 implements lazy.nvim:** `require("lazy.core.config").plugins`, `_.installed`, `dev`/`dir` specs **(spike S4)**.
- **vim.pack** arrives before publishing.

### 6.2 Conventions, checked in each plugin directory

| Convention | Format | Collection |
|---|---|---|
| `package.json` / `package.jsonc` with `contributes.snippets` | vscode | `<plugin>` |
| `luasnippets/<ft>.lua`, `luasnippets/<ft>/*.lua` (LuaSnip's own convention) | lua | `<plugin>` |
| `snippet-collections.json` | manifest | `<plugin>/<id>` per entry; the plugin's conventions are then not scanned |

A plugin that adds snippets from code (`ls.add_snippets` from its `setup()`, like luasnip-latex-snippets) becomes the collection `<plugin>` (format `runtime`) the first time it does (§8.2).

### 6.3 Manifest: `snippet-collections.json` at the plugin root
```json
{
  "version": 1,
  "name": "NoetherVim-tex",
  "collections": [
    { "label": "LaTeX snippets", "format": "lua", "path": "LuaSnip" },
    { "id": "conventions", "label": "Theorem family, two-argument form", "format": "lua",
      "path": "snippets/conventions", "default": "off" },
    { "id": "acronyms", "label": "Prose shorthand (wlog, tfae, iff)", "format": "lua",
      "path": "snippets/acronyms", "default": "off" }
  ]
}
```
- **`name`** (optional) replaces the install name as `<plugin>`, so ids survive a fork, a `name =` override, or a dev checkout in a differently named folder.
- **An entry without `id`** is the plugin's main collection, `<plugin>`. So a plugin that adopts a manifest keeps its users' records. There may be one such entry per format; together they are the main collection, as a plugin's conventions make it (a `package.json` at the root beside `luasnippets/`), and they must agree on `default`.
- **`id` and `name`** match `[A-Za-z0-9._-]+`.
- **`path`** is relative to the plugin root and is the collection's root, laid out as LuaSnip expects. It must not be absolute or contain `..`. A `package.json`'s own snippet paths are joined literally, as LuaSnip joins them (no `~` or `$` expansion); one that leaves its package is skipped with a note.
  - For `lua`: a directory of `<ft>.lua` and `<ft>/*.lua`.
  - For `vscode`: a directory holding a `package.json` or `package.jsonc`.
- **Compatibility.**
  - `version` changes only for an incompatible change.
  - Unknown fields are ignored.
  - An entry with an unknown `format` or a bad `path` or `id` is skipped alone, with a health note.
  - Only a malformed file, a missing or unknown `version` skips the whole plugin. That plugin's records then read **pending**, not orphaned.
  - Duplicate ids, a second entry without `id` for one format, overlapping `path`s within one format, and the same `path` for two formats (one directory is one root) are each a bad entry: the later entry is skipped. A `path` starting with `~` is bad; `$` is taken literally.
  - An entry skipped for a `format` this snipdex does not know leaves its records **pending**, not orphaned: a later snipdex will load it. For an entry with an `id`, that is every record naming it; for one without, the main collection's records whose file is not found.
  - `path = "."` names the plugin root, so a plugin with `package.json` at its root can adopt a manifest.
  - `default` is `"on"` (when absent) or `"off"`; any other value makes the entry bad.
  - Manifest authors should set `name` to their current install name, so their users' records keep matching.

  It never raises.

### 6.4 Your roots
- `<config>/LuaSnip`: your Lua snippets, copies included.
- Extra roots through `C.add_user_root{ path, label? }`, each becoming `@user/<label>`. NoetherVim-tex's `extra_snippet_paths` go here (§16).
  - Without a `label`, snipdex derives one from the normalised path's last component (`vim.fs.basename(vim.fs.normalize(path))`). `vim.fs.basename("~/my/snippets/")` is `""`, which is NoetherVim-tex's own documented form.
  - Any non-empty label is accepted, spaces and non-ASCII included, except one containing `/`, which would make `@user/<label>` ambiguous. An empty or duplicate label is rejected with a health note, never silently merged.
  - One directory is one root: a directory already registered under another id (the config root listed again as an extra root, or reached through a symlink) is refused with a health note, so no snippet's name depends on which id wins.

There are no user roots under `NOETHERVIM_NO_USER` (`false`, §14).

### 6.5 When discovery runs
- `C.setup()` runs **at startup**, from NoetherVim's startup hook. It only registers autocommands.
- A plugin's collections are discovered the first time any of these needs them:
  - a file under that plugin's directory is read (file protection, §13);
  - LuaSnip attaches;
  - the picker, health or `:LuaSnipEdit` opens.
- Manifest and `package.json` reads are cached in `stdpath("cache")`, keyed by path, mtime and size.

### 6.6 Filetypes
VS Code language ids are taken as LuaSnip takes them. Health lists, per collection, the ids that match no known filetype (`global`, `plaintext`, `shellscript`).

## 7. Identity

### 7.1 Form
`{ collection, file, <key fields> }`.
- A collection with both a `package.json` and a `luasnippets/` directory has one root per format. Each file is relative to its own format's root, and the two can never collide, since the extensions differ.
- A `<plugin>` id that is not `[A-Za-z0-9._-]+` (a lazy `name` starting with `@`, say), or a manifest `name` already taken by another plugin, is reported in health. The later plugin falls back to its install name, or, failing that, its snippets are unnamed.
- `file` is relative to **the collection's own root**: the manifest `path`, the `luasnippets/` directory, the `package.json` directory, or your root. Separators are always `/`. So NoetherVim-tex can move `LuaSnip/` to `snippets/core/` by changing its manifest `path`, and no record or copy link breaks.
- **Roots and call-stack frames go through `fs_realpath`**, cached per path. Recorded sources and add-key paths use root-prefix replacement (below), never `fs_realpath`, which would carry a per-file symlink outside its root and fails for a deleted file.
  - LuaSnip records real paths for roots that exist (`path.lua:79`, `loaders/util.lua:52`).
  - It keeps the path as given for a `lazy_paths` root created later (`path.lua:109-114`).
  - Frame sources keep the as-loaded path, so a symlinked config's frames differ from its real path (round-3 probes).
  - A root that does not exist yet is resolved once it does: when a recorded path first fails to locate, roots without a real path are resolved again, and add keys recorded under the old spelling are re-keyed, so both spellings are one key and the older instances are superseded (S64).
- A **file's** path is made comparable by **root-prefix replacement**: if it starts with a root's as-given or real path, that prefix is replaced by the root's real path, and the rest of the path is never resolved.
  - That is what LuaSnip records for a scanned file: the real root plus the unresolved rest (`path.lua:128-161`, `fs_watchers.lua:333-341`).
  - It keeps per-file symlinks and symlinked `<ft>/` subdirectories (stow without tree folding) inside their root.
  - It works for a file that has just been deleted.
  - A path under no root (a plugin file) is compared by `fs_realpath` of its plugin directory plus the rest.
  - Replacement repeats until it changes nothing. A root can sit inside another and be reached through the outer one's other spelling: a plugin directory under `/tmp` whose `luasnippets/` is a symlink leading elsewhere. One replacement turns `/tmp/…` into `/private/tmp/…`, which is the inner root's as-given spelling, and a second turns that into the inner root's real path (found by the large-corpus I-STAB, Phase 1).
- So a symlinked `LuaSnip/`, a symlinked config and macOS's `/tmp` and `/var` (→ `/private/…`) yield the same name in every session.

### 7.2 Key, by format
Keys are computed per **load** of a file: its instances as added for one filetype, the snippets table and the autosnippets table together (two separate adds of one file). They are computed lazily and cached by the file's generation. A file loaded for several filetypes yields the same keys in each, since its content is the same, and a repeat of the file never counts against itself. The instances of one entry are grouped by the object they expand to: a LuaSnip duplicate belongs to its original, and the aliases of a multi-prefix entry or an `ms()` share one snippet object.

- **VS Code:** `{ name = <the entry's JSON key> }`. LuaSnip sets `name` to the key (`from_vscode.lua:97`). A multi-prefix entry is one entry.
- **Lua `ms()`:** keyed the same way, by **its first alias's name**, counted once per `ms`. That is `common.name`, unless the first context sets its own `name`. Without either, LuaSnip names each child by its own trigger (`snippet.lua:203`), so the `ms` is keyed by its first context's trigger as its name, under the same uniqueness rule. Its trigger, for the `{trigger, nth}` form, is its first alias's trigger. Its file comes from the loader's add key (`__snippets__<ft>__<path>`, `loaders/util.lua:233`), since it records no source (G2).
- **Lua `s()`:** `{ name = n }` when `n` (which defaults to the trigger) is unique among the file's snippets, counting each `ms` once. Otherwise:
  - `{ trigger = t, nth = k }`, by recorded line. `k` is 1 plus the number of the file's snippets with trigger `t` on earlier lines. It exists only when every other snippet with that trigger has a known line, different from this one's; a snippet alone with its trigger is `nth = 1` whatever its line;
  - **unnamed** when it does not exist (several snippets built by one helper or loop call, or an `ms`, which records no line, sharing a trigger).
- **Added at runtime** (`ls.add_snippets()` outside any loader):
  - attributed to the plugin whose file is the nearest frame on the call stack, skipping the plugin manager's own frames;
  - when the plugin manager's loader is the caller, as it is for lazy's `opts = {}` and `config = true` specs (`lazy/core/loader.lua:384-388`), the add is credited to the plugin it is configuring: `require("lazy.core.loader").loading`'s top entry is that plugin's object, and its `.name` goes through the port (verified, S4);
  - otherwise it is credited to `@user`;
  - a tail call (`return ls.add_snippets(...)`) loses the plugin's frame in LuaJIT, so it is credited by these same rules to the caller. Health lists runtime adds credited to `@user`, with their call site;
  - **its key is `{ collection, name }`** (no file). Uniqueness is judged **per filetype**: a name repeated among the collection's snippets added to one filetype leaves those snippets unnamed in that filetype only, and a second filetype arriving later never unnames anything. The same name added to tex and to markdown is one entry serving both, as with a file serving two filetypes. Names come from code, default to the trigger (`snippet.lua:204`), and do not depend on order, so P1 holds. So a single unwanted snippet of luasnip-latex-snippets can be switched off without losing the pack. (That pack repeats a few names, such as `d/dx` and `hat`, which stay unnamed. It adds its snippets from `once = true` FileType autocmds, one filetype at a time.)

### 7.3 Resolving a record
- A record resolves by **its own key form**: a `{name}` record among names, a `{trigger, nth}` record by position.
- A `{name}` record for a **Lua** snippet also stores `hint = { trigger, nth }` (when its position exists, §7.2), used only when the name now matches two or more snippets. VS Code records carry no hint: JSON keys are unique within a file.
- A name that matches nothing is **orphaned**, never rebound through its hint.
- A name that matches several snippets, where no hint picks exactly one (a runtime record has no hint), is **ambiguous**. It applies to none of them and is reported with the orphaned records, so nothing silently switches back on.
- A `{trigger, nth}` record whose position no longer exists (lines now unknown or equal) is **ambiguous**; past the last snippet with that trigger it is **orphaned**.
- A `hint` is written once and never refreshed.
- Records written before NoetherVim-tex's renames keep resolving by their `{trigger, nth}` form.

### 7.4 Never part of an identity
Filetype, line, priority, load order, `pairs()` order.

### 7.5 Lines
Lines are for display and navigation only.
- Lua lines come from LuaSnip.
- JSON lines come from scanning the file for the entry's key at depth one, cached by mtime. **Verified (S2):**
  - all 6,343 friendly-snippets entries were found on the right line;
  - all 143 files took 60 ms, about 0.4 ms per file on demand;
  - JSONC comments and nested braces inside strings are handled.

### 7.6 Unnamed snippets
An unnamed snippet cannot be switched on its own (D12). The reason column shows `unnamed`, and `<C-x>`/`<C-y>` say why and offer its file or collection. The causes:
- no source recorded;
- a trigger that repeats with no usable lines;
- a name repeated within a runtime collection for this filetype (switch its collection instead).

### 7.7 Stability requirement
Every snippet in the fixture corpus has the same identity in 20 consecutive fresh processes, or is unnamed in all of them (test I-STAB).

## 8. Loading (the LuaSnip adapter)

### 8.1 Engine settings
- The host owns LuaSnip's settings. Snipdex **never calls `ls.setup()`**, because that rebuilds the whole configuration from LuaSnip's defaults (`config.lua:38`).
- `C.attach()` checks `loaders_store_source` in `require("luasnip.session").config`. When it is false, health says so and every snippet loaded from a file is unnamed. Runtime adds keep their `{collection, name}` keys, which never depended on a source.

### 8.2 The intake hook (verified, S1)

**Attach checks.** If any of these fails, snipdex **stands down**: it registers collections with plain `lazy_load`, except those off as a whole (§8.3), which need nothing of LuaSnip's to stay off; it applies no other state ("show too much"), refuses `set()` with `stood_down`, and health says why. A check that raises counts as one that fails. A miss in `originals` at run time also makes it stand down.
- `require("luasnip.session.snippet_collection").add_snippets` is a function taking two parameters;
- a plain probe snippet's `resolveExpandParams` closes over upvalues named `condition` and `user_resolve`;
- `require("luasnip.nodes.duplicate").duplicate_expandable(probe)` yields an object with `rawget(d, "_expandable") == probe`;
- invalidating a probe snippet leaves a raw `matches` on it, and that function is kept as `NO_MATCH`, LuaSnip's own `no_match`.

The Lua `Collection` class for §8.4's guard is checked separately. Failing that check switches off only the guard, not snipdex.

**What the hook does.** It wraps `add_snippets` once. Every snippet passes through it synchronously, before LuaSnip files it, because both LuaSnip's loaders (`loaders/util.lua:235,242`) and `ls.add_snippets` call it. Instances come from `addable:retrieve_all()`.

**Pass 1, before calling the original:**
1. **`originals`.** For every non-duplicate instance not yet in the object-keyed weak table `originals`, store LuaSnip's values: `{ show_condition, matches, own_priority = rawget(inst, "priority"), hidden }`.
   - **Every instance**, including a plain object that is re-added, reads these from `originals`, never from its own fields, which may already be snipdex's.
   - **A LuaSnip duplicate** reads them from `originals[inst._expandable]`.
   - `originals` survives `ls.cleanup()`, because from_vscode's cache can still hand out duplicates of pre-cleanup objects (verified in round 2: 0 misses).
   - Duplicates of duplicates do not occur in 2.5.0 (the cache stores only the first fetch).
2. **Attribute.**
   - The collection comes from the recorded source, else from `opts.key`'s path, else from the call stack.
   - A multisnippet's children get the container's `_source`; Lua `ms()` children get the file from `opts.key`.
3. **Priority.** `p = opts.override_priority or own_priority or opts.default_priority or 1000`, as LuaSnip computes it, with `own_priority` from `originals`.
   - `rawset` `offset(tier) + clamp(p, 1, 9999)` on every instance.
   - The original call receives `opts` with both priority options removed.

**Pass 2, after it returns:**
1. **Dead or alive.** An instance is **dead** when its own raw `matches` is `NO_MATCH`: LuaSnip invalidated it, possibly inside this very call (G13). Dead instances are skipped, because wrapping one would overwrite its `no_match`. Everything else is alive and wrapped, including a LuaSnip duplicate born with `invalidated = true` and `hidden = true`, which it copied from an invalidated cached original (`duplicate.lua:44-53`).
   - Such a duplicate is not dead: its `matches` runs the original's class method and **still expands on Tab** (round-5 probe `vsrereg.lua`).
   - So snipdex resets its raw `invalidated` to false and its `hidden` to `originals.hidden`, and wraps it like any other.
   - Every query uses the same rule: dead means raw `matches == NO_MATCH`, never the `invalidated` flag.
2. **Bookkeeping.**
   - An add with a key replaces what snipdex recorded under that key; the previous instances leave the side tables (G13).
   - An add without a key (runtime) is appended to its collection; its instances leave only when invalidated.
   - Every query skips dead instances (step 1's rule).
   - The object's registered filetypes gain `inst.filetype or <the add's filetype>`, which is where LuaSnip files it (G16). Its **kind** (autosnippet or not) is `inst.snippetType or opts.type`, which is how LuaSnip decides it (`snippet_collection/init.lua:258-259`). from_vscode adds every entry, autotrigger ones included, with `type = "snippets"`, so the instance's own field is what marks a JSON autosnippet. Neither read parses a proxy (`snippetProxy.lua:50-51`), and both forward on a duplicate.
   - Add keys are compared by (type, filetype, the key's file path made comparable by §7.1's root-prefix replacement), so a key spelled with an as-given path and the same key spelled with a real path are one key.
   - **Superseded instances.** When an add under one spelling replaces the instances recorded under the other, those instances leave the side tables, but LuaSnip may keep them live (it invalidates only under the identical key string). Snipdex marks them superseded in the object-keyed table: both wrappers refuse them, rows leave them out, and health counts them. "Most recently added" (§10.3) is the hook's own add-sequence counter, never `snip.id`.
   - The generation is bumped.
3. **Wrappers.** Install them (§11.1), closing over the instance object, from the values in `originals`.
4. **Copies.** An instance created by a `replaces()` copy registers its link (§12).

**Proxies are never parsed.** A proxy's `__index` answers method names and the nil-able context fields without parsing. In S1, 0 of 57 proxies were parsed by the hook, by blink building its cache, or by a state pass.

### 8.3 Registering collections
- Each collection that is not entirely off is registered with LuaSnip's loader for its format.
- **Your roots** keep today's options (`core/coding/snippets.lua:236-258`):
  - `paths = {}` and `lazy_paths = { root }`, so a root that does not exist yet is watched, and the first copy in a fresh config loads without a restart;
  - `fs_event_providers = { autocmd = true, libuv = true }`, so a saved snippet file reaches every running instance.
  - A per-file symlink inside your root (stow without tree folding, S65): LuaSnip's write watcher resolves the saved file to its target outside the root and never matches it, and its libuv watcher on macOS catches such a save only intermittently. So on `BufWritePost` snipdex notifies LuaSnip's watchers of the path inside the root (`fs_watchers.write_notify`), and the file reloads every time.
- **Plugin collections** use `paths = { root }` and `fs_event_providers = { autocmd = true }`.
- `paths` is never nil, because a nil `paths` scans the whole runtimepath (`loaders/util.lua:48-49`).
- **A collection that is off as a whole** (every one of its catalog (file, filetype) pairs resolves off at collection level or broader, defaults included) is not loaded, unless a more specific record turns something in it on. It is listed in the collections view, and loading follows when it is switched on.
- Finer-grained policy is applied as state (§11), never through `exclude`.

### 8.4 Plugin changes, file removal and cleanup
- **Lazy events.** On `User LazyInstall`, `LazyUpdate`, `LazySync`, `LazyClean` or `LazyRestore`, one pass runs per event-loop tick (`:Lazy sync` alone fires four). It:
  - invalidates the catalog cache;
  - reloads changed files with `require("luasnip.loaders").reload_file(path)` (`loaders/init.lua:148`); a file has changed when its (mtime, size) differs from what it was when it last loaded;
  - re-checks copies (§12.3).
- **A file that no longer exists** (`reload_file` refuses it):
  - its loaded instances are invalidated;
  - nothing is stopped or re-registered;
  - the same check runs on FocusGained for your roots.
- **Lua files that are deleted or broken (G14).** At attach, snipdex wraps the Lua loader's class method `Collection.load_file` once. The class is shared by every Lua collection and is reached before any collection exists, through the upvalue chain `from_lua.lazy_load` → `_load` → `Collection` (the technique S10 uses; round-6 probe `upv.lua`). The wrapper:
  - skips a path that no longer exists, recording `self.loaded_path_ft[path] = ft` as LuaSnip does before a load (`from_lua.lua:287`), so a file that reappears is reloaded;
  - calls the original inside `pcall`, and reports a load error once (`refused`-style notice and health), so one broken file costs only its own snippets, at startup, after `ls.cleanup()` and on reload alike (round-6 probes `startup.lua`, `synerr.lua`);
  - catches every load path: `do_lazy_load`, `add_file`, `reload`, and dependency reloads (`from_lua.lua:321`).

  If the upvalue chain cannot be followed, only this guard is off; snipdex does not stand down, and health reports G14 as unguarded **(spike S12)**. `reload_file` calls in the reload pass (§8.4) are also wrapped in `pcall`.

   JSON files need nothing: a missing one loads as empty (`from_vscode.lua:76-83`). This replaces the earlier stop-and-re-register design, which leaked `<ft>/` watchers (`fs_watchers.lua:134-139` stops them with `ipairs` over a keyed table) and produced live duplicates (round 5).
- **`User LuasnipCleanup`.**
  - Snipdex clears its key and collection bookkeeping and keeps `originals`.
  - It then **schedules** re-registration of every collection and root. A synchronous re-registration would be wiped by `loader.cleanup()`, which runs after the event (G15).
  - LuaSnip's `loaded_fts` survives cleanup, so open filetypes reload at once (verified in round 2).
  - Runtime collections are not re-registered, because snipdex cannot run a plugin's `setup()` again. Their records read pending until the plugin adds again. That is no regression: cleanup has always dropped such snippets until restart.

## 9. Policy

### 9.1 Layers, lowest first
1. **Author:** a manifest's `"default": "off"`. A snippet's `hidden` is not a layer: it keeps the snippet out of the menu only (§11.1).
2. **Host defaults:** NoetherVim's records (§15.3), built from this machine's `config.lua` `tiers` and `third_party`.
3. **Policy file:** portable; the interface writes it.

`config.lua` holds no single choices (D11), and there is no session layer (D12), so the picker's choices are never silently overridden.

### 9.2 Resolving one instance in a context (`F`, `E`)
The instance is considered only if it applies (`E`, §5).

**The `ft` qualifier.** A record with `ft = X` matches when `X ∈ F` (the buffer is that filetype) **or** `X` is the instance's **applying filetype**: "snippets for tex, and anything offered in a tex buffer" (D2).

The applying filetype is the first of the instance's registered filetypes in `E`'s order, which is the one through which it reaches this buffer. It never depends on whether a plugin or LuaSnip's cache files one object under several filetypes. So a snippet that a pack adds to both tex and markdown, as one object, is not switched off in markdown by NoetherVim's tex default.

0. **Replaced.** If a copy of its identity is `on` and applies in the context (§12.2), the result is `replaced`. This beats every layer.
1. **General state.** Among the matching records without `kind`, the winner is decided by these keys, in order:
   1. **Level:** entry 4 > file 3 > collection 2 > tier 1.
   2. **`ft`:** a record with an `ft` qualifier beats one without.
   3. **Layer:** the higher layer wins.
   4. **Off over on:** decides every remaining tie.

   No matching record → `on`.
2. **Autosnippet gate.** For an autosnippet, the instance also needs the gate to be on, unless step 1 was decided by one of your **entry** records (switching one snippet on yourself is consent enough). The gate is resolved the same way among the `kind = "auto"` records (tier and collection targets); with no gate record it is on. File and collection choices never open the gate: only a collection's `on+auto` (§15.4) or your entry record does.
3. **Result.** `on` or `off` decides Tab. The menu shows an instance that is `on`, not `hidden`, not shadowed, and not a suppressed repeat (§10).

**Examples:**
- `{tier = plugin, ft = tex, off}` (default) and `{collection = friendly, ft = tex, on}` (yours): friendly is on for tex and in tex buffers, and its autosnippets stay off through the gate.
- A file off and one entry in it on: the entry is on.

### 9.3 The policy file

**Path and absence.**
- Chosen by the host. NoetherVim uses `<config>/snippet-policy.json`, beside `lazy-lock.json`.
- When standalone, `nil` means the default `stdpath("config") .. "/snippet-policy.json"`; `false` means no file.

**Encoding** (deterministic):
```json
{
  "version": 1,
  "migrated": [
"sha256:…"
  ],
  "records": [
{"collection":"NoetherVim-tex/acronyms","state":"on"},
{"collection":"friendly-snippets","file":"snippets/markdown.json","name":"Insert bold text","state":"off"},
{"collection":"friendly-snippets","ft":"python","state":"off"}
  ]
}
```
- `migrated` and `records` are always written; an empty one is written `[]` on its header line (`"migrated": [],`). Non-empty, each element is on its own line, as above. Unknown top-level members follow `records`, sorted by byte order, each on its own line as `  "key": <value>`.
- Fields are always written in this order: `tier, collection, file, name, trigger, nth, hint, ft, kind, state`.
- Records are sorted by that tuple, without `hint` and `state`, one per line, and the file ends with a newline.
  - An absent field sorts before any value.
  - All string comparison is by **byte order**, never `strcoll`, so every build orders alike.
  - Ties (duplicate selectors, invalid records) break by `state`, then by the record's raw line.
  - An invalid record sorts by the same tuple, a field of the wrong type counting as absent. Since `tier` comes first, every collection record sorts before every tier record (pinned by F-ENC).
  - `_` fields are written sorted, after the known ones.
  - `hint` is written as `{"trigger":…,"nth":…}`, in that order.
  - Hex escapes are lowercase.
  - The example's layout (header lines, one record per line, `]` and `}` on their own lines) is normative.
  - `nth` sorts as a number.
  - `file` always uses `/`.
- Strings are written by snipdex's own pinned canonical JSON writer (§12.3), never by `vim.json.encode`, whose key order and escaping are not specified.
- `migrated` holds the converter's processed hashes (§17), sorted, one per line.
- Duplicate selectors (after a hand merge) are valid, and resolve off over on (§9.2).
- `ft = "all"` in a record is invalid; "every filetype" is written as no `ft`.
- **Selector equality** covers the target fields, `ft` and `kind`.
- **Invalid records**, and unknown top-level members, are kept as their **raw text** (so a value the writer cannot produce, such as a float, boolean, null or object, survives a rewrite unchanged), ignored, and listed in health. Raw text is kept minified: whitespace outside strings is dropped, everything else is byte for byte, so a file snipdex wrote round-trips exactly. `_` fields' values are kept the same way. A file with no `version` is damaged (§9.3). Examples: `kind` on an entry, a `trigger` without `nth` (or `nth` without `trigger`), `name` and `trigger` together, a `trigger` without `file`, a `hint` that is not exactly `{trigger, nth}` or sits on a record without `name` and `file`, a `file` that is absolute or holds `..` or `\`, `ft = "all"`, a field given twice, an unknown field, or an unknown value of a known field (a new `state`, say).
- **Compatibility** (format version 1, §9.7):
  - `version` is the **lowest snipdex format version that can read the file**. A writer writes the lowest version able to express what the file contains.
  - **A reader that finds a higher `version`** treats the file as damaged: it applies the last good copy and refuses actions, saying the file was written by a newer snipdex. It never writes to the file, so an older machine cannot strip or downgrade what a newer one wrote.
  - **A record with an unknown field is invalid, not widened.** That is why the previous rule matters: a field added later that narrows a record (an `except`, say) can never be silently ignored and make the record apply more widely than it was written.
  - **Fields whose name starts with `_`** are informational: kept, written after the known ones, ignored by resolution, and never a reason to mark a record invalid.
  - **Unknown top-level keys** are kept verbatim.

**Actions** (`C.set`; every key in the picker and the collections view). This is the algorithm.

**Terms.**
- **An action is judged exactly as its row is displayed.**
- **Action context `c`** (an `F` and `E`):
  - for a row, the row's context (§15.4);
  - in the collections view, the origin's;
  - for `<A-f>`, `F = {x}`.
- **Members of `S` in `c`.**
  - For a row action: the row's own (kept) instance.
  - For an entry selector given through the API: its kept instances registered for a filetype in `c.F` or `all`.
  - For tier, collection and file selectors: the catalog's (file, filetype) pairs of `S` with filetype in `c.F` or `all`. A runtime collection's pairs are (none, filetype) for each filetype it has added to. These are known before anything loads, so a collection that is off and not loaded (`acronyms`) can still be switched.
- **Broad state of a member**, with `c`'s `F`, over layers 1–3, consulting only records at `S`'s level **or broader**. Your narrower records are exceptions: never consulted here, never removed.
  - **An entry:** §9.2 steps 1 and 2. When an autosnippet is off only through the gate, the deciding record `w` is the gate's winner.
  - **A tier, collection or file selector without `kind`:** §9.2 step 1 only. These switches never touch the gate.
  - **A `kind = "auto"` selector:** the gate's own resolution only.

  The result is on or off plus `w`. "No record" counts as a `w` without an `ft`.
- **Records at `S`.** Your policy-file records with `S`'s target and `kind`, and:
  - when `S` has no `ft`: any `ft` that matches one of the members by §9.2's rule (in `c.F`, or the member's applying filetype);
  - when `S` has an `ft`: exactly that `ft`.

  For an entry, a record in the other key form that resolves to the same snippet also counts.

**`C.set(S, want, c)`:**
1. If the policy file cannot be written, refuse (D12, below).
2. If `S` is an unnamed entry, refuse with its cause and offer its file or collection.
3. If `S` has no members in `c`:
   - for a tier, collection or file selector, ask for one of the filetypes it serves, then continue with `S.ft` set to it and `c` as `F = {that filetype}`;
   - for an entry, refuse ("not available here").
4. If every member's broad state already is `want`, change nothing. The answer is "already <want> here", with the reason and where it differs elsewhere ("already off here (default·tex); still on in markdown, python: switch it from there").
5. Remove the records at `S` whose state is **not** `want`. Records at `S` that already say `want` stay, so pressing "off" can never switch anything on elsewhere.
6. Let `M` be the members whose broad state is still not `want`. If `M` is empty, stop.
7. Take `w` from the first member of `M` in `E`'s order, and write `{S, ft = S.ft or w.ft, state = want}`. That is D7: a switch reaches as far as what it overrides.
8. **Return per selector:**
   - what was removed and written;
   - **the reach in words**, computed from the removed and written records together: "everywhere" if any of them has no `ft`, otherwise the filetypes they name, with the direction actually changed ("on in tex only", "off everywhere", "on everywhere except tex");
   - your records that still make part of `S` differ: narrower ones, and same-target ones for other filetypes ("h1 stays off: your choice"; "still on in tex: your choice there").

An author-hidden snippet is already on, since it expands on Tab. `<C-y>` on one answers "on; its author keeps it out of the menu". Snipdex never unhides (today's rule, `snippets/engine.lua:82`).

**Properties.**
- Narrower choices of yours are never consulted, removed or overridden by a broader action; they are reported.
- **Round trip:** Off then On, or On then Off, in the same context restores `S`'s state in `c`. It restores the policy file byte for byte when step 5 of the first action removed nothing (S05, S06, S07, S58).
- **Multi-select:** rows are applied in list order, each judged on the state the earlier rows left, and the file is written once. Results are per row. Only step 1 refuses the whole batch; an unnamed row is refused alone. Steps 4 and 5 make the outcome independent of the order of the rows (S69).
- **Row keys target the entry.** There is no alias level (§24 R4-U5).

**Refusals** (D12). An action that cannot be saved changes nothing. Its result says why and what can be saved instead:
- an unnamed snippet: "switch its file or collection";
- `NOETHERVIM_NO_USER`: "your config is off";
- a damaged file: "fix line N of snippet-policy.json";
- an unwritable file: "the config directory is read-only".

A key press is **always** answered. The once-per-session rule is only for notices nobody asked for (§14).

**Feedback.**
- `<C-y>` on a `replaced` snippet names the copy.
- `<C-y>` on a `shadowed` one names the winner.
- Switching on a collection or a file whose autosnippets stay held back says so (`<C-y>` on a collection, `<A-y>` on a file).

**Reading and writing.**
- **Re-read** on startup, on FocusGained, when the picker opens, and before every write.
- **A write:**
  1. merges into the freshly read file;
  2. resolves the **real path**, so a stow-style symlink stays a symlink;
  3. writes a temporary file beside it and renames it into place.
- **Two instances** changing the same selector: the later write wins.

**A damaged file** (a parse error or merge-conflict markers):
- it is **not moved**, since it is tracked in git;
- you are warned once per damage, with line and column, and conflict markers are named as such (the same damage read again is not announced again; a different one is);
- the last good copy (`stdpath("state")/snipdex/last-good-policy.json`) is applied;
- actions are refused until the file parses.

**Not writable** (a read-only directory): every action is refused with its reason. Only the unprompted notice that the file is not writable is said once. Under `NOETHERVIM_NO_USER` the file is neither read nor written.

### 9.4 The host config (NoetherVim `config.lua`)
```lua
snippets = {
  tiers = { ["luasnip-latex-snippets.nvim"] = "curated" },          -- D8; restart to apply
  third_party = { autosnippets = false, on_curated_filetypes = false },
}
```
- **`tiers`** promotes a collection. It then counts as curated:
  - it ranks with NoetherVim's by its own priorities;
  - the plugin-tier defaults no longer apply to it, so it is on in curated filetypes with its autosnippets;
  - it does **not** add curated filetypes (§15.3).
- **`third_party`** adjusts the host defaults.
- **`snippets_disabled`** is read for one release, with a deprecation notice, and moved into the policy file by the converter (§17). It is not a layer.

### 9.6 Pending and orphaned records
- **Pending** (kept, shown as "waiting for <plugin>", never pruned) when any of these holds:
  - the record's plugin is not installed;
  - its collection is `@user/<label>` and that root is not registered yet (it registers from NoetherVim-tex's `setup()`);
  - its plugin is installed but has no conventional collection, so it may add snippets from code later;
  - its plugin's manifest was skipped (malformed, or of a later version). It stays skipped even when the plugin then loads its own snippets, which are unnamed;
  - its collection is a manifest entry in a format this snipdex does not know;
  - its file was loaded from a directory that is no declared root (a plugin or your config calling `from_lua.lazy_load` on a non-convention directory, as NoetherVim-tex does before its manifest lands). Such snippets are unnamed, with the cause "outside a declared root" and a health hint naming the directory. They belong to the main collection of the plugin whose directory holds the file, or to `@user` when none does.
- **Not loaded yet:** a record for a file the catalog lists but no buffer has loaded is neither pending nor orphaned. It is judged when the file loads (`resolve` answers `unloaded`).
- **Orphaned:** the plugin's collections are known and the collection id, file or key no longer exists. Orphaned records:
  - are kept;
  - are listed in health with their line in the policy file;
  - are listed in the collections view's "orphaned choices" group, where a key deletes them;
  - are named once per session when first detected (§14, notices).

### 9.7 Format version 1

These rules are **the format**: what a stored record or link means. They change only with a format version bump, and a converter for older files:
- identity and resolution: §7.1–7.3, and the selector forms in §5;
- resolution: §9.2 steps 0–2, the four tie-break keys, the `ft` rule with the applying filetype, and the gate with its entry-record bypass;
- the policy file's encoding and compatibility (§9.3);
- what a copy replaces (§12.2), the link's shape and the hash schemes (§12.1, §12.3);
- the manifest (§6.3);
- `curated` patterns: an exact collection id, or `<plugin>/*` for every manifest collection of a plugin, not including the main collection, which is named on its own. `tiers` takes exact ids only;
- how `@user/<label>` labels are derived and checked (§6.4).

These are **not** part of the format and may change in any release:
- §9.3's actions, including D7's `ft`-copying;
- tier offsets;
- shadowing and repeats (§10);
- the interface.

They decide what gets written, not what a written record means.

**When the format freezes.**
- A format change is expensive only once files exist in the wild. Until the first release no user holds a policy file, a copy link or a manifest, so a correction before then costs code and tests, not migrations, and needs no version bump.
- So format version 1 is **pinned by tests**, not by prose. The F-tests (§21.5a) are written in Phases 1–3 with golden byte-level vectors (hashes, encodings, sort orders). Implementation will expose any remaining ambiguity sooner and more reliably than another reading would.
- It is **frozen** at the Phase 9 gate, after one last narrow review of this surface against the code as built.
- One exception before then: your own policy file from Phase 8 dogfooding. A correction after that gets a one-line migration in the converter.

## 10. Precedence and shadowing

### 10.1 Tiers as priority offsets
- The intake hook sets each instance's priority to `offset(tier) + clamp(p, 1, 9999)`, where the offsets are:
  - plugin: 0;
  - curated: 10000;
  - user: 20000.
- Each collection's internal ordering survives (NoetherVim-tex's catch-all at 100 stays lowest among curated). No plugin can outrank your snippets on Tab, whatever priority it sets.
- Among curated collections, their own priorities decide. luasnip-latex-snippets adds with `default_priority = 0`, so even when promoted it loses collisions with NoetherVim-tex; to prefer it, switch off NoetherVim-tex's colliding snippets (S37).
- **Verified (S1):** your `b` (21000) expanded ahead of friendly's `b` (1000) and of a fixture `b` with `luasnip.priority = 5000`.
- **NEWS:** a snippet of yours whose explicit priority is below 1000 used to lose to NoetherVim's; it now wins. Health lists such snippets.
- **The menu order is not a guarantee.**
  - blink computes `sortText` per filetype cache (`sources/snippets/luasnip.lua:97-107`), and its score includes frecency and proximity.
  - NoetherVim's `max_items = 8` cap applies after sorting.
  - The guarantee is Tab; shadowing keeps losers out of the menu.

### 10.2 Shadowing
In a context, instance `L` is **shadowed** by instance `W` when all of these hold:
- both apply, and both are `on`;
- `W`'s tier is higher than `L`'s;
- both triggers are literal and equal;
- `W` is **unconditional**: its unwrapped `resolveExpandParams` closes over `condition = nil` and `user_resolve = nil`;
- `W` is visible in the menu: not `hidden`, and its unwrapped `show_condition` is LuaSnip's shared default;
- `W.wordTrig` is not stricter than `L.wordTrig`;
- if `L` is an autosnippet, `W` is one too.

A shadowed instance leaves the menu, and its row reads `shadowed` with "by <W>". A multi-prefix entry's row reads `shadowed` only when every alias is; an alias shadowed alone is named in the row's notes, and the others stay offered. When `W` would shadow `L` except that `W` is conditional, `L` stays and its reason is `may lose` ("may lose to <W> where its condition holds"). Health lists both.

**Verified (S10):**
- Every generated closure carries both upvalues by name (`nil` when absent), including after `vim.loader`'s bytecode cache.
- On NoetherVim-tex, 57 snippets are conditional and 15 unconditional; every friendly instance is unconditional.
- The default `show_condition` is one shared function.

### 10.3 One instance per identity per context
One identity may have several live instances that apply: a file registered for a filetype and `all` (G6), a collection registered twice (for example by a leftover `from_vscode.lazy_load()` in your config), or a stale instance a LuaSnip watcher re-added under an old key.
- Exactly one is **kept**: the first by `E`'s order of its filetype, and among those of one filetype, the **most recently added**, so the current body always wins over a stale one.
- The aliases of one multi-prefix entry or `ms()` share an identity but are not repeats of each other: repeats are judged per identity and alias position.
- The others are *suppressed repeats*. They are out of the menu **and refused on Tab** (the `matches` wrapper, §11.1), so a stale copy can never expand, whatever LuaSnip's insertion order.
- This is decided after state, among instances that are `on`.
- Health flags external registrations and stale repeats.

### 10.4 Collisions within a tier
- Nothing is hidden automatically.
- Health reports each collision with the instance that actually wins on Tab: priority, then `E`'s order, then insertion order (G7).
- A winner is *undetermined* only when it comes down to insertion order within one filetype. Inside one JSON file that order is random per process (G4).

### 10.5 Evaluation and caching
- State, shadowing and repeats are computed when the menu or Tab asks (§11.1).
- They are cached per (`F`, `E`), under a generation counter. The counter is bumped by:
  - any load or invalidation;
  - any policy-file read that changes something;
  - any `add_user_root`;
  - a `filetype_extend` change, which changes `E`. A window's context is keyed by its buffer, cursor, change tick and the redirects of its filetypes, so an extension takes effect without an edit.
- Cost: **spike S6**.

## 11. Applying state (the adapter)

### 11.1 Mechanism A (verified, S1)
The intake hook installs two wrappers on each instance with `rawset`, built from `originals`, closing over the instance object:
- **`show_condition`** → `function(ltc) return snipdex.visible(inst) and orig(ltc) end`.
  - blink copies this function into its cache when it builds it (`luasnip.lua:116`) and calls it on every request (`:133`). The wrapper is in place before any cache can be built.
  - `visible` evaluates the current window's context: on, not hidden, not shadowed, not a suppressed repeat, not replaced.
- **`matches`** → `function(self, ...) if not snipdex.expandable(inst) then return nil end return orig(self, ...) end`.
  - LuaSnip calls `matches` on Tab, for autosnippets, in `expandable()`, and from blink's `execute`.
  - It wraps `matches` rather than `resolveExpandParams`, because a duplicate's `matches` calls the original's (G12).
  - `expandable` means on, not replaced, and not a suppressed repeat (§10.3). Author-`hidden` snippets expand, as LuaSnip intends.

A change of state touches only snipdex's tables; both functions compute state on the spot when it is not cached.

**Menu accepts (G17).** blink's `execute` expands an accepted item even when `matches` refuses it. If blink's `use_show_condition` were off, an off snippet could then be listed and accepted with `<CR>`, `<C-y>`, or Tab in the `supertab` style.
- So the host's item filter also drops items snipdex does not show: NoetherVim's existing `transform_items` calls `C.visible_id(snip_id)`. It runs on every new provider list (`list.lua:95`), so `execute` only ever receives filtered items.
- That holds unless you replace NoetherVim's `transform_items` with your own. Health checks that NoetherVim's filter is the one installed, and warns if `use_show_condition` is also off.
- Within one completion context blink reuses the already-filtered list, so a change takes effect at the next context, as with `show_condition`.

**Author-hidden snippets** stay as their author made them: expandable on Tab, absent from the menu (blink drops them when it builds its cache, `luasnip.lua:95`). Snipdex never unhides one, and never calls `refresh_notify`.

**Verified in S1** with blink 1.10.2's own LuaSnip source:
- switching friendly's `h1` off removed it from the next menu with no refresh, and Tab no longer expanded it;
- switching it on restored both;
- the same held after `h1` had been expanded once, and for the multi-prefix `italic`.

Round 2's `originals` build was verified for all four instance kinds, including duplicates made after cleanup.

### 11.2 Invalidation
`Snippet:invalidate()` is used only for snippets that are truly gone (§8.4).

## 12. Copies

One model for every original.

### 12.1 Creating a copy
- **Destination** (D10): the buffer of `<config>/LuaSnip/<ft>/<plugin-slug>.lua`, unsaved, so `u` takes it back.
  - `<ft>` is the filetype of the row you acted on.
  - The slug is the plugin part of the collection id (the manifest `name`, else the install name), lowercased: `noethervim-tex.lua`, `friendly-snippets.lua`.
  - A new file starts as `return {` / `}`; the header and helpers go above the `return`.
  - LuaSnip loads `<ft>.lua` and `<ft>/*.lua` side by side (`loaders/util.lua:91`, verified).
- **From a Lua original,** today's extraction moves to snipdex:
  - the call, and the top-level locals it uses;
  - autosnippets go into the second returned table, or gain `snippetType = "autosnippet"`;
  - indentation is converted;
  - a copy already inserted but not yet saved is found, not duplicated.
- **From a JSON original:** `replaces({…}, parse(ctx, <body>, { trim_empty = false, dedent = false }))`, with `ctx = { trig = <prefix>, name = <key>, dscr = <description, or the key when there is none> }`.
  - `parse` and `ms` are in LuaSnip's default snippet environment (`default_config.lua:98`); `ls` is not, so the copy never names it (round-6 probe `lsenv.lua`).
  - The third argument matches how from_vscode parses (`from_vscode.lua:14-25`). `parse_snippet`'s defaults trim and dedent, which changes 199 of friendly's 6,343 bodies; react-es7's `useEffect` loses its trailing empty line (round-5 probe `copyexp.lua`).
  - The entry's `luasnip` fields are carried into `ctx` (`wordTrig`, `priority`, and `autotrigger` as `snippetType = "autosnippet"`, the singular spelling LuaSnip normalises, `snippet.lua:216-229`), so it expands as the original did (`from_vscode.lua:91-103`).
  - For several prefixes, the copy is `ms({ {trig = p1}, {trig = p2}, common = ctx }, parse(nil, <body>, { trim_empty = false, dedent = false }))`. **Verified (S13 core):** both aliases expand.
  - **The body is first sanitised as LuaSnip's parser does** (every `\r` removed, `util/parser/init.lua:36`), because a long string would turn a lone `\r` into `\n`. 34 friendly bodies hold carriage returns (S13).
  - **The body goes into a Lua long string** with one extra leading newline, which the long string drops, so a body that starts with a newline (19 friendly bodies) survives.
    - Its level is chosen over `body .. "]"`, above any `]=*]` that string contains. 12 friendly bodies contain `]]` or `]=]`, and 61 end in `]`, which would otherwise close the string early.
    - Verified over all 6,343 friendly bodies: 0 failures (round-6 probe `longstr_fix.lua`).
- **Name clashes.** A copy whose `name` already exists in the target file gets a suffix (`Itemize (2)`), because friendly's two LaTeX files share five keys. The link still names the original.
- **The link:** `replaces({ collection, file, <key fields>, hint, hash = "snipdex1:sha256:…" }, snip_or_ms)`.
  - Its fields are exactly `collection`, `file`, the entry's key (`name`, or `trigger` and `nth`), `hint`, `hash`, and `_`-prefixed ones; it must name one snippet (an entry, §5). Snipdex writes them in that order, as a one-line Lua table: `{ collection = "…", file = "…", name = "…", hint = { trigger = "…", nth = 1 }, hash = "…" }`.
  - A JSON copy's context is written `{ trig, name, dscr }`, then `priority`, `wordTrig` and `snippetType` when the entry's `luasnip` fields set them; for several prefixes, each alias is `{ trig = p }` and the rest goes in `common`.
  - **Compatibility:** as for records, a link carrying an unknown field whose name does not start with `_` replaces nothing, and is reported. So a link field added later to narrow what a copy replaces can never be ignored by an older snipdex and widened (test F-LINK).
  - New copies add a header when it is missing:
    ```lua
    local ok_sd, sd = pcall(require, "snipdex")
    local replaces = ok_sd and sd.replaces or function(_, snip) return snip end
    ```
    The `pcall` matters: a copy file outlives snipdex, P4 forbids rewriting it, and with snipdex absent the snippets still load, as plain snippets of yours.
  - JSON copies also bind, when the file does not define them, `local parse = require("luasnip").parser.parse_snippet` and `local ms = require("luasnip").multi_snippet`. These are LuaSnip's public names (`luasnip/init.lua:1385-1387`), so the copies do not depend on your `snip_env` or on LuaSnip's internal module paths.
  - It is recorded in a side table keyed by the object; the hook gives it to every child instance.
  - **Old-shape links** `{ owner, file, trigger?, nth?, line?, ft? }` resolve by the old rules (§17 step 2). They have exactly those fields (and `_`-prefixed ones); any other field, a format-1 one included, makes the link replace nothing, so the two shapes can never be mixed into a wider link:
    - no `trigger` replaces every snippet in the file;
    - a trigger that matches several snippets replaces them all;
    - `ft` and `line` are honoured.

    Every original they resolve to reads `replaced`.
  - `require("noethervim.snippets").replaces` stays as a **permanent** one-line shim forwarding to snipdex's, because existing copies require it and a missing module would stop the whole file loading.
- **Refused** under `NOETHERVIM_NO_USER`, and for snippets built in a loop or helper with no literal call, or added at runtime. Those open the source and say why.

### 12.2 What a copy does
A copy that is `on` **replaces its original wherever the copy applies** in the context. A JSON original that serves markdown and rmd, copied from a markdown row, stays live in rmd buffers until you copy it there too.

### 12.3 Staleness
- **Hashes** carry their scheme: `"snipdex1:sha256:<hex>"`, the hex exactly 64 lowercase digits; anything else is an unknown tag.
  - A later snipdex keeps every older scheme's normaliser and compares under the stored tag.
  - An unknown tag reads `untracked`, never `expired`.
  - Scheme `snipdex1` is:
    - **A Lua original:** the call's tokens under LuaJIT 2.1's lexer, joined by single spaces, after these normalisations:
      - comments and whitespace are dropped;
      - each string token is replaced by the canonical JSON of its **decoded value**. Decoding covers `\ddd`, `\x`, `\z`, `\u{}`, a long string's dropped first newline, and newline normalisation, so `'x'`, `"x"` and `[[x]]` hash alike;
      - `f"s"` and `f{…}` are hashed as `f("s")` and `f({…})`;
      - a `;` table separator is hashed as `,`;
      - a trailing separator before `}` is dropped;
      - number tokens stay as written.

      So stylua changing quotes, spacing, call parentheses (`{t '\\mapsto'}` → `t("\\mapsto")`, the style of `math.lua:272`, which NoetherVim-tex's `.stylua.toml` leaves at stylua's default) or trailing commas does not expire copies. Stylua removing redundant parentheses around expressions is not covered. F-HASH pins the scheme with golden hex vectors.
    - **A JSON original:** the entry in canonical JSON:
      - keys sorted;
      - `prefix` always an array;
      - `body` always an array of lines: a string body is split on `\n`; an array body is joined with `\n` and split again, so `["a\nb"]` and `["a", "b"]` hash alike;
      - `description` a string or absent; an array `description` is joined with `\n`;
      - a `luasnip` table with sorted keys;
      - an empty object stays `{}` and `null` stays `null`;
      - integers as written; a non-integer, or an integer of 2^53 or more, in its shortest exact form (`%.17g`).
  - **Canonical JSON** is snipdex's own writer, used everywhere snipdex writes or hashes JSON (§9.3):
    - no insignificant whitespace;
    - strings escaped as `\"`, `\\`, `\n`, `\t`, and `\u00xx` (lowercase hex) for every other control character, U+0000–U+001F and U+007F; everything else, non-ASCII UTF-8 and `/` included, is written as is;
    - integers without a fraction;
    - no other number forms. On reading, a number that is not an exact integer (a fraction, an exponent, or 2^53 or more) is kept as written, so where a field needs an integer (`nth`) the record is invalid and survives unchanged.
- **When checked:** in the reload pass (§8.4), and whenever an original's file loads. That covers a dev checkout updated with `git pull` outside lazy.
- **Expired:** the original's hash differs from the stored one.
  - One notice per session: "N snippet copies are out of date. SearchLeader+cs, then `<A-o>`."
  - The picker offers **diff** (your copy against the original's current text, from `C.original`) and **acknowledge** (rewrites the stored hash in the buffer, unsaved).
  - Changes to helpers the original calls are not detected (documented).
- **Orphaned:** the original no longer resolves while its plugin's collections are known.
  - Your copy keeps working, and you are told once a session.
  - If the plugin renamed the snippet, the renamed original is live beside your copy, and the notice says so.
  - **Unlink** (`<A-a>` on an orphaned copy) removes the `replaces(...)` wrapper in the buffer, unsaved, leaving a plain snippet of yours.
- **Identical:** your copy's hash equals the original's. Restore is offered.
- **Pending:** the original's plugin is not installed, or its file has not loaded yet; judged when it loads. **Invalid:** a link that replaces nothing (§12.1, F-LINK), reported in health.
- **Identical** is judged by comparing the copy's expression with what a fresh copy of the current original would hold, under the token normalisation above.
- **Untracked:** a link without a hash (today's copies, the old shape) is never `expired`. It reads `untracked` (reason column, and listed by `<A-o>`), health counts these copies, and `<A-a>` records the original's current hash, after which it is tracked like any other. On an old-shape link, `<A-a>` rewrites it as a format-1 link to the one named snippet it resolves to; it is refused when it resolves to several.
- **Restore:** the picker deletes the copy's block in the buffer, unsaved; saving restores the original.

## 13. File protection

- **Your files:** editable.
- **An installed plugin's files:** `readonly` and `nomodifiable`, unless the buffer already holds changes, in which case only `readonly` (today's behaviour).
- **A dev checkout's** (a `dev` plugin, or any outside the manager's install root): `readonly`, so `:w!` still writes.

The rule:
- applies to files that belong to a collection: snippet files of both formats, `package.json`, `snippet-collections.json`;
- excludes LuaSnip's own source tree;
- is decided on `BufReadPost` (registered by `C.setup()` at startup) from the owning plugin's directory and its discovered collections;
- reapplies on `:edit`.

Snipdex fires `User SnipdexFile` with `{ buf, access, collection, file }`. NoetherVim adds the keys and its once-only notice.

## 14. Public API (snipdex)

```lua
local C = require("snipdex")
C.setup({                            -- at startup; cheap
  user_root = path|false|nil,        -- nil: stdpath("config").."/LuaSnip"; false: none
  policy_file = path|false|nil,      -- nil: stdpath("config").."/snippet-policy.json"; false: none
  host_config = function() return { tiers = {}, third_party = {} } end,
  host_defaults = function(catalog, host_config) return records end,
  curated = { "NoetherVim-tex", "NoetherVim-tex/*" },
  protect_files = true,
})
C.attach()                           -- from LuaSnip's config, before any load; may stand down
C.active()                           -- true once setup() ran
C.claims(dir)                        -- true only when setup() ran and a manifest or convention at realpath(dir)
                                     --   yields at least one collection (not counting snippets the plugin
                                     --   loads itself or adds from code); runs that plugin's discovery
                                     --   synchronously if needed (§16)
C.add_user_root({ path, label? })  -- label derived and checked when absent (§6.4)
C.collections({ win = w })
  -- per collection: id, tier, label, format, loaded, files, has_auto,
  --   state, reason and gate state in w's context (collection level or broader, §9.3),
  --   per-filetype states, pending/orphaned records
C.snippets({ win = w } | { ft = x }, filter?)
  -- evaluated in window w's context, or as F = {x}, E = redirect({x, "all"}).
  -- filter = { collection?, file?, only = "changed"? }
  -- → SnippetInfo[]: identity|unnamed cause, instances, ft(s), trigger(s), kind, tier,
  --   pattern, state, reason, winner record, shadowed_by, replaced_by, may_lose_to,
  --   source{file,line}, copy{expired, orphaned, identical}
C.load(collection, ft?)
C.set({ { selector, ctx = { win = w } | { ft = x } }, ... }, "on"|"off")
  -- each selector in its own context; the file is written once
  -- → { saved = bool, refused = cause?, alternative = selector?,
  --     changed = { on = n, off = n }, removed = records, written = records,
  --     still_differs = records }
C.copy(identity, ctx)      -- → { path, line } | { refused = cause }
C.restore(copy_identity)   -- → { path, line }; takes the copy's identity (one original may have per-filetype copies)
C.acknowledge(copy_identity) -- → { path, line }; on an orphaned copy: unlinks
C.original(identity)       -- → { text = lines, file, line } of the current original
C.replaces(link, snip_or_ms) -- the wrapper copies use (§12.1)
C.visible_id(snip_id, win?) -- for the host's completion filter (§11.1)
C.audit()                  -- { collections, records = { pending, orphaned, invalid },
                           --   copies = { expired, orphaned, identical }, collisions, may_lose,
                           --   runtime_credited_to_user, low_user_priorities,
                           --   unnamed = { [cause] = n }, checks = { store_source,
                           --   show_condition, hook, stood_down = reason? } }
C.access(path)             -- "yours"|"installed"|"checkout"|nil, collection
C.is_pattern(snip_id)
C.migrate(inputs)          -- the converter's core (§17) → report
-- events (User):
--   SnipdexChanged  { generation, what = "policy"|"load"|"copy" }
--   SnipdexFile     { buf, access, collection, file }
--   SnipdexNotice   { kind = "expired"|"orphaned"|"new_collection_off"|"refused"|
--                            "damaged"|"converted"|"deprecated"|"stood_down", items }
```

**Notices.**
- These are notices nobody asked for. A key press's result is always returned to the caller and always shown (§9.3).
- Snipdex emits each notice **once per (kind, item) per session**, and owns that deduplication.
- `new_collection_off` covers a collection that is held back in any way: off in a curated filetype, **or** its autosnippets held back by the gate.
- On the first run after upgrading, collections whose effect changed are listed once, in the converter's summary or, when the converter does not run, in one `new_collection_off` notice. Examples: friendly starts loading outside tex; luasnip-latex-snippets stops in tex.
- It also owns `new_collection_off`'s per-machine bookkeeping in `stdpath("state")`. It derives "off by default" from layers 1 and 2, which it has through `host_defaults`.
- The host renders every event it receives, in its own words and naming its own keys.
- When the converter runs, its summary is the only migration notice. `deprecated` (for `snippets_disabled` and NoetherVim-tex's options) fires only where the converter did not run, for example on a second machine whose inputs are already in `migrated`.

Nothing returned is a LuaSnip object.

**`:Snipdex`** (arrives in Phase 9, for users without NoetherVim) is a `vim.ui.select` front end on this API. It lists collections with their three-state value, then a collection's snippets with on/off, and calls `C.set`. It has no copy, diff or health views of its own; those stay with the host.

## 15. NoetherVim integration

### 15.1 `core/coding/snippets.lua`
- The LuaSnip spec, engine settings and keys are unchanged (`loaders_store_source = true` is already set).
- It adds the snippet-snipdex spec.
- **At startup** (its `startup` hook, replacing `snippets.files`): `C.setup()` with:
  - `user_root` and `policy_file` from `require("noethervim.config").user_dir()` (`false` under `NOETHERVIM_NO_USER`; R5);
  - `host_config` from `config.get().snippets`;
  - `host_defaults`.
- **In LuaSnip's `config`**, after `ls.setup()` and before any load: `C.attach()`.
- The blink `transform_items` filter calls `C.is_pattern`, and drops items for which `C.visible_id` is false (§11.1, G17).
- NoetherVim renders `SnipdexNotice` events.

### 15.2 Removed
`lua/noethervim/snippets/{engine,id,store,copy,files}.lua`. `init.lua` becomes the permanent `replaces` shim.

### 15.3 NoetherVim's default records (layer 2)
- The curated filetypes are those served by NoetherVim's own curated collections (`NoetherVim-tex`, `NoetherVim-tex/*`). A promoted collection does not add to them.
- `{ tier = "plugin", kind = "auto", state = "off" }`, unless `third_party.autosnippets = true`.
- `{ tier = "plugin", ft = ft, state = "off" }` for each curated filetype, unless `third_party.on_curated_filetypes = true`. With §9.2's `ft` rule this is D2.
- Manifest defaults (`acronyms`, `conventions` off) come from layer 1.
- **A newly installed collection that is off by default in a curated filetype** is announced once (notice `new_collection_off`, which NoetherVim renders naming `<A-c>`). Snipdex keeps the bookkeeping (§14, notices).

### 15.4 Picker (`:NoetherVim snippets`, SearchLeader+cs)
- **Scope.** It lists every loaded snippet, as today.
  - One row per (identity, filetype), showing the kept instance (§10.3); suppressed repeats and superseded instances get no row.
  - Rows whose filetype is in the origin's `F`, or is `all`, are evaluated in the origin window's context.
  - Other rows, including filetypes reached only through `filetype_extend`, are evaluated as their own filetype (`F = {ft}`).
  - Rows evaluated in the origin's context come first. The others follow, their state and filetype dimmed, since their state is what they do in their own buffers.
  - The title names the origin's filetypes and counts the rows here and elsewhere: `Snippets (tex) · 72 here, 20 elsewhere`.
  - Actions on a row use the row's context.
- **Columns:** state, reason, filetype, label (a pattern trigger shows its name), `auto`, then description or file. A reason decided by a record for one filetype shows that filetype (`you·tex`, `default·tex`).
- **File mode,** which `<LocalLeader>cs` opens in a snippet file, as today: it loads the owning plugin and filetypes, lists only that file in file order, and lands on the snippet under the cursor. A file serving several filetypes (G5) lists one row per (snippet, filetype), each evaluated as its filetype.
- **Keys** (provisional; checked against Snacks' defaults in Phase 5):

  | Key | Action |
  |---|---|
  | `<CR>` | Open the source at its line |
  | `<Tab>` | Select (multi-select, as today) |
  | `<C-q>` | Send to quickfix (as today) |
  | `<C-x>` / `<C-y>` | Off / on (§9.3, D7) |
  | `<A-x>` / `<A-y>` | Its file off / on |
  | `<C-e>` | Edit: yours opens; a foreign snippet is copied (§12), or its copy opens |
  | `<A-r>` | Restore |
  | `<A-d>` | Diff an expired copy |
  | `<A-a>` | Acknowledge an expired copy; unlink an orphaned one |
  | `<A-o>` | Only changed: rows decided by a record of yours, and replaced, expired, orphaned or `may lose` rows. Defaults stay visible through the reason column, not here |
  | `<A-c>` | Collections view |

- **Collections view (`<A-c>`).**
  - **One row per collection:** tier, loaded or not, its **state as actions judge it** (collection level or broader, in the origin context), the **reason** for that state (as on snippet rows: `you·tex`, `default·tex`, `default` for a manifest's default-off), and per-filetype differences.
  - **Collections with autosnippets** show a **three-state** value: `off`, `on`, or `on+auto` (D3). `on` means the Tab snippets are on and the autosnippets are held back; `on+auto` means both are on. For example: `on · off in tex`, `on+auto`.
  - A collection that does not apply in the origin shows its per-filetype states.
  - **The three-state value maps onto `C.set` like this.** `S` is the collection, `G` the same collection with `kind = "auto"`. Each call follows §9.3, so each says how far it reached.

    | Key | Calls |
    |---|---|
    | `<C-x>` | `C.set(S, off)` |
    | `<C-y>` | `C.set(S, on)`; the gate is untouched, so the row becomes `on` or `on+auto` by the gate's state |
    | `<C-a>` on `off` | `C.set(S, on)`, then `C.set(G, on)` |
    | `<C-a>` on `on` | `C.set(G, on)` |
    | `<C-a>` on `on+auto` | `C.set(G, off)` |
    | `<A-f>` value `x` for filetype `t` | `off`: `C.set(S·t, off)`. `on`: `C.set(S·t, on)` and `C.set(G·t, off)`. `on+auto`: `C.set(S·t, on)` and `C.set(G·t, on)`. Here `S·t` and `G·t` carry `ft = t`, judged as `F = {t}` |

    **A collection whose snippets are all autosnippets** (acronyms) is offered `off` and `on+auto` only: `on` would hold back every snippet it has. `<C-y>` switches it to `on+auto`, `<C-a>` steps between `off` and `on+auto`, and `<A-f>` offers the two values. Snipdex reports this as `only_auto`, known once the collection has loaded; the view loads it first, as `<CR>` does (agreed 2026-12-16, after S59).

    **Reach of `<C-a>`.** The gate's default has no `ft`, so `<C-a>` reaches everywhere the collection is on. This is intended, and the result says so: "on in tex; autosnippets on everywhere it is on". It restores luasnip-latex-snippets in one press on upgrade day, in tex and in markdown.
  - **Keys** (the same as the snippet list):
    - `<C-x>` / `<C-y>`: off / on, judged in the origin context (§9.3). On a collection that does not apply here, they first ask which filetype;
    - `<C-a>`: autosnippets on/off (the `kind = "auto"` selector), stepping between `on` and `on+auto`. From `off` it goes straight to `on+auto`: the collection on, then its autosnippets on;
    - `<A-f>`: for one filetype. It asks for the filetype (the collection's, with the origin's first; never `all`), then for `off`, `on` or `on+auto`;
    - `<CR>`: opens the snippet list filtered to that collection, loading it first if needed. That is how you preview `acronyms` before switching it on.
  - Unloaded collections and filetypes appear only here.
  - A final "orphaned choices" group lists orphaned policy records, with a key to delete one.
- `<C-o>` (copy a config entry) is gone, and there is no session key (D12).

### 15.5 `:LuaSnipEdit`
Kept, reading the catalog, with today's behaviour:
- your files first;
- plugin files read-only;
- `(new)`, `(not loaded)` and `(syntax error: none of it loads)` tags;
- asks before creating a file;
- warns when the buffer has no filetype.

### 15.6 Health
- **Stand-down reason**, first, if any.
- **Collections:** tier, state, and counts on / off / shadowed / unnamed.
- **External registrations** (§10.3).
- **Records:** pending, orphaned (with their policy-file line), invalid.
- **Copies:** expired, orphaned, identical.
- **Unloadable user files.**
- **Collisions:** undetermined within a tier, and `may lose` across tiers.
- **Your low priorities:** your snippets with an explicit priority below 1000.
- **Runtime adds credited to `@user`**, with their call site.
- **Unnamed snippets by cause,** linking #1451 only for its own cause.
- **jsregexp.**
- **The attach checks** and `use_show_condition`.
- **The policy file:** path, validity, writability, and whether the last good copy is in use.
- **Unmapped VS Code language ids.**

### 15.7 vim.snippet sessions
Neovim 0.11+ maps `<Tab>` to `vim.snippet.jump` when a session is active, and blink's `fallback` runs it (`keymap/fallback.lua:13-31`). **Verified (S11):** `vim.snippet.expand('a${1}b${2}c')`, then `X<Tab>Y`, gives `aXbYc` with blink's buffer-local Tab active, and a plain Tab still inserts a tab. No change is needed; S25 keeps it.

### 15.8 Config, docs and tutor
- **Config:** `types.lua` gains `snippets = { tiers, third_party }`; `snippets_disabled` is marked deprecated.
- **Vimdoc** is rewritten, keeping today's promise that a saved snippet file works at once in every running instance.
- **The model in user docs:**
  1. Everything is on unless a choice says off.
  2. The most specific choice wins: a snippet, then its file, then its collection. At the same level, a choice for one filetype beats one for all.
  3. Your choices beat NoetherVim's defaults (plugin snippets off in tex). Autosnippets are sentence 5's business.
  4. A switch reaches as far as the reason it overrides: if the row's reason ends in `·tex`, the switch is for tex only; otherwise it is for everywhere. File and collection switches look past your choices on single snippets, and name them. Every switch tells you how far it reached.
  5. A plugin's autosnippets fire as you type, with no Tab, so they start held back even where the plugin is on. A collection is `off`, `on`, or `on+auto`; switching one snippet on yourself is enough for that one.
  6. On Tab, when triggers collide, yours win over NoetherVim's, which win over plugins'; a snippet that can never win leaves the menu.
- **Tutor:** `tutor/noethervim-11-snippets.tutor` is rewritten, teaching the state column, then regenerated with `nvim --headless -l tools/gen-tutor-json.lua`.
- **NEWS** carries the priority note (§10.1) and the copy destination (D10). `docs/latex-setup.md` is updated (D9).

### 15.9 Lint
`tools/lint-layers.lua`: `R1_PLUGINS` is updated.

## 16. NoetherVim-tex changes

- **Manifest:** add `snippet-collections.json` (§6.3) with `"name": "NoetherVim-tex"`, a main entry without `id` (`LuaSnip/`), `conventions` (off) and `acronyms` (off). It lands only after the format freeze (§9.7).
- **Unique names:** rename the 7 snippets whose names repeat within their file (4 in `math.lua`, 3 in `acronyms.lua`). Add a test that names are unique per file, counted over both tables.
- **`setup()`:** `local ok, sd = pcall(require, "snipdex")`. When `ok and sd.claims and sd.claims(<its own plugin directory>)`, which is true only when snipdex will load at least one collection from it (a manifest it can read, or a convention):
  - skip its own `lazy_load` calls;
  - register each `extra_snippet_paths` entry with `sd.add_user_root({ path = p })`, letting snipdex derive and check the label (§6.4);

  Under a plugin manager snipdex's port does not list (a runtimepath-only dev checkout, say), `claims` is false and NoetherVim-tex loads its own snippets as today, so they are never lost between the two.
  - if `snippets = { … }` options are present and the converter did not just report, emit `deprecated` (D9; §14 notices). *As built (Phase 6):* the host emits it, since the host runs the converter and alone knows whether it just reported; snipdex's report counts already-converted inputs by source (`already_by.tex`) for this.
- **Standalone:** without snipdex, behaviour is unchanged.
- **As built (Phase 6):** the 7 renames are `square matrix`, `absolute value` (`||`), `angle brackets` (`<<`, whose description was the set's), `create superscript` (`^^`), `if and only if (maths)`, and the Tfae/TFAE variants of `the following are equivalent`. `setup()` calls `M.load_snippets()`, which returns `"snipdex"` or `"self"` (kept as `snippets_loaded_by`).

## 17. The converter

**Inputs:**
- the old toggle file (`stdpath("state")/noethervim/snippet-toggles.json`; per machine);
- `snippets_disabled` in `config.lua`, and NoetherVim-tex's `snippets = { … }` options (both travel with your config).

**Runs:**
- at the end of `C.attach()`, scheduled after the first loads, when an input is unprocessed;
- never under `NOETHERVIM_NO_USER`.

**Processed means:**
- **For inputs that travel**, `migrated` holds one hash **per old record**, over that record encoded with sorted keys. Only records not seen before are converted. So:
  - editing `snippets_disabled` later converts only the new entries;
  - a choice you changed since (including one removed by `<C-y>`) is never reverted;
  - a second machine does not convert again.
- **For the toggle file**, converted records are removed from it; the file is renamed `snippet-toggles.json.migrated` only once none remain. Before the first removal its original is copied once beside it as `snippet-toggles.json.premigration`, so nothing listed in the report (an unresolved record, say) is lost. A toggle file that holds no records is left alone.
- NoetherVim-tex's options are processed records too: each option given (`conventions`, `acronyms`, true or false) is hashed as the canonical JSON of `{ input = "noethervim-tex", option, value }`. An option not given is nothing to convert.
- Plugins installed since start are discovered and registered before records are resolved, so a record that was pending on an earlier start converts on the first start that has its plugin.
- **A record that is pending on this machine**, by exactly the conditions in §9.6 (including a file under no declared root), is **neither converted nor hashed**, so another machine, or this one later, converts it. It is retried on later starts.
- **`migrated` is never removed automatically.** Whether an old input still exists depends on what one machine can see, so a machine without NoetherVim-tex must not decide for the others. `migrated` is dropped in the release that stops reading the old inputs.

**Procedure:**
1. Load the filetypes the old records name.
2. Resolve each record with the old rules: owner, file, trigger, then `nth`, then line. A record with a trigger and no `nth` or line means every snippet with that trigger in the file, as today, and becomes one record per match.
3. Translate the result into a new selector, keeping `ft` as a qualifier when the file serves more than one filetype. `ft = "all"` becomes unqualified.
4. Merge into the policy file. **Existing records always win.** Between old inputs on a shared selector, the toggle wins over `snippets_disabled`, as before.
5. **In the same write** as the records: add their hashes to `migrated`. Only after that write succeeds, remove the converted records from the toggle file. If the policy file cannot be written, nothing is marked, and the notice says why.
6. **Paths are translated** from today's form (relative to the owner's plugin directory, `LuaSnip/tex/math.lua`) to the new one (relative to the collection's root, §7.1).
   - Today's owner `config` (paths `LuaSnip/…`) becomes `@user`, with `LuaSnip/` stripped.
   - Today's owner `absolute` becomes the `@user/<label>` root containing the path, or is reported.
   - Old-shape `replaces` links resolve `owner` against **install names**, never a manifest `name`, then take this same translation.
   - Records that now resolve to an unnamed snippet join M-DIFF's closed list as "now unnamed".

**Results by kind of old record:**

| Old record | Result |
|---|---|
| From `snippets_disabled` | Copied, so the `config.lua` list can be deleted safely |
| Toggle, off | Persistent; it now travels (decision 2) |
| Toggle, on | Persistent |
| Resolves to nothing, or ambiguous, with its plugin installed | Listed in the report; not retried |
| Its plugin or root pending on this machine | Left unconverted and unhashed; retried on later starts |
| `nth` on a JSON file (G4) | Listed as unreliable; re-pointed by name only when its trigger leaves exactly one candidate |
| NoetherVim-tex options | Collection records |

**Afterwards:** a notice (`converted`) summarises what was converted and what was not, and says that `snippets_disabled` can now be deleted. On that start it is the only migration notice (§14).

**Guarantee, tested as M-DIFF:** on the fixture corpus, the set of snippets off before equals the set off after, minus exactly the records the report lists, by class: unresolved, ambiguous, unreliable `nth`, toggles that the old system's machine-only semantics applied differently, and snippets now unnamed. It also allows one class the other way: **newly reached**, snippets that today's system could not name (G2, such as multi-prefix aliases a whole-file record missed), which the converted record now covers. The oracle is snipdex.nvim's `tests/characterisation/today_store.json`. The test asserts equality with that closed list.

## 18. Edge-case register

| # | Case | Handling | Test |
|---|---|---|---|
| E1 | Snippets added at runtime | The plugin becomes a collection; single snippets named `{collection, name}` when unique per filetype (§7.2) | S23, S37 |
| E2 | Snippets built in loops or helpers | Named if the key allows, else unnamed; not copied | I-LOOP |
| E3 | Upstream renames a key, file, manifest id or plugin, or is forked | Orphaned, never rebound (§7.3) | S13, S32 |
| E4 | The same collection twice | One instance per identity per context (§10.3); health flags it | S47 |
| E5 | Hash order | Never used for identity or precedence | I-STAB |
| E6 | VS Code language ids that are not Vim filetypes | Reported per collection | I-LANG |
| E7 | One identity through `all` and a filetype, in either load order | Offered once | S28, S41 |
| E8 | `filetype_extend`, compound filetypes, cursor-dependent `ft_func`, code fences | `F` and `E` per §5, computed in the context's window | S48, I-FT |
| E9 | One file serving several filetypes | No filetype in identity; copies replace per context (§12.2) | I-MULTIFT |
| E10 | Third-party autosnippets | Gate off by default; switch in the collections view | S09, S38, S34 |
| E11 | Menu order and NoetherVim's cap of 8 | Not guaranteed; shadowing removes losers | S02 |
| E12 | Repeated saves; objects re-added; keyless adds | Keyed replacement, appended keyless, invalidated skipped and never re-wrapped | S43, I-READD |
| E13 | A copy that needs a removed plugin's helpers | One file per origin plugin | S31 |
| E14 | JSONC | Read leniently where LuaSnip does; a strict `.json` that fails is reported | I-JSONC |
| E15 | VS Code variables, transformations, `luasnip` fields in copies | Body verbatim; `luasnip` fields carried | S53, I-VARS |
| E16 | Fresh machine; late user roots; runtime collections before their first add | Pending, never pruned | S18 |
| E17 | Lazy events while running | One reload pass per tick | S29, S32 |
| E18 | Two instances | Policy re-read on focus, picker open and before writing; snippet files via libuv | S03, S40 |
| E19 | `NOETHERVIM_NO_USER` | `false` roots and file; actions refused with the reason; no converter | S20 |
| E20 | Damaged, conflicted, read-only or symlinked policy file | Not moved; last good copy; actions refused until fixed; symlink kept | S21, S22, S44 |
| E21 | Language servers' snippet items | Out of scope in v1 | — |
| E22 | Another plugin's `vim.snippet` session | Neovim's own Tab mapping through blink's `fallback` (verified) | S25 |
| E23 | Pattern triggers in the menu | Hidden from the menu, labelled by name in the picker | I-PATTERN |
| E24 | Cost | Discovery on demand; P8; budgets in §21.7 | P-* |
| E25 | Copying third-party snippets into public dotfiles | The copy file names its origin plugin | — |
| E26 | Writing and code profiles | Not in v1 | — |
| E27 | Upstream adds a second snippet with a recorded name | The hint chooses (§7.3) | I-FLIP |
| E28 | `ls.cleanup()` | Scheduled re-registration; `originals` kept (§8.4) | S42 |
| E29 | blink `use_show_condition = false`; menu accepts bypassing `matches` (G17) | The host's item filter drops invisible items; health notes the option | I-USC, S57 |
| E30 | Author-hidden snippets | Expand on Tab, stay out of the menu; snipdex never unhides | S46 |
| E31 | The picker opened right after a load | Processed synchronously by the hook | I-RACE |
| E32 | A deleted Lua file not yet loaded | `Collection.load_file` guard skips missing paths (G14, §8.4) | S32 |
| E33 | A choice revisited in another filetype; round trips | §9.3 actions | S05, S06, S36 |
| E34 | Your explicit priorities below 1000 | Health and NEWS | I-PRIO |
| E35 | A conditional cross-tier winner | `may lose` | S27 |
| E36 | A tail-called `ls.add_snippets` | Credited to the caller; health lists credits to `@user` | S50 |
| E37 | Real paths against configured roots | Roots resolved before relativising (§7.1) | I-REAL |
| E38 | Lua `ms()` | Keyed by its common name (§7.2) | S54 |
| E39 | Names clashing in a copy file | Suffix (§12.1) | S56 |
| E40 | A plugin updated outside lazy (`git pull` in a dev checkout) | Staleness checked when the original's file loads | S55 |
| E41 | A snippet's own `filetype` field (G16) | Registered filetype is `inst.filetype or` the add's | I-FTFIELD |
| E42 | Runtime adds through lazy's `opts`/`config = true` | Credited to the plugin being configured (§7.2) | S50 |
| E43 | A broad action over narrower choices of yours | Never erased; named in the result (§9.3) | S07, S58 |
| E44 | Actions on collections not loaded, or not applying in the origin | Judged over the catalog; "for one filetype" offers its filetypes | S08, S59 |
| E45 | Runtime collections after `ls.cleanup()` | Pending until the plugin adds again | S42 |
| E46 | JSON autotrigger entries (added with `type = "snippets"`) | Kind from the instance's `snippetType` (§8.2) | S63 |
| E47 | Two live instances of one snippet (an as-given and a real-path key, a leaked LuaSnip watcher, a leftover registration) | Keys compared by real path; the newest repeat kept, the others refused on Tab (§10.3) | S64, S71 |
| E48 | Per-file symlinks inside a root | Directory-only resolution (§7.1) | S65 |
| E49 | Broad actions over members whose states differ | Members in `c.F` and `all`, judged at `S`'s level or broader; `w` from the first by `E`'s order (§9.3) | S61 |
| E50 | One unwanted snippet in a runtime pack | Named by `{collection, name}` when unique (§7.2) | S62 |
| E51 | A key press that already matches (`<C-x>` on an off row) | Answered "already off here"; nothing removed elsewhere (§9.3 step 4) | S68 |
| E52 | Multi-select order | Outcome independent of order (§9.3 steps 4–5) | S69 |
| E53 | File and collection switches and the autosnippet gate | They never touch the gate; only `on+auto` or your entry record opens it | S70 |
| E54 | LuaSnip duplicates born with an inherited `invalidated` flag that still expand | Dead only when raw `matches` is `NO_MATCH`; such duplicates are wrapped and their flags reset (§8.2) | S71 |
| E55 | JSON bodies that `parse_snippet`'s defaults would trim or dedent; bodies with `]]` | `{ trim_empty = false, dedent = false }`; long-string level chosen per body (§12.1) | S72 |
| E56 | Symlinked `<ft>/` subdirectories | Root-prefix replacement (§7.1) | S73 |
| E57 | A Lua snippet file with a syntax error | The `load_file` guard runs it in `pcall`; one notice (§8.4) | S77 |
| E58 | Instances superseded by a re-spelled key but kept live by LuaSnip | Refused by both wrappers; no row; health counts them (§8.2) | S64 |
| E59 | Copies without a hash (old shape) | `untracked`, never `expired` (§12.3) | S78 |
| E60 | Rows reached only through `filetype_extend` | Evaluated, and acted on, as their own filetype (§15.4, §9.3) | S74 |
| E61 | Policy files shared between snipdex versions | Format version 1's compatibility rules (§9.3, §9.7) | F-COMPAT |
| E62 | One snippet object filed under several filetypes | `ft` matched against the applying filetype (§9.2) | F-APPLY |
| E63 | A formatter reformatting a plugin's snippet files | Token-level, value-compared hashes (§12.3) | F-HASH |
| E64 | A plugin adopting a manifest, moving its files, or being forked or renamed | An id-less main entry; manifest `name`; `file` relative to the collection root (§6.3, §7.1) | F-IDS |
| E65 | Converting on a machine that lacks a plugin | Left unconverted and unhashed until the plugin is there (§17) | F-CONV |
| E66 | A copy file loaded without snipdex | `pcall` header; the copy loads as a plain snippet (§12.1) | F-NOSD |

## 19. Upstream work

Snipdex never depends on any of this landing. Every workaround carries a `-- UPSTREAM:` comment naming what removes it.

1. **LuaSnip PR:** multisnippet children inherit `_source`; `ms` records debuginfo; VS Code entries record their line.
2. **LuaSnip issue or PR:** `from_lua` must not raise for a registered file deleted before it loaded (G14).
3. **LuaSnip PR or issue:** store `condition` on the snippet.
4. **#1451:** rebase and ping.
5. **#458:** propose a non-destructive enable/disable, with mechanism A as a working reference.
6. **LuaSnip issue:** `TreeWatcher:stop` iterates its keyed `dir_watchers` with `ipairs`, so `<ft>/` subdirectory watchers survive `stop()` and `ls.cleanup()` (`fs_watchers.lua:134-139, 368`).
7. **LuaSnip issue:** `duplicate_expandable` copies `invalidated` and `hidden` from an invalidated cached original, yet the duplicate still expands on Tab (`duplicate.lua:44-53, 19-25`).

## 20. Implementation plan

Each phase ends at a gate: its tests green, a short demo, and your review before the next phase starts. Nothing is committed without showing you the message first, and nothing is pushed or published without your explicit go-ahead.

| Phase | Deliverable | Gate |
|---|---|---|
| **0. Foundations** | `~/git/snipdex.nvim` (local only, laid out like textobjects-extras); a dev spec for nvdn (written only once you say so, in `~/.config/nvim/lua/plugins/`); the fixture corpus (§21.2); spikes S4, S6, S8, S9, S12; baseline timings; characterisation tests of today's system (the converter's oracle); **golden outputs**: your `b`/`i`, today's health text, and about 20 NoetherVim-tex triggers (prose and maths `iff`, maths autosnippets, the `:` catch-all against a specific environment, a choice node) | Every "(spike)" resolved or redesigned in this document |
| **1. Catalog and identity** | The lazy port, discovery, the manifest, the intake hook (both passes, `originals`, keys, attach checks), identity per file and resolution by key form, the line scan, attribution | I-STAB 20/20; I-DUPORDER; I-READD; every fixture snippet named, or unnamed with a cause; L1 and L2 green |
| **2. Policy and wrappers** | Layers, resolution with `F`/`E`, the gate, the policy file (encoding, the §9.3 algorithm, refusals, merge, real path, last good copy), tier offsets, shadowing, repeats, the wrappers, stand-down | Matrix rows for state, persistence, actions, the gate, shadowing and precedence green at L2 |
| **3. Copies** | Lua and JSON-to-Lua copies, staleness and its notices, diff, acknowledge, unlink, restore, file protection | Copy rows green at L2, with updates simulated by swapping fixture trees and firing `User LazyUpdate` |
| **4. Converter** | `C.migrate` plus NoetherVim's and NoetherVim-tex's inputs | M-DIFF green; the report read by you |
| **5. NoetherVim integration** | The core unit rewired; old modules removed; picker (two columns, collections view); notices; rows; health; `:LuaSnipEdit`; `types.lua`; lint | Every story green at its level (§21.5): L3 stories on a fresh sandbox and on a copy of your config, on 0.12, 0.13 and nightly; the NoetherVim-tex goldens unchanged |
| **6. NoetherVim-tex** | Manifest, names, `setup()` deferring to snipdex | Its tests, the tex stories and the goldens green |
| **7. Upstream** | LuaSnip PRs and issues drafted for your review | You decide whether to open them |
| **8. Docs and dogfood** | Vimdoc, tutor, NEWS, docs pages; one week of daily use in nvdn with the checklist | Your sign-off on the checklist |
| **9. Publish** | The vim.pack port and `:Snipdex` (§14); one last narrow review of the expensive surface against the code as built (§9.7); plugin repo public (your go-ahead); NoetherVim's commit lands after the plugin is pushed | CI green on 0.12, 0.13 and nightly; the F-tests green; format version 1 frozen |

## 21. Verification plan

### 21.1 Levels

| Level | What | Where | Runs |
|---|---|---|---|
| **L1 Unit** | Identity and resolution by key form, levels, the `ft` rule, the gate, actions and round trips, tier offsets, the shadowing predicate, policy encoding, manifest parsing, converter mapping | snipdex `tests/*_spec.lua` | every change, seconds |
| **L2 Integration** | Headless, with the real LuaSnip 2.5.0, the real blink.cmp 1.10.2 and real fixture collections, in isolated XDG directories. Keys go through the real mappings; menus are read from blink's own source; restarts are separate processes. The verified spike probes and round 2's probes (`/tmp/rv2-src.rVHFg/probes/`) become tests here. | snipdex `tests/integration/` | every change, under a minute |
| **L3 Live TUI** | A real terminal Neovim in a private tmux server, with full NoetherVim from this checkout, snipdex and NoetherVim-tex checkouts, friendly-snippets pinned and the fixture plugins. Input through `tmux send-keys`; assertions on probe output, rendered picker rows, files on disk and the captured screen. For what needs a terminal: rendered rows, notices, file flags on `:e`, focus between instances, restarts, `:Lazy update`, goldens. | NoetherVim `tests/snippets_live.sh` + `tests/live/` | each gate, and before every commit touching snippets |
| **L4 Lifecycle** | One real round trip: a fixture plugin from a local bare git repo, installed by lazy from a `file://` URL, then `:Lazy update` to v2 (changed), v3 (key renamed) and v4 (file removed) | part of L3 | gates 3, 5 and 9 |
| **L5 Performance** | `--startuptime` and `vim.uv.hrtime` probes, compared with today's main | `tests/live/perf.lua` | gates 2, 5 and 9 |
| **L6 Human** | Daily use plus a checklist of what only eyes judge | you | gate 8 |

### 21.2 Fixtures
- **friendly-snippets**, pinned to commit 7a1c9f7.
- **NoetherVim-tex**, pinned to the commit under test.
- **Synthetic collections**, each exercising one edge:

  | Fixture | What it contains |
  |---|---|
  | `fx-vscode` | Multi-prefix entries; a prefix repeated across keys; one file for `all` and a filetype; JSONC; variables and transformations; an entry with `luasnip = { priority = 5000, autotrigger = true, wordTrig = false }` |
  | `fx-lua` | Conditional siblings; a conditional snippet whose `show_condition` is false somewhere; regex and ecma triggers; autosnippets in a second table, one sharing a name with a snippet in the first; `ms()`; loop- and helper-built snippets; explicit priorities including 5000; an author-hidden snippet |
  | `fx-runtime` | A plugin calling `ls.add_snippets("tex", …)` several times without a key, with autosnippets and `default_priority = 0`, from `setup()`, plus one tail call and one snippet with its own `filetype` field; shaped like luasnip-latex-snippets |
  | `fx-updatable` | Trees v1–v4 for L2, and a bare git repo with tags v1–v4 for L4 |
  | `fx-manifest` | A manifest with a default-off collection |
  | `user` | Lua in both layouts, under a symlinked root; a conditional `iff` meeting a plugin's unconditional `iff`; copies of Lua and JSON originals; an old-shape `replaces`; a snippet with explicit priority 500; an `ms()`; a leftover `from_vscode.lazy_load()` of friendly |

### 21.3 The acceptance matrix

Rows are features. Columns are sources: user Lua, curated Lua, plugin JSON single-prefix, plugin JSON multi-prefix, plugin runtime. Each cell is a test id at L2, and at L3 where a story covers it. N/A cells are written down with their reason.

| Feature |
|---|
| Discovered (before its plugin loads, or when it first adds) |
| Listed in the picker with its source and line |
| Expands by Tab; offered in the menu |
| Off: gone from menu and Tab, survives a restart, seen by another instance on focus |
| On again; round trip byte-identical |
| File off, then one snippet on |
| Collection on/off; on for one filetype with the gate unaffected; the gate from the collections view |
| Precedence by tier, including priority 5000 and a promoted collection |
| Shadowed; never shadowed by a conditional or menu-hidden winner; `may lose` shown |
| Copy: create, take effect on save, original replaced where the copy applies |
| Expired (with the notice); diff; acknowledge |
| Orphaned (with the notice); unlink |
| Identical; restore |
| File protection on `:e` |
| Health reports it, matching the expected text |
| The converter carries an old record across |

Gate rule: every cell that is not N/A is green at L2, and every story is green at its level.

### 21.4 The live harness (L3)

As built in Phase 5 (`tests/snippets_live.sh`, `tests/live/`):
- **Isolation:**
  - its own `NVIM_APPNAME` (`nvsnip`), and config, state and cache directories fresh per story under `$TMPDIR`; plugins install once into a shared data directory (`~/.cache/snipdex-live`, `--fresh` to rebuild);
  - friendly-snippets is cloned from snipdex's pinned checkout, so its files are an installed plugin's; the fixture plugins load from snipdex's tree with `dir`; `fx-updatable` is cloned from a bare repository built in the story's root from the trees v1–v4, one commit each, so `:Lazy update` fetches real commits (L4);
  - never your `nvim` or `noethervim` state; git runs without your git config.
- **Launch:** `tmux -L snipdex-live new-session -d -x 160 -y 48 "env -u NVIM … nvim --listen <sock> …"`, with `--cmd 'let g:noethervim_auto_install = v:false'`. The runner talks to each Neovim over its socket.
- **Input:** keys go in through `nvim_input`, one key at a time a few milliseconds apart, as typed. A burst would land in the typeahead before any of it ran, so what a key sets up for the next ones (blink maps its keys on the first InsertEnter) would not be there yet. A mapping's right-hand side (`<Cmd>…<CR>`) goes in as one burst.
- **Observation:** a probe module, loaded from the first line of the generated `init.lua` so it catches notices sent at startup, answers over RPC: buffer lines, blink's current menu items, the **rendered picker rows** and the collections view's, snipdex state, the policy file, the notices, and the notifier's history (snacks replaces `vim.notify` after anything could wrap it).
- **Waiting:** the runner polls with a timeout and never sleeps blindly; "settled" means the Neovim ran its event loop for a moment after the last key. A timeout puts `tmux capture-pane -p` into the failure report.
- **Assertions:** on probe answers, files on disk, and expected-output files under `tests/live/goldens/`: health's snippets section (paths normalised; S17), and NoetherVim-tex's goldens as NoetherVim typed them before snipdex (S45, recorded with `LIVE_RECORD=1` from the commit before snipdex).
- **Restarts:** quit through the helper that stops persistence and mini.sessions, then relaunch in the same root. Two-instance stories use two tmux sessions; focus is a `FocusGained` event.
- **A copy of your config:** `--config <dir>` copies that config (read, never written), keeps its `init.lua`, bundles, plugins, options and keys, and swaps only its snippet root for the fixtures', so stories still know what must expand. Its plugins install into their own data directory.
- **Hygiene, from the testing notes:**
  - check `~/.local/state/noethervim/sessions/` after each run;
  - never position the cursor with `N|`;
  - account for the `ui2` pager and lazy's update notification.
- **Versions:** `--nvim <binary>`:
  - 0.12.6 locally at every gate;
  - 0.13.0 and nightly at gates 5 and 9, and in CI once published.
- **Timings (L5, S30):** `LIVE_PERF=1`, against a baseline tree named by `LIVE_BASELINE`: the commit before snipdex, with only what Phase 5 fixed outside snippets carried over (the statusline no longer loads LuaSnip on its first redraw), so the difference measured is snipdex's.

### 21.5 Stories

The Lvl column gives where each runs: L3 in the live terminal, L2 headless with the real engine and blink.

Stories that need NoetherVim-tex's manifest run from Phase 6: S08, S10, S11, S23, S37, S48, S49, S59, S62 and S75. Before it, NoetherVim-tex's snippets are unnamed ("outside a declared root", §9.6) and no filetype is curated, so nothing is off in tex by default (found building Phase 5's harness). S45, the goldens, runs from Phase 5.

As built: S37's pack is written by the story (fx-runtime has no trigger in common with NoetherVim-tex), and S75's "fire in markdown" cannot be shown with fx-runtime, whose autosnippets are tex's; its records show the reach instead. S59's "on for tex" is `on+auto`: every acronym is an autosnippet, and `on` holds them back.

| # | Lvl | Story | Observed outcome |
|---|---|---|---|
| S01 | L3 | Add friendly-snippets to your plugins | In markdown, `h1<Tab>` gives `# `; `h1` in the menu |
| S02 | L3 | Your `b` against friendly's | `b<Tab>` gives `****`; the menu lists one `b`, yours; friendly's `bold`/`b` row reads `on` and names `b` as shadowed by yours (§10.2: one alias of a multi-prefix entry) |
| S03 | L3 | `<C-x>` on friendly `h1` | Not in the menu, no Tab expansion; one new record; still off after a restart; a second instance drops it after FocusGained |
| S04 | L3 | Off on the entry `bold`/`b` (your `b` removed) | Neither alias expands or is listed; survives a restart |
| S05 | L2 | Then `<C-y>` on it | Policy file byte-identical to before S04 |
| S06 | L2 | In markdown, `<C-x>` then `<C-y>` on friendly's `date` (an `all` snippet) | Policy file byte-identical; `date` still absent in tex buffers |
| S07 | L2 | File off (`<A-x>`), then one snippet in it on; then file on, then file off again | Only that snippet expands; file on then off leaves the snippet's own record in place and the file byte-identical |
| S08 | L3 | Collections view: `NoetherVim-tex/acronyms` on | `wlog<Tab>` expands in tex; persists |
| S09 | L3 | `fx-lua`'s third-party autosnippet | Typing its trigger does nothing; after switching it on, it expands |
| S10 | L3 | friendly and `fx-vscode` in tex (friendly has no autosnippets; `fx-vscode` has one) | No plugin item in the tex menu, `all`'s `date` included; in markdown extended to tex, friendly's tex snippets absent; after `<A-f>` "on for tex" on both, they appear, and `fx-vscode`'s autosnippet still does not fire |
| S11 | L3 | `<C-e>` on a NoetherVim-tex snippet | Copy in `LuaSnip/tex/noethervim-tex.lua`; after save the original reads `replaced`; editing the copy changes the expansion; restore and save bring the original back |
| S12 | L3 | `:Lazy update` v1→v2 (changed) | One "out of date" notice; the copy's reason `expired`; the diff contains a line unique to each version; acknowledge clears it |
| S13 | L3 | v2→v3 (key renamed) | Copy `orphaned`, one notice, still expands; the renamed original is `on`, not rebound; `<A-a>` unlinks the copy |
| S14 | L3 | `<C-e>` on friendly's `bold`/`b` | `ms` copy in `LuaSnip/markdown/friendly-snippets.lua`; after save both aliases expand the copy in markdown; in rmd the original still expands; saving unchanged reads `identical` |
| S15 | L3 | `:e` a friendly JSON file | `readonly` and `nomodifiable`; the notice once; `<LocalLeader>cs` opens file mode on the snippet under the cursor; `<LocalLeader>ce` inserts its copy |
| S16 | L3 | `:LuaSnipEdit` in markdown | Your files first; plugin files tagged read-only |
| S17 | L3 | `:checkhealth noethervim` | Equals the expected-output file |
| S18 | L2 | Fresh machine, policy file naming friendly | Pending before install; applied after install and a restart; record kept |
| S19 | L2 | Old `snippets_disabled`, toggle file and NoetherVim-tex options | Converted; M-DIFF holds; a second start does nothing |
| S20 | L3 | `NOETHERVIM_NO_USER=1` with a policy file holding an off record | That snippet is on; no file written; `<C-x>` is refused with "your config is off" |
| S21 | L3 | Policy file with conflict markers | One warning naming the conflict; last good choices applied; `<C-x>` refused naming the line; the converter does not run |
| S22 | L2 | Config directory read-only | Every action refused with its reason; the unprompted "not writable" notice appears once |
| S23 | L3 | `fx-runtime` in a tex buffer | Its collection listed, off by default in tex; its snippets named, except one whose name repeats, which reads `unnamed` |
| S24 | L2 | An unnamed snippet, `<C-x>` | Refused; the result names the cause and offers its file or collection |
| S25 | L3 | `vim.snippet.expand("a${1}b${2}c")`, type, Tab | Cursor at the second tabstop |
| S26 | L3 | Your selection-wrapping `b` and `i` | Equal to the goldens |
| S27 | L3 | Your conditional `iff` against a plugin's unconditional `iff` | Where your condition holds, yours expands; elsewhere the plugin's expands and reads `may lose` |
| S28 | L2 | friendly `date` in markdown, markdown loaded first | Offered once |
| S29 | L3 | `:Lazy update` while editing | Changed snippets reload without a restart; one reload pass |
| S30 | L3 | Timings | Median of 15 runs within §21.7 |
| S31 | L3 | A copy whose origin plugin is removed | Only `LuaSnip/<ft>/<slug>.lua` fails to load; other snippets work; health names it |
| S32 | L3 | v3→v4 (file removed), then open that filetype for the first time | Its snippets gone; records `orphaned`; nothing raises |
| S33 | L2 | `fx-vscode`'s priority-5000 entry against your same trigger | Yours expands |
| S34 | L2 | `third_party.autosnippets = true`, then `fx-vscode` stepped from `on+auto` to `on` | A gate record is written; its autosnippet stops firing |
| S35 | L2 | A second machine with your synced policy file and its own old toggle file | Its toggles merge in; nothing of the first machine's is lost; `migrated` prevents re-converting the synced inputs |
| S36 | L2 | In tex `<C-y>` on friendly's `date`; then in markdown `<C-x>` and `<C-y>` | `date` on in tex throughout; the `<C-x>` result names the tex choice |
| S37 | L3 | `fx-runtime` promoted with `tiers`, after a restart | On in tex with its autosnippets; against a NoetherVim-tex snippet with the same trigger, NoetherVim-tex's wins (priorities); after switching that one off, the pack's expands |
| S38 | L3 | From a markdown buffer, the collections view for `fx-vscode` | The row reads `on` (three-state); `<C-a>` makes it `on+auto` and its autosnippet fires in markdown; friendly's row (no autosnippets) shows plain on/off |
| S39 | L3 | Fresh config without `LuaSnip/`: `<C-e>` copy, save | The copy expands without a restart |
| S40 | L3 | Save a snippet file of yours in instance A | Instance B expands the change without a restart |
| S41 | L2 | friendly `date` in markdown after `all` loaded first | Offered once (I-DUPORDER) |
| S42 | L2 | `ls.cleanup()`, then type in markdown and tex | Snippets reload; switching one off still works; none listed twice; `fx-runtime`'s records read pending until it adds again |
| S43 | L2 | Save your snippet file twice | One instance per snippet; its record still resolves |
| S44 | L2 | Policy file is a symlink into a dotfiles repo | Still a symlink after `<C-x>`; the target changed |
| S45 | L3 | NoetherVim-tex goldens | Every golden trigger expands to its recorded output |
| S46 | L2 | An author-hidden snippet | Expands on Tab, not in the menu; `<C-y>` answers "on; its author keeps it out of the menu" and writes nothing |
| S47 | L2 | A leftover `from_vscode.lazy_load()` of friendly | Each friendly snippet offered once; health names the external registration |
| S48 | L3 | `ls.filetype_extend("markdown", { "tex" })` | In markdown, NoetherVim-tex's snippets expand and friendly's tex snippets do not (D2); a copy in `LuaSnip/tex/` replaces its original in markdown too |
| S49 | L3 | Install a collection that serves tex | One notice naming `<A-c>`; not repeated after a restart |
| S50 | L2 | `fx-runtime`'s tail call, set up once from a config file and once through lazy's `opts = {}` | From the config: credited to `@user` and listed in health with its call site; through lazy: credited to `fx-runtime` |
| S51 | L3 | Collections view: delete an orphaned choice | The record leaves the policy file; the notice does not return |
| S52 | L2 | Policy file damaged, then fixed | Last good choices applied meanwhile; actions refused meanwhile; after the fix, actions persist again |
| S53 | L2 | Copy `fx-vscode`'s entry with `luasnip` fields | The copy keeps priority, `autotrigger` and `wordTrig` |
| S54 | L2 | `<C-x>` on an `ms()` of yours | An entry record is written; all its aliases are off; survives a restart |
| S55 | L2 | A dev checkout of `fx-updatable` changed outside lazy, then its filetype opened | The copy is marked `expired` and the notice appears |
| S56 | L2 | Copy friendly's `Itemize` from both LaTeX files | The second copy's name gets a suffix; both link to their own originals |
| S57 | L2 | `use_show_condition = false`, a snippet switched off, the menu opened | The snippet is not offered, so it cannot be accepted |
| S58 | L2 | `<C-x>` on `h1`, collection off, collection on | `{h1, off}` is still in the file and `h1` is still off |
| S59 | L3 | From markdown, collections view: `acronyms` "on for tex" | `{NoetherVim-tex/acronyms, ft = tex, on}` written; `wlog` expands in tex |
| S60 | L2 | Multi-select three rows from different filetypes, one unnamed | Two rows switched, each judged in its own context; the unnamed row refused alone; one write |
| S61 | L2 | In markdown: `friendly/markdown.json` off, then friendly off, then friendly on | The file record survives; the policy file after "on" equals the one before "off"; friendly stays off in tex |
| S62 | L3 | `fx-runtime` set to `on` for tex (`<A-f>`), then `<C-x>` on one of its uniquely named snippets in tex | Persisted as `{fx-runtime, name, ft = tex, off}` (reach: tex only); the rest of the pack still works; survives a restart |
| S63 | L2 | `fx-vscode`'s `autotrigger` entry, no records | Treated as an autosnippet: held back by the gate; after the collection is set to `on+auto`, it fires |
| S64 | L2 | A late-created root, then `ls.cleanup()`, then an edit of a `LuaSnip/<ft>/` file | No snippet listed twice; Tab expands the current body |
| S65 | L2 | A per-file symlink inside `LuaSnip/` (stow without folding) | Its snippets are attributed to `@user` with a `LuaSnip/…` path. Saving through the link reloads with the libuv provider (on macOS; checked on Linux in CI); the autocmd provider alone does not, which is documented |
| S66 | L3 | Config directory read-only, `<C-x>` pressed twice | Both presses answered with the refusal |
| S67 | L3 | Install `fx-vscode` (has an autosnippet) | One notice names it as held back and points to `<A-c>` |
| S68 | L2 | In markdown `<C-x>` on friendly's `date`; then in a tex buffer `<C-x>` on it (the row reads `off · you`) | Answered "already off here"; `date` stays off in markdown and everywhere |
| S69 | L2 | Starting from `{date, ft=tex, on}`, select `date`'s tex and markdown rows and press `<C-x>`, in both orders | The same policy file either way |
| S70 | L2 | In markdown, `<A-x>` then `<A-y>` on `fx-vscode`'s file | Its autosnippet never fires; the policy file returns to its starting bytes |
| S71 | L2 | A leftover external registration of `fx-vscode`, then `ls.cleanup()` | No snippet is listed twice; a switched-off snippet stays off on Tab, including the duplicate LuaSnip creates with an inherited `invalidated` flag |
| S72 | L2 | Copy JSON entries whose bodies start with a newline, end with an empty line, contain `]]`, and end in `]` | Every copy compiles and expands to exactly the original's text |
| S73 | L2 | A symlinked `<ft>/` subdirectory inside `LuaSnip/` | Its snippets are attributed to `@user` with a `LuaSnip/<ft>/…` path |
| S74 | L2 | S48's setup (markdown extended to tex): `<C-y>` then `<C-x>` on a tex row | The row is judged as displayed (`F = {tex}`); the policy file returns to its starting bytes |
| S75 | L3 | In a tex buffer, `<C-a>` on `fx-runtime` (reading `off`) | It becomes `on+auto` in tex, and its autosnippets also fire in markdown; the result names both reaches |
| S76 | L2 | In a markdown buffer, `<C-a>` on `fx-vscode` (reading `on`) | `on+auto`; one gate record without `ft` |
| S77 | L2 | A Lua snippet file of yours with a syntax error, at startup, after `ls.cleanup()`, and after a save | Nothing raises; the file's snippets are absent; the rest of your root loads; one notice and a health line name the file |
| S78 | L2 | A copy made by today's system (old-shape link, no hash) after upgrading | Reads `untracked`, not `expired`; `<A-a>` records a hash, after which it is tracked |

### 21.5a Format tests (L1/L2)

These are written in Phase 1–2 and must stay green for the life of format version 1 (§9.7).

| Id | Test |
|---|---|
| F-COMPAT | A policy file with `version = 2` makes a version-1 reader apply its last good copy, refuse actions and leave the file byte-identical. A record with an unknown field or `state` is invalid, not widened. `_`-prefixed fields and unknown top-level keys survive a write |
| F-APPLY | One snippet object added to both tex and markdown: NoetherVim's tex default turns it off in tex only |
| F-HASH | A NoetherVim-tex fixture reformatted by stylua keeps every copy's hash. A copy carrying an unknown hash tag reads `untracked` |
| F-IDS | `fx-manifest` adopting a manifest with an id-less main entry keeps every existing record. Moving its root and updating `path` keeps every record and link. A manifest `name` overrides a differing install name |
| F-CONV | The converter on a machine without friendly-snippets leaves friendly's `snippets_disabled` entries unconverted and unhashed; on a second machine with it, they convert |
| F-NOSD | A copy file loads, its snippets expanding, with snipdex absent from the runtimepath |
| F-LINK | A `replaces` link carrying an unknown non-`_` field replaces nothing and is reported |
| F-ENC | Golden files: byte-order sorting with non-ASCII ids, ties broken by `state` then raw line, `hint` and `_` field order, lowercase hex, an invalid record holding a float, boolean, null and object, all byte-identical after a rewrite; a file with no `version` is treated as damaged |
| F-CLAIMS | `claims` is false for a NoetherVim-tex whose manifest has an unknown `version`, and NoetherVim-tex then loads its own snippets; `claims` is true before any InsertEnter for a readable manifest |

### 21.6 Fault injection
Each fault must be reported once and must never raise:
- a policy file that is unreadable, unwritable or a dangling symlink;
- a malformed manifest;
- a `package.json` with no snippets;
- a snippet file with a syntax error;
- a copy naming a missing key;
- a hash in the wrong format;
- a symlinked config directory;
- a plugin directory deleted while running;
- any attach check failing (snipdex stands down and says so);
- a miss in `originals` at run time.

### 21.7 Performance budgets
Baselines are measured in Phase 0 on today's main. Each figure is the median of 15 runs, compared with the baseline's median.
- **Startup:** at most 1 ms over baseline with friendly-snippets installed.
- **Discovery of every plugin:** under 15 ms cold with about 100 plugins, under 3 ms warm.
- **First InsertEnter in markdown with friendly:** at most 10 ms over baseline.
- **Resolving state:** under 5 ms for 1,000 loaded instances, with zero proxies parsed by a state pass (asserted).
- **Opening the picker** with friendly's and NoetherVim-tex's filetypes loaded: under 150 ms.
- **blink's menu request:** no more than 1 ms slower with the wrappers.

### 21.8 Definition of done (per feature)
1. Specified here.
2. L1 and L2 tests green.
3. Its matrix cells green.
4. Its stories green at their level; L3 stories on a fresh sandbox and on a copy of your config.
5. Documented in vimdoc, and in the tutor where you meet it.
6. Health reports it.
7. Reviewed by you.

### 21.9 Your checklist (L6, about 10 minutes)
1. Type `b<Tab>` and `i<Tab>` in markdown, with and without a selection.
2. Open the picker, switch three snippets off, restart, check.
3. Copy a NoetherVim-tex snippet, change it, save, use it, restore it.
4. Copy a friendly snippet, change its body, use it, restore it.
5. Read `:checkhealth noethervim` and say whether every line makes sense.
6. Open a friendly JSON file and read the notice.
7. Switch the acronyms collection on and use `wlog`.
8. Look at your `snippet-policy.json` diff in git: one readable line per choice.

## 22. Spikes

**Every spike is verified** (Phase 0, 2026-12-15). Each is a permanent spec in snipdex.nvim's `tests/spikes/`, run by `bash tests/run.sh`.

| Spike | Question | Result / fallback |
|---|---|---|
| S1 | The intake hook plus mechanism A for every instance kind, zero proxies parsed | **Verified 2026-12-15.** Round 2 verified `originals` for all kinds, including after cleanup |
| S2 | A JSON entry's line by scanning | **Verified** (§7.5) |
| S4 | lazy's `_.installed`, dev directories, the user events including `LazyRestore`; vim.pack's names | **Verified 2026-12-15** (`tests/spikes/s04_plugin_managers_spec.lua`): `plugin.dir`, `_.installed`, URL-derived names, `loading`'s top entry is the plugin object, `Lazy<Mode>` events and an explicit `LazySync`; vim.pack names by the source's last part |
| S6 | Cost of resolving state per request with the cache | **Verified 2026-12-15** (`s06_resolution_cost_spec.lua`): a prototype resolves 6,800 instances in about 4 ms (0.6 ms per 1,000, budget 5) |
| S7 | LuaSnip loading `<ft>.lua` and `<ft>/*.lua` together | **Verified** (`loaders/util.lua:91`) |
| S8 | `reload_file` for a changed file | **Verified 2026-12-15** (`s08_reload_file_spec.lua`): Lua and VS Code files reload; the old instance is dead by raw `matches == NO_MATCH`; a missing path returns an error message |
| S9 | The converter resolving old records by loading only their filetypes | **Verified 2026-12-15** (`s09_converter_load_spec.lua`), with today's own modules |
| S10 | `condition` and `user_resolve` through `debug.getupvalue` | **Verified** (§10.2) |
| S11 | vim.snippet's Tab mapping through blink's `fallback` | **Verified** (§15.7) |
| S12 | Wrapping `Collection.load_file` through the upvalue chain | **Verified 2026-12-15** (`s12_load_file_guard_spec.lua`): reached before any collection exists; deleted and broken files contained; a reappearing file loads; G14 reproduced without the guard |
| S13 | Copy forms for JSON originals | **Verified 2026-12-15** (`s13_copy_forms_spec.lua`): copies expand exactly as originals; every friendly body round-trips once carriage returns are stripped |

**Open questions, for later:**
- Serving snipdex as an in-process LSP for blink v2 (PR #2636).
- Filtering language-server snippet items (E21).
- Selectors by writing/code class (E26).

## 23. Risks

| Risk | Mitigation |
|---|---|
| LuaSnip slows down (last code commit 2026-05; #1451 unreviewed) | The engine port; no dependency on upstream fixes; fork only on a concrete trigger |
| The intake hook wraps an internal function and relies on `_expandable` | Attach checks and a run-time miss check; snipdex stands down and says so; a test pins the LuaSnip version |
| blink v2 changes its LuaSnip source | Integration tests pin blink 1.10.2 and also run against `main` |
| Reading closure upvalues for shadowing | Checked at attach; fails safe; upstream request (§19) |
| Scope creep | Phase gates; the v1 non-goals |
| Moving to vim.pack | The port interface |
| Tests that pass while the editor is broken | The live harness drives real keys in a real terminal; rendered rows asserted; goldens; your checklist |

## 24. Review ledger

The design was reviewed in six rounds of three-lens agent review (source truth, implementability, user and simplicity), after spikes S1, S2, S10, S11 and S13's core. About 150 findings were fixed; one was rejected (R4-U6, because the owner had decided D8).

After the six rounds, two narrow **freeze passes** over only the expensive-to-change surface (stored formats, identity, the converter, cross-repo contracts) replaced the round cap as the reason to stop. The first found one blocker and eleven other issues; the second found no blockers and ten precision items. All are fixed. Format version 1 (§9.7) is now pinned by golden tests from Phase 1 and frozen at the Phase 9 gate.

The full ledger is in [`snippets-review-ledger.md`](snippets-review-ledger.md).
