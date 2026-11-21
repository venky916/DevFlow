#!/usr/bin/env bash
# Runs ON THE SERVER. The GitHub deploy key is allowed to run only this script (see authorized_keys),
# and what the caller asked for arrives in SSH_ORIGINAL_COMMAND:
#
#   deploy <commit hash>   pull that release, switch to it, and roll back if it is not healthy
#   rollback               switch back to the copy that was running before the last deploy
#   status                 show what is running
#
# Copy it to ~/devflow/deploy.sh with scp (like host-metrics.sh) and run chmod 700 on it.
set -euo pipefail

REPO="${DOCKER_REPO:-venkateshmaliga}"
SERVICES="api ws workers"
KEEP_RELEASES=3
cd "${DEPLOY_DIR:-$HOME/devflow}"

log() { printf '%s %s\n' "$(date -u +%H:%M:%S)" "$*"; }

request="${SSH_ORIGINAL_COMMAND:-${*:-}}"
action=""
tag=""
extra=""
read -r action tag extra <<<"$request" || true

# The api and ws answer on localhost (Caddy is not involved)
healthy() {
  local i
  for i in $(seq 1 30); do
    if curl -fsS --max-time 5 http://127.0.0.1:4000/health 2>/dev/null | grep -q '"status":"ok"' &&
      curl -fsS --max-time 5 http://127.0.0.1:4001/health 2>/dev/null | grep -q '"status":"ok"'; then
      return 0
    fi
    sleep 4
  done
  return 1
}

# The workers have no address, so they must simply stay up and not restart
workers_ok() {
  sleep 15
  local id
  id="$(docker compose ps -q workers | head -n 1)"
  [ -n "$id" ] && [ "$(docker inspect -f '{{.State.Running}} {{.RestartCount}}' "$id")" = "true 0" ]
}

# Compose reads the image tag from the TAG variable
switch_to() {
  # shellcheck disable=SC2086
  TAG="$1" docker compose up -d --no-deps --force-recreate $SERVICES
}

# Keep a copy of what is running right now, so there is something to roll back to
save_rollback_copy() {
  local s id image
  for s in $SERVICES; do
    id="$(docker compose ps -q "$s" | head -n 1)"
    if [ -n "$id" ]; then
      image="$(docker inspect --format '{{.Image}}' "$id")"
      docker tag "$image" "$REPO/devflow-$s:rollback"
    else
      log "no running $s container, so no rollback copy of it"
    fi
  done
}

# Later manual "docker compose up" commands use this tag
remember_tag() {
  touch .env
  grep -v '^TAG=' .env >.env.tmp || true
  printf 'TAG=%s\n' "$1" >>.env.tmp
  mv .env.tmp .env
}

# Keep the newest releases, remove the older tags. The tags latest, rollback and v1, v2 are never touched.
prune_old_releases() {
  local s old
  for s in $SERVICES; do
    docker image ls "$REPO/devflow-$s" --format '{{.CreatedAt}}|{{.Tag}}' |
      sort -r | cut -d'|' -f2 | grep -E '^[0-9a-f]{7,40}$' | tail -n +$((KEEP_RELEASES + 1)) |
      while read -r old; do
        docker rmi "$REPO/devflow-$s:$old" >/dev/null 2>&1 || true
      done || true
  done
  docker image prune -f >/dev/null || true
}

case "$action" in
  deploy)
    if ! [[ "$tag" =~ ^[0-9a-f]{7,40}$ ]] || [ -n "$extra" ]; then
      echo "usage: deploy <commit hash>" >&2
      exit 2
    fi
    log "deploying release $tag"
    save_rollback_copy
    export TAG="$tag"
    # shellcheck disable=SC2086
    docker compose pull $SERVICES
    switch_to "$tag"
    if healthy && workers_ok; then
      remember_tag "$tag"
      prune_old_releases
      log "release $tag is healthy"
    else
      log "release $tag is NOT healthy, rolling back"
      # shellcheck disable=SC2086
      docker compose logs --tail 30 $SERVICES || true
      switch_to rollback
      remember_tag rollback
      exit 1
    fi
    ;;
  rollback)
    docker image inspect "$REPO/devflow-api:rollback" >/dev/null 2>&1 || {
      echo "there is no rollback copy" >&2
      exit 1
    }
    log "rolling back"
    switch_to rollback
    remember_tag rollback
    healthy || {
      log "still not healthy after the rollback"
      exit 1
    }
    log "rolled back and healthy"
    ;;
  status)
    log "TAG in .env: $(grep '^TAG=' .env 2>/dev/null || echo '(none, so latest)')"
    docker compose ps
    if healthy; then log "api and ws answer on localhost"; else log "api or ws does NOT answer"; fi
    ;;
  *)
    echo "usage: deploy <commit hash> | rollback | status" >&2
    exit 2
    ;;
esac