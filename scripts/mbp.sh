#!/usr/bin/env bash
# Sync this repo to the Mac (ssh) and build/run it there.
# Usage: scripts/mbp.sh sync|build|test|install|run|deploy|shell
# deploy = sync + build + install (to ~/Applications/kici.app, so Spotlight/Launchpad find it) + run.
set -euo pipefail

HOST="${MBP_HOST:-mbp}"                       # ssh config alias of the Mac
REMOTE_DIR="${MBP_DIR:-Developer/vPet}"       # relative to the MBP user's $HOME
BUILD_CMD="${BUILD_CMD:-scripts/build-app.sh}"
TEST_CMD="${TEST_CMD:-DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test}"
INSTALL_CMD="${INSTALL_CMD:-mkdir -p ~/Applications && rm -rf ~/Applications/kici.app && ditto build/kici.app ~/Applications/kici.app}"
RUN_CMD="${RUN_CMD:-pkill -x kici; sleep 1; open ~/Applications/kici.app}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

sync() {
  ssh "$HOST" "mkdir -p '$REMOTE_DIR'"
  rsync -az --delete \
    --exclude .git/ --exclude .agent/ --exclude .claude/ \
    --exclude .build/ --exclude build/ --exclude dist/ --exclude node_modules/ \
    --exclude .env --exclude '.env.*' \
    "$ROOT/" "$HOST:$REMOTE_DIR/"
  echo "synced -> $HOST:~/$REMOTE_DIR"
}
remote() { ssh "$HOST" "cd '$REMOTE_DIR' && $1"; }

case "${1:-}" in
  sync)   sync ;;
  build)  sync; remote "$BUILD_CMD" ;;
  test)   sync; remote "$TEST_CMD" ;;
  install) remote "$INSTALL_CMD" ;;
  run)    remote "$RUN_CMD" ;;
  deploy) sync; remote "$BUILD_CMD"; remote "$INSTALL_CMD"; remote "$RUN_CMD" ;;
  shell)  ssh -t "$HOST" "cd '$REMOTE_DIR' && exec \$SHELL -l" ;;
  *) echo "usage: $0 sync|build|test|install|run|deploy|shell" >&2; exit 2 ;;
esac
