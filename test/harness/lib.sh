#!/bin/bash
#
# Helpers shared by the test scripts. Every test starts with:
#
#   source /test/harness/lib.sh
#
# A test creates a repository on the local git server (init_repo), prepares its
# history, runs a workflow with act (run_workflow) and asserts on the outcome:
# the jobs, the branches and files pushed to the git server, and the requests
# received by the mock GitHub API.
#
# Everything a test creates is named after the test (its repository id), so
# tests do not interfere with each other and can be run in any order.
#
set -euo pipefail

TEST_SCRIPT=$(basename "${BASH_SOURCE[1]}")
ID=${TEST_SCRIPT#Test_}
TARGET=/target/$ID
INSPECT=/target/.inspect-$ID
LOG_DIR=/var/log/act
ACT_LOG=$LOG_DIR/$ID.act.log
MOCK=http://localhost:8080
GITEA=http://localhost:3000
WORKFLOWS_DIR=/workflows
TEST_WORKFLOWS_DIR=/test/resources/workflows
TOKEN_ENC=$(jq -rn --arg v "$TOKEN" '$v|@uri')
REMOTE="http://${ACTOR}:${TOKEN_ENC}@localhost:3000/${ACTOR}/${ID}.git"
REMOTE_INTERNAL="http://${ACTOR}:${TOKEN_ENC}@gitserver:3000/${ACTOR}/${ID}.git"
ACT_RC=
STUBS=()

mkdir -p "$LOG_DIR"

# Every directory is safe for git, without writing the global config file (tests
# that run in parallel would fight over its lock).
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=safe.directory GIT_CONFIG_VALUE_0='*'

_cleanup() {
  local id
  for id in "${STUBS[@]:-}"; do
    [[ -n "$id" ]] && curl -s -X DELETE "$MOCK/__admin/mappings/$id" >/dev/null || true
  done
}
trap _cleanup EXIT

# ----------------------------------------------------------------------------
# Output and assertions
# ----------------------------------------------------------------------------

step() { echo "-- $*"; }
fail() { echo "FAIL: $*" >&2; exit 1; }

assert_eq() { # actual expected message
  [[ "$1" == "$2" ]] || fail "$3: expected '$2' but got '$1'"
}

assert_contains() { # text pattern message
  grep -qF -- "$2" <<< "$1" || fail "$3: '$2' not found in: $1"
}

assert_not_contains() { # text pattern message
  ! grep -qF -- "$2" <<< "$1" || fail "$3: '$2' unexpectedly found in: $1"
}

# ----------------------------------------------------------------------------
# Repository (local git server)
# ----------------------------------------------------------------------------

# Creates the repository from a workdir (test/resources/workdirs/<name>): main
# with an initial commit, and develop, both pushed to the git server. Leaves the
# working copy on develop.
init_repo() { # workdir
  curl -s -o /dev/null -u "$ACTOR:$TOKEN" -X DELETE "$GITEA/api/v1/repos/$ACTOR/$ID" || true
  rm -rf "$TARGET" "$INSPECT"
  mkdir -p "$TARGET"
  cp -dR "/test/resources/workdirs/$1/." "$TARGET/"
  cd "$TARGET"
  git init --initial-branch=main --quiet
  git remote add local "$REMOTE"
  git remote add origin "$REMOTE_INTERNAL"
  git add .
  git commit -q -m "Initial commit"
  git push -q --set-upstream local main
  git checkout -q -b develop
  git push -q --set-upstream local develop
}

# Empty commit on the current branch: commit <subject> [body]
commit() {
  if [[ -n "${2:-}" ]]; then
    git commit -q --allow-empty -m "$1" -m "$2"
  else
    git commit -q --allow-empty -m "$1"
  fi
}

# Pushes branches to the git server (forced, tests rewrite history freely).
push() { git push -q --force "$REMOTE" "$@"; }

# Tags the tip of a branch and pushes the tag: tag_release <tag> [branch]
tag_release() {
  git tag "$1" "${2:-main}"
  git push -q "$REMOTE" "$1"
}

# Replaces the working copy with a clone of the git server (the workflows replace
# it with their own checkout): clone_repo <branch>
clone_repo() {
  cd /
  rm -rf "$TARGET"
  git clone -q "$REMOTE" "$TARGET"
  cd "$TARGET"
  git remote add internal "$REMOTE_INTERNAL"
  git checkout -q "$1"
}

# Replaces the content of a file in the working copy and commits it.
edit_commit() { # message file sed-expression
  sed -i "$3" "$2"
  git add "$2"
  git commit -q -m "$1"
}

# Fresh clone of the git server (no checkout) to look at what the workflows pushed.
inspect() {
  rm -rf "$INSPECT"
  git clone -q --no-checkout "$REMOTE" "$INSPECT"
}

remote_branches() { git ls-remote --heads "$REMOTE" | sed 's#.*refs/heads/##'; }
remote_tags() { git ls-remote --tags "$REMOTE" | sed 's#.*refs/tags/##'; }
# The list is captured first: grep -q stops at the first match, and with pipefail
# the producer killed by SIGPIPE would make a found name look missing.
remote_has_branch() { local list; list=$(remote_branches); grep -qxF "$1" <<< "$list"; }
remote_has_tag() { local list; list=$(remote_tags); grep -qxF "$1" <<< "$list"; }

# Content of a file in a branch of the git server: remote_file <branch> <path>
remote_file() { git -C "$INSPECT" show "origin/$1:$2"; }

# Message of the last commit of a branch: remote_message <branch>
remote_message() { git -C "$INSPECT" log -1 --format=%B "origin/$1"; }

# Version of the pom in a branch of the git server.

# Number of commits in <to> that are not in <from>.
remote_ahead() { git -C "$INSPECT" rev-list --count "origin/$1..origin/$2"; }

assert_branch() { remote_has_branch "$1" || fail "branch '$1' does not exist (branches: $(remote_branches | tr '\n' ' '))"; }
assert_no_branch() { ! remote_has_branch "$1" || fail "branch '$1' must not exist"; }
assert_tag() { remote_has_tag "$1" || fail "tag '$1' does not exist"; }
assert_no_tag() { ! remote_has_tag "$1" || fail "tag '$1' must not exist"; }

# ----------------------------------------------------------------------------
# Events and workflow execution
# ----------------------------------------------------------------------------

event_file() { echo "/tmp/event-$ID.json"; }

event_push() { # branch [message]
  jq -n --arg r "$ACTOR/$ID" --arg ref "refs/heads/$1" --arg m "${2:-}" \
    '{repository: {name: $r}, ref: $ref, head_commit: {id: "abc123", message: $m}}' > "$(event_file)"
}

event_pull_request() { # action merged head base [title]
  jq -n --arg r "$ACTOR/$ID" --arg a "$1" --argjson merged "$2" --arg h "$3" --arg b "$4" --arg t "${5:-}" \
    '{action: $a, repository: {name: $r}, pull_request: {merged: $merged, title: $t, head: {ref: $h}, base: {ref: $b}}}' > "$(event_file)"
}

# The branch the workflow runs on (github.ref) is the current one unless given.
event_dispatch() { # [inputs-json] [branch]
  local branch=${2:-$(git -C "$TARGET" rev-parse --abbrev-ref HEAD)}
  jq -n --arg r "$ACTOR/$ID" --arg ref "refs/heads/$branch" --argjson i "${1:-{\}}" \
    '{action: "workflow_dispatch", ref: $ref, repository: {name: $r}, inputs: $i}' > "$(event_file)"
}

# Runs a workflow with act. The workflow is a caller of src/ or a test caller of
# test/resources/workflows/. The result is kept in ACT_RC and in the act log.
#   run_workflow <push|pull_request|workflow_dispatch> <workflow> [act options]
# The options are passed to act, e.g. --var NAME=value for a repository variable.
run_workflow() {
  local event=$1 workflow=$2 file
  shift 2
  file=$WORKFLOWS_DIR/$workflow.yml
  [[ -f "$file" ]] || file=$TEST_WORKFLOWS_DIR/$workflow.yml
  [[ -f "$file" ]] || fail "workflow '$workflow' not found"
  # act names the containers of a job after the name of the job that calls the
  # workflow and the called workflow: two tests that run the same workflow at the
  # same time would remove each other's containers. A copy of the caller with the
  # test id in the names of its jobs makes them different.
  local copy=/tmp/callers-$ID/$workflow.yml
  mkdir -p "$(dirname "$copy")"
  cp "$file" "$copy"
  ID=$ID yq -i '.jobs |= with_entries(.value.name = ((.value.name // .key) + " " + strenv(ID)))' "$copy"
  file=$copy
  step "run $workflow ($event)"
  cd "$TARGET"
  # The job containers are new for every job: a volume keeps ~/.m2 (the Maven
  # distribution of the wrapper, plugins and dependencies) between jobs and tests.
  # One volume per workflow: the tests of a workflow run one after the other, so
  # two jobs never write the same Maven repository at the same time.
  # ACT_NO_M2_CACHE=1 disables it, to test with a clean Maven repository.
  # act starts an artifact server per run on a fixed port: tests in parallel need their own.
  local port=$((34600 + $(cksum <<< "$ID" | cut -d' ' -f1) % 5000))
  local m2=(--container-options "-v act_m2_${workflow}:/root/.m2")
  [[ -n "${ACT_NO_M2_CACHE:-}" ]] && m2=()
  set +e
  local attempt
  for attempt in 1 2; do
    act ${ACT_VERBOSE:+-vv} "$event" -C "$TARGET" -e "$(event_file)" -W "$file" \
      --env GIT_SERVER_URL="http://${ACTOR}:${TOKEN_ENC}@gitserver:3000" \
      --env GITHUB_REPOSITORY="${ACTOR}/${ID}" \
      -s GPG_SECRET_KEY="$(cat ~/.gpgkey)" --artifact-server-port "$port" \
      --action-cache-path "${ACT_CACHES:-/caches}" "${m2[@]}" "$@" > "$ACT_LOG" 2>&1
    ACT_RC=$?
    # With tests in parallel, act can fail on its own infrastructure (it resets
    # the shared cache of an action while another run reads it or copies it, or a
    # container is removed): these errors are not the workflow's, so the run is repeated once.
    if [[ $ACT_RC -ne 0 && $attempt -eq 1 ]] && grep -qE 'Unable to (reset|checkout) |No such container: |Cannot find module .\/var\/run\/act\/actions\/|^\[[^]]*\] remove /(caches|var/cache/act-actions)/' "$ACT_LOG"; then
      echo "   (act infrastructure error, repeating the run)"
      mv "$ACT_LOG" "$ACT_LOG.1"
      continue
    fi
    break
  done
  set -e
  grep -E '(Job succeeded|Job failed|Skipping job)' "$ACT_LOG" | sed 's/^/   /' || true
}

# Result of a job in the last run: success, failure, skipped or missing. The
# jobs of a matrix are named <job>-<n> by act, and the result is a failure if
# any of them failed.
job_result() {
  local job="$1(-[0-9]+)?"
  if grep -qE "^\[$job\].*Job failed" "$ACT_LOG"; then echo failure
  elif grep -qE "^\[$job\].*Job succeeded" "$ACT_LOG"; then echo success
  elif grep -qE "^\[$job\].*Skipping job" "$ACT_LOG"; then echo skipped
  else echo missing
  fi
}

# A job whose condition is false is not started by act, so "skipped" also
# accepts a job that never ran.
assert_job() { # job expected
  local actual
  actual=$(job_result "$1")
  if [[ "$2" == skipped && "$actual" == missing ]]; then return 0; fi
  assert_eq "$actual" "$2" "job '$1'"
}

assert_act_success() { [[ "$ACT_RC" == 0 ]] || fail "the workflow failed (act exit code $ACT_RC)"; }
assert_act_failure() { [[ "$ACT_RC" != 0 ]] || fail "the workflow was expected to fail"; }

# A line of the act log (workflow output): assert_log "text"
assert_log() { grep -qF -- "$1" "$ACT_LOG" || fail "'$1' not found in the workflow log"; }
assert_no_log() { ! grep -qF -- "$1" "$ACT_LOG" || fail "'$1' unexpectedly found in the workflow log"; }

# ----------------------------------------------------------------------------
# Mock of the GitHub API (WireMock)
# ----------------------------------------------------------------------------

# Number of requests received by the mock for a repository of the git server:
#   mock_count_in <repository> <method> <path after /repos/owner/repo> [bodyPatterns-json]
mock_count_in() {
  local path=$3 body=${4:-[]}
  jq -n --arg m "$2" --arg u "/api/v3/repos/$ACTOR/$1/${path}" --argjson b "$body" \
    '{method: $m, urlPattern: $u, bodyPatterns: $b}' \
    | curl -s -X POST "$MOCK/__admin/requests/count" -H 'Content-Type: application/json' -d @- | jq -r '.count'
}

# The same for this test's repository: mock_count <method> <path> [bodyPatterns-json]
mock_count() { mock_count_in "$ID" "$@"; }

# Bodies of the requests received by the mock: mock_bodies <method> <path>
mock_bodies() {
  jq -n --arg m "$1" --arg u "/api/v3/repos/$ACTOR/$ID/$2" '{method: $m, urlPattern: $u}' \
    | curl -s -X POST "$MOCK/__admin/requests/find" -H 'Content-Type: application/json' -d @- \
    | jq -r '.requests[].body'
}

assert_mock_count() { # expected method path [bodyPatterns-json]
  local actual
  actual=$(mock_count "$2" "$3" "${4:-[]}")
  assert_eq "$actual" "$1" "requests $2 $3"
}

# A stub for this test only (removed when the test ends): mock_stub <json>
mock_stub() {
  local id
  id=$(curl -s -X POST "$MOCK/__admin/mappings" -H 'Content-Type: application/json' -d "$1" | jq -r '.id')
  STUBS+=("$id")
}

# The mock reports an open pull request for a head branch (of this test's
# repository, or of the given one).
mock_open_pr() { # number head-branch [repository]
  mock_stub "$(jq -n --arg u "/api/v3/repos/$ACTOR/${3:-$ID}/pulls" --arg h "$ACTOR:$2" --argjson n "$1" '{
    priority: 1,
    request: {method: "GET", urlPath: $u, queryParameters: {head: {equalTo: $h}, state: {equalTo: "open"}}},
    response: {status: 200, headers: {"Content-Type": "application/json"}, jsonBody: [{number: $n}]}
  }')"
}

# ----------------------------------------------------------------------------
# Release assertions
# ----------------------------------------------------------------------------

# Project version in a branch of the git server (the revision property, if the
# pom uses it): remote_version <branch>
remote_version() {
  local pom
  pom=$(remote_file "$1" pom.xml)
  if grep -q '<revision>' <<< "$pom"; then
    sed -n 's#.*<revision>\(.*\)</revision>.*#\1#p' <<< "$pom" | head -n 1
  else
    sed -n 's#^    <version>\(.*\)</version>#\1#p' <<< "$pom" | head -n 1
  fi
}

# The release branch generated by the workflow: assert_release_branch <version> <source>
assert_release_branch() {
  local branch="release/v$1"
  assert_branch "$branch"
  inspect
  assert_eq "$(remote_message "$branch" | head -n 1)" "chore(release): v$1" "release commit"
  assert_contains "$(remote_message "$branch")" "Release-Source: $2" "release commit trailer"
  assert_eq "$(remote_version "$branch")" "$1" "version in $branch"
  assert_contains "$(remote_file "$branch" CHANGELOG.md)" "## [$1] - $(date +%F)" "changelog section"
  assert_not_contains "$(remote_file "$branch" CHANGELOG.md)" "[unreleased]" "changelog"
}

# A pull request was created for the head branch (and only once).
assert_pr_created() { # head-branch [base]
  assert_mock_count 1 POST pulls "[{\"matchesJsonPath\": {\"expression\": \"\$.head\", \"equalTo\": \"$1\"}}, {\"matchesJsonPath\": {\"expression\": \"\$.base\", \"equalTo\": \"${2:-main}\"}}]"
}

# ----------------------------------------------------------------------------
# Maven repository for snapshots (Nexus)
# ----------------------------------------------------------------------------

nexus_api() { docker exec act_nexus curl -s -u "$ACTOR:$TOKEN" "$@"; }

# Ids of the components of an artifact in the snapshot repository.
nexus_components() { # artifactId
  nexus_api "http://localhost:8081/service/rest/v1/search?repository=maven-snapshots&name=$1" | jq -r '.items[].id'
}

nexus_delete() { # artifactId
  local id
  for id in $(nexus_components "$1"); do
    nexus_api -X DELETE "http://localhost:8081/service/rest/v1/components/$id" > /dev/null
  done
}

assert_nexus_has() { # artifactId
  [[ -n "$(nexus_components "$1")" ]] || fail "'$1' was not deployed to the snapshot repository"
}

assert_nexus_lacks() { # artifactId
  [[ -z "$(nexus_components "$1")" ]] || fail "'$1' must not be in the snapshot repository"
}

# ----------------------------------------------------------------------------
# GitHub release assets
# ----------------------------------------------------------------------------

# The mock returns a release for a tag, whose assets are uploaded to this test's
# repository: mock_release_by_tag <tag> [existing-assets-json]
mock_release_by_tag() {
  mock_stub "$(jq -n --arg u "/api/v3/repos/$ACTOR/$ID/releases/tags/$1" \
    --arg upload "https://mockserver:8443/repos/$ACTOR/$ID/releases/1/assets{?name,label}" \
    --arg tag "$1" --argjson assets "${2:-[]}" '{
    priority: 1,
    request: {method: "GET", urlPath: $u},
    response: {status: 200, headers: {"Content-Type": "application/json"},
               jsonBody: {id: 1, tag_name: $tag, upload_url: $upload, assets: $assets}}
  }')"
}

# Number of times an asset was uploaded to the release: mock_uploads <file name>
mock_uploads() {
  jq -n --arg u "/repos/$ACTOR/$ID/releases/1/assets\\?name=$1" '{method: "POST", urlPattern: $u}' \
    | curl -s -X POST "$MOCK/__admin/requests/count" -H 'Content-Type: application/json' -d @- | jq -r '.count'
}

assert_uploaded() { # file name, times
  assert_eq "$(mock_uploads "$1")" "${2:-1}" "uploads of $1"
}

# Simulates what GitHub does when a release pull request is merged with a merge
# commit: the release branch (one commit over main) is merged into main with a
# merge commit and main is pushed. Leaves the working copy on main.
#   merge_release_to_main [release branch]
merge_release_to_main() {
  local branch=${1:-release/v0.0.1}
  cd "$TARGET"
  git checkout -q -b "$branch" main
  commit "chore(release): ${branch#*/}"
  git checkout -q main
  git merge -q --no-ff "$branch" -m "Merge $branch"
  git push -q "$REMOTE" main
}

# ----------------------------------------------------------------------------
# Tags
# ----------------------------------------------------------------------------

# Commit of a (lightweight) tag or of a branch in the git server.
remote_tag_sha() { git ls-remote "$REMOTE" "refs/tags/$1" | cut -f1; }
remote_branch_sha() { git ls-remote "$REMOTE" "refs/heads/$1" | cut -f1; }

assert_tag_at() { # tag branch
  assert_eq "$(remote_tag_sha "$1")" "$(remote_branch_sha "$2")" "commit of the tag $1"
}

# ----------------------------------------------------------------------------
# Other repositories of the git server (for the workflows that update them)
# ----------------------------------------------------------------------------

other_repo_url() { echo "http://${ACTOR}:${TOKEN_ENC}@localhost:3000/${ACTOR}/$ID-$1.git"; }

# Creates another repository, named after the test (<test id>-<name>), with an
# initial commit on main; files can be added with other_repo_commit.
other_repo() { # name
  local repo="$ID-$1" dir="/target/$ID-$1"
  curl -s -o /dev/null -u "$ACTOR:$TOKEN" -X DELETE "$GITEA/api/v1/repos/$ACTOR/$repo" || true
  rm -rf "$dir"
  mkdir -p "$dir"
  git -C "$dir" init -q --initial-branch=main
  git -C "$dir" remote add origin "$(other_repo_url "$1")"
  echo "# $repo" > "$dir/README.md"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Initial commit"
  git -C "$dir" push -q origin main
}

# Writes a file in the repository and pushes it: other_repo_commit <name> <path> <content>
other_repo_commit() {
  local dir="/target/$ID-$1"
  mkdir -p "$(dirname "$dir/$2")"
  printf '%s\n' "$3" > "$dir/$2"
  git -C "$dir" add -A
  git -C "$dir" commit -q -m "Add $2"
  git -C "$dir" push -q origin main
}

other_repo_has_branch() { git ls-remote --exit-code --heads "$(other_repo_url "$1")" "$2" > /dev/null 2>&1; }

# Content of a file in a branch of the repository: other_repo_file <name> <branch> <path>
other_repo_file() {
  local dir rc=0
  dir=$(mktemp -d)
  git clone -q --depth 1 --branch "$2" "$(other_repo_url "$1")" "$dir"
  cat "$dir/$3" || rc=$?
  rm -rf "$dir"
  return $rc
}

# The source of the sync, in the main branch of this test's repository: the
# callers of src/ and .github/syncs.yml, with one entry for the repositories given
# (suffixes of other_repo) that copies the files listed in <files> (default: all).
#   write_callers <repo suffixes, comma separated> [src:dest ...]
write_callers() {
  local repos=$1 entry file
  shift
  cd "$TARGET"
  git checkout -q main
  mkdir -p src .github
  printf 'name: Validate\n# current version\n' > src/validate.yml
  printf 'name: Publish\n' > src/publish.yml
  printf '# Contributing\n' > src/CONTRIBUTING.md
  printf 'Describe the change\n' > src/pull_request_template.md
  local files=("$@")
  if [[ ${#files[@]} -eq 0 ]]; then
    files=(src/validate.yml:.github/workflows/validate.yml src/publish.yml:.github/workflows/publish.yml
           src/CONTRIBUTING.md:CONTRIBUTING.md src/pull_request_template.md:.github/pull_request_template.md)
  fi
  {
    echo "syncs:"
    echo "  - repos:"
    for entry in ${repos//,/ }; do echo "      - $ID-$entry"; done
    echo "    files:"
    for file in "${files[@]}"; do
      echo "      - src: ${file%%:*}"
      echo "        dest: ${file#*:}"
    done
  } > .github/syncs.yml
  git add -A
  git commit -q -m "feat: callers"
  git push -q "$REMOTE" main
}
