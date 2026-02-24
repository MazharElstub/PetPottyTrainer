# Pet Potty Trainer (iPhone)

Pet Potty Trainer is an iPhone-first app for puppy toilet training.

## Implemented in this scaffold
- Required account flows: Email/Password + Sign in with Apple.
- Onboarding: create household and first pet.
- Multi-pet support.
- Potty logging (`pee`, `poo`, `accident`) in app.
- Interactive widget for one-tap `pee`/`poo` logs.
- Dashboard, timeline with edit/delete, and insights charts.
- Smart reminders with quiet hours.
- Shared household invite API integration.
- Offline-first local data store (app group shared), sync queue and Supabase sync engine.
- Supabase schema/RLS/RPC migration + edge function stubs.
- Unit and UI test scaffolding.

## Project Structure
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainer.xcodeproj`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainer`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetCore`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetWidgetExtension`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainerTests`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainerUITests`
- `/Users/mazharelstub/Documents/New project/PetManager_iOS/Supabase`

## Setup
1. Open `/Users/mazharelstub/Documents/New project/PetManager_iOS/PetPottyTrainer.xcodeproj` in Xcode 26+.
2. Configure your Team ID and bundle identifiers.
3. Configure Supabase keys:
   - `./scripts/configure_supabase_keys.sh --url <SUPABASE_URL> --anon-key <SUPABASE_ANON_KEY> --redirect-url petpottytrainer://auth/callback`
4. In Apple Developer + App ID capabilities, enable:
   - Sign in with Apple
   - App Groups (`group.com.petpottytrainer.shared`)
   - Run `./scripts/verify_ios_capabilities.sh` for a local entitlement pre-check.
5. Apply Supabase migrations and deploy edge functions from `/Users/mazharelstub/Documents/New project/PetManager_iOS/Supabase/README.md`.
6. Build and run the `PetPottyTrainer` scheme.

## Notes
- The app intentionally stays functional without backend config by using local-only auth/session fallback for development.
- Production should use a real Supabase project and remove placeholder config values.
