-- Urji messaging foundation: conversations, contextual messages, attachments, and call signaling.
-- Run only after creating Supabase Auth users for the app's profiles.
create extension if not exists pgcrypto;

create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  kind text not null default 'direct' check (kind in ('direct','support','group')),
  title text,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'student' check (role in ('student','parent','counselor','finance','admin','super_admin')),
  joined_at timestamptz not null default now(),
  last_read_at timestamptz,
  primary key (conversation_id,user_id)
);

create or replace function public.is_conversation_member(target uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.conversation_members cm where cm.conversation_id=target and cm.user_id=auth.uid()); $$;

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete restrict,
  body text,
  message_type text not null default 'text' check (message_type in ('text','voice','file','system')),
  context_type text check (context_type in ('document','task','application','scholarship','invoice')),
  context_id uuid,
  context_label text,
  reply_to uuid references public.messages(id) on delete set null,
  created_at timestamptz not null default now(),
  edited_at timestamptz,
  deleted_at timestamptz,
  constraint message_has_content check (body is not null or message_type in ('voice','file','system'))
);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id,created_at desc);

create table if not exists public.message_attachments (
  id uuid primary key default gen_random_uuid(),
  message_id uuid not null references public.messages(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  uploaded_by uuid not null references auth.users(id) on delete restrict,
  storage_path text not null,
  file_name text not null,
  mime_type text not null,
  size_bytes bigint not null check (size_bytes >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.call_sessions (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  started_by uuid not null references auth.users(id) on delete restrict,
  call_type text not null check (call_type in ('audio','video')),
  status text not null default 'ringing' check (status in ('ringing','accepted','declined','ended','missed')),
  started_at timestamptz not null default now(),
  ended_at timestamptz
);

-- SDP offer/answer and ICE candidates are short-lived, private signaling records.
-- Never store raw audio/video recordings here; use encrypted Storage paths for message attachments.
create table if not exists public.call_signals (
  id bigint generated always as identity primary key,
  call_id uuid not null references public.call_sessions(id) on delete cascade,
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  recipient_id uuid references auth.users(id) on delete cascade,
  signal_type text not null check (signal_type in ('offer','answer','ice','hangup','accept','decline')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists call_signals_call_created_idx on public.call_signals(call_id,created_at);

alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.message_attachments enable row level security;
alter table public.call_sessions enable row level security;
alter table public.call_signals enable row level security;

drop policy if exists "conversation members read their conversations" on public.conversations;
create policy "conversation members read their conversations" on public.conversations for select to authenticated using (public.is_conversation_member(id));
drop policy if exists "members read conversation membership" on public.conversation_members;
create policy "members read conversation membership" on public.conversation_members for select to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members read messages" on public.messages;
create policy "members read messages" on public.messages for select to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members send own messages" on public.messages;
create policy "members send own messages" on public.messages for insert to authenticated with check (sender_id=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "sender edits own message" on public.messages;
create policy "sender edits own message" on public.messages for update to authenticated using (sender_id=auth.uid() and public.is_conversation_member(conversation_id)) with check (sender_id=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "conversation members read attachment metadata" on public.message_attachments;
create policy "conversation members read attachment metadata" on public.message_attachments for select to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members add own attachment metadata" on public.message_attachments;
create policy "members add own attachment metadata" on public.message_attachments for insert to authenticated with check (uploaded_by=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "members read call sessions" on public.call_sessions;
create policy "members read call sessions" on public.call_sessions for select to authenticated using (public.is_conversation_member(conversation_id));
drop policy if exists "members start calls" on public.call_sessions;
create policy "members start calls" on public.call_sessions for insert to authenticated with check (started_by=auth.uid() and public.is_conversation_member(conversation_id));
drop policy if exists "participants update call status" on public.call_sessions;
create policy "participants update call status" on public.call_sessions for update to authenticated using (public.is_conversation_member(conversation_id)) with check (public.is_conversation_member(conversation_id));
drop policy if exists "members read call signals" on public.call_signals;
create policy "members read call signals" on public.call_signals for select to authenticated using (public.is_conversation_member(conversation_id) and (recipient_id is null or recipient_id=auth.uid()));
drop policy if exists "members send own call signals" on public.call_signals;
create policy "members send own call signals" on public.call_signals for insert to authenticated with check (sender_id=auth.uid() and public.is_conversation_member(conversation_id));

-- Private Storage bucket for message audio/files. Store paths as conversation_id/user_id/random_filename.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('urji-message-attachments','urji-message-attachments',false,26214400,array['audio/webm','audio/ogg','audio/mp4','audio/mpeg','video/mp4','image/jpeg','image/png','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document'])
on conflict (id) do nothing;
drop policy if exists "conversation members read private message files" on storage.objects;
create policy "conversation members read private message files" on storage.objects for select to authenticated using (bucket_id='urji-message-attachments' and exists(select 1 from public.conversation_members cm where cm.conversation_id::text=split_part(name,'/',1) and cm.user_id=auth.uid()));
drop policy if exists "members upload own message files" on storage.objects;
create policy "members upload own message files" on storage.objects for insert to authenticated with check (bucket_id='urji-message-attachments' and split_part(name,'/',2)=auth.uid()::text and exists(select 1 from public.conversation_members cm where cm.conversation_id::text=split_part(name,'/',1) and cm.user_id=auth.uid()));
drop policy if exists "owners delete their message files" on storage.objects;
create policy "owners delete their message files" on storage.objects for delete to authenticated using (bucket_id='urji-message-attachments' and split_part(name,'/',2)=auth.uid()::text and exists(select 1 from public.conversation_members cm where cm.conversation_id::text=split_part(name,'/',1) and cm.user_id=auth.uid()));

-- Add messaging tables to Realtime publication if this project has the standard publication.
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='messages') then alter publication supabase_realtime add table public.messages; end if;
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='call_signals') then alter publication supabase_realtime add table public.call_signals; end if;
  end if;
end $$;
