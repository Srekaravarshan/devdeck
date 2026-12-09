#!/bin/zsh
# Exit codes understood by DevDeck: 0 running, 1 stopped, 2 partial, other = error. First stdout line = detail.
source "${0:A:h}/lib.sh"
docker info >/dev/null 2>&1 || { echo "Docker daemon down"; exit 1; }
total=$(compose config --services 2>/dev/null | wc -l | tr -d ' ')
up=$(compose ps --status running --services 2>/dev/null | wc -l | tr -d ' ')
echo "$up/$total running"
(( up == 0 )) && exit 1
(( up < total )) && exit 2
exit 0
