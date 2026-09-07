#!/bin/bash
# Host-side rebuild for Gallery (run from /home/ambrus/apps/gallery).
set -euo pipefail

cd "$(dirname "$0")/.."

mkdir -p data/albums /home/ambrus/www/aml/gallery.aml.one/downloads
chmod -R u+rwX,g+rwX data || true

docker compose build --pull
docker compose up -d

echo "Waiting for gallery on 127.0.0.1:4070 ..."
for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
  if curl -sf "http://127.0.0.1:4070/health" >/dev/null; then
    echo "gallery is up"
    exit 0
  fi
  sleep 3
done
echo "gallery health check timed out" >&2
docker compose logs --tail=80
exit 1
