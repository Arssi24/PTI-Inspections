-- Nobody can start a new fleet from the internet (only YLM uses this app). Joining an existing fleet
-- works as before. To allow new fleets again, re-run the handle_new_user() part of security_fix_2.sql.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_role text := coalesce(new.raw_user_meta_data->>'role', 'driver');
  v_name text := left(coalesce(new.raw_user_meta_data->>'name', ''), 80);
  v_phone text := left(new.raw_user_meta_data->>'phone', 40);
  v_fleet_code text := new.raw_user_meta_data->>'fleet_code';
  v_manager_code text := new.raw_user_meta_data->>'manager_code';
begin
  if v_role not in ('driver', 'manager') then
    raise exception 'Unknown account type';
  end if;

  if v_role = 'driver' then
    if v_fleet_code is null or not exists (select 1 from public.fleets where code = v_fleet_code) then
      raise exception 'Fleet code not found';
    end if;
  elsif v_fleet_code is not null and v_fleet_code <> '' then
    if not exists (select 1 from public.fleets where code = v_fleet_code) then
      raise exception 'Fleet code not found';
    end if;
    if not public.check_manager_code(v_fleet_code, coalesce(v_manager_code, '')) then
      raise exception 'Wrong manager security code';
    end if;
  else
    raise exception 'New fleets are closed. Join with your fleet code and manager security code.';
  end if;

  insert into public.profiles (id, name, email, phone, role, fleet_code)
  values (new.id, v_name, new.email, v_phone, v_role, v_fleet_code);

  return new;
end;
$$;