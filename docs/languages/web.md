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
Open a file under `src/`. For a program without a page, `npm init -y` in an
empty directory is enough.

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
| `<Leader>td` | debug the test under the cursor |
| `<Leader>db` | breakpoint on or off |
| `<F5>` | start the debugger, and continue |
| `<F10>`, `<F11>` | step over, step into |
<!-- END GENERATED: language-keys -->

## What is recognised

- `<Leader>rf` runs a file with Node, or `tsx` when the project has it. On a
  page or a component it starts the project, which shows its address in the
  output.
- `<Leader>rp` runs the `start` or `dev` script, with npm, pnpm, yarn or bun
  as the lockfile says.
- Tests are Vitest's or Jest's, from the package the file is in.
- `<F5>` offers the file, the project, and the page in a browser. For the
  page, start the project first. Breakpoints in components work.
- The project's own tools are used where it has them: Biome, Deno or oxfmt
  for formatting, and ESLint, Biome or oxlint for linting.

## When something is wrong

- **`<Leader>ff` changes all my quotes.** Without settings of its own a
  project gets Prettier's style: double quotes, two spaces, semicolons. A
  [`.prettierrc`](https://prettier.io/docs/configuration) says otherwise,
  for everyone who works on it.
- **"its packages are not installed yet".** Run `npm install` in a project
  you have just cloned.
- **A notice about `tsserver.js` and TypeScript 7.** The language server
  does not read TypeScript 7 yet and uses its own TypeScript 6. Editing
  works; `npx tsc` has the last word.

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
