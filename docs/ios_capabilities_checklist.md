# iOS Capabilities Checklist

Targets:
- App target: `PetPottyTrainer`
- Widget target: `PetWidgetExtension`

Bundle IDs configured in project:
- App: `com.petpottytrainer.PetPottyTrainer`
- Widget: `com.petpottytrainer.PetPottyTrainer.WidgetExtension`

Shared App Group:
- `group.com.petpottytrainer.shared`

## Required capability setup

1. In Xcode -> target `PetPottyTrainer` -> Signing & Capabilities:
- Enable `Sign in with Apple`
- Enable `App Groups`
- Add `group.com.petpottytrainer.shared`

2. In Xcode -> target `PetWidgetExtension` -> Signing & Capabilities:
- Enable `App Groups`
- Add `group.com.petpottytrainer.shared`

3. Apple Developer portal:
- For both App IDs, enable the same capabilities.
- Confirm provisioning profiles include these entitlements.

## Local verification

Run:
- `./scripts/verify_ios_capabilities.sh`

If this script passes, local entitlements are correctly configured in source.
