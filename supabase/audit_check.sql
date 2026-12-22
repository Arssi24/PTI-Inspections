-- Read-only: lists every security rule and database function that is actually live.
select 'policy' as kind, schemaname || '.' || tablename as obj, policyname as name,
       cmd || ' | using: ' || coalesce(qual, '-') || ' | check: ' || coalesce(with_check, '-') as detail
  from pg_policies where schemaname in ('public', 'storage')
union all
select 'function', p.proname, pg_get_function_identity_arguments(p.oid),
       case when p.prosecdef then 'DEFINER' else 'invoker' end
       || ' | anon=' || has_function_privilege('anon', p.oid, 'execute')
       || ' | user=' || has_function_privilege('authenticated', p.oid, 'execute')
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
union all
select 'table', c.relname, case when c.relrowsecurity then 'RLS on' else 'RLS OFF' end, c.relkind::text
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','v','m')
union all
select 'bucket', id, case when public then 'PUBLIC' else 'private' end, coalesce(file_size_limit::text, 'no limit') from storage.buckets
union all
select 'accounts', role, fleet_code, count(*)::text from public.profiles group by role, fleet_code
order by 1, 2, 3;
