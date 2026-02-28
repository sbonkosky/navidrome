#!/usr/bin/env bash
set -euo pipefail

docker build -t registry.bonk.website/navidrome:latest .
docker push registry.bonk.website/navidrome:latest

cd "$HOME/Projects/_homelab/docker/projects/media"
if command -v rdc >/dev/null 2>&1; then
  rdc pull navidrome
  rdc up -d --no-deps navidrome
else
  docker --context docker-vm compose pull navidrome
  docker --context docker-vm compose up -d --no-deps navidrome
fi
