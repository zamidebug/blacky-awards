-- Blacky Awards 2026 – Supabase-Setup
-- Einmal komplett im Supabase SQL Editor ausführen (Run).
-- VORHER unten bei "insert into blacky.admin_secret" dein Admin-Passwort eintragen (mind. 12 Zeichen).
--
-- Funktioniert auch in einem bestehenden Projekt: Tabellen liegen im eigenen Schema "blacky"
-- (nicht über die API erreichbar), Funktionen heißen alle "blacky_…". Nichts Bestehendes wird verändert.
-- Erneutes Ausführen ist gefahrlos, abgegebene Stimmen bleiben erhalten.

create schema if not exists blacky;
revoke all on schema blacky from public, anon, authenticated;

-- ---------- Tabellen ----------
create table if not exists blacky.ballots (
  id          uuid primary key default gen_random_uuid(),
  token_hash  text not null unique,
  nick        text not null,
  pub         boolean not null default false,
  data        jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists blacky.settings (
  k text primary key,
  v jsonb
);

create table if not exists blacky.admin_secret (
  k text primary key,
  v text not null
);

alter table blacky.ballots      enable row level security;
alter table blacky.settings     enable row level security;
alter table blacky.admin_secret enable row level security;
revoke all on blacky.ballots, blacky.settings, blacky.admin_secret from public, anon, authenticated;

-- ---------- Admin-Passwort ----------
insert into blacky.admin_secret (k, v)
values ('admin_key', 'HIER-DEIN-ADMIN-PASSWORT')
on conflict (k) do update set v = excluded.v;

-- ---------- Interne Hilfsfunktionen (Schema blacky, nicht öffentlich) ----------
create or replace function blacky.voting_open()
returns boolean language sql stable as $$
  select now() < timestamptz '2026-12-24 12:00:00 Europe/Vienna'
$$;

create or replace function blacky.is_admin(p_key text)
returns boolean language sql stable security definer set search_path = blacky, pg_catalog as $$
  select exists (
    select 1 from blacky.admin_secret
    where k = 'admin_key' and v = p_key and v not like 'HIER-%' and length(v) >= 12
  )
$$;

create or replace function blacky.tok_hash(p_token text)
returns text language sql immutable as $$
  select encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
$$;

revoke execute on function blacky.voting_open(), blacky.is_admin(text), blacky.tok_hash(text)
  from public, anon, authenticated;

-- ---------- API-Funktionen (public.blacky_…) ----------
create or replace function public.blacky_save_ballot(p_token text, p_nick text, p_pub boolean, p_data jsonb)
returns timestamptz language plpgsql security definer set search_path = blacky, pg_catalog as $$
begin
  if not blacky.voting_open() then raise exception 'Voting geschlossen'; end if;
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'Ungültiger Code'; end if;
  if p_nick is null or length(btrim(p_nick)) = 0 or length(p_nick) > 40 then raise exception 'Ungültiger Name'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or length(p_data::text) > 30000 then raise exception 'Ungültige Daten'; end if;

  insert into blacky.ballots (token_hash, nick, pub, data)
  values (blacky.tok_hash(p_token), btrim(p_nick), coalesce(p_pub, false), p_data)
  on conflict (token_hash) do update
    set nick = excluded.nick, pub = excluded.pub, data = excluded.data, updated_at = now();
  return now();
end $$;

create or replace function public.blacky_get_my_ballot(p_token text)
returns jsonb language sql stable security definer set search_path = blacky, pg_catalog as $$
  select jsonb_build_object('nick', nick, 'pub', pub, 'data', data, 'updated_at', updated_at)
  from blacky.ballots where token_hash = blacky.tok_hash(p_token)
$$;

create or replace function public.blacky_get_public()
returns setof jsonb language sql stable security definer set search_path = blacky, pg_catalog as $$
  select jsonb_build_object('nick', nick, 'data', data)
  from blacky.ballots where pub order by lower(nick)
$$;

create or replace function public.blacky_get_results()
returns jsonb language sql stable security definer set search_path = blacky, pg_catalog as $$
  select v from blacky.settings where k = 'results'
$$;

create or replace function public.blacky_admin_ballots(p_key text)
returns setof jsonb language plpgsql stable security definer set search_path = blacky, pg_catalog as $$
begin
  if not blacky.is_admin(p_key) then raise exception 'Kein Admin'; end if;
  return query
    select jsonb_build_object('id', id, 'nick', nick, 'pub', pub, 'data', data,
                              'created_at', created_at, 'updated_at', updated_at)
    from blacky.ballots order by updated_at;
end $$;

create or replace function public.blacky_admin_set_results(p_key text, p_results jsonb)
returns void language plpgsql security definer set search_path = blacky, pg_catalog as $$
begin
  if not blacky.is_admin(p_key) then raise exception 'Kein Admin'; end if;
  if p_results is null or p_results = 'null'::jsonb then
    delete from blacky.settings where k = 'results';
  else
    insert into blacky.settings (k, v) values ('results', p_results)
    on conflict (k) do update set v = excluded.v;
  end if;
end $$;

create or replace function public.blacky_admin_delete_ballot(p_key text, p_id uuid)
returns void language plpgsql security definer set search_path = blacky, pg_catalog as $$
begin
  if not blacky.is_admin(p_key) then raise exception 'Kein Admin'; end if;
  delete from blacky.ballots where id = p_id;
end $$;

-- ---------- Rechte: nur die blacky_-Funktionen, sonst nichts ----------
revoke execute on function
  public.blacky_save_ballot(text, text, boolean, jsonb),
  public.blacky_get_my_ballot(text),
  public.blacky_get_public(),
  public.blacky_get_results(),
  public.blacky_admin_ballots(text),
  public.blacky_admin_set_results(text, jsonb),
  public.blacky_admin_delete_ballot(text, uuid)
from public;
grant execute on function
  public.blacky_save_ballot(text, text, boolean, jsonb),
  public.blacky_get_my_ballot(text),
  public.blacky_get_public(),
  public.blacky_get_results(),
  public.blacky_admin_ballots(text),
  public.blacky_admin_set_results(text, jsonb),
  public.blacky_admin_delete_ballot(text, uuid)
to anon, authenticated;
