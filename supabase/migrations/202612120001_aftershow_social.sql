-- aftershow social foundation: profiles, taste, reviews, mutual matches and safe private chat
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique check (username is null or username ~ '^[a-zA-Z0-9_]{3,24}$'),
  display_name text not null default 'viewer' check (char_length(display_name) between 1 and 32),
  bio text not null default '' check (char_length(bio) <= 240),
  avatar_url text,
  is_discoverable boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.show_interests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  tmdb_id bigint not null,
  media_type text not null check (media_type in ('movie','tv')),
  title text not null check (char_length(title) between 1 and 180),
  poster_path text,
  created_at timestamptz not null default now(),
  unique(user_id, tmdb_id, media_type)
);
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  tmdb_id bigint not null,
  media_type text not null check (media_type in ('movie','tv')),
  title text not null check (char_length(title) between 1 and 180),
  score smallint not null check (score between 1 and 5),
  body text not null default '' check (char_length(body) <= 800),
  is_spoiler boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(user_id, tmdb_id, media_type)
);
create table if not exists public.swipes (
  id uuid primary key default gen_random_uuid(),
  from_user uuid not null references public.profiles(id) on delete cascade,
  to_user uuid not null references public.profiles(id) on delete cascade,
  liked boolean not null,
  created_at timestamptz not null default now(),
  unique(from_user,to_user),
  check (from_user <> to_user)
);
create table if not exists public.matches (
  id uuid primary key default gen_random_uuid(),
  user_one uuid not null references public.profiles(id) on delete cascade,
  user_two uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  unique(user_one,user_two),
  check (user_one < user_two)
);
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null unique references public.matches(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key(conversation_id,user_id)
);
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),
  check(blocker_id <> blocked_id)
);
create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reported_user_id uuid references public.profiles(id) on delete set null,
  message_id uuid references public.messages(id) on delete set null,
  reason text not null check (reason in ('harassment','hate','sexual_content','spam','underage_safety','other')),
  details text not null default '' check (char_length(details) <= 1000),
  status text not null default 'open' check (status in ('open','reviewing','resolved','dismissed')),
  created_at timestamptz not null default now(),
  check(reported_user_id is not null or message_id is not null)
);

create index if not exists show_interests_user_idx on public.show_interests(user_id);
create index if not exists reviews_user_idx on public.reviews(user_id,created_at desc);
create index if not exists swipes_to_idx on public.swipes(to_user);
create index if not exists messages_conversation_idx on public.messages(conversation_id,created_at);
create index if not exists reports_status_idx on public.reports(status,created_at);

create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin new.updated_at = now(); return new; end $$;
drop trigger if exists profiles_touch_updated_at on public.profiles;
create trigger profiles_touch_updated_at before update on public.profiles for each row execute function public.touch_updated_at();
drop trigger if exists reviews_touch_updated_at on public.reviews;
create trigger reviews_touch_updated_at before update on public.reviews for each row execute function public.touch_updated_at();

create or replace function public.create_profile_for_new_user()
returns trigger language plpgsql security definer set search_path = public, auth as $$
declare desired_name text;
begin
  desired_name := coalesce(nullif(new.raw_user_meta_data->>'display_name',''), split_part(new.email,'@',1), 'viewer');
  insert into public.profiles(id,display_name) values(new.id,left(desired_name,32)) on conflict(id) do nothing;
  return new;
end $$;
drop trigger if exists aftershow_auth_user_created on auth.users;
create trigger aftershow_auth_user_created after insert on auth.users for each row execute function public.create_profile_for_new_user();

create or replace function public.make_mutual_match()
returns trigger language plpgsql security definer set search_path = public as $$
declare a uuid; b uuid; m_id uuid; c_id uuid;
begin
  if new.liked and exists(select 1 from public.swipes s where s.from_user=new.to_user and s.to_user=new.from_user and s.liked=true) then
    a := least(new.from_user,new.to_user); b := greatest(new.from_user,new.to_user);
    insert into public.matches(user_one,user_two) values(a,b) on conflict(user_one,user_two) do nothing;
    select id into m_id from public.matches where user_one=a and user_two=b;
    insert into public.conversations(match_id) values(m_id) on conflict(match_id) do nothing;
    select id into c_id from public.conversations where match_id=m_id;
    insert into public.conversation_members(conversation_id,user_id) values(c_id,a),(c_id,b) on conflict do nothing;
  end if;
  return new;
end $$;
drop trigger if exists aftershow_mutual_match on public.swipes;
create trigger aftershow_mutual_match after insert on public.swipes for each row execute function public.make_mutual_match();

alter table public.profiles enable row level security;
alter table public.show_interests enable row level security;
alter table public.reviews enable row level security;
alter table public.swipes enable row level security;
alter table public.matches enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.blocks enable row level security;
alter table public.reports enable row level security;

drop policy if exists "profiles visible to signed-in users" on public.profiles;
create policy "profiles visible to signed-in users" on public.profiles for select to authenticated using (is_discoverable or id = auth.uid());
drop policy if exists "users insert own profile" on public.profiles;
create policy "users insert own profile" on public.profiles for insert to authenticated with check (id = auth.uid());
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "interests visible to signed-in users" on public.show_interests;
create policy "interests visible to signed-in users" on public.show_interests for select to authenticated using (exists(select 1 from public.profiles p where p.id=user_id and p.is_discoverable) or user_id=auth.uid());
drop policy if exists "manage own interests" on public.show_interests;
create policy "manage own interests" on public.show_interests for all to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "reviews visible to signed-in users" on public.reviews;
create policy "reviews visible to signed-in users" on public.reviews for select to authenticated using (true);
drop policy if exists "manage own reviews" on public.reviews;
create policy "manage own reviews" on public.reviews for all to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "users read own swipes" on public.swipes;
create policy "users read own swipes" on public.swipes for select to authenticated using (from_user=auth.uid());
drop policy if exists "users create own swipes" on public.swipes;
create policy "users create own swipes" on public.swipes for insert to authenticated with check (from_user=auth.uid() and exists(select 1 from public.profiles p where p.id=to_user and p.is_discoverable));
drop policy if exists "matched users read own matches" on public.matches;
create policy "matched users read own matches" on public.matches for select to authenticated using (auth.uid() in (user_one,user_two));
drop policy if exists "matched users read conversations" on public.conversations;
create policy "matched users read conversations" on public.conversations for select to authenticated using (exists(select 1 from public.matches m where m.id=match_id and auth.uid() in (m.user_one,m.user_two)));
drop policy if exists "members read conversation membership" on public.conversation_members;
create policy "members read conversation membership" on public.conversation_members for select to authenticated using (user_id=auth.uid() or exists(select 1 from public.conversation_members cm where cm.conversation_id=conversation_id and cm.user_id=auth.uid()));
drop policy if exists "members read messages" on public.messages;
create policy "members read messages" on public.messages for select to authenticated using (exists(select 1 from public.conversation_members cm where cm.conversation_id=messages.conversation_id and cm.user_id=auth.uid()));
drop policy if exists "members send messages" on public.messages;
create policy "members send messages" on public.messages for insert to authenticated with check (
  sender_id=auth.uid()
  and exists(select 1 from public.conversation_members cm where cm.conversation_id=messages.conversation_id and cm.user_id=auth.uid())
  and not exists(select 1 from public.conversation_members cm join public.blocks b on b.blocker_id=cm.user_id and b.blocked_id=auth.uid() where cm.conversation_id=messages.conversation_id)
);
drop policy if exists "users read own blocks" on public.blocks;
create policy "users read own blocks" on public.blocks for select to authenticated using (blocker_id=auth.uid());
drop policy if exists "users manage own blocks" on public.blocks;
create policy "users manage own blocks" on public.blocks for all to authenticated using (blocker_id=auth.uid()) with check (blocker_id=auth.uid());
drop policy if exists "users submit reports" on public.reports;
create policy "users submit reports" on public.reports for insert to authenticated with check (reporter_id=auth.uid());
drop policy if exists "users read own reports" on public.reports;
create policy "users read own reports" on public.reports for select to authenticated using (reporter_id=auth.uid());

grant usage on schema public to authenticated;
grant select,insert,update on public.profiles to authenticated;
grant select,insert,delete on public.show_interests to authenticated;
grant select,insert,update,delete on public.reviews to authenticated;
grant select,insert on public.swipes to authenticated;
grant select on public.matches,public.conversations,public.conversation_members to authenticated;
grant select,insert on public.messages to authenticated;
grant select,insert,delete on public.blocks to authenticated;
grant select,insert on public.reports to authenticated;
