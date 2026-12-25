// Reine Helfer für das aiUsage-Widget: keine QML-Typen, keine Nebenwirkungen,
// damit sie mit `node --test` aus tests/ geprüft werden können.
//
// bin/ai-usage liefert je Anbieter die Rohantwort. Hier wird daraus eine
// einheitliche Form, aus der Ringe (Bar) und Zeilen (Popout) entstehen:
//
//   { id, name, plan, error, errorKind, fetchedAt,
//     limits: [{ key, slot, label, detail, windowSeconds, percent, resetsAt, ring }] }
//
// slot ist "5h", "week" oder "month" -- daran hängt die einstellbare Farbe,
// unabhängig davon, wie der Anbieter das Limit nennt.
// percent ist 0..100 (oder null, wenn unbekannt), resetsAt Millisekunden oder 0.
// ring = true heißt: erscheint als Ring in der Bar. Die Ringe stehen nach
// Fensterlänge sortiert, das längste Limit außen.

var HOUR = 3600
var DAY = 24 * HOUR
var WEEK = 7 * DAY
var MONTH = 30 * DAY

var WARN_PERCENT = 75
var CRITICAL_PERCENT = 90

function num(value) {
  var n = Number(value)
  return value === null || value === undefined || value === "" || !isFinite(n) ? null : n
}

function clampPercent(value) {
  var n = num(value)
  if (n === null) return null
  return Math.max(0, Math.min(100, n))
}

function parseTime(value) {
  if (value === null || value === undefined || value === "") return 0
  if (typeof value === "number") return value < 1e12 ? value * 1000 : value
  var t = Date.parse(String(value))
  return isFinite(t) ? t : 0
}

// --- Anthropic ---------------------------------------------------------------

var ANTHROPIC_PLANS = {
  pro: "Pro",
  max: "Max",
  team: "Team",
  enterprise: "Enterprise",
  free: "Free",
}

// "team" + "default_claude_max_5x" -> "Team · Max 5x"
function anthropicPlan(account) {
  var a = account || {}
  var type = String(a.subscriptionType || "").toLowerCase()
  var tier = String(a.rateLimitTier || "").toLowerCase()
  var base = ANTHROPIC_PLANS[type] || (type ? type.charAt(0).toUpperCase() + type.slice(1) : "")
  var m = tier.match(/max_(\d+)x/)
  var tierLabel = m ? "Max " + m[1] + "x" : ""
  if (tierLabel && base && base !== "Max") return base + " · " + tierLabel
  return tierLabel || base
}

function scopeName(scope) {
  if (!scope) return ""
  var parts = []
  if (scope.model && (scope.model.display_name || scope.model.id))
    parts.push(scope.model.display_name || scope.model.id)
  if (scope.surface)
    parts.push(
      typeof scope.surface === "string"
        ? scope.surface
        : scope.surface.display_name || scope.surface.id || ""
    )
  return parts
    .filter(function (p) {
      return p
    })
    .join(" · ")
}

// Neuere Antworten haben ein Feld "limits" mit allen Limits in einer Liste;
// ältere nur five_hour / seven_day / seven_day_opus / seven_day_sonnet.
// Beide Formen werden verstanden, "limits" hat Vorrang.
function anthropicLimits(usage) {
  var u = usage || {}
  var out = []
  if (Array.isArray(u.limits) && u.limits.length > 0) {
    u.limits.forEach(function (l, i) {
      if (!l) return
      var kind = String(l.kind || "")
      var group = String(l.group || "")
      var scope = scopeName(l.scope)
      var isSession = kind === "session" || group === "session"
      var isWeekly = group === "weekly" || kind.indexOf("weekly") === 0
      out.push({
        key: (kind || "limit" + i) + (scope ? ":" + scope : ""),
        slot: isSession ? "5h" : isWeekly ? "week" : "",
        label: isSession ? "5 Stunden" : isWeekly ? "Woche" : kind || "Limit",
        detail: scope,
        windowSeconds: isSession ? 5 * HOUR : isWeekly ? WEEK : 0,
        percent: clampPercent(l.percent !== undefined ? l.percent : l.utilization),
        resetsAt: parseTime(l.resets_at),
        ring: !scope && (isSession || isWeekly),
      })
    })
    return out
  }
  var legacy = [
    ["five_hour", "5 Stunden", "", 5 * HOUR, true, "5h"],
    ["seven_day", "Woche", "", WEEK, true, "week"],
    ["seven_day_opus", "Woche", "Opus", WEEK, false, "week"],
    ["seven_day_sonnet", "Woche", "Sonnet", WEEK, false, "week"],
  ]
  legacy.forEach(function (row) {
    var w = u[row[0]]
    if (!w) return
    out.push({
      key: row[0],
      slot: row[5],
      label: row[1],
      detail: row[2],
      windowSeconds: row[3],
      percent: clampPercent(w.utilization),
      resetsAt: parseTime(w.resets_at),
      ring: row[4],
    })
  })
  return out
}

// Zusatz-Guthaben (extra_usage), nur wenn eingeschaltet.
function anthropicExtra(usage) {
  var e = (usage || {}).extra_usage
  if (!e || !e.is_enabled) return null
  var limit = num(e.monthly_limit)
  var used = num(e.used_credits)
  return {
    percent: clampPercent(e.utilization),
    used: used,
    limit: limit,
    currency: e.currency || "USD",
  }
}

function fromAnthropic(raw) {
  var r = raw || {}
  var p = {
    id: "anthropic",
    name: "Claude",
    plan: anthropicPlan(r.account),
    error: r.error || "",
    errorKind: r.errorKind || "",
    fetchedAt: num(r.fetchedAt) || 0,
    limits: r.usage ? anthropicLimits(r.usage) : [],
    extra: r.usage ? anthropicExtra(r.usage) : null,
  }
  return p
}

// --- opencode Go -------------------------------------------------------------
//
// Aktuelle Form (anomalyco/opencode packages/core/src/usage-limits.ts):
//   {"usage": {"rolling": {status, percent, resetsAt}, "weekly": {...}, "monthly": {...}}}
// Erste Form aus PR #16513, wird weiter verstanden:
//   {"rollingUsage": {usagePercent, resetInSec, status}, "weeklyUsage": ..., "monthlyUsage": ...}
// status "rate-limited" heißt: Limit erreicht, gilt als 100 %.

var GO_WINDOWS = [
  ["rolling", "rollingUsage", "5 Stunden", 5 * HOUR, "5h"],
  ["weekly", "weeklyUsage", "Woche", WEEK, "week"],
  ["monthly", "monthlyUsage", "Monat", MONTH, "month"],
]

function goMeter(meter, fetchedAt) {
  if (!meter || typeof meter !== "object") return null
  var pct = clampPercent(meter.percent !== undefined ? meter.percent : meter.usagePercent)
  if (meter.status === "rate-limited") pct = 100
  var resetsAt = parseTime(meter.resetsAt)
  var inSec = num(meter.resetInSec)
  if (!resetsAt && inSec !== null) resetsAt = (fetchedAt || 0) + inSec * 1000
  return { percent: pct, resetsAt: resetsAt }
}

function opencodeGoLimits(usage, fetchedAt) {
  var u = usage || {}
  var current = u.usage && typeof u.usage === "object" ? u.usage : null
  var out = []
  GO_WINDOWS.forEach(function (w) {
    var m = goMeter(current ? current[w[0]] : u[w[1]], fetchedAt)
    if (!m) return
    out.push({
      key: w[0],
      slot: w[4],
      label: w[2],
      detail: "",
      windowSeconds: w[3],
      percent: m.percent,
      resetsAt: m.resetsAt,
      ring: true,
    })
  })
  return out
}

function fromOpencodeGo(raw) {
  var r = raw || {}
  var fetchedAt = num(r.fetchedAt) || 0
  return {
    id: "opencode-go",
    name: "opencode Go",
    plan: "Go",
    error: r.error || "",
    errorKind: r.errorKind || "",
    fetchedAt: fetchedAt,
    limits: r.usage ? opencodeGoLimits(r.usage, fetchedAt) : [],
    extra: null,
  }
}

// --- Allgemein ---------------------------------------------------------------

function normalize(raw) {
  var id = raw && raw.provider
  if (id === "anthropic") return fromAnthropic(raw)
  if (id === "opencode-go") return fromOpencodeGo(raw)
  return {
    id: id || "",
    name: id || "?",
    plan: "",
    error: (raw && raw.error) || "Unbekannte Antwort",
    errorKind: (raw && raw.errorKind) || "parse",
    fetchedAt: 0,
    limits: [],
  }
}

// Liegt der Reset schon hinter uns, ist das Fenster leer -- auch wenn die
// letzte Antwort älter ist (Token abgelaufen, Rechner im Standby).
function effectivePercent(limit, now) {
  if (!limit || limit.percent === null || limit.percent === undefined) return null
  if (limit.resetsAt && limit.resetsAt <= now) return 0
  return limit.percent
}

// Einstellungs-Schlüssel der Ringfarbe: colorAnthropicWeek, colorOpencodeGo5h, ...
function colorKey(providerId, slot) {
  var camel = String(providerId || "")
    .split(/[^a-zA-Z0-9]+/)
    .filter(function (p) {
      return p
    })
    .map(function (p) {
      return p.charAt(0).toUpperCase() + p.slice(1)
    })
    .join("")
  return (
    "color" +
    camel +
    (slot === "5h" ? "5h" : slot ? slot.charAt(0).toUpperCase() + slot.slice(1) : "")
  )
}

// Die Ringe je Anbieter in fester Reihenfolge (außen -> innen), auch ohne
// Daten -- für die Einstellungen.
var SLOTS = {
  anthropic: [
    ["week", "Woche"],
    ["5h", "5 Stunden"],
  ],
  "opencode-go": [
    ["month", "Monat"],
    ["week", "Woche"],
    ["5h", "5 Stunden"],
  ],
}

function slotsOf(providerId) {
  return SLOTS[providerId] || []
}

function severity(percent) {
  if (percent === null || percent === undefined) return "unknown"
  if (percent >= CRITICAL_PERCENT) return "critical"
  if (percent >= WARN_PERCENT) return "warning"
  return "normal"
}

// Die Ringe für die Bar: nur Limits mit ring = true, längstes Fenster zuerst
// (= außen). Bei gleicher Länge bleibt die Reihenfolge der Antwort.
function rings(provider, now) {
  if (!provider || !provider.limits) return []
  return provider.limits
    .map(function (l, i) {
      return { l: l, i: i }
    })
    .filter(function (x) {
      return x.l.ring
    })
    .sort(function (a, b) {
      return b.l.windowSeconds - a.l.windowSeconds || a.i - b.i
    })
    .map(function (x) {
      var pct = effectivePercent(x.l, now)
      return {
        key: x.l.key,
        slot: x.l.slot || "",
        label: x.l.label,
        percent: pct,
        severity: severity(pct),
      }
    })
}

// Höchster Wert über alle Limits -- bestimmt die Farbe des Anbieters und die
// Zahl, die optional neben den Ringen steht.
function peak(provider, now) {
  var best = null
  ;((provider && provider.limits) || []).forEach(function (l) {
    var p = effectivePercent(l, now)
    if (p !== null && (best === null || p > best)) best = p
  })
  return best
}

function pad2(n) {
  return n < 10 ? "0" + n : String(n)
}

var WEEKDAYS = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]

// "in 2 h 14 min", "in 3 Tagen", "jetzt"
function describeRemaining(ms) {
  var s = Math.max(0, Math.round(ms / 1000))
  if (s < 60) return "gleich"
  var d = Math.floor(s / DAY)
  var h = Math.floor((s % DAY) / HOUR)
  var m = Math.floor((s % HOUR) / 60)
  if (d >= 2) return d + " Tagen" + (h ? " " + h + " h" : "")
  if (d === 1) return "1 Tag" + (h ? " " + h + " h" : "")
  if (h > 0) return h + " h" + (m ? " " + m + " min" : "")
  return m + " min"
}

// Zeitpunkt des Resets: heute nur die Uhrzeit, sonst Wochentag (+ Datum,
// wenn über eine Woche entfernt).
function describeClock(resetsAt, now) {
  var t = new Date(resetsAt)
  var n = new Date(now)
  var clock = pad2(t.getHours()) + ":" + pad2(t.getMinutes())
  var sameDay =
    t.getFullYear() === n.getFullYear() &&
    t.getMonth() === n.getMonth() &&
    t.getDate() === n.getDate()
  if (sameDay) return clock
  if (resetsAt - now < 6 * DAY * 1000) return WEEKDAYS[t.getDay()] + " " + clock
  return t.getDate() + "." + (t.getMonth() + 1) + ". " + clock
}

function describeReset(resetsAt, now) {
  if (!resetsAt) return ""
  if (resetsAt <= now) return "zurückgesetzt"
  var rest = describeRemaining(resetsAt - now)
  var lead = rest === "gleich" ? "gleich" : "in " + rest
  return lead + " · " + describeClock(resetsAt, now)
}

function formatPercent(percent) {
  if (percent === null || percent === undefined) return "–"
  return Math.round(percent) + " %"
}

// "vor 3 min", "gerade eben"
function describeAge(fetchedAt, now) {
  if (!fetchedAt) return "noch nie"
  var s = Math.max(0, Math.round((now - fetchedAt) / 1000))
  if (s < 60) return "gerade eben"
  if (s < HOUR) return "vor " + Math.floor(s / 60) + " min"
  if (s < DAY) return "vor " + Math.floor(s / HOUR) + " h"
  return "vor " + Math.floor(s / DAY) + " Tagen"
}

// Neue Antwort mit der alten zusammenführen: Schlägt ein Abruf fehl, bleiben
// die letzten Werte stehen (mit Fehler und altem fetchedAt), statt dass die
// Ringe leer werden.
function merge(previous, next) {
  if (!next) return previous || null
  if (!next.error || !previous || !previous.limits || previous.limits.length === 0) return next
  var kept = {}
  for (var k in previous) kept[k] = previous[k]
  kept.error = next.error
  kept.errorKind = next.errorKind
  if (next.plan) kept.plan = next.plan
  return kept
}

// Sekunden bis zum nächsten Abruf: im Fehlerfall Backoff, damit ein
// abgelaufener Token oder 429 nicht im Minutentakt angefragt wird.
function nextDelay(intervalSeconds, failures) {
  var base = Math.max(60, Number(intervalSeconds) || 300)
  var f = Math.max(0, Number(failures) || 0)
  return Math.min(base * Math.pow(2, Math.min(f, 4)), 3600)
}

if (typeof module !== "undefined") {
  module.exports = {
    HOUR: HOUR,
    DAY: DAY,
    WEEK: WEEK,
    MONTH: MONTH,
    anthropicPlan: anthropicPlan,
    anthropicLimits: anthropicLimits,
    fromAnthropic: fromAnthropic,
    opencodeGoLimits: opencodeGoLimits,
    fromOpencodeGo: fromOpencodeGo,
    normalize: normalize,
    effectivePercent: effectivePercent,
    severity: severity,
    colorKey: colorKey,
    slotsOf: slotsOf,
    rings: rings,
    peak: peak,
    describeRemaining: describeRemaining,
    describeClock: describeClock,
    describeReset: describeReset,
    describeAge: describeAge,
    formatPercent: formatPercent,
    merge: merge,
    nextDelay: nextDelay,
  }
}
