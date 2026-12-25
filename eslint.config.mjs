// Two kinds of JavaScript live here:
//  - */Model.js and miri/toml.js run inside Qt's QML engine (V4), imported by
//    the widgets; the `module` guard at the end lets node tests require them.
//    They are scripts, with Qt and console as the only host globals.
//  - tests and tooling run under node (CommonJS).
import js from "@eslint/js"
import globals from "globals"

// ".pragma library" is QML syntax, not JavaScript: blank it out for the
// parser, keeping line numbers, the same way the node tests do.
const qmlPragma = {
  preprocess: (text) => [text.replace(/^\.pragma library[ \t]*$/m, "")],
  postprocess: (messages) => messages.flat(),
  supportsAutofix: false,
}

export default [
  { ignores: ["node_modules/", "dist/", ".venv/"] },
  js.configs.recommended,
  {
    rules: {
      // `catch {}` without a binding is a syntax error in V4 (see
      // scripts/check-qml-js.py), so an unused `catch (e)` stays.
      "no-unused-vars": ["error", { caughtErrors: "none" }],
    },
  },
  {
    files: ["**/*.js"],
    languageOptions: {
      ecmaVersion: 2022,
      sourceType: "commonjs",
      globals: globals.node,
    },
  },
  {
    files: ["*/Model.js", "miri/toml.js"],
    languageOptions: {
      sourceType: "script",
      globals: { Qt: "readonly", console: "readonly", module: "writable" },
    },
  },
  {
    files: ["miri/toml.js"],
    processor: qmlPragma,
  },
  {
    files: ["**/*.mjs"],
    languageOptions: { sourceType: "module", globals: globals.node },
  },
]
