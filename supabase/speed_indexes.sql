-- ============ SPEED: database indexes ============
-- Safe to run any time, and safe to re-run. Adds nothing that changes what anyone can see or do —
-- it only lets the database find rows quickly instead of reading the whole table.
-- Paste this whole file into Supabase > SQL Editor > Run.

-- Manager dashboard: "this fleet's inspections, newest first" (the main list, the counts, the purge)
create index if not exists inspections_fleet_created_idx
  on public.inspections (fleet_code, created_at desc);

-- A driver's own history / the driver window: "this driver's inspections, newest first"
create index if not exists inspections_driver_created_idx
  on public.inspections (driver_id, created_at desc);

-- Drivers & managers lists, and the helper that looks up "which fleet am I in" (runs on nearly every request)
create index if not exists profiles_fleet_role_idx
  on public.profiles (fleet_code, role);

-- Units list per fleet is already covered by the unique (fleet_code, unit) key.

analyze public.inspections;
analyze public.profiles;
