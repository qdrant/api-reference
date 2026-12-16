#!/usr/bin/env bash

set -euo pipefail

# Copies the Serverless REST spec from the REST proxy in qdrant/qdrant-serverless, which takes the point
# routes from the Qdrant OpenAPI and defines the collection routes itself, and gives it the same overrides
# (titles, descriptions, snippets) as the Qdrant API for the endpoints serverless serves.
# Usage: tools/sync-serverless-openapi.sh [path/to/openapi.json]  (default: qdrant-serverless's dev via gh)

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
API_DIR="$PROJECT_ROOT/fern/apis/serverless"
SOURCE="$(mktemp)"
SNIPPETS="$(mktemp)"
trap 'rm -f "$SOURCE" "$SNIPPETS"' EXIT

if [ $# -ge 1 ]; then
    cp "$1" "$SOURCE"
else
    gh api "repos/qdrant/qdrant-serverless/contents/crates/rest-proxy/api/openapi.json?ref=${REST_PROXY_REF:-dev}" \
        -H "Accept: application/vnd.github.raw" > "$SOURCE"
fi

cd "$PROJECT_ROOT"
python tools/order_openapi_file.py --openapi "$SOURCE" --output "$API_DIR/openapi.json"

python tools/generate_snippet_overwrites.py --openapi "$API_DIR/openapi.json" --output "$SNIPPETS" > /dev/null
yq eval-all 'select(fileIndex == 0) * select(fileIndex == 1) * select(fileIndex == 2)' \
    fern/openapi-overrides-template.yml \
    "$SNIPPETS" \
    fern/api-description-overwrites.yml \
    > "$API_DIR/openapi-overrides.yml"
python tools/clear_overrides.py --openapi "$API_DIR/openapi.json" --overrides "$API_DIR/openapi-overrides.yml" > /dev/null
# The spec describes the collection routes it defines itself; keep its text there.
yq -i '.paths |= with_entries(select(.key | test("/points|/facet$") | not) |= (.value[] |= del(.description)))' \
    "$API_DIR/openapi-overrides.yml"
yq -i 'del(.paths[] | select(length == 0))' "$API_DIR/openapi-overrides.yml"
