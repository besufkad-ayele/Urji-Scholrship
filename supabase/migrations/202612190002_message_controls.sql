-- Durable pins and per-recipient delivery/read details for message info.
create table if not exists public.message_pins (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  message_id uuid not null references public.messages(id) on delete cascade,
  pinned_by uuid not null references auth.users(id) on delete restrict,
  pinned_at timestamptz not null default now(),
  primary key (conversation_id,message_id)
);
create table if not exists public.message_receipts (
  message_id uuid not null references public.messages(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  delivered_at timestamptz,
  read_at timestamptz,
  primary key (message_id,user_id)
);
alter table public.message_pins enable row level security;
alter table public.message_receipts enable row level security;
drop policy if exists "members view pins" on public.message_pins;
create policy "members view pins" on public.message_pins for select to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members pin messages" on public.message_pins;
create policy "members pin messages" on public.message_pins for insert to authenticated with check (pinned_by=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "members unpin messages" on public.message_pins;
create policy "members unpin messages" on public.message_pins for delete to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members see receipts in their conversations" on public.message_receipts;
create policy "members see receipts in their conversations" on public.message_receipts for select to authenticated using (exists(select 1 from public.messages m where m.id=message_id and public.is_conversation_member(m.conversation_id)));
drop policy if exists "users update their own read receipts" on public.message_receipts;
create policy "users update their own read receipts" on public.message_receipts for insert to authenticated with check (user_id=auth.uid() and exists(select 1 from public.messages m where m.id=message_id and public.is_conversation_member(m.conversation_id)));
drop policy if exists "users update own receipt timestamps" on public.message_receipts;
create policy "users update own receipt timestamps" on public.message_receipts for update to authenticated using (user_id=auth.uid()) with check (user_id=auth.uid());
