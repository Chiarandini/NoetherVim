# JavaScript, TypeScript and the web

## Install

[Node](https://nodejs.org/en/download), which npm comes with. NoetherVim
installs the language servers, Prettier and the debugger itself.

## Start a project

```sh
npm create vite@latest hello
cd hello && npm install
npm install --save-dev vitest
```

Vite asks what kind: plain JavaScript or TypeScript, React, Vue and others.
Open a file under `src/`. For a program without a page, this in an empty
directory is enough:

```sh
npm init -y && npm pkg set type=module
```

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

- `<Leader>rf` runs a file with Node, or `tsx` when the project has it. In a
  Bun project it uses Bun; the debugger cannot, so `<F5>` uses Node. On a
  page or a component it starts the project, which shows its address in the
  output.
- `<Leader>rp` runs the `start` or `dev` script, with npm, pnpm, yarn or bun
  as the lockfile says.
- Tests are Vitest's or Jest's, from the package the file is in.
  `<Leader>ta` runs those of every package in a workspace. With another
  runner, Node's own for one, `<Leader>ta` runs `npm test`: all of them, and
  `<F5>` in a test file debugs that file.
- In an npm, pnpm or yarn workspace a package with a `start` or `dev`
  script runs in its own directory, as `npm run` does. From a library,
  `<Leader>rp` and `<F5>` ask which of them to start.
- `<F5>` offers the file, the project, and the page in a browser. For the
  page, the project starts by itself when it is not running, and `<C-c>` in
  its output ends it. Breakpoints in components work.
- The project's own tools are used where it has them: Biome, Deno or oxfmt
  for formatting, and ESLint, Biome or oxlint for linting. TypeScript 7 and
  later is its own language server; before that, and outside a project, it is
  `ts_ls`.

## When something is wrong

- **`<Leader>ff` changes all my quotes.** Without settings of its own a
  project gets Prettier's style: double quotes, two spaces, semicolons. A
  [`.prettierrc`](https://prettier.io/docs/configuration) says otherwise,
  for everyone who works on it.
- **"its packages are not installed yet".** Run `npm install` in a project
  you have just cloned.
- **"Cannot use import statement outside a module".** The project's
  `package.json` says `"type": "commonjs"`, which `npm init` writes:
  `npm pkg set type=module` changes it.
- **`const name` is an error in a file of its own.** Without an `import` or
  `export` TypeScript reads a file as a script, which shares its names with
  the browser's. Another name, or `export {}` at the end, settles it.
- **"Cannot find name 'node:fs'".** The program runs; the editor lacks Node's
  types: `npm install --save-dev @types/node` in a project.

## More commands

<!-- BEGIN GENERATED: web-commands -->
- `:LspTypescriptSourceAction`: organise imports, and other whole-file fixes
- `:LspEslintFixAll`: apply ESLint's fixes
<!-- END GENERATED: web-commands -->

## Where to learn

<!-- BEGIN GENERATED: web-learn -->
- [Learn web development (MDN)](https://developer.mozilla.org/en-US/docs/Learn_web_development)
- [The TypeScript handbook](https://www.typescriptlang.org/docs/handbook/intro.html)
- [Getting started with Vite](https://vite.dev/guide/)
<!-- END GENERATED: web-learn -->
