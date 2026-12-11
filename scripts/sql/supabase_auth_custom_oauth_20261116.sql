-- Isolated restore target only; never apply to production.
-- Official Auth migration 20261116120000 adds two columns to
-- auth.custom_oauth_providers. The pinned Supabase CLI 2.115.0 local Auth
-- schema predates that migration, while the production data export already
-- carries both columns, so the isolated restore target must gain them
-- before data.sql is loaded (Issue #6544).
/* auth_migration: 20261116120000 */
alter table auth.custom_oauth_providers
    add column if not exists client_auth_method text not null default 'client_secret';

/* auth_migration: 20261116120000 */
alter table auth.custom_oauth_providers
    add column if not exists client_assertion_audience text;
