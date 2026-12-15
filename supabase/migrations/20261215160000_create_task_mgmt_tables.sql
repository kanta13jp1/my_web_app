-- Task management (Issue #6945): per-user tasks, sprints, and statuses.
-- This is a new, user-owned model for personal task management (Kanban /
-- Gantt UIs follow in later issues). It deliberately does NOT reuse the
-- existing wbs_tasks / wbs_milestones tables: those are the public
-- development-roadmap tables (readable by everyone, writable only by
-- admins, no user ownership), so per-user task CRUD with owner RLS needs
-- its own tables. The task_mgmt_ prefix also avoids the legacy public
-- `tasks` table referenced by old root-level SQL scripts.

begin;

create table if not exists public.task_mgmt_statuses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  color text not null default '#6B7280',
  position int not null default 0,
  is_done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint task_mgmt_statuses_name_not_blank
    check (length(btrim(name)) > 0),
  constraint task_mgmt_statuses_position_non_negative
    check (position >= 0),
  constraint task_mgmt_statuses_user_name_unique
    unique (user_id, name)
);

create table if not exists public.task_mgmt_sprints (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  goal text,
  starts_on date,
  ends_on date,
  status text not null default 'planned',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint task_mgmt_sprints_name_not_blank
    check (length(btrim(name)) > 0),
  constraint task_mgmt_sprints_status_check
    check (status in ('planned', 'active', 'completed', 'cancelled')),
  constraint task_mgmt_sprints_date_range_check
    check (starts_on is null or ends_on is null or ends_on >= starts_on)
);

create table if not exists public.task_mgmt_tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  description text,
  status_id uuid references public.task_mgmt_statuses(id) on delete set null,
  sprint_id uuid references public.task_mgmt_sprints(id) on delete set null,
  priority text not null default 'medium',
  position int not null default 0,
  due_date date,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint task_mgmt_tasks_title_not_blank
    check (length(btrim(title)) > 0),
  constraint task_mgmt_tasks_priority_check
    check (priority in ('high', 'medium', 'low')),
  constraint task_mgmt_tasks_position_non_negative
    check (position >= 0)
);

create index if not exists task_mgmt_statuses_user_position_idx
  on public.task_mgmt_statuses (user_id, position, id);

create index if not exists task_mgmt_sprints_user_start_idx
  on public.task_mgmt_sprints (user_id, starts_on, id);

create index if not exists task_mgmt_tasks_user_status_idx
  on public.task_mgmt_tasks (user_id, status_id, position, id);

create index if not exists task_mgmt_tasks_user_sprint_idx
  on public.task_mgmt_tasks (user_id, sprint_id, position, id);

comment on table public.task_mgmt_statuses is
  'Per-user task statuses (Kanban columns) for personal task management. Distinct from wbs_tasks.status, which is a fixed text column on the public roadmap table.';
comment on table public.task_mgmt_sprints is
  'Per-user sprints for personal task management.';
comment on table public.task_mgmt_tasks is
  'Per-user tasks for personal task management. Distinct from wbs_tasks (public roadmap, admin-written) and the legacy tasks table.';

alter table public.task_mgmt_statuses enable row level security;
alter table public.task_mgmt_sprints enable row level security;
alter table public.task_mgmt_tasks enable row level security;

drop policy if exists task_mgmt_statuses_select_own
  on public.task_mgmt_statuses;
create policy task_mgmt_statuses_select_own
on public.task_mgmt_statuses
for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists task_mgmt_statuses_insert_own
  on public.task_mgmt_statuses;
create policy task_mgmt_statuses_insert_own
on public.task_mgmt_statuses
for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_statuses_update_own
  on public.task_mgmt_statuses;
create policy task_mgmt_statuses_update_own
on public.task_mgmt_statuses
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_statuses_delete_own
  on public.task_mgmt_statuses;
create policy task_mgmt_statuses_delete_own
on public.task_mgmt_statuses
for delete
to authenticated
using (auth.uid() = user_id);

drop policy if exists task_mgmt_sprints_select_own
  on public.task_mgmt_sprints;
create policy task_mgmt_sprints_select_own
on public.task_mgmt_sprints
for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists task_mgmt_sprints_insert_own
  on public.task_mgmt_sprints;
create policy task_mgmt_sprints_insert_own
on public.task_mgmt_sprints
for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_sprints_update_own
  on public.task_mgmt_sprints;
create policy task_mgmt_sprints_update_own
on public.task_mgmt_sprints
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_sprints_delete_own
  on public.task_mgmt_sprints;
create policy task_mgmt_sprints_delete_own
on public.task_mgmt_sprints
for delete
to authenticated
using (auth.uid() = user_id);

drop policy if exists task_mgmt_tasks_select_own
  on public.task_mgmt_tasks;
create policy task_mgmt_tasks_select_own
on public.task_mgmt_tasks
for select
to authenticated
using (auth.uid() = user_id);

drop policy if exists task_mgmt_tasks_insert_own
  on public.task_mgmt_tasks;
create policy task_mgmt_tasks_insert_own
on public.task_mgmt_tasks
for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_tasks_update_own
  on public.task_mgmt_tasks;
create policy task_mgmt_tasks_update_own
on public.task_mgmt_tasks
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

drop policy if exists task_mgmt_tasks_delete_own
  on public.task_mgmt_tasks;
create policy task_mgmt_tasks_delete_own
on public.task_mgmt_tasks
for delete
to authenticated
using (auth.uid() = user_id);

create or replace function public.set_task_mgmt_statuses_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists task_mgmt_statuses_updated_at
  on public.task_mgmt_statuses;
create trigger task_mgmt_statuses_updated_at
before update on public.task_mgmt_statuses
for each row execute function public.set_task_mgmt_statuses_updated_at();

create or replace function public.set_task_mgmt_sprints_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists task_mgmt_sprints_updated_at
  on public.task_mgmt_sprints;
create trigger task_mgmt_sprints_updated_at
before update on public.task_mgmt_sprints
for each row execute function public.set_task_mgmt_sprints_updated_at();

create or replace function public.set_task_mgmt_tasks_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists task_mgmt_tasks_updated_at
  on public.task_mgmt_tasks;
create trigger task_mgmt_tasks_updated_at
before update on public.task_mgmt_tasks
for each row execute function public.set_task_mgmt_tasks_updated_at();

commit;
