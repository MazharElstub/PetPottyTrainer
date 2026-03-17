drop policy if exists "Admins can delete pets" on public.pets;
create policy "Admins can delete pets"
on public.pets for delete
using (public.is_household_admin(household_id));
