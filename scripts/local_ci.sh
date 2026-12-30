#!/usr/bin/env bash
# Run CI for pull requests on this machine and post a "local-ci" commit status.
#   usage: scripts/local_ci.sh PR_NUMBER...
# This is the primary CI gate; keep the steps in step with .github/workflows/ci.yml.
# It runs the PR's code with your credentials, so PRs from forks are refused.
set -u
[ $# -gt 0 ] || { echo 'usage: scripts/local_ci.sh PR_NUMBER...' >&2; exit 2; }
export PATH="$HOME/.rbenv/shims:$HOME/.rbenv/bin:$HOME/.local/node/bin:$PATH"
export RUBY_YJIT_ENABLE=1 PUPPETEER_SKIP_DOWNLOAD=1
repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner) || exit 2
url=$(git remote get-url origin) || exit 2
logs="${LOCAL_CI_LOGS:-$HOME/.local/state/local-ci}"; mkdir -p "$logs"

exec 9>"$logs/lock"; flock -n 9 || { echo 'another local CI run is active' >&2; exit 2; }

# Puppeteer's Chrome download is x86-only, so use a local Chromium.
chrome=${LOCAL_CI_CHROME:-$(ls -d "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux*/chrome 2>/dev/null | tail -1)}
[ -x "$chrome" ] || { echo 'no Chromium found; set LOCAL_CI_CHROME' >&2; exit 2; }
wrapper=$(mktemp); printf '#!/bin/sh\nexec "%s" --no-sandbox "$@"\n' "$chrome" > "$wrapper"; chmod +x "$wrapper"
export PUPPETEER_EXECUTABLE_PATH=$wrapper

work=
stop_server() {
  local pid_file="$work/tmp/pids/sim_server.pid"
  [ -n "$work" ] && [ -f "$pid_file" ] && kill -TERM -- "-$(cat "$pid_file")" 2>/dev/null
  return 0
}
cleanup() { stop_server; [ -n "$work" ] && rm -rf "$work"; rm -f "$wrapper"; }
trap cleanup EXIT

status() { # sha state description
  gh api -X POST "repos/$repo/statuses/$1" -f state="$2" -f context=local-ci -f description="$3" >/dev/null ||
    echo "could not post status for $1" >&2
}

step() { echo "=== STEP: $1"; }

run_steps() (
  set -e
  cd "$work"
  step 'bundle install'; bundle install
  step 'npm ci'; [ ! -f package.json ] || npm ci
  step 'rules:build'; bundle exec rake rules:build
  step 'UI build'; (cd ui && npm install && npm run build)
  step 'rake all'; timeout 1800 bundle exec rake all
  step 'balance'; timeout 900 bundle exec rake test:balance
)

failed=0
for pr in "$@"; do
  read -r sha head_repo < <(gh api "repos/$repo/pulls/$pr" --jq '"\(.head.sha) \(.head.repo.full_name)"')
  if [ "$head_repo" != "$repo" ]; then
    echo "PR $pr: skipped, head is in a fork ($head_repo)"; failed=1; continue
  fi
  if (exec 3<>/dev/tcp/127.0.0.1/4567) 2>/dev/null; then
    echo 'port 4567 is in use; E2E would test the wrong server' >&2; exit 2
  fi
  work=$(mktemp -d); log="$logs/$sha.log"
  status "$sha" pending "Running on $(uname -m)"
  git clone -q "$url" "$work" && git -C "$work" checkout -q "$sha" || { status "$sha" error 'Checkout failed'; failed=1; continue; }
  start=$SECONDS
  run_steps > "$log" 2>&1; rc=$?
  stop_server
  took="$(( (SECONDS - start) / 60 ))m$(( (SECONDS - start) % 60 ))s"
  if [ $rc = 0 ]; then
    status "$sha" success "Passed on $(uname -m) in $took"
    echo "PR $pr ${sha:0:8}: success in $took"
  else
    last=$(grep '^=== STEP: ' "$log" | tail -1 | cut -d' ' -f3-)
    status "$sha" failure "Failed at '$last' after $took"
    echo "PR $pr ${sha:0:8}: FAILED at '$last' (log: $log)"; failed=1
  fi
  rm -rf "$work"; work=
done
exit $failed
