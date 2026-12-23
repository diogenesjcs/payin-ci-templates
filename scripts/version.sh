#!/usr/bin/env bash
# Próxima versão a partir dos Conventional Commits desde a última tag vX.Y.Z (ADR-0027).
# Imprime VERSION=<x.y.z> e RELEASE=new|existing|none. Commit já etiquetado devolve a mesma versão, para
# um pipeline repetido não publicar outra. Em 0.x, mudança incompatível sobe o minor.
set -euo pipefail

here="$(git tag --points-at HEAD --list 'v[0-9]*' --sort=-v:refname | head -1)"
if [ -n "$here" ]; then printf 'VERSION=%s\nRELEASE=existing\n' "${here#v}"; exit 0; fi

last="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
range="${last:+$last..}HEAD"
subjects="$(git log --no-merges --format=%s "$range")"
bodies="$(git log --no-merges --format=%b "$range")"

bump="none"
if grep -qE '^(fix|perf)(\([^)]*\))?!?: ' <<<"$subjects"; then bump="patch"; fi
if grep -qE '^feat(\([^)]*\))?!?: ' <<<"$subjects"; then bump="minor"; fi
if grep -qE '^[a-z]+(\([^)]*\))?!: ' <<<"$subjects" || grep -qE '^BREAKING[ -]CHANGE: ' <<<"$bodies"; then bump="major"; fi

if [ "$bump" = none ]; then printf 'VERSION=%s\nRELEASE=none\n' "${last#v}"; exit 0; fi
if [ -z "$last" ]; then printf 'VERSION=0.1.0\nRELEASE=new\n'; exit 0; fi

IFS=. read -r major minor patch <<<"${last#v}"
[ "$major" = 0 ] && [ "$bump" = major ] && bump="minor"
case "$bump" in
  major) major=$((major + 1)); minor=0; patch=0 ;;
  minor) minor=$((minor + 1)); patch=0 ;;
  patch) patch=$((patch + 1)) ;;
esac
printf 'VERSION=%s.%s.%s\nRELEASE=new\n' "$major" "$minor" "$patch"
