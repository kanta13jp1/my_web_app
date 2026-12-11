#!/usr/bin/env bash
set -euo pipefail

service_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
image="$1"

exec docker build --tag "$image" --file - "$service_dir" <<'DOCKERFILE'
FROM python:3.12-slim-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/* \
    && pip install --no-cache-dir Pillow==12.2.0
WORKDIR /app
COPY server.py .
USER 65532:65532
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
CMD ["python", "server.py"]
DOCKERFILE
