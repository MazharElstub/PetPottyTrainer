#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUPABASE_DIR="$ROOT_DIR/Supabase"

if [[ ! -d "$SUPABASE_DIR" ]]; then
  echo "Supabase directory missing: $SUPABASE_DIR" >&2
  exit 1
fi

if [[ -z "${SUPABASE_PROJECT_REF:-}" ]]; then
  echo "Missing SUPABASE_PROJECT_REF env var" >&2
  exit 1
fi

if [[ -z "${SUPABASE_ACCESS_TOKEN:-}" ]]; then
  echo "Missing SUPABASE_ACCESS_TOKEN env var" >&2
  exit 1
fi

run_supabase() {
  if command -v supabase >/dev/null 2>&1; then
    supabase "$@"
  else
    npm_config_cache=/tmp/npm-cache npx --yes supabase "$@"
  fi
}

cd "$SUPABASE_DIR"

run_supabase login --token "$SUPABASE_ACCESS_TOKEN"
run_supabase link --project-ref "$SUPABASE_PROJECT_REF"
run_supabase db push
run_supabase functions deploy edge_create_invite --project-ref "$SUPABASE_PROJECT_REF"
run_supabase functions deploy edge_accept_invite --project-ref "$SUPABASE_PROJECT_REF"

echo "Supabase migration and functions deployed for project: $SUPABASE_PROJECT_REF"
