#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLIST_PATH="$ROOT_DIR/PetPottyTrainer/Info.plist"
PLIST_BUDDY="/usr/libexec/PlistBuddy"

usage() {
  cat <<USAGE
Usage:
  $(basename "$0") --url <SUPABASE_URL> --anon-key <SUPABASE_ANON_KEY> [--redirect-url <URL>]

Example:
  $(basename "$0") \\
    --url https://abc123.supabase.co \\
    --anon-key eyJ... \\
    --redirect-url petpottytrainer://auth/callback
USAGE
}

SUPABASE_URL=""
SUPABASE_ANON_KEY=""
SUPABASE_REDIRECT_URL="petpottytrainer://auth/callback"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url)
      SUPABASE_URL="${2:-}"
      shift 2
      ;;
    --anon-key)
      SUPABASE_ANON_KEY="${2:-}"
      shift 2
      ;;
    --redirect-url)
      SUPABASE_REDIRECT_URL="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "$SUPABASE_URL" || -z "$SUPABASE_ANON_KEY" ]]; then
  echo "Both --url and --anon-key are required." >&2
  usage
  exit 1
fi

if [[ ! -f "$PLIST_PATH" ]]; then
  echo "Info.plist not found at: $PLIST_PATH" >&2
  exit 1
fi

set_key() {
  local key="$1"
  local value="$2"

  if "$PLIST_BUDDY" -c "Print :$key" "$PLIST_PATH" >/dev/null 2>&1; then
    "$PLIST_BUDDY" -c "Set :$key $value" "$PLIST_PATH"
  else
    "$PLIST_BUDDY" -c "Add :$key string $value" "$PLIST_PATH"
  fi
}

set_key "SupabaseURL" "$SUPABASE_URL"
set_key "SupabaseAnonKey" "$SUPABASE_ANON_KEY"
set_key "SupabaseRedirectURL" "$SUPABASE_REDIRECT_URL"

echo "Updated Supabase keys in $PLIST_PATH"
