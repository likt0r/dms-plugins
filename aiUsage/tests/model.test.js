// Model.js ist pur gebaut, also lassen sich die Entscheidungen des Widgets hier
// prüfen statt durch Starren auf eine laufende Bar: welche Limits zu Ringen
// werden und in welcher Reihenfolge, wann ein Fenster als zurückgesetzt gilt,
// wie Fehler die letzten Werte stehen lassen. Dazu bin/ai-usage gegen
// Fixtures ohne Netz.

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")

const root = path.join(__dirname, "..")
const Model = require(path.join(root, "Model.js"))
const manifest = require(path.join(root, "plugin.json"))

// --- Manifest -------------------------------------------------------------

test("manifest declares a widget whose components exist", () => {
  assert.match(manifest.id, /^[a-zA-Z][a-zA-Z0-9]*$/)
  assert.equal(manifest.type, "widget")
  assert.match(manifest.version, /^\d+\.\d+\.\d+$/)
  for (const key of ["component", "settings"]) {
    assert.match(manifest[key], /^\.\/.*\.qml$/)
    assert.ok(fs.existsSync(path.join(root, manifest[key])), `${key} missing`)
  }
  assert.ok(manifest.permissions.includes("settings_write"), "settings UI needs settings_write")
})

test("QML files and the IPC target use the manifest id", () => {
  const settings = fs.readFileSync(path.join(root, "Settings.qml"), "utf8")
  const widget = fs.readFileSync(path.join(root, "AiUsageWidget.qml"), "utf8")
  assert.match(settings, new RegExp(`pluginId: "${manifest.id}"`))
  assert.match(widget, new RegExp(`target: "${manifest.id}"`))
})

// Inline components inside popoutContent are silently ignored by DMS.
test("inline components live in the root object", () => {
  const widget = fs.readFileSync(path.join(root, "AiUsageWidget.qml"), "utf8")
  for (const match of widget.matchAll(/^( *)component \w+:/gm)) {
    assert.equal(match[1].length, 4, "inline component must be indented one level")
  }
})

test("the helper script is executable", () => {
  fs.accessSync(path.join(root, "bin", "ai-usage"), fs.constants.X_OK)
})

// --- Anthropic --------------------------------------------------------------

const NOW = Date.parse("2026-11-16T10:00:00Z")

// Gekürzt, echte Form von /api/oauth/usage (November 2026).
const anthropicRaw = {
  provider: "anthropic",
  fetchedAt: NOW,
  error: "",
  errorKind: "",
  account: { subscriptionType: "team", rateLimitTier: "default_claude_max_5x" },
  usage: {
    five_hour: { utilization: 3.0, resets_at: "2026-11-16T14:40:00+00:00" },
    seven_day: { utilization: 57.0, resets_at: "2026-11-19T00:00:00+00:00" },
    seven_day_opus: null,
    extra_usage: { is_enabled: false },
    limits: [
      {
        kind: "session",
        group: "session",
        percent: 3,
        resets_at: "2026-11-16T14:40:00+00:00",
        scope: null,
      },
      {
        kind: "weekly_all",
        group: "weekly",
        percent: 57,
        resets_at: "2026-11-19T00:00:00+00:00",
        scope: null,
      },
      {
        kind: "weekly_scoped",
        group: "weekly",
        percent: 38,
        resets_at: "2026-11-19T00:00:00+00:00",
        scope: { model: { id: null, display_name: "Fable" }, surface: null },
      },
    ],
  },
}

test("plan label combines subscription and tier", () => {
  assert.equal(
    Model.anthropicPlan({ subscriptionType: "team", rateLimitTier: "default_claude_max_5x" }),
    "Team · Max 5x"
  )
  assert.equal(
    Model.anthropicPlan({ subscriptionType: "max", rateLimitTier: "default_claude_max_20x" }),
    "Max 20x"
  )
  assert.equal(
    Model.anthropicPlan({ subscriptionType: "pro", rateLimitTier: "default_claude_pro" }),
    "Pro"
  )
  assert.equal(Model.anthropicPlan(null), "")
})

test("limits[] wins; scoped weekly limits are rows, not rings", () => {
  const p = Model.normalize(anthropicRaw)
  assert.equal(p.limits.length, 3)
  const scoped = p.limits.find((l) => l.detail === "Fable")
  assert.equal(scoped.label, "Woche")
  assert.equal(scoped.ring, false)
  assert.equal(scoped.percent, 38)
  assert.equal(p.extra, null)
})

test("rings go from the longest window (outside) to the shortest", () => {
  const rings = Model.rings(Model.normalize(anthropicRaw), NOW)
  assert.deepEqual(
    rings.map((r) => [r.key, r.percent]),
    [
      ["weekly_all", 57],
      ["session", 3],
    ]
  )
})

test("every ring has a slot for its colour, scoped rows share the weekly one", () => {
  const p = Model.normalize(anthropicRaw)
  assert.deepEqual(
    p.limits.map((l) => l.slot),
    ["5h", "week", "week"]
  )
  assert.deepEqual(
    Model.rings(p, NOW).map((r) => r.slot),
    ["week", "5h"]
  )
  assert.deepEqual(
    Model.slotsOf("anthropic").map((s) => s[0]),
    ["week", "5h"]
  )
  assert.deepEqual(
    Model.slotsOf("opencode-go").map((s) => s[0]),
    ["month", "week", "5h"]
  )
})

test("colour keys match the settings keys", () => {
  const settings = fs.readFileSync(path.join(root, "Settings.qml"), "utf8")
  for (const id of ["anthropic", "opencode-go"]) {
    for (const [slot] of Model.slotsOf(id)) {
      const key = Model.colorKey(id, slot)
      assert.match(settings, new RegExp(`settingKey: "${key}"`), key)
    }
  }
  assert.equal(Model.colorKey("opencode-go", "5h"), "colorOpencodeGo5h")
})

test("legacy response without limits[] still works", () => {
  const raw = JSON.parse(JSON.stringify(anthropicRaw))
  delete raw.usage.limits
  raw.usage.seven_day_opus = { utilization: 12, resets_at: "2026-11-19T00:00:00+00:00" }
  const p = Model.normalize(raw)
  assert.deepEqual(
    p.limits.map((l) => [l.key, l.percent, l.ring]),
    [
      ["five_hour", 3, true],
      ["seven_day", 57, true],
      ["seven_day_opus", 12, false],
    ]
  )
})

test("extra usage only shows when enabled", () => {
  const raw = JSON.parse(JSON.stringify(anthropicRaw))
  raw.usage.extra_usage = {
    is_enabled: true,
    monthly_limit: 50,
    used_credits: 12.5,
    utilization: 25,
    currency: "USD",
  }
  assert.deepEqual(Model.normalize(raw).extra, {
    percent: 25,
    used: 12.5,
    limit: 50,
    currency: "USD",
  })
})

// --- opencode Go ------------------------------------------------------------

test("current Go shape: rolling, weekly, monthly; rate-limited counts as full", () => {
  const p = Model.normalize({
    provider: "opencode-go",
    fetchedAt: NOW,
    usage: {
      usage: {
        rolling: { status: "rate-limited", percent: 97.5, resetsAt: "2026-11-16T11:00:00Z" },
        weekly: { status: "ok", percent: 40, resetsAt: "2026-11-20T00:00:00Z" },
        monthly: { status: "ok", percent: 12, resetsAt: "2026-12-01T00:00:00Z" },
      },
    },
  })
  assert.deepEqual(
    Model.rings(p, NOW).map((r) => [r.key, r.percent, r.severity]),
    [
      ["monthly", 12, "normal"],
      ["weekly", 40, "normal"],
      ["rolling", 100, "critical"],
    ]
  )
  assert.deepEqual(
    Model.rings(p, NOW).map((r) => r.slot),
    ["month", "week", "5h"]
  )
})

test("first Go shape from the PR: usagePercent and resetInSec", () => {
  const p = Model.normalize({
    provider: "opencode-go",
    fetchedAt: NOW,
    usage: {
      useBalance: false,
      rollingUsage: { usagePercent: 20, resetInSec: 3600, status: "ok" },
      weeklyUsage: { usagePercent: 50, resetInSec: 86400, status: "ok" },
      monthlyUsage: { usagePercent: 5, resetInSec: 864000, status: "ok" },
    },
  })
  const rolling = p.limits.find((l) => l.key === "rolling")
  assert.equal(rolling.percent, 20)
  assert.equal(rolling.resetsAt, NOW + 3600 * 1000)
  assert.equal(p.limits.length, 3)
})

// --- Allgemein --------------------------------------------------------------

test("a window whose reset has passed counts as empty", () => {
  const limit = { percent: 80, resetsAt: NOW - 1 }
  assert.equal(Model.effectivePercent(limit, NOW), 0)
  assert.equal(Model.effectivePercent({ percent: 80, resetsAt: NOW + 1 }, NOW), 80)
  assert.equal(Model.effectivePercent({ percent: null, resetsAt: 0 }, NOW), null)
})

test("severity thresholds", () => {
  assert.equal(Model.severity(74), "normal")
  assert.equal(Model.severity(75), "warning")
  assert.equal(Model.severity(90), "critical")
  assert.equal(Model.severity(null), "unknown")
})

test("a failed fetch keeps the last values and shows the error", () => {
  const good = Model.normalize(anthropicRaw)
  const bad = Model.normalize({
    provider: "anthropic",
    error: "Token abgelaufen",
    errorKind: "auth",
    fetchedAt: NOW + 1,
  })
  const merged = Model.merge(good, bad)
  assert.equal(merged.limits.length, 3)
  assert.equal(merged.error, "Token abgelaufen")
  assert.equal(merged.fetchedAt, NOW, "age stays that of the last good answer")
  assert.equal(Model.merge(merged, good).error, "", "next good answer clears the error")
  assert.equal(Model.merge(null, bad), bad)
})

test("backoff doubles on failures and caps at one hour", () => {
  assert.equal(Model.nextDelay("300", 0), 300)
  assert.equal(Model.nextDelay(300, 1), 600)
  assert.equal(Model.nextDelay(300, 10), 3600)
  assert.equal(Model.nextDelay(10, 0), 60, "never faster than once a minute")
})

test("reset and age texts", () => {
  const local = new Date(NOW)
  const later = new Date(local.getTime())
  later.setHours(local.getHours() + 2, local.getMinutes() + 14)
  assert.match(Model.describeReset(later.getTime(), NOW), /^in 2 h 14 min · \d\d:\d\d$/)
  assert.equal(Model.describeReset(NOW - 1, NOW), "zurückgesetzt")
  assert.equal(Model.describeReset(0, NOW), "")
  assert.equal(Model.describeRemaining(3 * 86400 * 1000), "3 Tagen")
  assert.equal(Model.describeAge(NOW - 5 * 60 * 1000, NOW), "vor 5 min")
  assert.equal(Model.describeAge(0, NOW), "noch nie")
  assert.equal(Model.formatPercent(56.6), "57 %")
})

// --- bin/ai-usage -----------------------------------------------------------

function runScript(args, env) {
  const out = execFileSync(path.join(root, "bin", "ai-usage"), args, {
    env: Object.assign({ PATH: process.env.PATH, HOME: os.tmpdir() }, env),
    encoding: "utf8",
  })
  return JSON.parse(out)
}

test("script: unknown provider is a config error with exit 0", () => {
  const out = runScript(["nope"], {})
  assert.equal(out.errorKind, "config")
})

test("script: expired Claude token is reported without a request", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "aiusage-"))
  const file = path.join(dir, "creds.json")
  fs.writeFileSync(
    file,
    JSON.stringify({
      claudeAiOauth: {
        accessToken: "x",
        expiresAt: 1000,
        subscriptionType: "max",
        rateLimitTier: "default_claude_max_20x",
      },
    })
  )
  const viaFile = runScript(["anthropic"], { AI_USAGE_CLAUDE_CREDENTIALS: file })
  assert.equal(viaFile.errorKind, "auth")
  assert.match(viaFile.error, /abgelaufen/)
  assert.equal(viaFile.account.subscriptionType, "max")
  const viaCommand = runScript(["anthropic"], { AI_USAGE_CLAUDE_COMMAND: `cat '${file}'` })
  assert.match(viaCommand.error, /abgelaufen/, "command source reads the same JSON")
})

test("script: failing command and missing file are auth errors", () => {
  assert.match(
    runScript(["anthropic"], { AI_USAGE_CLAUDE_COMMAND: "echo nope >&2; exit 255" }).error,
    /Code 255: nope/
  )
  assert.equal(
    runScript(["anthropic"], { AI_USAGE_CLAUDE_CREDENTIALS: "/nonexistent" }).errorKind,
    "auth"
  )
})

test("script: no Go key anywhere is a config error", () => {
  const out = runScript(["opencode-go"], {
    XDG_DATA_HOME: fs.mkdtempSync(path.join(os.tmpdir(), "aiusage-")),
  })
  assert.equal(out.errorKind, "config")
})
