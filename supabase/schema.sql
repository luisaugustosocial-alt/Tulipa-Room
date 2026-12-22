-- Tulipa Room: esquema do espaço acadêmico.
create extension if not exists pgcrypto with schema extensions;
create table if not exists public.workspace_settings(id boolean primary key default true check(id),pin_hash text not null);
insert into public.workspace_settings(id,pin_hash) values(true,extensions.crypt('0000',extensions.gen_salt('bf'))) on conflict(id) do nothing;
alter table public.workspace_settings enable row level security;
revoke all on public.workspace_settings from anon,authenticated;
create table if not exists public.workspace_members(user_id uuid primary key references auth.users(id) on delete cascade,joined_at timestamptz not null default now());
alter table public.workspace_members enable row level security;
drop policy if exists "Members read own membership" on public.workspace_members;
create policy "Members read own membership" on public.workspace_members for select to authenticated using(user_id=(select auth.uid()));
-- Endurecimento 2026-12-22: trava global contra força bruta no PIN
-- (10 falhas = 15 min de bloqueio; retorna false p/ o contador gravar;
-- front já trata false — deploy do front ANTES deste SQL).
alter table public.workspace_settings
  add column if not exists failed_attempts integer not null default 0,
  add column if not exists locked_until timestamptz;
create or replace function public.join_workspace(p_pin text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  ok boolean;
  locked timestamptz;
begin
  if auth.uid() is null then
    raise exception 'Sessão não autenticada';
  end if;
  -- Já é membro: sessão restaurada continua válida sem redigitar o PIN.
  if exists (select 1 from public.workspace_members where user_id = auth.uid()) then
    return true;
  end if;
  select locked_until into locked from public.workspace_settings where id = true;
  if locked is not null and locked > now() then
    return false;
  end if;
  select extensions.crypt(coalesce(p_pin, ''), pin_hash) = pin_hash into ok
    from public.workspace_settings where id = true;
  if coalesce(ok, false) = false then
    update public.workspace_settings
       set failed_attempts = failed_attempts + 1,
           locked_until = case when failed_attempts + 1 >= 10
                               then now() + interval '15 minutes' else locked_until end
     where id = true;
    return false;
  end if;
  update public.workspace_settings
     set failed_attempts = 0, locked_until = null where id = true;
  insert into public.workspace_members (user_id) values (auth.uid())
    on conflict (user_id) do nothing;
  return true;
end;
$$;
-- Troca do PIN: só membro, conferindo o PIN atual; novo PIN 4-8 dígitos.
create or replace function public.change_workspace_pin(p_current_pin text, p_new_pin text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  ok boolean;
begin
  if auth.uid() is null
     or not exists (select 1 from public.workspace_members where user_id = auth.uid()) then
    raise exception 'Sessão não autorizada';
  end if;
  if p_new_pin is null or p_new_pin !~ '^[0-9]{4,8}$' then
    raise exception 'Novo código inválido';
  end if;
  select extensions.crypt(coalesce(p_current_pin, ''), pin_hash) = pin_hash into ok
    from public.workspace_settings where id = true;
  if coalesce(ok, false) = false then
    return false;
  end if;
  update public.workspace_settings
     set pin_hash = extensions.crypt(p_new_pin, extensions.gen_salt('bf')),
         failed_attempts = 0, locked_until = null
   where id = true;
  return true;
end;
$$;
revoke all on function public.change_workspace_pin(text, text) from public, anon;
grant execute on function public.change_workspace_pin(text, text) to authenticated;
revoke all on function public.join_workspace(text) from public,anon;
grant execute on function public.join_workspace(text) to authenticated;
create table if not exists public.subjects(id uuid primary key default gen_random_uuid(),name text not null,semester text not null default '2026.1',user_id uuid not null default 'ead61e7c-19bc-462d-8055-90fd9768de26',grade_data jsonb not null default '{"columns":[]}'::jsonb,attendance_data jsonb not null default '{"records":[]}'::jsonb,attendance_config jsonb not null default '{}'::jsonb,created_at timestamptz not null default now());
create unique index if not exists subjects_workspace_semester_name on public.subjects(user_id,semester,name);
create table if not exists public.documents(id uuid primary key default gen_random_uuid(),title text not null,name text not null,subject text not null default 'Sem matéria',description text not null default '',storage_path text not null unique,mime_type text not null default 'application/octet-stream',size_bytes bigint not null default 0,semester text not null default '2026.1',user_id uuid not null default 'ead61e7c-19bc-462d-8055-90fd9768de26',created_at timestamptz not null default now());
create table if not exists public.semesters(id uuid primary key default gen_random_uuid(),name text not null,user_id uuid not null default 'ead61e7c-19bc-462d-8055-90fd9768de26',created_at timestamptz not null default now(),unique(user_id,name));
create table if not exists public.academic_planner(id uuid primary key default gen_random_uuid(),user_id uuid not null default 'ead61e7c-19bc-462d-8055-90fd9768de26',title text not null,category text not null default 'Prova',due_date date not null,due_time time,subject text,description text not null default '',completed boolean not null default false,notification_config jsonb not null default '{"enabled":false}'::jsonb,created_at timestamptz not null default now());
create table if not exists public.academic_notices(id uuid primary key default gen_random_uuid(),user_id uuid not null default 'ead61e7c-19bc-462d-8055-90fd9768de26',semester text not null default '2026.1',title text not null,body text not null default '',kind text not null default 'Anotação',subject text,due_date date,pinned boolean not null default false,notification_config jsonb not null default '{"enabled":false}'::jsonb,created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create table if not exists public.push_subscriptions(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id) on delete cascade,endpoint text not null unique,p256dh text not null,auth text not null,expiration_time bigint,created_at timestamptz not null default now());
do $$ declare tbl text; begin foreach tbl in array array['subjects','documents','semesters','academic_planner','academic_notices'] loop
 execute format('alter table public.%I enable row level security',tbl);
 execute format('drop policy if exists "Workspace members manage rows" on public.%I',tbl);
 execute format('create policy "Workspace members manage rows" on public.%I for all to authenticated using (user_id = ''ead61e7c-19bc-462d-8055-90fd9768de26''::uuid and exists(select 1 from public.workspace_members m where m.user_id=(select auth.uid()))) with check (user_id = ''ead61e7c-19bc-462d-8055-90fd9768de26''::uuid and exists(select 1 from public.workspace_members m where m.user_id=(select auth.uid())))',tbl);
end loop; end $$;
alter table public.push_subscriptions enable row level security;
drop policy if exists "Users manage own push subscriptions" on public.push_subscriptions;
create policy "Users manage own push subscriptions" on public.push_subscriptions for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
grant select,insert,update,delete on public.subjects,public.documents,public.semesters,public.academic_planner,public.academic_notices,public.push_subscriptions to authenticated;
insert into storage.buckets(id,name,public,file_size_limit) values('academic-files','academic-files',false,52428800) on conflict(id) do update set public=false,file_size_limit=52428800;
drop policy if exists "Workspace members access academic files" on storage.objects;
create policy "Workspace members access academic files" on storage.objects for all to authenticated using(bucket_id='academic-files' and exists(select 1 from public.workspace_members m where m.user_id=(select auth.uid()))) with check(bucket_id='academic-files' and exists(select 1 from public.workspace_members m where m.user_id=(select auth.uid())));
