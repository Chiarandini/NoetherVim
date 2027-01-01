# C and C++

## Install

A compiler: on a Mac `xcode-select --install`, on Linux your package
manager's `gcc` and `g++`, or Clang. [CMake](https://cmake.org/download/)
3.21 or newer for projects with tests or libraries. NoetherVim installs
clangd, clang-format and the debugger codelldb itself.

## Start a project

A file on its own compiles and runs with `<Leader>rf`, together with the
`.c` or `.cpp` files beside it whose headers it includes. That is enough to
learn the language with.

For tests, libraries or more than a few files, use CMake. Put this in
`CMakeLists.txt`, beside `main.cpp`:

```cmake
cmake_minimum_required(VERSION 3.21)
project(hello CXX)
set(CMAKE_CXX_STANDARD 20)
add_executable(hello main.cpp)
enable_testing()
add_test(NAME hello_runs COMMAND hello)
```

`<Leader>rf` configures it, builds it in `build/` and runs it. Add `build/`
to your `.gitignore`. For a test framework, follow
[GoogleTest's CMake page](https://google.github.io/googletest/quickstart-cmake.html);
its tests then run under the same keys.

## The keys

<!-- BEGIN GENERATED: language-keys -->
| Key | |
|---|---|
| `<Leader>rf` | run the file |
| `<Leader>rp` | run the project |
| `<Leader>ra` | set the arguments the program is given |
| `<Leader>ff` | format |
| `<Leader>tt` | run the test under the cursor; `<Leader>to` shows its output |
| `<Leader>ta` | run every test |
| `<Leader>tg` | go to the tests of this file, and back |
| `SearchLeader+t` | find a test |
| `<Leader>td` | debug the test under the cursor |
| `<Leader>db` | breakpoint on or off |
| `<F5>` | start the debugger, and continue |
| `<F10>`, `<F11>` | step over, step into |
<!-- END GENERATED: language-keys -->

## What is recognised

- **CMake**, with the preset if the project has one. When you open a
  project that was never configured, NoetherVim shows the command and asks:
  clangd needs `compile_commands.json` to find the headers, and making it runs
  the project's own CMake files. `run = { configure = true }` in
  `lua/config.lua` never asks, and `false` never does it.
- **Meson**: set up in `build/`, when you open it as well.
- **Make**: the program the Makefile builds under the file's name, or
  `make`, and `make run` when the Makefile has that target.
- **Neither**: the compiler directly, C++ as C++17, into NoetherVim's
  cache and not your directory.

`<Leader>ta` runs the project's tests with CTest. Those of GoogleTest, Catch2
and doctest are marked beside the code and run one at a time; plain programs
registered with `add_test()` run together, and the output says which failed.
Meson's tests run with `meson test`, and a Makefile's with its `test` or
`check` target, all of them at once.
GoogleTest's `TEST_P` is one test here, whatever the number of its values.

Programs run from the top directory, so a path you give with `<Leader>ra`
begins there. From a library, `<Leader>rp` and `<F5>` ask which of the
project's programs to start.

## When something is wrong

- **clangd underlines an `#include` that compiles.** It does not know the
  project's flags. With CMake, run the program once: a message says why it
  could not be configured. With Make,
  [Bear](https://github.com/rizsotto/Bear) writes them down:
  `bear -- make`.
- **No tests are found.** CTest learns of them from `enable_testing()` and
  `add_test()` or `gtest_discover_tests()`, in `CMakeLists.txt`.

## More commands

<!-- BEGIN GENERATED: c-cpp-commands -->
- `:LspClangdSwitchSourceHeader`: from the source to its header, and back
<!-- END GENERATED: c-cpp-commands -->

## Where to learn

<!-- BEGIN GENERATED: c-cpp-learn -->
- [Learn C++](https://www.learncpp.com/)
- [Beej's guide to C](https://beej.us/guide/bgc/)
- [The CMake tutorial](https://cmake.org/cmake/help/latest/guide/tutorial/index.html)
<!-- END GENERATED: c-cpp-learn -->
