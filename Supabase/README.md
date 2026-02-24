# Supabase Setup

## 1) Create projects
- Create separate Supabase projects for `dev`, `staging`, and `prod`.

## 2) Set required environment variables
- `export SUPABASE_PROJECT_REF=<your-project-ref>`
- `export SUPABASE_ACCESS_TOKEN=<your-access-token>`

## 3) Apply migration + deploy edge functions
- From repo root run:
- `./scripts/deploy_supabase.sh`
- This runs:
- `supabase link --project-ref <ref>`
- `supabase db push`
- `supabase functions deploy edge_create_invite --project-ref <ref>`
- `supabase functions deploy edge_accept_invite --project-ref <ref>`

## 4) Configure app keys
- Use:
- `./scripts/configure_supabase_keys.sh --url <SUPABASE_URL> --anon-key <SUPABASE_ANON_KEY> --redirect-url petpottytrainer://auth/callback`

## 5) Configure auth providers
- Enable Email/Password auth.
- Enable Sign in with Apple in Supabase Auth provider settings.
- Register `petpottytrainer://auth/callback` as a redirect URL.

## Notes
- Edge function folders are:
- `Supabase/functions/edge_create_invite`
- `Supabase/functions/edge_accept_invite`
