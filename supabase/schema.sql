-- RMRP LIFE: общий поиск напарников и чат
-- Выполнить целиком в Supabase -> SQL Editor -> New query.

create extension if not exists pgcrypto;

create table if not exists public.partner_listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  game_nick text not null check (char_length(game_nick) between 2 and 32),
  server_name text not null check (char_length(server_name) between 2 and 50),
  job text not null check (job in ('Мусоровоз','Курьер','Инкассатор')),
  team_size int not null check (team_size between 2 and 4),
  slots_open int not null check (slots_open between 1 and 3 and slots_open < team_size),
  play_time text not null default '' check (char_length(play_time) <= 60),
  description text not null default '' check (char_length(description) <= 300),
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now()
);

create index if not exists partner_listings_feed_idx
  on public.partner_listings (status, created_at desc);
create index if not exists partner_listings_server_idx
  on public.partner_listings (server_name);

create table if not exists public.partner_messages (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.partner_listings(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid not null references auth.users(id) on delete cascade,
  game_nick text not null check (char_length(game_nick) between 2 and 32),
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now(),
  constraint partner_messages_no_self check (sender_id <> recipient_id)
);

create index if not exists partner_messages_thread_idx
  on public.partner_messages (listing_id, created_at asc);

alter table public.partner_listings enable row level security;
alter table public.partner_messages enable row level security;

drop policy if exists "Anyone can read open partner listings" on public.partner_listings;
create policy "Anyone can read open partner listings"
on public.partner_listings for select
using (status = 'open' or owner_id = auth.uid());

drop policy if exists "Signed-in users can create own listings" on public.partner_listings;
create policy "Signed-in users can create own listings"
on public.partner_listings for insert to authenticated
with check (owner_id = auth.uid());

drop policy if exists "Owners can update own listings" on public.partner_listings;
create policy "Owners can update own listings"
on public.partner_listings for update to authenticated
using (owner_id = auth.uid())
with check (owner_id = auth.uid());

drop policy if exists "Owners can delete own listings" on public.partner_listings;
create policy "Owners can delete own listings"
on public.partner_listings for delete to authenticated
using (owner_id = auth.uid());

drop policy if exists "Participants can read their messages" on public.partner_messages;
create policy "Participants can read their messages"
on public.partner_messages for select to authenticated
using (sender_id = auth.uid() or recipient_id = auth.uid());

drop policy if exists "Participants can send messages about a listing" on public.partner_messages;
create policy "Participants can send messages about a listing"
on public.partner_messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.partner_listings l
    where l.id = listing_id
      and l.status = 'open'
      and (
        (l.owner_id = auth.uid() and recipient_id <> auth.uid())
        or
        (l.owner_id = recipient_id and sender_id <> l.owner_id)
      )
  )
);

-- Включаем realtime для новых объявлений и сообщений (безопасно повторно).
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'partner_listings'
  ) then
    alter publication supabase_realtime add table public.partner_listings;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'partner_messages'
  ) then
    alter publication supabase_realtime add table public.partner_messages;
  end if;
end $$;

grant select, insert, update, delete on public.partner_listings to authenticated;
grant select, insert on public.partner_messages to authenticated;
grant select on public.partner_listings to anon;
