# Language support

Last reviewed: 2027-01-01

This document describes the design of NoetherVim's language layer and the
reasons for it. The file format is documented in
[docs/languages/your-own.md](../docs/languages/your-own.md), and the steps for
adding a language in
[CONTRIBUTING.md](../CONTRIBUTING.md#adding-a-language).

## Purpose

Neovim detects filetypes and communicates with language servers. It has no
general description of how a language's projects are run, tested or debugged.
The language layer provides one. Each supported language has a file that
returns a table with this information, and the features that need it read it
from there:

| Feature | Information used |
|---|---|
| `\rf`, `\rp`, `\rc` | the command that runs the file or project |
| `<F5>` | the build command and the program to debug |
| `\tt`, `\ta` | whether the project can run tests, and the command for all tests |
| `<Space>cl`, `:checkhealth noethervim` | the state of the toolchain, project and tools |

Using a single source keeps these features consistent: they agree on the
project root, the environment and the program.

## Structure

Paths are relative to `lua/noethervim/`.

| Path | Contents |
|---|---|
| `languages/<filetype>.lua` | The description of a language |
| `languages/<filetype>/` | Supporting modules, shared with the language's bundle |
| `language/` | The file format, lookups, the loader and debugger checks |
| `project.lua` | Functions for reading project files, common to all languages |
| `run.lua`, `run/` | Conversion of a description into a running command |
| `bundles/languages/`, `lib/<bundle>/` | Plugin configuration: servers, formatters, parsers, debuggers and test adapters |

User files are in `lua/languages/<filetype>.lua` in the user's configuration.
The loader merges them over the built-in descriptions.

## Design decisions

### Language files are separate from bundles

lazy.nvim reads plugin specs at every start. Language files are read on first
use of their filetype, so the number of supported languages has little effect on
startup time. The separation also makes language files available when the
corresponding bundle is disabled: `\rc` can run a Go file without the Go bundle,
and NoetherVim can suggest enabling it.

### Built-in and user files share one format

A field in a user file replaces the built-in field of the same name. Fields
that are not set keep their built-in values and continue to receive updates. A
function that returns `nil` falls back to the built-in behaviour. Tables are
replaced as a whole, not merged.

### Bundles do not install toolchains

Bundles install editor tools, such as gopls, through Mason. The language itself
(Go, Cargo, Python) is installed by the user. The language card reports missing
tools and how to install them.

### The layer does not depend on feature plugins

No module in `language/`, `languages/`, `run/` or `project.lua` requires
nvim-dap, neotest, overseer.nvim or a language-specific plugin. Integration with
these plugins belongs in bundles and `lib/`, which limits the effect of breaking
changes in a plugin to the bundle that uses it.

## Alternatives considered

NoetherVim uses nvim-dap for debugging, neotest for tests and overseer.nvim for
tasks. The language layer supplies the project information these plugins need.
The following plugins were evaluated as replacements for it in January 2027:

| Plugin | Limitation |
|---|---|
| code_runner.nvim | Maps filetypes and project types to commands; does not cover tests or debugging |
| compiler.nvim | No commits since August 2025; the plain Rust entry assumes `main.rs` in the working directory |
| overseer.nvim templates | List the available Cargo commands, but do not select one for the current file |
| vim-test | Covers tests only, and does not show results in the editor |
| rustaceanvim, cmake-tools.nvim | Each covers one language or build system |

The decision should be revisited if a maintained plugin provides run, test and
debug information for several languages.

## Maintenance

The layer is about 4,000 lines of code. Two guidelines limit its growth:

1. Add a `languages/<filetype>/` directory only when a module is shared with the
   bundle or the language file becomes too long. Go, for example, has none.
2. Prefer a maintained plugin over custom code where it covers the same need.

Language files depend mainly on the conventions of build tools such as Cargo,
npm and CMake, which change infrequently. The following modules use internal
interfaces of plugins and are more likely to break when those plugins change:

| Module | Plugin |
|---|---|
| `lib/java/test.lua` | neotest-java |
| `lib/c_cpp/test.lua` | neotest-ctest |
| `lib/rust/loose.lua` | rustaceanvim |

`tests/capability.sh` tests each language with its real toolchain. It runs
weekly on GitHub, and on pull requests that change a related file. Workarounds
should be removed once the underlying issue is fixed upstream.
