# Shared by start/stop/status. Pinned to app-v1 so worktree2's compose file (same container names) is never picked up.
compose() {
  docker compose --project-name "$STACK_PROJECT" --project-directory "$STACK_DIR" \
    -f "$STACK_DIR/docker-compose.yml" --ansi never "$@"
}

# Docker app behind the current context: OrbStack or Docker Desktop.
docker_app() {
  case "$(docker context show 2>/dev/null)" in
    orbstack) echo OrbStack ;;
    *) echo Docker ;;
  esac
}

ensure_daemon() {
  docker info >/dev/null 2>&1 && return 0
  local app; app="$(docker_app)"
  echo "Docker daemon not reachable, opening $app…"
  open -ga "$app"
  for _ in {1..90}; do
    docker info >/dev/null 2>&1 && { echo "Docker daemon is up."; return 0; }
    sleep 2
  done
  echo "Docker daemon did not come up within 180s." >&2
  return 1
}
