#!/usr/bin/env bash
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib/workflow.sh
source "$(dirname "$0")/lib/workflow.sh"

node_major=$(tr -d '[:space:]v' < "$root/frontend/.nvmrc" | cut -d. -f1)
# shellcheck disable=SC2034 # workflow czyta lib/workflow.sh
workflow="$root/.github/workflows/ci.yml"
frontend=$(job frontend)
grep -Fxq "        node: [\"22.13.0\", \"$node_major\"]" <<< "$frontend" \
  || fail "frontend CI must test Node $node_major and the declared Node 22.13.0 minimum"

# Renovate wybiera pnpm osobno dla aktualizowanej gałęzi.
# Ten kontrakt sprawdza renovate-frontend-preparation.test.sh.
for workflow_file in ci release; do
  awk '
    /^      - / { setup = /uses: pnpm\/action-setup@/; setups += setup }
    setup && /^          package_json_file: frontend\/package\.json$/ { configured++ }
    setup && /^          version:/ { explicit++ }
    END { exit !(setups && setups == configured && !explicit) }
  ' "$root/.github/workflows/$workflow_file.yml" \
    || fail "$workflow_file must select pnpm from frontend/package.json"
done

echo 'OK: frontend CI uses the canonical Node and pnpm versions and tests the minimum Node version'
