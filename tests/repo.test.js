// Checks across all plugins, against the source tree or a built artifact.
//
// DMS loads a plugin from its directory at runtime, so a manifest that names
// a missing file, a helper that lost its executable bit or a backend left out
// of the tarball only shows up as a dead widget on the user's bar. These
// tests catch that before a release.
//
// Tests named "@smoke" also run against the unpacked release tarball:
//   PLUGINS_ROOT=/path/to/dms-plugins-1.2.3 node --test --test-name-pattern=@smoke tests/
// Without PLUGINS_ROOT they check the repository itself.

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")

const repo = path.join(__dirname, "..")
const root = path.resolve(process.env.PLUGINS_ROOT || repo)
const isArtifact = root !== repo

const TYPES = ["widget", "daemon", "launcher", "desktop", "composite"]
// Names DMS knows (Modules/Settings/PluginBrowser.qml). The field is optional;
// only settings_write is enforced, by the settings page.
const PERMISSIONS = [
  "settings_read",
  "settings_write",
  "process",
  "process_read",
  "shell_execute",
  "network",
  "clipboard_read",
  "filesystem_read",
  "filesystem_write",
  "state_read",
  "state_write",
]
const SEMVER = /^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?$/

const pluginDirs = fs
  .readdirSync(root, { withFileTypes: true })
  .filter((d) => d.isDirectory() && fs.existsSync(path.join(root, d.name, "plugin.json")))
  .map((d) => d.name)
  .sort()

function manifest(dir) {
  return JSON.parse(fs.readFileSync(path.join(root, dir, "plugin.json"), "utf8"))
}

function qmlFiles(dir) {
  return fs
    .readdirSync(path.join(root, dir))
    .filter((f) => f.endsWith(".qml"))
    .map((f) => ({ name: f, text: fs.readFileSync(path.join(root, dir, f), "utf8") }))
}

// Files a manifest points at: component, settings, startupCheck and, for
// composite plugins, every entry of components.
function manifestFiles(m) {
  const files = ["component", "settings", "startupCheck"].map((k) => m[k]).filter(Boolean)
  return files.concat(Object.values(m.components || {}))
}

// Paths inside its own directory that a plugin's QML loads or runs.
function referencedPaths(text) {
  const found = new Set()
  for (const [, p] of text.matchAll(/^\s*import\s+"([^"]+)"/gm)) found.add(p)
  for (const [, p] of text.matchAll(/Qt\.resolvedUrl\("([^"]+)"\)/g)) if (p !== ".") found.add(p)
  for (const [, p] of text.matchAll(/\b(?:pluginDir|base)\s*\+\s*"\/([^"]+)"/g)) found.add(p)
  return [...found]
}

function sandboxEnv() {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "dms-plugins-smoke-"))
  const env = { PATH: process.env.PATH, LANG: "C.UTF-8", HOME: home }
  for (const [k, sub] of [
    ["XDG_CONFIG_HOME", "config"],
    ["XDG_STATE_HOME", "state"],
    ["XDG_CACHE_HOME", "cache"],
    ["XDG_DATA_HOME", "data"],
  ]) {
    env[k] = path.join(home, sub)
    fs.mkdirSync(env[k])
  }
  return { env, cleanup: () => fs.rmSync(home, { recursive: true, force: true }) }
}

function run(file, args) {
  const { env, cleanup } = sandboxEnv()
  try {
    return execFileSync(path.join(root, file), args, { env, encoding: "utf8", timeout: 30000 })
  } finally {
    cleanup()
  }
}

test("@smoke the plugin set is complete", () => {
  // A plugin missing here was dropped from the tarball or its manifest moved.
  assert.deepEqual(pluginDirs, [
    "aiUsage",
    "aufnahmeKachel",
    "bildschirme",
    "calendar",
    "diktatKachel",
    "flugmodus",
    "miri",
    "reminder",
    "schalter",
    "scribe",
    "voxtype",
    "vpn",
    "warthemahl",
  ])
})

test("@smoke every manifest is well-formed", () => {
  const ids = new Map()
  for (const dir of pluginDirs) {
    const m = manifest(dir)
    // DMS rejects a manifest without id or name, or without any component.
    assert.match(m.id, /^[a-zA-Z][a-zA-Z0-9]*$/, `${dir}: id`)
    assert.ok(!ids.has(m.id), `${dir}: id ${m.id} also used by ${ids.get(m.id)}`)
    ids.set(m.id, dir)
    for (const key of ["name", "description", "author"]) {
      assert.equal(typeof m[key], "string", `${dir}: ${key}`)
      assert.ok(m[key].trim() !== "", `${dir}: ${key} is empty`)
    }
    assert.match(m.version, SEMVER, `${dir}: version`)
    assert.ok(TYPES.includes(m.type), `${dir}: unknown type ${m.type}`)
    const permissions = m.permissions ?? []
    assert.ok(Array.isArray(permissions), `${dir}: permissions`)
    for (const p of permissions)
      assert.ok(PERMISSIONS.includes(p), `${dir}: unknown permission ${p}`)
    if (m.requires_dms !== undefined)
      assert.match(m.requires_dms, /^[<>=~^]*\d+\.\d+\.\d+$/, `${dir}: requires_dms`)
    if (m.type === "composite")
      assert.ok(Object.keys(m.components || {}).length > 0, `${dir}: no components`)
    else assert.ok(m.component, `${dir}: no component`)
    if (m.settings)
      assert.ok(permissions.includes("settings_write"), `${dir}: settings UI needs settings_write`)
  }
})

test("@smoke every file a manifest names exists", () => {
  for (const dir of pluginDirs) {
    for (const file of manifestFiles(manifest(dir))) {
      assert.match(file, /^\.\/[\w./-]+\.qml$/, `${dir}: ${file}`)
      assert.ok(fs.existsSync(path.join(root, dir, file)), `${dir}: ${file} is missing`)
    }
  }
})

test("@smoke every file the QML loads or runs from its own directory is there", () => {
  let checked = 0
  for (const dir of pluginDirs) {
    for (const { name, text } of qmlFiles(dir)) {
      for (const rel of referencedPaths(text)) {
        checked++
        const full = path.join(root, dir, rel)
        assert.ok(fs.existsSync(full), `${dir}/${name} references ${rel}, which is missing`)
        if (/(^|\/)(bin\/[\w-]+|scribe)$/.test(rel)) {
          fs.accessSync(full, fs.constants.X_OK)
        }
      }
    }
  }
  // Model.js imports, helpers in bin/, scribe and its icon table.
  assert.ok(checked >= 15, `only ${checked} references found; did the patterns stop matching?`)
})

test("@smoke helpers run offline from where they are installed", async (t) => {
  await t.test("scribe finds its shipped backends", () => {
    const out = JSON.parse(run("scribe/scribe", ["backends", "--json"]))
    for (const backend of ["anthropic", "claude-cli", "openai"]) {
      assert.ok(out.backends.includes(backend), `backend ${backend} missing: ${out.backends}`)
    }
  })
  await t.test("ai-usage answers in its JSON contract on bad input", () => {
    const out = JSON.parse(run("aiUsage/bin/ai-usage", ["no-such-provider"]))
    assert.equal(out.errorKind, "config")
    assert.match(out.error, /anthropic/)
  })
  await t.test("dms-reminder prints its usage", () => {
    assert.match(run("reminder/bin/dms-reminder", ["--help"]), /dms-reminder show/)
  })
  await t.test("proton-locations reports a missing server list as JSON", () => {
    const out = JSON.parse(run("vpn/bin/proton-locations", []))
    assert.deepEqual(out.countries, [])
    assert.notEqual(out.error, "")
  })
})

test("@smoke themes are complete", () => {
  const themes = fs.readdirSync(path.join(root, "themes"))
  assert.ok(themes.length > 0, "no themes")
  for (const name of themes) {
    const dir = path.join(root, "themes", name)
    const theme = JSON.parse(fs.readFileSync(path.join(dir, "theme.json"), "utf8"))
    assert.equal(theme.id, name)
    assert.match(theme.version, SEMVER)
    assert.deepEqual(
      Object.keys(theme.dark).sort(),
      Object.keys(theme.light).sort(),
      `${name}: dark and light differ`
    )
    for (const [mode, colors] of [
      ["dark", theme.dark],
      ["light", theme.light],
    ]) {
      for (const [key, value] of Object.entries(colors)) {
        assert.match(value, /^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})?$/, `${name}.${mode}.${key}`)
      }
    }
    for (const file of ["preview-dark.svg", "preview-light.svg"]) {
      assert.ok(fs.existsSync(path.join(dir, file)), `${name}: ${file} missing`)
    }
  }
})

test(
  "@smoke the artifact carries its version and no development files",
  { skip: !isArtifact && "source tree" },
  () => {
    assert.match(fs.readFileSync(path.join(root, "VERSION"), "utf8").trim(), SEMVER)
    for (const dir of pluginDirs) {
      for (const dev of ["tests", "tools"]) {
        assert.ok(
          !fs.existsSync(path.join(root, dir, dev)),
          `${dir}/${dev} shipped in the artifact`
        )
      }
    }
    for (const dev of [".github", "scripts", "tests"]) {
      assert.ok(!fs.existsSync(path.join(root, dev)), `${dev}/ shipped in the artifact`)
    }
  }
)

// --- Release configuration (source tree only) --------------------------------

test(
  "release-please, version.txt and the manifest agree",
  { skip: isArtifact && "artifact" },
  () => {
    const config = JSON.parse(
      fs.readFileSync(path.join(repo, "release-please-config.json"), "utf8")
    )
    const versions = JSON.parse(
      fs.readFileSync(path.join(repo, ".release-please-manifest.json"), "utf8")
    )
    const pkg = config.packages["."]
    assert.ok(pkg, "release-please has no root package")
    assert.equal(pkg["release-type"], "simple")
    assert.equal(pkg["changelog-path"], "CHANGELOG.md")
    // Tags are plain vX.Y.Z: without this, package-name ends up in the tag
    // (dms-plugins-v1.0.0) and publish-release.yml rejects it.
    assert.notEqual(pkg["include-v-in-tag"], false, "tags keep the v prefix")
    assert.equal(pkg["include-component-in-tag"], false, "no package name in tags")
    assert.equal(versions["."], fs.readFileSync(path.join(repo, "version.txt"), "utf8").trim())
  }
)
