-- Notes realtime sync (Issue #6920, split from #6736).
--
-- Adds public.notes to the supabase_realtime publication so the app can
-- subscribe to postgres_changes for the signed-in user's notes and refresh
-- other devices in near real time. This is additive only: it changes no
-- table, column, policy, or row. Until this migration is applied (at
-- release deploy), the app simply receives no realtime events and keeps
-- working with manual refresh; the optimistic-concurrency guard on
-- updated_at does not depend on this migration at all.
--
-- The DO block follows the idempotent pattern already used by
-- 20261124001400_create_cross_device_voice_sessions.sql: it is a no-op
-- when the publication does not exist or the table is already a member.

do $$
begin
  if exists (
    select 1
    from pg_publication
    where pubname = 'supabase_realtime'
  ) and not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'notes'
  ) then
    alter publication supabase_realtime
      add table public.notes;
  end if;
end
$$;
