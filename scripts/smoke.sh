#!/usr/bin/env bash
# Smoke depois do deploy (ADR-0026). Uso: smoke.sh <ambiente>. Precisa de SERVICE e VERSION.
set -euo pipefail
base="https://$SERVICE.$1.localtest.me"; deadline=$((SECONDS + ${SMOKE_TIMEOUT:-420})); got=""
# Uma versão mais nova também serve: outro pipeline chegou antes.
reached() { [ -n "$got" ] && [ "$(printf '%s\n%s\n' "$got" "$VERSION" | sort -V | tail -1)" = "$got" ]; }
until reached; do
  got="$(curl -sS --max-time 5 "$base/status" 2>/dev/null | jq -r '.version // empty' 2>/dev/null || true)"
  if reached; then break; fi
  [ "$SECONDS" -lt "$deadline" ] || { echo "✘ $base/status responde '${got:-nada}', esperado $VERSION"; exit 1; }
  sleep 5
done
echo "✔ $base na versão $got (${SECONDS}s)"
code="$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 "$base/")"
if [ "$code" = 401 ]; then echo "✔ sem token: 401"; else echo "✘ sem token: $code, esperado 401"; exit 1; fi
