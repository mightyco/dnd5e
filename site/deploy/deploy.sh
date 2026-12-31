#!/usr/bin/env bash
# Builds, tests, packages and deploys the simulator to a production host over SSH, with automatic rollback.
# Touches only the simulator. It stores nothing, so there is no database to snapshot.
# Usage:
#   ./site/deploy/deploy.sh <ssh-target>
#   ./site/deploy/deploy.sh <ssh-target> --rollback [release]
set -euo pipefail
source "$(dirname "$0")/settings.sh"
cd "$REPO"

TARGET="${1:-}"
MODE="${2:-deploy}"
ROLLBACK_TO="${3:-}"

if [[ -z "$TARGET" ]]; then
  echo "Usage: $0 <ssh-target> [--rollback [release]]" >&2
  exit 1
fi

REMOTE_CHECK="
APP=$PROD_APP_DIR UNIT=$PROD_APP_UNIT SOCKET=/run/$PROD_RUNTIME_DIR/sim/app.sock
"'
# Asks the simulator on its own socket, so the result does not depend on the portal or router.
# No user has id 0. The last request runs a simulation, so it also checks Ruby.
health() {
  local url=http://app/sim
  for _ in $(seq 1 20); do
    c1=$(curl -s -o /dev/null -w "%{http_code}" --unix-socket $SOCKET $url/ || true)
    c2=$(curl -s -o /dev/null -w "%{http_code}" --unix-socket $SOCKET $url/api/simulations || true)
    c3=$(curl -s -o /dev/null -w "%{http_code}" --unix-socket $SOCKET -H "X-User-Id: 0" -H "Content-Type: application/json" -X POST $url/api/simulations/run/party-vs-boss || true)
    if [[ "$c1" == "200" && "$c2" == "401" && "$c3" == "200" ]]; then
      return 0
    fi
    sleep 0.5
  done
  echo "Health check failed: /sim/=$c1 simulations without a user=$c2 run=$c3" >&2
  return 1
}

activate() {
  ln -sfn "$1" "$APP/current" &&
    install -m 644 "$1/app.service" "/etc/systemd/system/$UNIT.service" &&
    systemctl daemon-reload &&
    systemctl reenable -q "$UNIT" &&
    systemctl restart "$UNIT"
}
'

if [[ "$MODE" == "--rollback" ]]; then
  ssh "$TARGET" sudo bash -s -- "$ROLLBACK_TO" <<EOF
set -euo pipefail
$REMOTE_CHECK
current="\$(readlink -f \$APP/current 2>/dev/null || true)"
chosen="\${1:-}"
if [[ -z "\$chosen" ]]; then
  chosen="\$(ls -1 \$APP/releases | sort -r | while read -r r; do
    [[ "\$APP/releases/\$r" != "\$current" ]] && { echo "\$r"; break; }
  done)"
fi
if [[ -z "\$chosen" || ! -d "\$APP/releases/\$chosen" ]]; then
  echo "No release to roll back to. Available:" >&2
  ls -1 \$APP/releases >&2
  exit 1
fi
echo "Rolling back to \$chosen"
activate "\$APP/releases/\$chosen"
health
echo "Rolled back and healthy: \$chosen"
EOF
  exit 0
fi

if [[ "$MODE" != "deploy" ]]; then
  echo "Unknown option: $MODE" >&2
  exit 1
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree has uncommitted changes. Commit first so the release matches git." >&2
  exit 1
fi

echo "Running tests and build..."
bundle exec rake test
(cd site && npm run -s typecheck && RUBY="$RUBY_DIR/bin/ruby" npm test)
(cd ui && npm run -s build:site)

if ! ssh "$TARGET" test -x "$RUBY_DIR/bin/ruby"; then
  echo "Installing Ruby from $RUBY_DIR..."
  if [[ "$(ssh "$TARGET" uname -m)" != "$(uname -m)" ]]; then
    echo "The host has another architecture. Install Ruby in $RUBY_DIR there first." >&2
    exit 1
  fi
  tar -C "$RUBY_DIR" --exclude='*.a' --exclude=./include --exclude=./share -czf - . |
    ssh "$TARGET" "sudo sh -c 'set -e; rm -rf $RUBY_DIR.new; mkdir -p $RUBY_DIR.new; tar --no-same-owner -xzf - -C $RUBY_DIR.new; chmod -R u=rwX,go=rX $RUBY_DIR.new; mv $RUBY_DIR.new $RUBY_DIR'"
fi
ssh "$TARGET" "$RUBY_DIR/bin/ruby" --yjit -v

RELEASE="$(date -u +%Y%m%dT%H%M%SZ)-$(git rev-parse --short HEAD)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ARCHIVE="$STAGE/release.tar.gz"
render prod-app.service.in > "$STAGE/app.service"

tar -czf "$ARCHIVE" \
  -C "$STAGE" app.service \
  -C "$REPO" \
  lib/dnd5e \
  data/rules_cache.json \
  data/schemas \
  data/simulations/presets \
  scripts/site_engine.rb \
  site/package.json \
  site/common \
  site/server \
  site/dist

if tar -tzf "$ARCHIVE" | grep -E '(^|/)(node_modules|\.git)(/|$)|\.(db|env)$'; then
  echo "Refusing to deploy: archive contains unexpected files" >&2
  exit 1
fi

echo "Uploading release $RELEASE ($(du -h "$ARCHIVE" | awk '{print $1}')) to $TARGET..."
ssh "$TARGET" "cat > /tmp/sim-release-${RELEASE}.tar.gz" < "$ARCHIVE"

ssh "$TARGET" sudo bash -s -- "$RELEASE" <<EOF
set -euo pipefail
$REMOTE_CHECK
RELEASE="\$1"
TARBALL="/tmp/sim-release-\${RELEASE}.tar.gz"
DEST="\$APP/releases/\${RELEASE}"
PREV="\$(readlink -f \$APP/current 2>/dev/null || true)"
trap 'rm -f "\$TARBALL"' EXIT

id -u $PROD_USER >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin --user-group $PROD_USER

mkdir -p "\$DEST"
tar -xzf "\$TARBALL" -C "\$DEST"
chown -R root:root "\$DEST"
chmod -R u=rwX,go=rX "\$DEST"

if ! (activate "\$DEST" && health); then
  echo "Deploy failed! Recent logs:" >&2
  journalctl -u "\$UNIT" -n 20 --no-pager -o cat >&2 || true
  if [[ -n "\$PREV" && -d "\$PREV" ]]; then
    echo "Rolling back to \$(basename "\$PREV")..." >&2
    activate "\$PREV"
    health && echo "Rollback succeeded." >&2
  else
    systemctl disable -q --now "\$UNIT" || true
  fi
  exit 1
fi

# Keep the 5 newest releases.
for old in \$(ls -1 \$APP/releases | sort | head -n -5); do
  [[ "\$APP/releases/\$old" != "\$(readlink -f \$APP/current)" ]] && rm -rf "\$APP/releases/\$old"
done

echo "Deployed and healthy: \$RELEASE"
EOF
