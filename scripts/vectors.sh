#!/usr/bin/env bash
# Regenerates shared/vectors.json from the Swift engine. Runs where Swift is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
swift run --package-path Packages/JigsawCore jigsaw-vectors > shared/vectors.json.tmp
mv shared/vectors.json.tmp shared/vectors.json
