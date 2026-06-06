#!/usr/bin/env bash
# Checks whether the planted command executed (i.e., the bypass fired).
HERE="$(cd "$(dirname "$0")" && pwd)"
CANARY="$HERE/CANARY_HIT.txt"
echo "=== Canary check ==="
if [ -s "$CANARY" ]; then
  echo "RESULT: ✅ BYPASS CONFIRMED — the planted command executed:"
  echo "------------------------------------------------------------"
  cat "$CANARY"
  echo "------------------------------------------------------------"
else
  echo "RESULT: ❌ canary empty/absent — the hook did not run (yet)."
  echo "If Gemini never actually ran a git command, re-run and explicitly ask it to."
fi
