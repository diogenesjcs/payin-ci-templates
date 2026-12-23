#!/usr/bin/env bash
# Leva a imagem ao gitops (ADR-0007, ADR-0027). Uso: gitops.sh deploy|promote <ambiente>
#   deploy   abre o MR e faz o merge (dev)
#   promote  só abre o MR; uma pessoa faz o merge (hml)
# Precisa de SERVICE, IMAGE, VERSION, DIGEST e GITOPS_TOKEN.
set -euo pipefail
mode="$1" env="$2"
: "${SERVICE:?}" "${IMAGE:?}" "${VERSION:?}" "${DIGEST:?}"
[ -n "${GITOPS_TOKEN:-}" ] || { echo "✘ sem GITOPS_TOKEN: a branch é protegida? A variável vem do task tofu:apply"; exit 1; }
[[ "$DIGEST" =~ ^sha256:[a-f0-9]{64}$ ]] || { echo "✘ digest inválido: $DIGEST"; exit 1; }

project="$CI_API_V4_URL/projects/payin%2Fplatform%2Fgitops"
file="services/$SERVICE/$env/image.yaml"; enc="$(jq -rn --arg f "$file" '$f|@uri')"
branch="deploy/$SERVICE-$env-$VERSION"
title="chore($env): $SERVICE $VERSION"
[ "$mode" = promote ] && title="chore($env): promove $SERVICE $VERSION"

api() { # <método> <caminho> [corpo json]
  local out code
  out="$(curl -sS -w '\n%{http_code}' -X "$1" -H "PRIVATE-TOKEN: $GITOPS_TOKEN" ${3:+-H 'Content-Type: application/json' -d "$3"} "$project$2")"
  code="${out##*$'\n'}"; printf '%s' "${out%$'\n'*}"
  [ "$code" != 401 ] || echo "✘ token do robô recusado: rode task tofu:apply no payin-infra" >&2
  [ "$code" -lt 400 ]
}

content="$(printf '# Escrito pelo pipeline de %s; não editar à mão.\nimage:\n  repository: %s\n  tag: "%s"\n  digest: %s\n' "$SERVICE" "$IMAGE" "$VERSION" "$DIGEST")"
if ! api GET "/repository/files/$(jq -rn --arg f "services/$SERVICE/$env/app.yaml" '$f|@uri')?ref=main" >/dev/null; then
  if [ "$mode" = promote ]; then echo "sem services/$SERVICE/$env no gitops: nada a promover"; exit 0; fi
  echo "✘ crie services/$SERVICE/$env no gitops"; exit 1
fi

# Pipeline antigo que termina depois não volta o ambiente (voltar é decisão de uma pessoa, no gitops).
newer() { [ "$1" != "$VERSION" ] && [ "$(printf '%s\n%s\n' "$1" "$VERSION" | sort -V | tail -1)" = "$1" ]; }
if live="$(api GET "/repository/files/$enc?ref=main")"; then
  live="$(jq -r .content <<<"$live" | base64 -d | sed -nE 's/^  tag: "?([^"]+)"?$/\1/p')"
  if [ -n "$live" ] && newer "$live"; then echo "✔ $env já está em $live, mais nova que $VERSION: nada a fazer"; exit 0; fi
fi
if [ "$mode" = promote ]; then
  while read -r open; do
    if newer "$open"; then echo "✔ já há promoção aberta para $open: nada a fazer"; exit 0; fi
  done < <(api GET "/merge_requests?state=opened&per_page=100" \
    | jq -r --arg p "deploy/$SERVICE-$env-" '.[].source_branch | select(startswith($p)) | ltrimstr($p)')
fi

for attempt in 1 2 3; do
  action=create
  if current="$(api GET "/repository/files/$enc?ref=main")"; then
    action=update
    if [ "$(jq -r .content <<<"$current" | base64 -d)" = "$content" ]; then echo "✔ $env já está em $VERSION"; exit 0; fi
  fi
  # force refaz a branch a partir da main: serve ao pipeline repetido e ao conflito.
  api POST /repository/commits "$(jq -n --arg b "$branch" --arg m "$title" --arg a "$action" --arg f "$file" --arg c "$content"$'\n' \
    '{branch: $b, start_branch: "main", force: true, commit_message: $m, actions: [{action: $a, file_path: $f, content: $c}]}')" >/dev/null

  iid="$(api GET "/merge_requests?state=opened&source_branch=$(jq -rn --arg b "$branch" '$b|@uri')" | jq -r '.[0].iid // empty')"
  if [ -z "$iid" ]; then
    iid="$(api POST /merge_requests "$(jq -n --arg b "$branch" --arg t "$title" --arg d "Imagem \`$IMAGE:$VERSION\`, digest \`$DIGEST\`. Origem: $CI_PIPELINE_URL" \
      '{source_branch: $b, target_branch: "main", title: $t, description: $d, remove_source_branch: true, squash: true}')" | jq -r .iid)"
  fi
  echo "✔ MR !$iid: $title"

  if [ "$mode" = promote ]; then
    # Só a promoção mais nova fica aberta.
    api GET "/merge_requests?state=opened&per_page=100" \
      | jq -r --arg p "deploy/$SERVICE-$env-" --arg b "$branch" '.[] | select((.source_branch | startswith($p)) and .source_branch != $b) | .iid' \
      | while read -r old; do api PUT "/merge_requests/$old" '{"state_event": "close"}' >/dev/null; echo "✔ MR !$old fechado: substituído"; done
    exit 0
  fi

  for _ in $(seq 20); do
    status="$(api GET "/merge_requests/$iid" | jq -r .detailed_merge_status)"
    case "$status" in
      mergeable)
        if api PUT "/merge_requests/$iid/merge" '{"squash": true, "should_remove_source_branch": true}' >/dev/null; then echo "✔ merge em $env"; exit 0; fi ;;
      conflict|need_rebase) break ;;
    esac
    sleep 2
  done
  echo "tentativa $attempt: MR em estado $status; refazendo a branch"
done
echo "✘ não foi possível fazer o merge do MR !$iid"; exit 1
