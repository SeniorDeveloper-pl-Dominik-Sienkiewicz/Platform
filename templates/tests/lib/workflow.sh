#!/usr/bin/env bash
# Helpery wycinające bloki między znacznikami z .github/workflows/*.yml, źródłowane przez
# scripts/smoke-deployment-image.sh. Źródłujący ustawia `workflow` na plik YAML.
# Bloki mają układ `# >>> nazwa` / `# <<< nazwa` w kroku `run: |` (wcięcie 10 spacji).

# shellcheck disable=SC2034,SC2154 # root i workflow należą do skryptu źródłującego
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)

# fail <komunikat>: kończy skrypt; jeśli zapisał wyjście badanego bloku do "$tmp/out", pokazuje je.
fail() {
  echo "FAIL: $*" >&2
  cat "${tmp:-/dev/null}/out" 2>/dev/null >&2 || true
  exit 1
}

# block <nazwa>: treść bloku między znacznikami, bez wcięcia YAML.
block() {
  awk -v from="# >>> $1" -v to="# <<< $1" \
    'index($0, from) { inside = 1; next } index($0, to) { inside = 0 } inside { sub(/^          /, ""); print }' "$workflow"
}
