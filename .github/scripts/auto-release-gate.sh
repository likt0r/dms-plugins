#!/usr/bin/env bash
# Decides whether auto-release.yml may merge the pending release-please PR.
#
# Merge only when all of these hold:
#   1. an open PR labelled "autorelease: pending" against main exists and
#      GitHub reports it MERGEABLE (no conflicts; UNKNOWN waits a round),
#   2. no ci.yml run on main is queued or in progress,
#   3. the latest finished ci.yml run on main is for main's HEAD and green,
#   4. the newer of main's last commit and the PR's updatedAt is at least
#      DEBOUNCE_SECONDS old (default 900), unless SKIP_DEBOUNCE=true.
# The debounce bundles merges that land within a few minutes into one release.
#
# Environment: GH_REPO (owner/name), GH_TOKEN, optional SKIP_DEBOUNCE,
# DEBOUNCE_SECONDS, NOW (epoch seconds, for tests), GITHUB_OUTPUT.
# Writes should_merge=true|false, pr_number and reason to GITHUB_OUTPUT.
set -euo pipefail

: "${GH_REPO:?GH_REPO must be set (owner/name)}"
debounce="${DEBOUNCE_SECONDS:-900}"
now="${NOW:-$(date +%s)}"
output="${GITHUB_OUTPUT:-/dev/stdout}"

decide() {
  local merge="$1" pr="$2" reason="$3"
  echo "should_merge=$merge: $reason"
  {
    echo "should_merge=$merge"
    echo "pr_number=$pr"
    echo "reason=$reason"
  } >>"$output"
  exit 0
}

prs=$(gh pr list --repo "$GH_REPO" --state open --base main \
  --label "autorelease: pending" --json number,mergeable,updatedAt,headRefName --limit 10)
[[ $(jq 'length' <<<"$prs") -gt 0 ]] || decide false "" "no open release PR"
pr=$(jq -r 'sort_by(.number) | last | .number' <<<"$prs")
mergeable=$(jq -r 'sort_by(.number) | last | .mergeable' <<<"$prs")
pr_updated=$(jq -r 'sort_by(.number) | last | .updatedAt' <<<"$prs")
[[ $mergeable == MERGEABLE ]] || decide false "$pr" "release PR #$pr is $mergeable"

# Runs on main started by a push or by hand; a pull_request run from a
# branch that happens to be called main does not count.
runs=$(gh run list --repo "$GH_REPO" --workflow ci.yml --branch main --limit 30 \
  --json databaseId,status,conclusion,headSha,event,createdAt \
  | jq '[.[] | select(.event == "push" or .event == "workflow_dispatch")] | sort_by(.createdAt) | reverse')
active=$(jq '[.[] | select(.status != "completed")] | length' <<<"$runs")
[[ $active -eq 0 ]] || decide false "$pr" "$active ci.yml run(s) on main still running"

head=$(gh api "repos/$GH_REPO/commits/main")
head_sha=$(jq -r '.sha' <<<"$head")
head_date=$(jq -r '.commit.committer.date' <<<"$head")

last=$(jq -c '[.[] | select(.status == "completed")] | first // empty' <<<"$runs")
[[ -n $last ]] || decide false "$pr" "no finished ci.yml run on main"
last_sha=$(jq -r '.headSha' <<<"$last")
last_conclusion=$(jq -r '.conclusion' <<<"$last")
[[ $last_sha == "$head_sha" ]] \
  || decide false "$pr" "latest ci.yml run on main is for ${last_sha:0:7}, HEAD is ${head_sha:0:7}"
[[ $last_conclusion == success ]] \
  || decide false "$pr" "latest ci.yml run on main HEAD ended in $last_conclusion"

newest=$(date -d "$head_date" +%s)
pr_epoch=$(date -d "$pr_updated" +%s)
if ((pr_epoch > newest)); then newest=$pr_epoch; fi
age=$((now - newest))
if [[ ${SKIP_DEBOUNCE:-false} != true ]] && ((age < debounce)); then
  decide false "$pr" "quiet for ${age}s, waiting for ${debounce}s"
fi

decide true "$pr" "release PR #$pr is mergeable, main is green and quiet for ${age}s"
