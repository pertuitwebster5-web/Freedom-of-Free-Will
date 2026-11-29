create extension if not exists pgcrypto;

create table if not exists public.polls (
  id text primary key,
  title text not null,
  question text not null,
  choices jsonb not null,
  opens_at timestamptz not null default now(),
  closes_at timestamptz,
  results_public boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.invitations (
  id uuid primary key default gen_random_uuid(),
  poll_id text not null references public.polls(id),
  email text not null,
  token_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  communications_opt_in boolean not null default false,
  unsubscribed_at timestamptz,
  delivery_status text not null default 'pending' check (delivery_status in ('pending','sent','failed')),
  created_at timestamptz not null default now()
);
create unique index if not exists invitations_poll_email_idx on public.invitations(poll_id, lower(email));

create table if not exists public.votes (
  id bigint generated always as identity primary key,
  poll_id text not null references public.polls(id),
  choice text not null,
  submitted_at timestamptz not null default now()
);
create index if not exists votes_poll_choice_idx on public.votes(poll_id, choice);

create table if not exists public.donations (
  id uuid primary key default gen_random_uuid(),
  stripe_session_id text not null unique,
  campaign text not null default 'freedom-of-free-will',
  amount_cents integer not null check (amount_cents > 0),
  currency text not null default 'usd',
  created_at timestamptz not null default now()
);

create table if not exists public.stripe_events (
  event_id text primary key,
  received_at timestamptz not null default now()
);

alter table public.polls enable row level security;
alter table public.invitations enable row level security;
alter table public.votes enable row level security;
alter table public.donations enable row level security;
alter table public.stripe_events enable row level security;

revoke all on public.polls, public.invitations, public.votes, public.donations, public.stripe_events from anon, authenticated;

insert into public.polls (id, title, question, choices)
values (
  'freedom-of-free-will',
  'Freedom of Free Will',
  'Do you agree with the Freedom of Free Will policy?',
  '[{"id":"agree","label":"Agree"},{"id":"disagree","label":"Disagree"},{"id":"unsure","label":"Unsure / need more information"}]'::jsonb
)
on conflict (id) do nothing;

-- Atomically consumes one unexpired invitation and inserts an anonymous vote.
-- The vote row deliberately contains no invitation ID, email, or user ID.
create or replace function public.cast_invited_vote(p_token_hash text, p_choice text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_poll_id text;
  v_allowed boolean;
begin
  select i.poll_id into v_poll_id
  from public.invitations i
  join public.polls p on p.id = i.poll_id
  where i.token_hash = p_token_hash
    and i.used_at is null
    and i.expires_at > now()
    and p.opens_at <= now()
    and (p.closes_at is null or p.closes_at > now())
  for update of i;

  if v_poll_id is null then
    return false;
  end if;

  select exists (
    select 1 from public.polls p,
      jsonb_array_elements(p.choices) as choices(choice)
    where p.id = v_poll_id and choice->>'id' = p_choice
  ) into v_allowed;

  if not v_allowed then
    return false;
  end if;

  update public.invitations
    set used_at = now()
    where token_hash = p_token_hash and used_at is null;
  if not found then
    return false;
  end if;

  insert into public.votes(poll_id, choice) values (v_poll_id, p_choice);
  return true;
end;
$$;
revoke all on function public.cast_invited_vote(text, text) from public, anon, authenticated;
grant execute on function public.cast_invited_vote(text, text) to service_role;

create or replace function public.record_stripe_donation(
  p_event_id text,
  p_session_id text,
  p_amount_cents integer,
  p_currency text,
  p_campaign text
)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.stripe_events(event_id) values (p_event_id)
    on conflict (event_id) do nothing;
  if not found then return false; end if;
  insert into public.donations(stripe_session_id, amount_cents, currency, campaign)
    values (p_session_id, p_amount_cents, lower(p_currency), p_campaign)
    on conflict (stripe_session_id) do nothing;
  return true;
end;
$$;
revoke all on function public.record_stripe_donation(text, text, integer, text, text) from public, anon, authenticated;
grant execute on function public.record_stripe_donation(text, text, integer, text, text) to service_role;

create table if not exists public.crypto_donations (
  id uuid primary key default gen_random_uuid(),
  btcpay_invoice_id text not null unique,
  amount_fiat_cents integer not null check (amount_fiat_cents > 0),
  currency text not null default 'usd',
  status text not null default 'new' check (status in ('new','processing','settled','expired','invalid')),
  campaign text not null default 'freedom-of-free-will',
  created_at timestamptz not null default now(),
  settled_at timestamptz
);
create table if not exists public.btcpay_events (
  delivery_id text primary key,
  received_at timestamptz not null default now()
);
alter table public.crypto_donations enable row level security;
alter table public.btcpay_events enable row level security;
revoke all on public.crypto_donations, public.btcpay_events from anon, authenticated;

create or replace function public.record_btcpay_event(p_delivery_id text, p_invoice_id text, p_status text)
returns boolean
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.btcpay_events(delivery_id) values (p_delivery_id)
    on conflict (delivery_id) do nothing;
  if not found then return false; end if;
  update public.crypto_donations
    set status = p_status,
        settled_at = case when p_status = 'settled' then coalesce(settled_at, now()) else settled_at end
    where btcpay_invoice_id = p_invoice_id;
  return found;
end;
$$;
revoke all on function public.record_btcpay_event(text, text, text) from public, anon, authenticated;
grant execute on function public.record_btcpay_event(text, text, text) to service_role;

create or replace function public.issue_or_rotate_invitation(
  p_poll_id text,
  p_email text,
  p_token_hash text,
  p_expires_at timestamptz,
  p_communications_opt_in boolean
)
returns uuid
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
  v_used_at timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_poll_id || ':' || lower(p_email), 0));
  select id, used_at into v_id, v_used_at from public.invitations
    where poll_id = p_poll_id and lower(email) = lower(p_email) for update;
  if found then
    if v_used_at is not null then return null; end if;
    update public.invitations set token_hash = p_token_hash, expires_at = p_expires_at,
      delivery_status = 'pending',
      communications_opt_in = communications_opt_in or p_communications_opt_in,
      unsubscribed_at = case when p_communications_opt_in then null else unsubscribed_at end
      where id = v_id;
    return v_id;
  end if;
  insert into public.invitations(poll_id,email,token_hash,expires_at,communications_opt_in)
    values (p_poll_id,lower(p_email),p_token_hash,p_expires_at,p_communications_opt_in)
    returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.issue_or_rotate_invitation(text,text,text,timestamptz,boolean) from public, anon, authenticated;
grant execute on function public.issue_or_rotate_invitation(text,text,text,timestamptz,boolean) to service_role;

create table if not exists public.email_subscribers (
  id uuid primary key default gen_random_uuid(),
  email text not null unique,
  status text not null default 'pending' check (status in ('pending','active','unsubscribed')),
  confirmation_token_hash text,
  confirmation_expires_at timestamptz,
  confirmed_at timestamptz,
  unsubscribed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.email_subscribers enable row level security;
revoke all on public.email_subscribers from anon, authenticated;
