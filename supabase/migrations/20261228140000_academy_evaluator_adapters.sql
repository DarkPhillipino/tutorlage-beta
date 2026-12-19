-- Tutorlage Academy, D20: evaluator adapters, SHADOW result storage, exception queue and audit (PM line 215 step 3). Not applied to any database by this commit.
--
-- WHAT IT IS. A contract that lets an automated evaluator (an AI, or a rule-based scorer) run BESIDE the human decision so that agreement data can accumulate.
--   input  (what a caller hands over): an attempt reference, a rubric version, an evidence REFERENCE (never the evidence itself)
--   output (what is stored): criteria (jsonb), confidence (0 to 1), evaluator version, status, flags
-- Both statements of the CEO stand: AI never DECIDES competence until validated, and no reviewer network is built. So:
--   * every adapter is in mode 'shadow' and the column cannot hold anything else (a check constraint). Nothing in code lifts it: lifting means a later
--     migration, written after the CEO records an approved policy.
--   * the stored output is NEVER read by any decision. This file adds no function that reads academy_evaluator_results except the three admin reads and the
--     recorder; the test scans every function body in the database to prove no decision function (completion, stage, tier, gate, attempt marking) mentions it.
--   * a TECHNICAL FAILURE is its own status ('technical_failure'), never a failed attempt: it is stored and queued, and touches no attempt.
--   * flags (low confidence, disagreement, safeguarding concern, ...) and technical failures open an EXCEPTION in a queue. A super admin can resolve, pause or
--     override one. An override needs a reason AND an evidence reference, writes an audit row, and is REFUSED for a safeguarding exception (not overridable).
--   * every change writes an append-only audit row (updates and deletes are refused by a trigger).
-- Tutors, students, parents and anonymous callers get nothing: there is no tutor-facing function and no direct table access.
-- WHAT IS ADDED: academy_evaluator_adapters, academy_evaluator_results, academy_evaluator_exceptions, academy_evaluator_audit; internal academy_record_evaluator_result
-- (no role has execute: a future server-side job calls it); admin calls admin_academy_register_adapter, admin_academy_set_adapter_status, admin_academy_evaluator_exceptions,
-- admin_academy_evaluator_summary, admin_academy_resolve_exception, admin_academy_pause_exception, admin_academy_override_exception.
-- Not touched: the course engine, completions, the teaching stage, the Tier 4 gate, prices, levels, commission, safeguarding tables.
-- UNDO: drop the functions named above, then the four tables (children first).

create table if not exists public.academy_evaluator_adapters (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[a-z][a-z0-9_]{2,39}$'),
  kind text not null check (kind in ('ai', 'automated_rule')),
  description text not null check (char_length(btrim(description)) >= 10),
  contract_version integer not null default 1 check (contract_version > 0),
  mode text not null default 'shadow' check (mode = 'shadow'),            -- nothing in code lifts shadow; see the header
  status text not null default 'registered' check (status in ('registered', 'paused', 'retired')),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.academy_evaluator_results (
  id uuid primary key default gen_random_uuid(),
  adapter_id uuid not null references public.academy_evaluator_adapters(id) on delete restrict,
  tutor_id uuid references public.tutor_profiles(id) on delete cascade,
  attempt_ref uuid not null,                                                -- what was evaluated (a course attempt now, a practical later): a reference only
  rubric_version text not null check (char_length(btrim(rubric_version)) between 1 and 40),
  evidence_ref text not null check (char_length(btrim(evidence_ref)) between 1 and 200),
  evaluator_version text not null check (char_length(btrim(evaluator_version)) between 1 and 60),
  status text not null check (status in ('ok', 'technical_failure')),
  criteria jsonb not null default '{}'::jsonb,
  confidence numeric(4, 3) check (confidence is null or confidence between 0 and 1),
  flags text[] not null default '{}' check (flags <@ array['low_confidence', 'disagrees_with_human', 'needs_second_look', 'safeguarding_concern', 'evidence_unreadable']),
  detail text check (detail is null or char_length(detail) <= 500),         -- for a technical failure: what broke, no personal data
  created_at timestamptz not null default now(),
  constraint academy_result_failure_has_no_criteria check (status = 'ok' or (criteria = '{}'::jsonb and confidence is null))
);
create index if not exists academy_evaluator_results_adapter on public.academy_evaluator_results (adapter_id, created_at desc);
create index if not exists academy_evaluator_results_attempt on public.academy_evaluator_results (attempt_ref);

create table if not exists public.academy_evaluator_exceptions (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references public.academy_evaluator_results(id) on delete cascade,
  kind text not null check (kind in ('technical_failure', 'flagged', 'safeguarding')),
  status text not null default 'open' check (status in ('open', 'paused', 'resolved', 'overridden')),
  opened_at timestamptz not null default now(),
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  note text,
  override_decision text check (override_decision is null or override_decision in ('proceed', 'hold')),
  override_reason text,
  override_evidence text,
  constraint academy_exception_override_complete check (status <> 'overridden' or (override_decision is not null
    and char_length(btrim(coalesce(override_reason, ''))) >= 10 and char_length(btrim(coalesce(override_evidence, ''))) >= 10)),
  constraint academy_exception_safeguarding_not_overridable check (kind <> 'safeguarding' or status <> 'overridden')
);
create unique index if not exists academy_exception_one_per_result on public.academy_evaluator_exceptions (result_id);
create index if not exists academy_exception_open on public.academy_evaluator_exceptions (status, opened_at);

create table if not exists public.academy_evaluator_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid references public.profiles(id) on delete set null,
  action text not null check (action in ('adapter_registered', 'adapter_status', 'result_recorded', 'exception_opened', 'exception_resolved', 'exception_paused', 'exception_overridden')),
  adapter_id uuid,
  result_id uuid,
  exception_id uuid,
  detail jsonb not null default '{}'::jsonb
);
create or replace function public.academy_evaluator_audit_append_only()
returns trigger language plpgsql as $$
begin
  raise exception 'the evaluator audit log is append-only' using errcode = '55000';
end;
$$;
drop trigger if exists academy_evaluator_audit_append_only on public.academy_evaluator_audit;
create trigger academy_evaluator_audit_append_only before update or delete on public.academy_evaluator_audit
  for each row execute function public.academy_evaluator_audit_append_only();

alter table public.academy_evaluator_adapters enable row level security;
alter table public.academy_evaluator_results enable row level security;
alter table public.academy_evaluator_exceptions enable row level security;
alter table public.academy_evaluator_audit enable row level security;
revoke all on public.academy_evaluator_adapters, public.academy_evaluator_results, public.academy_evaluator_exceptions, public.academy_evaluator_audit
  from public, anon, authenticated, service_role;

create or replace function public.academy_evaluator_log(p_action text, p_adapter uuid, p_result uuid, p_exception uuid, p_detail jsonb)
returns void language sql security definer set search_path = public as $$
  insert into public.academy_evaluator_audit (actor, action, adapter_id, result_id, exception_id, detail) values (auth.uid(), p_action, p_adapter, p_result, p_exception, coalesce(p_detail, '{}'::jsonb))
$$;
revoke all on function public.academy_evaluator_log(text, uuid, uuid, uuid, jsonb) from public, anon, authenticated, service_role;

-- INTERNAL: store one evaluator output. No role has execute. It never reads or changes an attempt, a completion, a stage or a level.
create or replace function public.academy_record_evaluator_result(p_adapter_code text, p_tutor uuid, p_attempt_ref uuid, p_rubric_version text, p_evidence_ref text,
  p_evaluator_version text, p_status text, p_criteria jsonb, p_confidence numeric, p_flags text[], p_detail text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_adapter public.academy_evaluator_adapters;
  v_id uuid;
  v_kind text;
  v_flags text[] := coalesce(p_flags, '{}');
begin
  select * into v_adapter from public.academy_evaluator_adapters a where a.code = p_adapter_code;
  if v_adapter.id is null or v_adapter.status <> 'registered' then
    raise exception 'adapter_not_available' using errcode = '55000';
  end if;
  insert into public.academy_evaluator_results (adapter_id, tutor_id, attempt_ref, rubric_version, evidence_ref, evaluator_version, status, criteria, confidence, flags, detail)
  values (v_adapter.id, p_tutor, p_attempt_ref, p_rubric_version, p_evidence_ref, p_evaluator_version, p_status,
          case when p_status = 'ok' then coalesce(p_criteria, '{}'::jsonb) else '{}'::jsonb end, case when p_status = 'ok' then p_confidence end, v_flags, p_detail)
  returning id into v_id;
  perform public.academy_evaluator_log('result_recorded', v_adapter.id, v_id, null, jsonb_build_object('status', p_status, 'flags', to_jsonb(v_flags)));
  v_kind := case when 'safeguarding_concern' = any (v_flags) then 'safeguarding' when p_status = 'technical_failure' then 'technical_failure'
                 when cardinality(v_flags) > 0 then 'flagged' end;
  if v_kind is not null then
    insert into public.academy_evaluator_exceptions (result_id, kind) values (v_id, v_kind);
    perform public.academy_evaluator_log('exception_opened', v_adapter.id, v_id, (select e.id from public.academy_evaluator_exceptions e where e.result_id = v_id), jsonb_build_object('kind', v_kind));
  end if;
  return v_id;
end;
$$;
revoke all on function public.academy_record_evaluator_result(text, uuid, uuid, text, text, text, text, jsonb, numeric, text[], text) from public, anon, authenticated, service_role;

-- admin: adapters (super admin) ---------------------------------------------------------------------------------------------------------------
create or replace function public.admin_academy_register_adapter(p_code text, p_kind text, p_description text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  insert into public.academy_evaluator_adapters (code, kind, description, created_by) values (p_code, p_kind, btrim(p_description), auth.uid()) returning id into v_id;
  perform public.academy_evaluator_log('adapter_registered', v_id, null, null, jsonb_build_object('code', p_code, 'kind', p_kind, 'mode', 'shadow'));
  return v_id;
exception when check_violation or unique_violation then
  raise exception 'invalid_field: a unique short code, a kind (ai or automated_rule) and a description of at least ten characters' using errcode = '22023';
end;
$$;
revoke all on function public.admin_academy_register_adapter(text, text, text) from public, anon;
grant execute on function public.admin_academy_register_adapter(text, text, text) to authenticated;

-- pause or retire (never "enable for decisions": there is no such status)
create or replace function public.admin_academy_set_adapter_status(p_code text, p_status text, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if p_status not in ('registered', 'paused', 'retired') or char_length(btrim(coalesce(p_reason, ''))) < 10 then
    raise exception 'invalid_field: a status (registered, paused or retired) and a reason' using errcode = '22023';
  end if;
  update public.academy_evaluator_adapters set status = p_status where code = p_code returning id into v_id;
  if v_id is null then
    raise exception 'unknown adapter' using errcode = '22023';
  end if;
  perform public.academy_evaluator_log('adapter_status', v_id, null, null, jsonb_build_object('status', p_status, 'reason', btrim(p_reason)));
end;
$$;
revoke all on function public.admin_academy_set_adapter_status(text, text, text) from public, anon;
grant execute on function public.admin_academy_set_adapter_status(text, text, text) to authenticated;

-- admin: the exception queue and a summary (read) ---------------------------------------------------------------------------------------------
create or replace function public.admin_academy_evaluator_exceptions(p_status text default 'open')
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'status', e.status, 'opened_at', e.opened_at, 'adapter', a.code, 'result_status', r.status,
           'flags', to_jsonb(r.flags), 'confidence', r.confidence, 'rubric_version', r.rubric_version, 'evaluator_version', r.evaluator_version, 'detail', r.detail,
           'note', e.note, 'overridable', e.kind <> 'safeguarding') order by e.opened_at)
         from public.academy_evaluator_exceptions e join public.academy_evaluator_results r on r.id = e.result_id join public.academy_evaluator_adapters a on a.id = r.adapter_id
         where p_status is null or e.status = p_status), '[]'::jsonb);
end;
$$;
revoke all on function public.admin_academy_evaluator_exceptions(text) from public, anon;
grant execute on function public.admin_academy_evaluator_exceptions(text) to authenticated;

-- counts only (agreement against the human decision is added when 1C stores that decision)
create or replace function public.admin_academy_evaluator_summary()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not public.admin_role_in(array['super_admin', 'verification_officer']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'mode', 'shadow: stored, never used for a decision',
    'adapters', (select count(*) from public.academy_evaluator_adapters),
    'results', (select count(*) from public.academy_evaluator_results),
    'technical_failures', (select count(*) from public.academy_evaluator_results r where r.status = 'technical_failure'),
    'open_exceptions', (select count(*) from public.academy_evaluator_exceptions e where e.status in ('open', 'paused')));
end;
$$;
revoke all on function public.admin_academy_evaluator_summary() from public, anon;
grant execute on function public.admin_academy_evaluator_summary() to authenticated;

-- admin: deciding an exception (super admin) ---------------------------------------------------------------------------------------------------
create or replace function public.admin_academy_resolve_exception(p_id uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_ex public.academy_evaluator_exceptions;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'invalid_field: say what was checked and decided' using errcode = '22023';
  end if;
  update public.academy_evaluator_exceptions set status = 'resolved', decided_by = auth.uid(), decided_at = now(), note = btrim(p_note)
   where id = p_id and status in ('open', 'paused') returning * into v_ex;
  if v_ex.id is null then
    raise exception 'no open exception' using errcode = '22023';
  end if;
  perform public.academy_evaluator_log('exception_resolved', null, v_ex.result_id, v_ex.id, jsonb_build_object('kind', v_ex.kind));
end;
$$;
revoke all on function public.admin_academy_resolve_exception(uuid, text) from public, anon;
grant execute on function public.admin_academy_resolve_exception(uuid, text) to authenticated;

create or replace function public.admin_academy_pause_exception(p_id uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_ex public.academy_evaluator_exceptions;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if char_length(btrim(coalesce(p_note, ''))) < 10 then
    raise exception 'invalid_field: say why it is paused' using errcode = '22023';
  end if;
  update public.academy_evaluator_exceptions set status = 'paused', decided_by = auth.uid(), decided_at = now(), note = btrim(p_note)
   where id = p_id and status = 'open' returning * into v_ex;
  if v_ex.id is null then
    raise exception 'no open exception' using errcode = '22023';
  end if;
  perform public.academy_evaluator_log('exception_paused', null, v_ex.result_id, v_ex.id, jsonb_build_object('kind', v_ex.kind));
end;
$$;
revoke all on function public.admin_academy_pause_exception(uuid, text) from public, anon;
grant execute on function public.admin_academy_pause_exception(uuid, text) to authenticated;

-- an override records a HUMAN decision to proceed or hold despite the exception. It needs a reason and an evidence reference, writes an audit row, and is refused
-- for a safeguarding exception. It changes nothing else: no attempt, completion, stage or level.
create or replace function public.admin_academy_override_exception(p_id uuid, p_decision text, p_reason text, p_evidence text)
returns void language plpgsql security definer set search_path = public as $$
declare v_ex public.academy_evaluator_exceptions;
begin
  if not public.admin_role_in(array['super_admin']) then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  select * into v_ex from public.academy_evaluator_exceptions e where e.id = p_id for update;
  if v_ex.id is null or v_ex.status not in ('open', 'paused') then
    raise exception 'no open exception' using errcode = '22023';
  end if;
  if v_ex.kind = 'safeguarding' then
    raise exception 'not_overridable: a safeguarding exception can be resolved by review, never overridden' using errcode = '55000';
  end if;
  if p_decision not in ('proceed', 'hold') or char_length(btrim(coalesce(p_reason, ''))) < 10 or char_length(btrim(coalesce(p_evidence, ''))) < 10 then
    raise exception 'invalid_field: a decision (proceed or hold), a reason and an evidence reference are all needed' using errcode = '22023';
  end if;
  update public.academy_evaluator_exceptions set status = 'overridden', decided_by = auth.uid(), decided_at = now(), override_decision = p_decision,
         override_reason = btrim(p_reason), override_evidence = btrim(p_evidence) where id = p_id;
  perform public.academy_evaluator_log('exception_overridden', null, v_ex.result_id, v_ex.id, jsonb_build_object('kind', v_ex.kind, 'decision', p_decision));
end;
$$;
revoke all on function public.admin_academy_override_exception(uuid, text, text, text) from public, anon;
grant execute on function public.admin_academy_override_exception(uuid, text, text, text) to authenticated;
