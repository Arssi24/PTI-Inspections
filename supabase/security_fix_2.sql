-- Security fixes from the pre-launch audit (December 2026). Run AFTER URGENT_fix_1.sql.
-- Safe to run more than once. Changes rules only, never deletes data.

begin;

-- ---------- 1) Driver profiles: only MANAGERS may see, edit or remove other people.
-- Before this, any driver could read, rewrite or delete every other driver's profile in the fleet.
drop policy if exists "Managers can read their fleet's driver profiles" on public.profiles;
create policy "Managers can read their fleet's driver profiles"
  on public.profiles for select
  using (fleet_code = public.current_fleet_code() and public.current_is_manager());

drop policy if exists "Managers can remove their fleet's drivers" on public.profiles;
create policy "Managers can remove their fleet's drivers"
  on public.profiles for delete
  using (fleet_code = public.current_fleet_code() and role = 'driver' and public.current_is_manager());

drop policy if exists "Managers can edit their fleet's drivers" on public.profiles;
create policy "Managers can edit their fleet's drivers"
  on public.profiles for update
  using (fleet_code = public.current_fleet_code() and role = 'driver' and public.current_is_manager())
  with check (fleet_code = public.current_fleet_code() and role = 'driver' and public.current_is_manager());

-- ---------- 2) Lock down helper functions
alter function public.current_fleet_code() set search_path = public;
alter function public.current_is_manager() set search_path = public;
revoke all on function public.gen_manager_code() from public, anon, authenticated;

-- ---------- 3) Sign-up: only real roles, and a driver must join a fleet that exists
-- (before this, a made-up fleet code gave a stranger a private folder to fill with 500 MB files).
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
  v_candidate text;
  v_attempt int := 0;
  v_chars text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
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
    loop
      v_attempt := v_attempt + 1;
      v_candidate := 'F';
      for i in 1..5 loop
        v_candidate := v_candidate || substr(v_chars, 1 + floor(random() * length(v_chars))::int, 1);
      end loop;
      begin
        insert into public.fleets (code, manager_id, manager_name) values (v_candidate, new.id, v_name);
        v_fleet_code := v_candidate;
        insert into public.fleet_secrets (fleet_code, manager_code) values (v_candidate, public.gen_manager_code());
        exit;
      exception when unique_violation then
        if v_attempt >= 6 then
          raise exception 'Could not generate a unique fleet code, try signing up again';
        end if;
      end;
    end loop;
  end if;

  insert into public.profiles (id, name, email, phone, role, fleet_code)
  values (new.id, v_name, new.email, v_phone, v_role, v_fleet_code);

  return new;
end;
$$;

-- ---------- 4) Inspections can't be back-dated or point at other people's / other fleets' files
create or replace function public.defects_ok(d jsonb, fleet text) returns boolean
language plpgsql
immutable
set search_path = public
as $$
declare e jsonb;
begin
  if d is null or jsonb_typeof(d) <> 'array' or jsonb_array_length(d) > 300 then return false; end if;
  for e in select * from jsonb_array_elements(d) loop
    if jsonb_typeof(e) <> 'object' then return false; end if;
    if coalesce(jsonb_typeof(e->'t'), 'null') not in ('number', 'null') then return false; end if;
    if coalesce(jsonb_typeof(e->'x'), 'null') not in ('number', 'null') then return false; end if;
    if coalesce(jsonb_typeof(e->'y'), 'null') not in ('number', 'null') then return false; end if;
    if e ? 'photo_path' and left(coalesce(e->>'photo_path', ''), length(fleet) + 1) <> fleet || '/' then return false; end if;
  end loop;
  return true;
end;
$$;

create or replace function public.stamp_inspection_driver() returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare p record;
begin
  -- real driver details, never what the phone says
  select name, email, phone into p from public.profiles where id = new.driver_id;
  if found then
    new.driver_name := p.name;
    new.driver_email := p.email;
    new.driver_phone := p.phone;
  end if;
  -- the server's clock, never the phone's: records can't be back-dated
  new.created_at := now();
  new.duration_sec := greatest(0, least(new.duration_sec, 14400));
  if length(new.unit) > 60 then
    raise exception 'Truck / trailer number is too long';
  end if;
  if new.video_path is not null and left(new.video_path, length(new.fleet_code) + 1) <> new.fleet_code || '/' then
    raise exception 'Invalid video location';
  end if;
  if not public.defects_ok(new.defects, new.fleet_code) then
    raise exception 'Invalid defect marks';
  end if;
  return new;
end;
$$;

-- ---------- 5) Uploads only into the normal folders: <fleet>/<type>/<id>/<file>
drop policy if exists "Fleet members can upload to their fleet folder" on storage.objects;
create policy "Fleet members can upload to their fleet folder"
  on storage.objects for insert
  with check (
    bucket_id = 'inspection-media'
    and (storage.foldername(name))[1] = public.current_fleet_code()
    and (storage.foldername(name))[2] in ('PTI', 'HOOK', 'DROP', 'BASELINE')
    and array_length(storage.foldername(name), 1) = 3
  );

-- ---------- 6) A driver may delete their own upload ONLY while no inspection uses it
-- (lets a retake clean up the half-finished video; submitted inspections stay untouchable).
drop policy if exists "Drivers can delete their own unused uploads" on storage.objects;
create policy "Drivers can delete their own unused uploads"
  on storage.objects for delete
  using (
    bucket_id = 'inspection-media'
    and owner_id = (select auth.uid())::text
    and (storage.foldername(name))[1] = public.current_fleet_code()
    and not exists (
      select 1 from public.inspections i
      where i.driver_id = (select auth.uid())
        and (i.video_path = objects.name or position(objects.name in i.defects::text) > 0)
    )
  );

commit;
