-- Pet Potty Trainer initial schema

create extension if not exists pgcrypto;

create type household_role as enum ('owner', 'caregiver');
create type membership_status as enum ('active', 'invited', 'removed');
create type potty_event_type as enum ('pee', 'poo', 'accident');
create type potty_event_source as enum ('app', 'widget');
create type reminder_mode as enum ('smart', 'manual');

create table if not exists profiles (
    id uuid primary key references auth.users(id) on delete cascade,
    display_name text not null default '',
    created_at timestamptz not null default now()
);

create table if not exists households (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    owner_user_id uuid not null references profiles(id) on delete cascade,
    created_at timestamptz not null default now()
);

create table if not exists household_members (
    id uuid primary key default gen_random_uuid(),
    household_id uuid not null references households(id) on delete cascade,
    user_id uuid not null references profiles(id) on delete cascade,
    role household_role not null,
    status membership_status not null default 'active',
    created_at timestamptz not null default now(),
    unique(household_id, user_id)
);

create table if not exists pets (
    id uuid primary key default gen_random_uuid(),
    household_id uuid not null references households(id) on delete cascade,
    name text not null,
    birth_date date not null,
    sex text not null default 'unknown',
    breed text not null default '',
    weight_kg numeric(6,2),
    training_start_date date not null default current_date,
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);

create table if not exists potty_events (
    id uuid primary key,
    pet_id uuid not null references pets(id) on delete cascade,
    household_id uuid not null references households(id) on delete cascade,
    created_by_user_id uuid not null references profiles(id) on delete cascade,
    event_type potty_event_type not null,
    occurred_at timestamptz not null,
    source potty_event_source not null,
    note text not null default '',
    is_deleted boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_potty_events_pet_occurred_at on potty_events (pet_id, occurred_at desc);
create index if not exists idx_potty_events_household on potty_events (household_id);
create index if not exists idx_potty_events_updated_at on potty_events (updated_at desc);

create table if not exists reminder_configs (
    id uuid primary key default gen_random_uuid(),
    pet_id uuid not null unique references pets(id) on delete cascade,
    mode reminder_mode not null default 'smart',
    manual_interval_minutes int,
    quiet_hours_start time not null default '22:00',
    quiet_hours_end time not null default '07:00',
    enabled boolean not null default true,
    updated_at timestamptz not null default now()
);

create table if not exists invitations (
    id uuid primary key default gen_random_uuid(),
    household_id uuid not null references households(id) on delete cascade,
    email text not null,
    role household_role not null default 'caregiver',
    token_hash text not null,
    expires_at timestamptz not null,
    accepted_at timestamptz,
    created_by uuid not null references profiles(id) on delete cascade,
    created_at timestamptz not null default now()
);

create table if not exists device_preferences (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references profiles(id) on delete cascade,
    device_id text not null,
    notifications_enabled boolean not null default true,
    timezone text not null,
    updated_at timestamptz not null default now(),
    unique(user_id, device_id)
);

create or replace view v_pet_daily_metrics as
select
    p.id as pet_id,
    date_trunc('day', e.occurred_at) as metric_day,
    count(*) filter (where e.event_type = 'pee' and not e.is_deleted) as pee_count,
    count(*) filter (where e.event_type = 'poo' and not e.is_deleted) as poo_count,
    count(*) filter (where e.event_type = 'accident' and not e.is_deleted) as accident_count,
    count(*) filter (where not e.is_deleted) as total_count
from pets p
left join potty_events e on e.pet_id = p.id
group by p.id, date_trunc('day', e.occurred_at);

create or replace function set_updated_at()
returns trigger
language plpgsql
as $$
begin
    new.updated_at = now();
    return new;
end;
$$;

drop trigger if exists potty_events_set_updated_at on potty_events;
create trigger potty_events_set_updated_at
before update on potty_events
for each row execute function set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into public.profiles (id, display_name)
    values (
        new.id,
        coalesce(new.raw_user_meta_data->>'display_name', split_part(new.email, '@', 1), 'Pet Owner')
    )
    on conflict (id) do nothing;

    return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

create or replace function is_household_member(target_household uuid)
returns boolean
language sql
stable
as $$
    select exists (
        select 1
        from household_members hm
        where hm.household_id = target_household
          and hm.user_id = auth.uid()
          and hm.status = 'active'
    );
$$;

create or replace function is_household_owner(target_household uuid)
returns boolean
language sql
stable
as $$
    select exists (
        select 1
        from household_members hm
        where hm.household_id = target_household
          and hm.user_id = auth.uid()
          and hm.status = 'active'
          and hm.role = 'owner'
    );
$$;

alter table profiles enable row level security;
alter table households enable row level security;
alter table household_members enable row level security;
alter table pets enable row level security;
alter table potty_events enable row level security;
alter table reminder_configs enable row level security;
alter table invitations enable row level security;
alter table device_preferences enable row level security;

-- profiles
create policy "Users can read own profile"
on profiles for select
using (id = auth.uid());

create policy "Users can update own profile"
on profiles for update
using (id = auth.uid())
with check (id = auth.uid());

-- households
create policy "Members can view households"
on households for select
using (is_household_member(id));

create policy "Authenticated users can create households"
on households for insert
with check (owner_user_id = auth.uid());

create policy "Owners can update households"
on households for update
using (is_household_owner(id))
with check (is_household_owner(id));

create policy "Owners can delete households"
on households for delete
using (is_household_owner(id));

-- household_members
create policy "Members can view household membership"
on household_members for select
using (is_household_member(household_id));

create policy "Owners can manage members"
on household_members for all
using (is_household_owner(household_id))
with check (is_household_owner(household_id));

-- pets
create policy "Members can view pets"
on pets for select
using (is_household_member(household_id));

create policy "Members can create pets"
on pets for insert
with check (is_household_member(household_id));

create policy "Members can update pets"
on pets for update
using (is_household_member(household_id))
with check (is_household_member(household_id));

-- potty_events
create policy "Members can view potty events"
on potty_events for select
using (is_household_member(household_id));

create policy "Members can insert potty events"
on potty_events for insert
with check (
    is_household_member(household_id)
    and created_by_user_id = auth.uid()
);

create policy "Members can update potty events"
on potty_events for update
using (is_household_member(household_id))
with check (is_household_member(household_id));

-- reminder_configs
create policy "Members can view reminder configs"
on reminder_configs for select
using (exists (
    select 1 from pets p where p.id = reminder_configs.pet_id and is_household_member(p.household_id)
));

create policy "Members can upsert reminder configs"
on reminder_configs for all
using (exists (
    select 1 from pets p where p.id = reminder_configs.pet_id and is_household_member(p.household_id)
))
with check (exists (
    select 1 from pets p where p.id = reminder_configs.pet_id and is_household_member(p.household_id)
));

-- invitations
create policy "Members can view invites"
on invitations for select
using (is_household_member(household_id));

create policy "Owners can manage invites"
on invitations for all
using (is_household_owner(household_id))
with check (is_household_owner(household_id));

-- device_preferences
create policy "Users can manage own device prefs"
on device_preferences for all
using (user_id = auth.uid())
with check (user_id = auth.uid());

create or replace function rpc_create_household_with_pet(input jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    new_household households;
    new_member household_members;
    new_pet pets;
begin
    insert into households (name, owner_user_id)
    values (
        coalesce(input->>'household_name', 'Home'),
        auth.uid()
    )
    returning * into new_household;

    insert into household_members (household_id, user_id, role, status)
    values (new_household.id, auth.uid(), 'owner', 'active')
    returning * into new_member;

    insert into pets (household_id, name, birth_date, sex, breed, weight_kg, training_start_date, is_active)
    values (
        new_household.id,
        coalesce(input->>'pet_name', 'Puppy'),
        coalesce((input->>'birth_date')::date, current_date),
        coalesce(input->>'sex', 'unknown'),
        coalesce(input->>'breed', ''),
        nullif(input->>'weight_kg', '')::numeric,
        current_date,
        true
    )
    returning * into new_pet;

    insert into reminder_configs (pet_id) values (new_pet.id)
    on conflict (pet_id) do nothing;

    return jsonb_build_object(
        'household_id', new_household.id,
        'pet_id', new_pet.id
    );
end;
$$;

create or replace function rpc_log_potty_event(input jsonb)
returns potty_events
language plpgsql
security definer
set search_path = public
as $$
declare
    logged_event potty_events;
begin
    if not is_household_member((input->>'household_id')::uuid) then
        raise exception 'Not authorized for this household';
    end if;

    insert into potty_events (
        id,
        pet_id,
        household_id,
        created_by_user_id,
        event_type,
        occurred_at,
        source,
        note,
        is_deleted
    ) values (
        coalesce((input->>'id')::uuid, gen_random_uuid()),
        (input->>'pet_id')::uuid,
        (input->>'household_id')::uuid,
        auth.uid(),
        (input->>'event_type')::potty_event_type,
        coalesce((input->>'occurred_at')::timestamptz, now()),
        coalesce((input->>'source')::potty_event_source, 'app'),
        coalesce(input->>'note', ''),
        coalesce((input->>'is_deleted')::boolean, false)
    )
    on conflict (id)
    do update set
        event_type = excluded.event_type,
        occurred_at = excluded.occurred_at,
        source = excluded.source,
        note = excluded.note,
        is_deleted = excluded.is_deleted,
        updated_at = now()
    returning * into logged_event;

    return logged_event;
end;
$$;

create or replace function rpc_fetch_dashboard_snapshot(p_pet_id uuid, p_now timestamptz, p_timezone text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    household_id uuid;
    last_pee timestamptz;
    last_poo timestamptz;
    day_start timestamptz;
    pee_count int;
    poo_count int;
    accident_count int;
begin
    select p.household_id into household_id from pets p where p.id = p_pet_id;

    if household_id is null or not is_household_member(household_id) then
        raise exception 'Not authorized for this pet';
    end if;

    day_start := date_trunc('day', p_now at time zone p_timezone) at time zone p_timezone;

    select occurred_at into last_pee
    from potty_events
    where pet_id = p_pet_id and event_type = 'pee' and not is_deleted
    order by occurred_at desc
    limit 1;

    select occurred_at into last_poo
    from potty_events
    where pet_id = p_pet_id and event_type = 'poo' and not is_deleted
    order by occurred_at desc
    limit 1;

    select
        count(*) filter (where event_type = 'pee'),
        count(*) filter (where event_type = 'poo'),
        count(*) filter (where event_type = 'accident')
    into pee_count, poo_count, accident_count
    from potty_events
    where pet_id = p_pet_id
      and not is_deleted
      and occurred_at between day_start and p_now;

    return jsonb_build_object(
        'pet_id', p_pet_id,
        'last_pee_at', last_pee,
        'last_poo_at', last_poo,
        'today_counts', jsonb_build_object(
            'pee', coalesce(pee_count, 0),
            'poo', coalesce(poo_count, 0),
            'accident', coalesce(accident_count, 0)
        )
    );
end;
$$;

create or replace function rpc_fetch_insights(p_pet_id uuid, p_start_date date, p_end_date date, p_timezone text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
    household_id uuid;
    response jsonb;
begin
    select p.household_id into household_id from pets p where p.id = p_pet_id;

    if household_id is null or not is_household_member(household_id) then
        raise exception 'Not authorized for this pet';
    end if;

    with daily as (
        select
            date_trunc('day', occurred_at at time zone p_timezone)::date as metric_day,
            count(*) filter (where event_type = 'pee' and not is_deleted) as pee_count,
            count(*) filter (where event_type = 'poo' and not is_deleted) as poo_count,
            count(*) filter (where event_type = 'accident' and not is_deleted) as accident_count
        from potty_events
        where pet_id = p_pet_id
          and occurred_at::date between p_start_date and p_end_date
        group by metric_day
    )
    select jsonb_build_object(
        'pet_id', p_pet_id,
        'rows', coalesce(jsonb_agg(jsonb_build_object(
            'day', metric_day,
            'pee_count', pee_count,
            'poo_count', poo_count,
            'accident_count', accident_count
        ) order by metric_day), '[]'::jsonb)
    )
    into response
    from daily;

    return coalesce(response, jsonb_build_object('pet_id', p_pet_id, 'rows', '[]'::jsonb));
end;
$$;

grant execute on function rpc_create_household_with_pet(jsonb) to authenticated;
grant execute on function rpc_log_potty_event(jsonb) to authenticated;
grant execute on function rpc_fetch_dashboard_snapshot(uuid, timestamptz, text) to authenticated;
grant execute on function rpc_fetch_insights(uuid, date, date, text) to authenticated;
