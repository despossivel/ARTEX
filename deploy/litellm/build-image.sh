#!/usr/bin/env bash
# Build ARTEX's own LiteLLM gateway image from the Decepticon source tree,
# so ARTEX does not depend on pulling the prebuilt image from the Decepticon
# container registry.
#
# The gateway is upstream LiteLLM (ghcr.io/berriai/litellm) plus Decepticon's
# OAuth handler files. Those files are Apache-2.0 licensed and live in the
# Decepticon repo (https://github.com/bittersecurity/decepticon); they are NOT
# vendored into this repo. You need a local checkout of that repo to build.
#
# Usage:
#   deploy/litellm/build-image.sh [PATH_TO_DECEPTICON_SRC] [IMAGE_TAG]
# Defaults:
#   PATH_TO_DECEPTICON_SRC = ~/Documents/laboratorio/decepticon
#   IMAGE_TAG              = artex-litellm:local
#
# Then set in your .env:
#   ARTEX_LITELLM_IMAGE=artex-litellm:local
# and bring it up:
#   docker compose -f docker-compose.yml -f docker-compose.litellm.yml up -d litellm litellm-db
set -euo pipefail

SRC="${1:-$HOME/Documents/laboratorio/decepticon}"
TAG="${2:-artex-litellm:local}"
DOCKERFILE="$SRC/containers/litellm.Dockerfile"

if [[ ! -f "$DOCKERFILE" ]]; then
  echo "error: $DOCKERFILE not found." >&2
  echo "Pass the path to a Decepticon source checkout as the first argument:" >&2
  echo "  $0 /path/to/decepticon" >&2
  exit 1
fi

echo ">> building $TAG from $SRC (dockerfile: containers/litellm.Dockerfile)"
docker build -f "$DOCKERFILE" -t "$TAG" "$SRC"
echo ">> done: $TAG"
echo ">> set ARTEX_LITELLM_IMAGE=$TAG in your .env, then bring up litellm."
