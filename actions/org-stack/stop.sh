#!/bin/zsh
# `compose stop`: containers and volumes are kept, next start is fast.
set -euo pipefail
source "${0:A:h}/lib.sh"
if ! docker info >/dev/null 2>&1; then
  echo "Docker daemon not running; nothing to stop."
  exit 0
fi
compose --progress plain stop
echo
compose ps -a --format 'table {{.Name}}\t{{.Status}}'
