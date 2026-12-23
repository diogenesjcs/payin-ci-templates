#!/usr/bin/env bash
# Cria a tag v<versão> e a release no commit atual, se ainda não existirem. Uso: release.sh <versão>
# O texto vem dos Conventional Commits desde a tag anterior.
set -euo pipefail
version="$1"; tag="v$version"
api="$CI_API_V4_URL/projects/$CI_PROJECT_ID"
code="$(curl -sS -o /dev/null -w '%{http_code}' -H "JOB-TOKEN: $CI_JOB_TOKEN" "$api/releases/$tag")"
if [ "$code" = 200 ]; then echo "release $tag já existe"; exit 0; fi
last="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
notes="$(git log --no-merges --format='- %s (%h)' "${last:+$last..}HEAD")"
jq -n --arg t "$tag" --arg r "$CI_COMMIT_SHA" --arg d "$notes" '{tag_name: $t, name: $t, ref: $r, description: $d}' \
  | curl -sS --fail-with-body -X POST -H "JOB-TOKEN: $CI_JOB_TOKEN" -H 'Content-Type: application/json' -d @- "$api/releases" >/dev/null
echo "release $tag criada"
