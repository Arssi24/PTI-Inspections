-- URGENT. Removes two old functions (from 8 Sep 2026) that let ANY manager account, including one a
-- stranger makes for themselves, jump into ANY fleet without the manager security code.
-- The app does not use them. Safe to run more than once.
drop function if exists public.set_active_fleet(text);
drop function if exists public.create_fleet(text);
