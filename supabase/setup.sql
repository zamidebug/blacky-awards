-- Blacky Awards 2026 – Supabase-Setup
-- Einmal komplett im Supabase SQL Editor ausführen (Run).
-- VORHER unten in Zeile "insert into public.admin_secret" dein Admin-Passwort eintragen
-- (lang und zufällig, z. B. 4–5 Wörter). Erneutes Ausführen ist gefahrlos, Stimmen bleiben erhalten.

-- ---------- Tabellen ----------
create table if not exists public.ballots (
  id          uuid primary key default gen_random_uuid(),
  token_hash  text not null unique,
  nick        text not null,
  pub         boolean not null default false,
  data        jsonb not null default '{}'::jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.settings (
  k text primary key,
  v jsonb
);

create table if not exists public.admin_secret (
  k text primary key,
  v text not null
);

-- Kein direkter Tabellenzugriff von außen: alles läuft über die Funktionen unten.
alter table public.ballots      enable row level security;
alter table public.settings     enable row level security;
alter table public.admin_secret enable row level security;
revoke all on public.ballots, public.settings, public.admin_secret from anon, authenticated, public;

-- ---------- Admin-Passwort ----------
insert into public.admin_secret (k, v)
values ('admin_key', 'HIER-DEIN-ADMIN-PASSWORT')
on conflict (k) do update set v = excluded.v;

-- ---------- Hilfsfunktionen ----------
create or replace function public.voting_open()
returns boolean language sql stable as $$
  select now() < timestamptz '2026-12-24 12:00:00 Europe/Vienna'
$$;

create or replace function public.is_admin(p_key text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from admin_secret
    where k = 'admin_key' and v = p_key and v not like 'HIER-%' and length(v) >= 12
  )
$$;

create or replace function public.tok_hash(p_token text)
returns text language sql immutable as $$
  select encode(sha256(convert_to(p_token, 'UTF8')), 'hex')
$$;

-- ---------- Öffentliche Funktionen ----------
create or replace function public.save_ballot(p_token text, p_nick text, p_pub boolean, p_data jsonb)
returns timestamptz language plpgsql security definer set search_path = public as $$
begin
  if not voting_open() then raise exception 'Voting geschlossen'; end if;
  if p_token is null or p_token !~ '^[0-9a-f]{32}$' then raise exception 'Ungültiger Code'; end if;
  if p_nick is null or length(btrim(p_nick)) = 0 or length(p_nick) > 40 then raise exception 'Ungültiger Name'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or length(p_data::text) > 30000 then raise exception 'Ungültige Daten'; end if;

  insert into ballots (token_hash, nick, pub, data)
  values (tok_hash(p_token), btrim(p_nick), coalesce(p_pub, false), p_data)
  on conflict (token_hash) do update
    set nick = excluded.nick, pub = excluded.pub, data = excluded.data, updated_at = now();
  return now();
end $$;

create or replace function public.get_my_ballot(p_token text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('nick', nick, 'pub', pub, 'data', data, 'updated_at', updated_at)
  from ballots where token_hash = tok_hash(p_token)
$$;

create or replace function public.get_public()
returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('nick', nick, 'data', data)
  from ballots where pub order by lower(nick)
$$;

create or replace function public.get_results()
returns jsonb language sql stable security definer set search_path = public as $$
  select v from settings where k = 'results'
$$;

-- ---------- Admin-Funktionen ----------
create or replace function public.admin_ballots(p_key text)
returns setof jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not is_admin(p_key) then raise exception 'Kein Admin'; end if;
  return query
    select jsonb_build_object('id', id, 'nick', nick, 'pub', pub, 'data', data,
                              'created_at', created_at, 'updated_at', updated_at)
    from ballots order by updated_at;
end $$;

create or replace function public.admin_set_results(p_key text, p_results jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin(p_key) then raise exception 'Kein Admin'; end if;
  if p_results is null or p_results = 'null'::jsonb then
    delete from settings where k = 'results';
  else
    insert into settings (k, v) values ('results', p_results)
    on conflict (k) do update set v = excluded.v;
  end if;
end $$;

create or replace function public.admin_delete_ballot(p_key text, p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not is_admin(p_key) then raise exception 'Kein Admin'; end if;
  delete from ballots where id = p_id;
end $$;

-- ---------- Rechte ----------
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.save_ballot(text, text, boolean, jsonb),
  public.get_my_ballot(text),
  public.get_public(),
  public.get_results(),
  public.admin_ballots(text),
  public.admin_set_results(text, jsonb),
  public.admin_delete_ballot(text, uuid)
to anon, authenticated;
