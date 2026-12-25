// The gate in .github/scripts/auto-release-gate.sh decides, every 15 minutes,
// whether the pending release PR gets merged -- a wrong "true" ships a release
// from a red or still-moving main. The real script runs here against a stand-in
// `gh` that serves canned GitHub API answers and logs every call.

const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { execFileSync } = require("node:child_process")

const gate = path.join(__dirname, "..", ".github", "scripts", "auto-release-gate.sh")

const NOW = Date.parse("2026-12-25T12:00:00Z") / 1000
const HEAD = "a".repeat(40)
const OLD = "b".repeat(40)
const minutesAgo = (m) => new Date((NOW - m * 60) * 1000).toISOString()

// gh stand-in: answers from JSON files next to it, logs its arguments.
const FAKE_GH = `#!/usr/bin/env bash
set -euo pipefail
dir="$(dirname "$0")"
printf '%s\\n' "$*" >>"$dir/calls.log"
case "$1 $2" in
  "pr list") cat "$dir/prs.json" ;;
  "run list") cat "$dir/runs.json" ;;
  "api repos/owner/repo/commits/main") cat "$dir/head.json" ;;
  *) echo "unexpected gh call: $*" >&2; exit 64 ;;
esac
`

function scenario({ prs, runs, head, env = {} }) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "gate-test-"))
  try {
    fs.writeFileSync(path.join(dir, "gh"), FAKE_GH, { mode: 0o755 })
    if (prs !== undefined) fs.writeFileSync(path.join(dir, "prs.json"), JSON.stringify(prs))
    fs.writeFileSync(path.join(dir, "runs.json"), JSON.stringify(runs))
    fs.writeFileSync(path.join(dir, "head.json"), JSON.stringify(head))
    const output = path.join(dir, "output")
    fs.writeFileSync(output, "")
    execFileSync("bash", [gate], {
      env: {
        PATH: `${dir}:${process.env.PATH}`,
        GH_REPO: "owner/repo",
        GITHUB_OUTPUT: output,
        NOW: String(NOW),
        ...env,
      },
      encoding: "utf8",
      stdio: "pipe",
    })
    const result = Object.fromEntries(
      fs
        .readFileSync(output, "utf8")
        .trim()
        .split("\n")
        .map((l) => l.split(/=(.*)/s).slice(0, 2))
    )
    result.calls = fs.readFileSync(path.join(dir, "calls.log"), "utf8").trim().split("\n")
    return result
  } finally {
    fs.rmSync(dir, { recursive: true, force: true })
  }
}

const pr = (o = {}) => ({
  number: 42,
  mergeable: "MERGEABLE",
  updatedAt: minutesAgo(30),
  headRefName: "release-please--branches--main",
  ...o,
})
const run = (o = {}) => ({
  databaseId: 1,
  status: "completed",
  conclusion: "success",
  headSha: HEAD,
  event: "push",
  createdAt: minutesAgo(25),
  ...o,
})
const head = (m = 20) => ({ sha: HEAD, commit: { committer: { date: minutesAgo(m) } } })

const green = { prs: [pr()], runs: [run()], head: head() }

test("merges when the PR is clean, main HEAD is green and quiet for 15 minutes", () => {
  const r = scenario(green)
  assert.equal(r.should_merge, "true", r.reason)
  assert.equal(r.pr_number, "42")
  assert.ok(
    r.calls.every((c) => !/\bmerge\b/.test(c)),
    "the gate itself never merges"
  )
  assert.match(r.calls[0], /--label autorelease: pending/)
  assert.match(r.calls[1], /--workflow ci\.yml --branch main/)
})

test("does nothing without an open release PR", () => {
  const r = scenario({ ...green, prs: [] })
  assert.equal(r.should_merge, "false")
  assert.equal(r.reason, "no open release PR")
})

for (const state of ["CONFLICTING", "UNKNOWN"]) {
  test(`waits while the release PR is ${state}`, () => {
    const r = scenario({ ...green, prs: [pr({ mergeable: state })] })
    assert.equal(r.should_merge, "false")
    assert.match(r.reason, new RegExp(state))
  })
}

for (const status of ["queued", "in_progress", "waiting"]) {
  test(`waits while a ci.yml run on main is ${status}`, () => {
    const r = scenario({
      ...green,
      runs: [run({ status, conclusion: "", createdAt: minutesAgo(1) }), run()],
    })
    assert.equal(r.should_merge, "false")
    assert.match(r.reason, /still running/)
  })
}

test("a run started by workflow_dispatch counts as running too", () => {
  const r = scenario({
    ...green,
    runs: [run({ status: "in_progress", conclusion: "", event: "workflow_dispatch" }), run()],
  })
  assert.equal(r.should_merge, "false")
})

test("a pull_request run on a branch named main is ignored", () => {
  const r = scenario({
    ...green,
    runs: [
      run({
        status: "in_progress",
        conclusion: "",
        event: "pull_request",
        createdAt: minutesAgo(1),
      }),
      run(),
    ],
  })
  assert.equal(r.should_merge, "true", r.reason)
})

for (const conclusion of ["failure", "cancelled", "timed_out"]) {
  test(`does not merge when the last run on main HEAD ended in ${conclusion}`, () => {
    const r = scenario({ ...green, runs: [run({ conclusion })] })
    assert.equal(r.should_merge, "false")
    assert.match(r.reason, new RegExp(conclusion))
  })
}

test("a green run for an older commit is not enough", () => {
  const r = scenario({ ...green, runs: [run({ headSha: OLD })] })
  assert.equal(r.should_merge, "false")
  assert.match(r.reason, /is for bbbbbbb, HEAD is aaaaaaa/)
})

test("the newest finished run decides, not an older green one", () => {
  const r = scenario({
    ...green,
    runs: [
      run({ databaseId: 1, createdAt: minutesAgo(60) }),
      run({ databaseId: 2, conclusion: "failure", createdAt: minutesAgo(25) }),
    ],
  })
  assert.equal(r.should_merge, "false")
})

test("does not merge without any finished run on main", () => {
  const r = scenario({ ...green, runs: [] })
  assert.equal(r.should_merge, "false")
  assert.equal(r.reason, "no finished ci.yml run on main")
})

test("waits until main has been quiet for 15 minutes", () => {
  const r = scenario({ ...green, head: head(14) })
  assert.equal(r.should_merge, "false")
  assert.match(r.reason, /quiet for 840s, waiting for 900s/)
  assert.equal(scenario({ ...green, head: head(15) }).should_merge, "true")
})

test("a recently updated release PR restarts the wait", () => {
  const r = scenario({ ...green, prs: [pr({ updatedAt: minutesAgo(3) })] })
  assert.equal(r.should_merge, "false")
  assert.match(r.reason, /quiet for 180s/)
})

test("skip_debounce merges right away, but never past a red main", () => {
  assert.equal(
    scenario({ ...green, head: head(1), env: { SKIP_DEBOUNCE: "true" } }).should_merge,
    "true"
  )
  const red = scenario({
    ...green,
    runs: [run({ conclusion: "failure" })],
    env: { SKIP_DEBOUNCE: "true" },
  })
  assert.equal(red.should_merge, "false")
})

test("fails loudly when gh fails instead of deciding", () => {
  // no prs.json: the stand-in exits non-zero like gh without network
  assert.throws(() => scenario({ ...green, prs: undefined }), /Command failed/)
})
