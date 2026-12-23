#!/usr/bin/env bash
# Versão do commit atual da main, pelos Conventional Commits (ADR-0027).
# Imprime VERSION=<x.y.z> e RELEASE=new|existing|none. Em 0.x, mudança incompatível sobe o minor.
#
# Percorre os merges desde a última tag, um a um: cada merge que gera versão tem número próprio. Assim, dois
# pipelines simultâneos da main nunca calculam a mesma versão, mesmo antes de o primeiro criar a tag.
set -euo pipefail

here="$(git tag --points-at HEAD --list 'v[0-9]*' --sort=-v:refname | head -1)"
if [ -n "$here" ]; then printf 'VERSION=%s\nRELEASE=existing\n' "${here#v}"; exit 0; fi

# Maior mudança trazida por um commit da linha principal: major, minor, patch ou none.
bump_of() {
  local range="$1" subjects bodies
  if git rev-parse -q --verify "$1^1" >/dev/null; then range="$1^1..$1"; fi
  subjects="$(git log --no-merges --format=%s "$range")"
  bodies="$(git log --no-merges --format=%b "$range")"
  if grep -qE '^[a-z]+(\([^)]*\))?!: ' <<<"$subjects" || grep -qE '^BREAKING[ -]CHANGE: ' <<<"$bodies"; then echo major
  elif grep -qE '^feat(\([^)]*\))?: ' <<<"$subjects"; then echo minor
  elif grep -qE '^(fix|perf)(\([^)]*\))?: ' <<<"$subjects"; then echo patch
  else echo none; fi
}

next() { # <versão ou vazio> <mudança>
  local major minor patch
  if [ -z "$1" ]; then echo 0.1.0; return; fi
  IFS=. read -r major minor patch <<<"$1"
  case "$2" in
    major) if [ "$major" = 0 ]; then echo "0.$((minor + 1)).0"; else echo "$((major + 1)).0.0"; fi ;;
    minor) echo "$major.$((minor + 1)).0" ;;
    patch) echo "$major.$minor.$((patch + 1))" ;;
  esac
}

last="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
version="${last#v}"; pending=0; bump=none
while read -r commit; do
  bump="$(bump_of "$commit")"
  if [ "$bump" != none ]; then version="$(next "$version" "$bump")"; pending=1; fi
done < <(git rev-list --first-parent --reverse "${last:+$last..}HEAD")

if [ "$pending" = 0 ]; then printf 'VERSION=%s\nRELEASE=none\n' "$version"; exit 0; fi
# Há versão anterior sem tag (pipeline ainda rodando ou que falhou): este commit a leva junto, com número próprio.
if [ "$bump" = none ]; then version="$(next "$version" patch)"; fi
printf 'VERSION=%s\nRELEASE=new\n' "$version"
