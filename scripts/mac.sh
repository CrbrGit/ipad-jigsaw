#!/usr/bin/env bash
# Syncs the project to the build Mac and runs a command there, from the project folder.
#   scripts/mac.sh 'cd Packages/JigsawCore && swift test'
# Set JIGSAW_MAC (user@host) and optionally JIGSAW_KEY (SSH key), here or in the untracked .mac.env.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f .mac.env ]; then . ./.mac.env; fi
: "${JIGSAW_MAC:?Set JIGSAW_MAC to user@host}"
key=${JIGSAW_KEY:-$HOME/.ssh/id_ed25519}
ssh_opts="-i $key -o IdentitiesOnly=yes -o BatchMode=yes"
rsync -az --delete -e "ssh $ssh_opts" \
  --exclude .git --exclude .claude --exclude .mac.env --exclude .build --exclude build \
  --exclude .work --exclude '*.xcodeproj' ./ "$JIGSAW_MAC:jigsaw/"
[ $# -eq 0 ] && exit 0
# shellcheck disable=SC2086,SC2029
ssh $ssh_opts "$JIGSAW_MAC" "cd jigsaw && $*"
