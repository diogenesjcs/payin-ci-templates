#!/usr/bin/env bash
# Testes do spec-check e do version.sh em repositórios temporários.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@payin.test GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@payin.test
export SC_SPECKIT=1.5.1 SC_PRESET=1.0.0
n=0; failed=0

result() { # <nome> <esperado 0|1> <obtido> <saída> <trecho esperado>
  n=$((n + 1))
  if [ "$2" = "$3" ] && grep -qF -- "$5" <<<"$4"; then echo "✔ $1"
  else echo "✘ $1 (código $3, esperado $2, trecho: $5)"; sed 's/^/    /' <<<"$4"; failed=$((failed + 1)); fi
}

# Repositório com uma feature entregue (001) e a feature 002 completa numa branch.
fixture() {
  rm -rf "$tmp/r"; mkdir -p "$tmp/r"; cd "$tmp/r" || exit 1
  git init -q -b main .
  mkdir -p .specify/presets/payin-base specs/001-a/checklists src
  echo '{"speckit_version": "1.5.1"}' > .specify/init-options.json
  printf 'schema_version: "1.0"\npreset:\n  id: "payin-base"\n  version: "1.0.0"\n' > .specify/presets/payin-base/preset.yml
  echo x | tee specs/001-a/spec.md specs/001-a/plan.md specs/001-a/tasks.md >/dev/null
  echo '| 001-a |' > specs/README.md; echo a > src/a.kt
  git add -A; git commit -qm "feat: base"
  git checkout -qb 002-b; mkdir -p specs/002-b/checklists
  echo ok | tee specs/002-b/spec.md specs/002-b/plan.md >/dev/null
  echo '- [X] T001 feito' > specs/002-b/tasks.md
  echo '- [x] CHK001 revisado' > specs/002-b/checklists/payments.md
  echo '| 002-b |' >> specs/README.md; echo b > src/b.kt
  export SC_BRANCH=002-b SC_BASE=main SC_LABELS="" SC_DESCRIPTION="Entrega specs/002-b"
}
check() { # <nome> <esperado> <trecho>
  git add -A; git commit -qm x --allow-empty
  local out rc=0; out="$(bash "$root/scripts/spec-check.sh" 2>&1)" || rc=$?
  result "spec-check: $1" "$2" "$rc" "$out" "$3"
}

fixture; check "feature completa" 0 "aprovado"
fixture; rm specs/002-b/spec.md; check "sem spec" 1 "specs/002-b/spec.md não existe"
fixture; rm -r specs/002-b; check "sem a pasta" 1 "specs/002-b/plan.md não existe"
fixture; echo 'FR [NEEDS CLARIFICATION: prazo]' >> specs/002-b/spec.md; check "ambiguidade aberta" 1 "ambiguidade aberta"
fixture; echo '- [ ] T002 falta' >> specs/002-b/tasks.md; check "tarefa aberta" 1 "T002 falta"
fixture; echo '- [ ] CHK002 falta' >> specs/002-b/checklists/payments.md; check "checklist não aprovado" 1 "CHK002 falta"
fixture; rm -r specs/002-b/checklists; check "sem checklist" 1 "não tem checklist"
fixture; echo '| 001-a |' > specs/README.md; check "fora do índice" 1 "não lista 002-b"
fixture; SC_DESCRIPTION="oi"; check "MR não cita a spec" 1 "não cita specs/002-b"
fixture; echo y >> specs/001-a/spec.md; check "feature entregue alterada" 1 "já entregue"
fixture; SC_BRANCH=ajuste; check "código sem spec" 1 "sem o rótulo no-spec"
fixture; SC_BRANCH=ajuste SC_LABELS="infra,no-spec"; check "código com no-spec" 0 "liberado pelo rótulo"
fixture; SC_BRANCH=ajuste; rm src/b.kt; check "sem código e sem spec" 0 "aprovado"
fixture; echo '{"speckit_version": "1.4.0"}' > .specify/init-options.json; check "Spec Kit divergente" 1 "o template exige 1.5.1"
fixture; sed -i s/1.0.0/0.9.0/ .specify/presets/payin-base/preset.yml; check "preset divergente" 1 "o template exige 1.0.0"

version() { # <nome> <esperado> <tag inicial ou -> <commits...>
  local name="$1" want="$2" tag="$3" out; shift 3
  rm -rf "$tmp/v"; mkdir -p "$tmp/v"; cd "$tmp/v" || exit 1; git init -q -b main .
  git commit -qm "chore: início" --allow-empty; [ "$tag" = - ] || git tag "$tag"
  for c in "$@"; do git commit -qm "$c" --allow-empty; done
  out="$(bash "$root/scripts/version.sh" | paste -sd' ')"
  result "versão: $name" 0 "$([ "$out" = "$want" ] && echo 0 || echo 1)" "$out" "$want"
}
version "primeira" "VERSION=0.1.0 RELEASE=new" - "feat: a"
version "fix sobe patch" "VERSION=1.2.4 RELEASE=new" v1.2.3 "fix(api): a"
version "feat vence fix" "VERSION=1.3.0 RELEASE=new" v1.2.3 "fix: a" "feat: b"
version "incompatível sobe major" "VERSION=2.0.0 RELEASE=new" v1.2.3 "feat(api)!: a"
version "incompatível no corpo" "VERSION=2.0.0 RELEASE=new" v1.2.3 "fix: a

BREAKING CHANGE: muda o contrato"
version "incompatível em 0.x" "VERSION=0.3.0 RELEASE=new" v0.2.5 "feat!: a"
version "docs não gera versão" "VERSION=1.2.3 RELEASE=none" v1.2.3 "docs: a" "chore: b"
# Dois merges sem tag entre eles: números diferentes, na ordem da main.
merges() { # <assunto de cada branch>
  rm -rf "$tmp/m"; mkdir -p "$tmp/m"; cd "$tmp/m" || exit 1; git init -q -b main .; git commit -qm "chore: início" --allow-empty
  local i=0 s
  for s in "$@"; do i=$((i + 1)); git checkout -q -b "b$i"; git commit -qm "$s" --allow-empty
    git checkout -q main; git merge -q --no-ff -m "Merge branch 'b$i' into 'main'" "b$i"; done
}
at() { git checkout -q "$1"; bash "$root/scripts/version.sh" | paste -sd' '; }
merges "feat: a" "feat: b" "docs: c"
out="$(at main~2) | $(at main~1) | $(at main)"; want="VERSION=0.1.0 RELEASE=new | VERSION=0.2.0 RELEASE=new | VERSION=0.2.1 RELEASE=new"
result "versão: merges simultâneos não repetem número" 0 "$([ "$out" = "$want" ] && echo 0 || echo 1)" "$out" "$want"
git tag v0.1.0 main~2; out="$(at main~1)"
result "versão: não muda quando a tag anterior chega" 0 "$([ "$out" = "VERSION=0.2.0 RELEASE=new" ] && echo 0 || echo 1)" "$out" "0.2.0"
cd "$tmp/v" || exit 1
git tag v9.0.0; out="$(bash "$root/scripts/version.sh" | paste -sd' ')"
result "versão: commit já etiquetado" 0 "$([ "$out" = "VERSION=9.0.0 RELEASE=existing" ] && echo 0 || echo 1)" "$out" "RELEASE=existing"

printf '\n%d testes, %d falhas\n' "$n" "$failed"; [ "$failed" -eq 0 ]
