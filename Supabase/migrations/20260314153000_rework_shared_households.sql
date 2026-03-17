alter type public.household_role add value if not exists 'admin';
alter type public.household_role add value if not exists 'logger';
alter type public.household_role add value if not exists 'viewer';

do $$
begin
    if exists (
        select 1
        from information_schema.columns
        where table_schema = 'public'
          and table_name = 'households'
          and column_name = 'owner_user_id'
    ) and not exists (
        select 1
        from information_schema.columns
        where table_schema = 'public'
          and table_name = 'households'
          and column_name = 'billing_owner_user_id'
    ) then
        alter table public.households rename column owner_user_id to billing_owner_user_id;
    end if;
end
$$;

do $$
begin
    if not exists (
        select 1 from information_schema.columns
        where table_schema = 'public'
          and table_name = 'profiles'
          and column_name = 'email'
    ) then
        alter table public.profiles add column email text not null default '';
    end if;
end
$$;

do $$
declare
    current_table_name text;
begin
    foreach current_table_name in array array['households', 'household_members', 'pets', 'invitations'] loop
        if not exists (
            select 1 from information_schema.columns
            where table_schema = 'public'
              and table_name = current_table_name
              and column_name = 'updated_at'
        ) then
            execute format('alter table public.%I add column updated_at timestamptz not null default now()', current_table_name);
        end if;
    end loop;
end
$$;

update public.profiles p
set email = coalesce(u.email, p.email, '')
from auth.users u
where u.id = p.id
  and coalesce(p.email, '') = '';

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into public.profiles (id, email, display_name)
    values (
        new.id,
        coalesce(new.email, ''),
        coalesce(new.raw_user_meta_data->>'display_name', split_part(new.email, '@', 1), 'Pet Owner')
    )
    on conflict (id) do update
    set email = excluded.email,
        display_name = excluded.display_name;

    return new;
end;
$$;

create or replace function public.is_household_member(target_household uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  return exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household
      and hm.user_id = auth.uid()
      and hm.status = 'active'
  );
end;
$$;

create or replace function public.is_household_admin(target_household uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  return exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household
      and hm.user_id = auth.uid()
      and hm.status = 'active'
      and hm.role::text in ('admin', 'owner')
  );
end;
$$;

create or replace function public.can_log_household_care(target_household uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  return exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household
      and hm.user_id = auth.uid()
      and hm.status = 'active'
      and hm.role::text in ('admin', 'owner', 'logger', 'caregiver')
  );
end;
$$;

create or replace function public.shares_household_with_user(target_user uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  return exists (
    select 1
    from public.household_members mine
    join public.household_members theirs
      on theirs.household_id = mine.household_id
    where mine.user_id = auth.uid()
      and mine.status = 'active'
      and theirs.user_id = target_user
      and theirs.status = 'active'
  );
end;
$$;

revoke all on function public.is_household_member(uuid) from public;
revoke all on function public.is_household_admin(uuid) from public;
revoke all on function public.can_log_household_care(uuid) from public;
revoke all on function public.shares_household_with_user(uuid) from public;

grant execute on function public.is_household_member(uuid) to authenticated;
grant execute on function public.is_household_admin(uuid) to authenticated;
grant execute on function public.can_log_household_care(uuid) to authenticated;
grant execute on function public.shares_household_with_user(uuid) to authenticated;

drop policy if exists "Users can read own profile" on public.profiles;
create policy "Users can read own or shared household profiles"
on public.profiles for select
using (id = auth.uid() or public.shares_household_with_user(id));

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
on public.profiles for update
using (id = auth.uid())
with check (id = auth.uid());

drop policy if exists "Members can view households" on public.households;
create policy "Members can view households"
on public.households for select
using (public.is_household_member(id));

drop policy if exists "Authenticated users can create households" on public.households;
create policy "Authenticated users can create households"
on public.households for insert
with check (billing_owner_user_id = auth.uid());

drop policy if exists "Owners can update households" on public.households;
create policy "Admins can update households"
on public.households for update
using (public.is_household_admin(id))
with check (public.is_household_admin(id));

drop policy if exists "Owners can delete households" on public.households;
create policy "Billing owner can delete households"
on public.households for delete
using (billing_owner_user_id = auth.uid());

drop policy if exists "Members can view household membership" on public.household_members;
create policy "Members can view household membership"
on public.household_members for select
using (public.is_household_member(household_id));

drop policy if exists "Owners can manage members" on public.household_members;
create policy "Admins can manage members"
on public.household_members for all
using (public.is_household_admin(household_id))
with check (public.is_household_admin(household_id));

drop policy if exists "Members can view pets" on public.pets;
create policy "Members can view pets"
on public.pets for select
using (public.is_household_member(household_id));

drop policy if exists "Members can create pets" on public.pets;
create policy "Admins can create pets"
on public.pets for insert
with check (public.is_household_admin(household_id));

drop policy if exists "Members can update pets" on public.pets;
create policy "Admins can update pets"
on public.pets for update
using (public.is_household_admin(household_id))
with check (public.is_household_admin(household_id));

drop policy if exists "Members can view potty events" on public.potty_events;
create policy "Members can view potty events"
on public.potty_events for select
using (public.is_household_member(household_id));

drop policy if exists "Members can insert potty events" on public.potty_events;
create policy "Loggers can insert potty events"
on public.potty_events for insert
with check (
    public.can_log_household_care(household_id)
    and created_by_user_id = auth.uid()
);

drop policy if exists "Members can update potty events" on public.potty_events;
create policy "Loggers can update potty events"
on public.potty_events for update
using (public.can_log_household_care(household_id))
with check (public.can_log_household_care(household_id));

drop policy if exists "Members can view reminder configs" on public.reminder_configs;
create policy "Members can view reminder configs"
on public.reminder_configs for select
using (exists (
    select 1 from public.pets p where p.id = reminder_configs.pet_id and public.is_household_member(p.household_id)
));

drop policy if exists "Members can upsert reminder configs" on public.reminder_configs;
create policy "Admins can upsert reminder configs"
on public.reminder_configs for all
using (exists (
    select 1 from public.pets p where p.id = reminder_configs.pet_id and public.is_household_admin(p.household_id)
))
with check (exists (
    select 1 from public.pets p where p.id = reminder_configs.pet_id and public.is_household_admin(p.household_id)
));

drop policy if exists "Members can view invites" on public.invitations;
create policy "Members can view invites"
on public.invitations for select
using (public.is_household_member(household_id));

drop policy if exists "Owners can manage invites" on public.invitations;
create policy "Admins can manage invites"
on public.invitations for all
using (public.is_household_admin(household_id))
with check (public.is_household_admin(household_id));

drop policy if exists "Members can view care events" on public.care_events;
create policy "Members can view care events"
on public.care_events for select
using (public.is_household_member(household_id));

drop policy if exists "Members can insert care events" on public.care_events;
create policy "Loggers can insert care events"
on public.care_events for insert
with check (
    public.can_log_household_care(household_id)
    and created_by_user_id = auth.uid()
);

drop policy if exists "Members can update care events" on public.care_events;
create policy "Loggers can update care events"
on public.care_events for update
using (public.can_log_household_care(household_id))
with check (public.can_log_household_care(household_id));

drop policy if exists "Members can view care status configs" on public.care_status_configs;
create policy "Members can view care status configs"
on public.care_status_configs for select
using (exists (
    select 1 from public.pets p
    where p.id = care_status_configs.pet_id
      and public.is_household_member(p.household_id)
));

drop policy if exists "Members can upsert care status configs" on public.care_status_configs;
create policy "Admins can upsert care status configs"
on public.care_status_configs for all
using (exists (
    select 1 from public.pets p
    where p.id = care_status_configs.pet_id
      and public.is_household_admin(p.household_id)
))
with check (exists (
    select 1 from public.pets p
    where p.id = care_status_configs.pet_id
      and public.is_household_admin(p.household_id)
));

drop policy if exists "Members can view care coverage periods" on public.care_coverage_periods;
create policy "Members can view care coverage periods"
on public.care_coverage_periods for select
using (public.is_household_member(household_id));

drop policy if exists "Members can insert care coverage periods" on public.care_coverage_periods;
create policy "Loggers can insert care coverage periods"
on public.care_coverage_periods for insert
with check (
    public.can_log_household_care(household_id)
    and created_by_user_id = auth.uid()
);

drop policy if exists "Members can update care coverage periods" on public.care_coverage_periods;
create policy "Loggers can update care coverage periods"
on public.care_coverage_periods for update
using (public.can_log_household_care(household_id))
with check (public.can_log_household_care(household_id));

drop trigger if exists households_set_updated_at on public.households;
create trigger households_set_updated_at
before update on public.households
for each row execute function public.set_updated_at();

drop trigger if exists household_members_set_updated_at on public.household_members;
create trigger household_members_set_updated_at
before update on public.household_members
for each row execute function public.set_updated_at();

drop trigger if exists pets_set_updated_at on public.pets;
create trigger pets_set_updated_at
before update on public.pets
for each row execute function public.set_updated_at();

drop trigger if exists invitations_set_updated_at on public.invitations;
create trigger invitations_set_updated_at
before update on public.invitations
for each row execute function public.set_updated_at();

create index if not exists idx_households_updated_at on public.households (updated_at desc);
create index if not exists idx_household_members_updated_at on public.household_members (updated_at desc);
create index if not exists idx_pets_updated_at on public.pets (updated_at desc);
create index if not exists idx_invitations_updated_at on public.invitations (updated_at desc);
create index if not exists idx_profiles_email on public.profiles (email);

create or replace function public.rpc_create_household_with_pet(input jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    new_household public.households;
    new_pet public.pets;
    species_value text := coalesce(input->>'species', 'dog');
begin
    insert into public.households (name, billing_owner_user_id)
    values (
        coalesce(input->>'household_name', 'Home'),
        auth.uid()
    )
    returning * into new_household;

    insert into public.household_members (household_id, user_id, role, status)
    values (new_household.id, auth.uid(), 'owner', 'active');

    insert into public.pets (household_id, name, birth_date, sex, species, breed, weight_kg, training_start_date, is_active)
    values (
        new_household.id,
        coalesce(input->>'pet_name', 'Pet'),
        coalesce((input->>'birth_date')::date, current_date),
        coalesce(input->>'sex', 'unknown'),
        species_value,
        coalesce(input->>'breed', ''),
        nullif(input->>'weight_kg', '')::numeric,
        current_date,
        true
    )
    returning * into new_pet;

    if species_value = 'dog' then
        insert into public.reminder_configs (pet_id) values (new_pet.id)
        on conflict (pet_id) do nothing;
    end if;

    insert into public.care_status_configs (pet_id, metric_key, warning_minutes, critical_minutes, notifications_enabled)
    select new_pet.id, metric_key, warning_minutes, critical_minutes, notifications_enabled
    from (
        values
            ('pee', 60, 90, true),
            ('poo', 180, 240, true),
            ('litterClean', 720, 1440, false)
    ) as defaults(metric_key, warning_minutes, critical_minutes, notifications_enabled)
    where (species_value = 'dog' and metric_key in ('pee', 'poo'))
       or (species_value = 'cat' and metric_key = 'litterClean')
    on conflict (pet_id, metric_key) do nothing;

    return jsonb_build_object(
        'household_id', new_household.id,
        'pet_id', new_pet.id
    );
end;
$$;
