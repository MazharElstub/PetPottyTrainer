do $$
begin
    if not exists (
        select 1 from information_schema.columns
        where table_schema = 'public'
          and table_name = 'pets'
          and column_name = 'species'
    ) then
        alter table public.pets
        add column species text not null default 'dog';
    end if;
end
$$;

do $$
begin
    if not exists (select 1 from pg_type where typname = 'care_event_type') then
        create type public.care_event_type as enum ('pee', 'poo', 'accident', 'litterClean');
    end if;
end
$$;

create table if not exists public.care_events (
    id uuid primary key,
    pet_id uuid not null references public.pets(id) on delete cascade,
    household_id uuid not null references public.households(id) on delete cascade,
    created_by_user_id uuid not null references public.profiles(id) on delete cascade,
    event_type public.care_event_type not null,
    occurred_at timestamptz not null,
    source public.potty_event_source not null,
    note text not null default '',
    is_deleted boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists idx_care_events_pet_occurred_at on public.care_events (pet_id, occurred_at desc);
create index if not exists idx_care_events_household on public.care_events (household_id);
create index if not exists idx_care_events_updated_at on public.care_events (updated_at desc);

insert into public.care_events (
    id, pet_id, household_id, created_by_user_id, event_type, occurred_at, source, note, is_deleted, created_at, updated_at
)
select
    pe.id,
    pe.pet_id,
    pe.household_id,
    pe.created_by_user_id,
    pe.event_type::text::public.care_event_type,
    pe.occurred_at,
    pe.source,
    pe.note,
    pe.is_deleted,
    pe.created_at,
    pe.updated_at
from public.potty_events pe
on conflict (id) do nothing;

create table if not exists public.care_status_configs (
    id uuid primary key default gen_random_uuid(),
    pet_id uuid not null references public.pets(id) on delete cascade,
    metric_key text not null,
    warning_minutes int not null,
    critical_minutes int not null,
    notifications_enabled boolean not null default false,
    updated_at timestamptz not null default now(),
    unique (pet_id, metric_key)
);

insert into public.care_status_configs (pet_id, metric_key, warning_minutes, critical_minutes, notifications_enabled)
select p.id, 'pee', 60, 90, true
from public.pets p
where p.species = 'dog'
on conflict (pet_id, metric_key) do nothing;

insert into public.care_status_configs (pet_id, metric_key, warning_minutes, critical_minutes, notifications_enabled)
select p.id, 'poo', 180, 240, true
from public.pets p
where p.species = 'dog'
on conflict (pet_id, metric_key) do nothing;

insert into public.care_status_configs (pet_id, metric_key, warning_minutes, critical_minutes, notifications_enabled)
select p.id, 'litterClean', 720, 1440, false
from public.pets p
where p.species = 'cat'
on conflict (pet_id, metric_key) do nothing;

alter table public.care_events enable row level security;
alter table public.care_status_configs enable row level security;

do $$
begin
    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_events' and policyname = 'Members can view care events'
    ) then
        create policy "Members can view care events"
        on public.care_events for select
        using (public.is_household_member(household_id));
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_events' and policyname = 'Members can insert care events'
    ) then
        create policy "Members can insert care events"
        on public.care_events for insert
        with check (
            public.is_household_member(household_id)
            and created_by_user_id = auth.uid()
        );
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_events' and policyname = 'Members can update care events'
    ) then
        create policy "Members can update care events"
        on public.care_events for update
        using (public.is_household_member(household_id))
        with check (public.is_household_member(household_id));
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_status_configs' and policyname = 'Members can view care status configs'
    ) then
        create policy "Members can view care status configs"
        on public.care_status_configs for select
        using (exists (
            select 1 from public.pets p
            where p.id = care_status_configs.pet_id
              and public.is_household_member(p.household_id)
        ));
    end if;

    if not exists (
        select 1 from pg_policies
        where schemaname = 'public' and tablename = 'care_status_configs' and policyname = 'Members can upsert care status configs'
    ) then
        create policy "Members can upsert care status configs"
        on public.care_status_configs for all
        using (exists (
            select 1 from public.pets p
            where p.id = care_status_configs.pet_id
              and public.is_household_member(p.household_id)
        ))
        with check (exists (
            select 1 from public.pets p
            where p.id = care_status_configs.pet_id
              and public.is_household_member(p.household_id)
        ));
    end if;
end
$$;

drop trigger if exists care_events_set_updated_at on public.care_events;
create trigger care_events_set_updated_at
before update on public.care_events
for each row execute function public.set_updated_at();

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
    insert into public.households (name, owner_user_id)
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
