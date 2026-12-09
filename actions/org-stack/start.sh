#!/bin/zsh
set -euo pipefail
source "${0:A:h}/lib.sh"
ensure_daemon
compose --progress plain up -d
echo
compose ps --format 'table {{.Name}}\t{{.Status}}'
