#!/usr/bin/env bash
# Deploy the static site to the kidscode EC2 box (Caddy serves /srv/actioncut/current).
#
#   scripts/deploy.sh              # test, build, upload, switch
#   SKIP_BUILD=1 scripts/deploy.sh # upload the existing build/ as is
#   scripts/deploy.sh --rollback   # point current back to the previous release
#
# Each deploy is a new folder in /srv/actioncut/releases; unchanged files are
# hard-linked to the previous release, the switch is an atomic symlink rename,
# and the last 5 releases are kept.
set -euo pipefail

HOST="${DEPLOY_HOST:-kidscode}"
ROOT=/srv/actioncut
KEEP=5

cd "$(dirname "$0")/.."

if [[ "${1:-}" == "--rollback" ]]; then
  ssh "$HOST" "set -e; cd $ROOT
    cur=\$(readlink current)
    prev=\$(ls -1d releases/* | sort | grep -B1 -x \"\$cur\" | head -n1)
    [ -n \"\$prev\" ] && [ \"\$prev\" != \"\$cur\" ] || { echo 'no previous release'; exit 1; }
    ln -sfn \"\$prev\" current.tmp && mv -Tf current.tmp current
    echo \"current: \$cur -> \$prev\""
  exit 0
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "warning: the working tree has uncommitted changes" >&2
fi

if [[ -z "${SKIP_BUILD:-}" ]]; then
  npm test
  npm run build
fi
[[ -f build/index.html ]] || { echo "build/index.html not found" >&2; exit 1; }

REL="releases/$(date -u +%Y%m%d-%H%M%S)-$(git rev-parse --short HEAD)"
PREV="$(ssh "$HOST" "readlink $ROOT/current || true")"

rsync -az --delete --exclude .DS_Store \
  ${PREV:+--link-dest="$ROOT/$PREV"} \
  build/ "$HOST:$ROOT/$REL/"

ssh "$HOST" "set -e; cd $ROOT
  ln -sfn $REL current.tmp && mv -Tf current.tmp current
  ls -1d releases/* | sort | head -n -$KEEP | xargs -r rm -rf
  echo \"current: \$(readlink current)\""
