update public.household_members
set role = 'admin'
where role::text = 'owner';

update public.invitations
set role = 'logger'
where role::text = 'caregiver';

alter table public.invitations alter column role set default 'logger';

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
    values (new_household.id, auth.uid(), 'admin', 'active');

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
