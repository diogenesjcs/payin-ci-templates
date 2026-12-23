#!/usr/bin/env bash
# spec-check (ADR-0034; processo SDD, seção 7): determinístico, sem LLM. Roda na raiz do repositório.
#
#   SC_BRANCH       branch de origem do MR
#   SC_BASE         commit da branch de destino
#   SC_LABELS       rótulos do MR, separados por vírgula
#   SC_DESCRIPTION  descrição do MR
#   SC_SPECKIT, SC_PRESET  versões exigidas
set -euo pipefail

: "${SC_BRANCH:?}" "${SC_BASE:?}" "${SC_SPECKIT:?}" "${SC_PRESET:?}"
errors=0
bad() { printf '✘ %s\n' "$*"; errors=$((errors + 1)); }
good() { printf '✔ %s\n' "$*"; }

mapfile -t changed < <(git diff --name-only "$SC_BASE...HEAD")
feature=""
[[ "$SC_BRANCH" =~ ^[0-9]{3}-[a-z0-9-]+$ ]] && feature="$SC_BRANCH"

# 1. Pasta da feature, ambiguidades, tarefas, checklists, índice e descrição do MR.
if [ -n "$feature" ]; then
  dir="specs/$feature"
  for f in spec.md plan.md tasks.md; do
    if [ -s "$dir/$f" ]; then good "$dir/$f existe"; else bad "$dir/$f não existe"; fi
  done
  if [ -d "$dir" ]; then
    if found="$(grep -rnF '[NEEDS CLARIFICATION' "$dir")"; then bad "ambiguidade aberta:"; sed 's/^/    /' <<<"$found"
    else good "nenhuma ambiguidade aberta"; fi
  fi
  if [ -f "$dir/tasks.md" ]; then
    if found="$(grep -nE '^[[:space:]]*[-*] \[ \]' "$dir/tasks.md")"; then bad "tarefas abertas em $dir/tasks.md:"; sed 's/^/    /' <<<"$found"
    else good "tarefas concluídas"; fi
  fi
  if compgen -G "$dir/checklists/*.md" >/dev/null; then
    if found="$(grep -nE '^[[:space:]]*[-*] \[ \]' "$dir"/checklists/*.md /dev/null)"; then bad "checklist não aprovado:"; sed 's/^/    /' <<<"$found"
    else good "checklists aprovados"; fi
  else
    bad "$dir/checklists/ não tem checklist"
  fi
  if grep -qF "$feature" specs/README.md 2>/dev/null; then good "specs/README.md lista a feature"; else bad "specs/README.md não lista $feature"; fi
  if [[ "${SC_DESCRIPTION:-}" == *"$dir"* ]]; then good "a descrição do MR cita $dir"; else bad "a descrição do MR não cita $dir"; fi
fi

# 2. Specs entregues não mudam: o que já está na branch de destino está entregue (flow-forward).
delivered=""
for f in "${changed[@]}"; do
  [[ "$f" =~ ^(specs/[0-9]{3}-[^/]+)/ ]] || continue
  d="${BASH_REMATCH[1]}"
  if git cat-file -e "$SC_BASE:$d" 2>/dev/null; then delivered+="    $f"$'\n'; fi
done
if [ -n "$delivered" ]; then bad "o MR altera feature já entregue:"; printf '%s' "$delivered"; else good "nenhuma feature entregue foi alterada"; fi

# 3. Código sem spec.
if [ -z "$feature" ] && printf '%s\n' "${changed[@]}" | grep -qE '(^|/)src/'; then
  if [[ ",${SC_LABELS:-}," == *",no-spec,"* ]]; then printf '⚠ código sem spec, liberado pelo rótulo no-spec\n'
  else bad "há mudança em src/ numa branch sem feature (NNN-nome) e sem o rótulo no-spec"; fi
fi

# 4. Versões do Spec Kit e do preset.
v="$(jq -r '.speckit_version // empty' .specify/init-options.json 2>/dev/null || true)"
if [ "$v" = "$SC_SPECKIT" ]; then good "Spec Kit $v"; else bad "Spec Kit ${v:-ausente}; o template exige $SC_SPECKIT"; fi
v="$(sed -nE 's/^  version: "?([^"]+)"?$/\1/p' .specify/presets/payin-base/preset.yml 2>/dev/null | head -1 || true)"
if [ "$v" = "$SC_PRESET" ]; then good "preset payin-base $v"; else bad "preset payin-base ${v:-ausente}; o template exige $SC_PRESET"; fi

if [ "$errors" -gt 0 ]; then printf '\nspec-check: %d problema(s)\n' "$errors"; exit 1; fi
printf '\nspec-check: aprovado\n'
