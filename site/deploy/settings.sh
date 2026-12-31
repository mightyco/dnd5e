# Sourced by the scripts here. Loads site.env and fills in the unit templates.
DEPLOY_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$DEPLOY_DIR/../.." && pwd)"
SETTINGS="$(grep -oE '^[A-Z_]+' "$DEPLOY_DIR/site.env.example")"

if [[ ! -f "$DEPLOY_DIR/site.env" ]]; then
  echo "Copy site/deploy/site.env.example to site/deploy/site.env and fill it in" >&2
  exit 1
fi
set -a
source "$DEPLOY_DIR/site.env"
set +a
export REPO
for name in $SETTINGS; do
  [[ -n "${!name:-}" ]] || { echo "$name is missing from site/deploy/site.env" >&2; exit 1; }
done

render() {
  envsubst "\$REPO $(printf '$%s ' $SETTINGS)" < "$DEPLOY_DIR/$1"
}
