-- Detailed student intake, counselor ownership, guardian consent, and public opportunity catalog.
create or replace function public.is_urji_admin()
returns boolean language sql stable
as $$ select coalesce(auth.jwt()->'app_metadata'->>'role','') in ('admin','super_admin'); $$;

create table if not exists public.student_application_profiles (
  student_id uuid primary key references auth.users(id) on delete cascade,
  legal_name text not null,
  date_of_birth date,
  nationality text not null,
  phone text not null,
  city text,
  passport_expiry date,
  last_institution text,
  highest_qualification text,
  major text,
  gpa numeric,
  gpa_scale text,
  graduation_year integer,
  language_proof text,
  language_score text,
  csca_status text,
  target_degree text not null check (target_degree in ('bachelors','masters')),
  target_field text not null,
  intake_year integer not null,
  teaching_language text,
  preferred_city text,
  funding_need text,
  study_goals text,
  guardian_involved boolean not null default false,
  guardian_name text,
  guardian_relationship text,
  guardian_email text,
  guardian_phone text,
  guardian_consent_at timestamptz,
  updated_at timestamptz not null default now(),
  constraint guardian_consent_required check (not guardian_involved or guardian_consent_at is not null)
);

create table if not exists public.student_counselor_assignments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  counselor_id uuid not null references auth.users(id) on delete restrict,
  assigned_by uuid not null references auth.users(id) on delete restrict,
  assigned_at timestamptz not null default now(),
  ended_at timestamptz,
  is_current boolean not null default true
);
create unique index if not exists one_current_counselor_per_student on public.student_counselor_assignments(student_id) where is_current;
create index if not exists current_counselor_students on public.student_counselor_assignments(counselor_id,student_id) where is_current;

create table if not exists public.guardian_links (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references auth.users(id) on delete cascade,
  guardian_user_id uuid references auth.users(id) on delete cascade,
  guardian_email text not null,
  relationship text,
  invited_at timestamptz not null default now(),
  accepted_at timestamptz,
  consent_at timestamptz not null,
  can_view_progress boolean not null default true,
  can_view_payments boolean not null default true,
  can_edit_documents boolean not null default false,
  unique(student_id,guardian_email)
);

create table if not exists public.scholarship_opportunities (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  country text not null default 'China',
  region text,
  degree_levels text[] not null default '{}',
  route_type text not null,
  funding_coverage text,
  deadline date,
  official_source_url text not null,
  verified_as_of date not null,
  publication_status text not null default 'draft' check (publication_status in ('draft','needs_review','published','archived')),
  eligibility_summary text,
  created_by uuid not null references auth.users(id) on delete restrict,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint published_route_requires_source check (publication_status <> 'published' or (official_source_url like 'https://%' and verified_as_of is not null))
);
create index if not exists public_opportunities_by_country on public.scholarship_opportunities(country,publication_status,deadline);

alter table public.student_application_profiles enable row level security;
alter table public.student_counselor_assignments enable row level security;
alter table public.guardian_links enable row level security;
alter table public.scholarship_opportunities enable row level security;

drop policy if exists "student and assigned team read application profile" on public.student_application_profiles;
create policy "student and assigned team read application profile" on public.student_application_profiles for select to authenticated using (student_id=auth.uid() or public.is_urji_admin() or exists(select 1 from public.student_counselor_assignments a where a.student_id=student_application_profiles.student_id and a.counselor_id=auth.uid() and a.is_current));
drop policy if exists "student edits own application profile" on public.student_application_profiles;
create policy "student edits own application profile" on public.student_application_profiles for insert to authenticated with check (student_id=auth.uid());
drop policy if exists "student updates own application profile" on public.student_application_profiles;
create policy "student updates own application profile" on public.student_application_profiles for update to authenticated using (student_id=auth.uid()) with check (student_id=auth.uid());
drop policy if exists "admins assign counselors" on public.student_counselor_assignments;
create policy "admins assign counselors" on public.student_counselor_assignments for all to authenticated using (public.is_urji_admin()) with check (public.is_urji_admin() and assigned_by=auth.uid());
drop policy if exists "counselors view their assignments" on public.student_counselor_assignments;
create policy "counselors view their assignments" on public.student_counselor_assignments for select to authenticated using (counselor_id=auth.uid() or student_id=auth.uid());
drop policy if exists "student and linked guardian view permitted link" on public.guardian_links;
create policy "student and linked guardian view permitted link" on public.guardian_links for select to authenticated using (student_id=auth.uid() or guardian_user_id=auth.uid() or public.is_urji_admin() or exists(select 1 from public.student_counselor_assignments a where a.student_id=guardian_links.student_id and a.counselor_id=auth.uid() and a.is_current));
drop policy if exists "student creates guardian invitation with consent" on public.guardian_links;
create policy "student creates guardian invitation with consent" on public.guardian_links for insert to authenticated with check (student_id=auth.uid() and consent_at is not null and can_edit_documents=false);
drop policy if exists "public can view published opportunities" on public.scholarship_opportunities;
create policy "public can view published opportunities" on public.scholarship_opportunities for select to anon,authenticated using (publication_status='published');
drop policy if exists "admins manage scholarship opportunities" on public.scholarship_opportunities;
create policy "admins manage scholarship opportunities" on public.scholarship_opportunities for all to authenticated using (public.is_urji_admin()) with check (public.is_urji_admin() and (created_by=auth.uid() or updated_by=auth.uid()));
