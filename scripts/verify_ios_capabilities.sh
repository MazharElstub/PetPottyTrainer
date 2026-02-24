#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ENTITLEMENTS="$ROOT_DIR/PetPottyTrainer/PetPottyTrainer.entitlements"
WIDGET_ENTITLEMENTS="$ROOT_DIR/PetWidgetExtension/PetWidgetExtension.entitlements"
PROJECT_FILE="$ROOT_DIR/PetPottyTrainer.xcodeproj/project.pbxproj"

required_group="group.com.petpottytrainer.shared"
required_apple_signin="com.apple.developer.applesignin"

pass=true

check_contains() {
  local file="$1"
  local pattern="$2"
  local description="$3"

  if /usr/bin/grep -q "$pattern" "$file"; then
    echo "[OK] $description"
  else
    echo "[MISSING] $description"
    pass=false
  fi
}

echo "Checking app entitlements..."
check_contains "$APP_ENTITLEMENTS" "$required_apple_signin" "App has Sign in with Apple entitlement"
check_contains "$APP_ENTITLEMENTS" "$required_group" "App has shared App Group"

echo "Checking widget entitlements..."
check_contains "$WIDGET_ENTITLEMENTS" "$required_group" "Widget has shared App Group"

echo "Checking bundle identifiers in project..."
check_contains "$PROJECT_FILE" "com.petpottytrainer.PetPottyTrainer;" "App bundle id set"
check_contains "$PROJECT_FILE" "com.petpottytrainer.PetPottyTrainer.WidgetExtension;" "Widget bundle id set"

cat <<MANUAL

Manual Apple Developer steps (required):
1. Open Xcode -> Signing & Capabilities for target "PetPottyTrainer":
   - Turn on "Sign in with Apple"
   - Turn on "App Groups" and add "$required_group"
2. Open target "PetWidgetExtension":
   - Turn on "App Groups" and add "$required_group"
3. In Apple Developer portal for both App IDs, ensure the same capabilities are enabled.
MANUAL

if [[ "$pass" == true ]]; then
  echo "Capability pre-check passed locally."
else
  echo "Capability pre-check found missing items." >&2
  exit 1
fi
