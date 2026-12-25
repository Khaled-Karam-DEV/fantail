-- Fantail. Nobody writes to a table directly: every change goes through one of
-- the functions below, and reading is limited to a person's own rows.
-- A refusal is an answer ({"refused": "..."}) and not an error, so that what
-- must be remembered about it, such as a wrong code, is not rolled back.

create schema app;
revoke all on schema app from public;
grant usage on schema app to authenticated;

-- The same limits as lib/motion/exercises.dart. A test compares the two.
create table public.exercise_rules (
  exercise   text primary key,
  goal_from  int not null,
  goal_to    int not null,
  tolerance  int not null
);
insert into public.exercise_rules values
  ('arm', 45, 170, 5), ('leg', 20, 50, 3), ('knee', 45, 90, 5);

create table public.physios (
  id      uuid primary key references auth.users on delete restrict,
  name    text not null check (name = btrim(name) and char_length(name) between 1 and 60),
  clinic  text not null check (clinic = btrim(clinic) and char_length(clinic) between 1 and 60),
  zone    text not null
);

create table public.patients (
  id          uuid primary key,
  physio      uuid not null references public.physios,
  name        text not null check (name = btrim(name) and char_length(name) between 1 and 60),
  user_id     uuid unique references auth.users on delete set null,
  connected   boolean generated always as (user_id is not null) stored,
  created_at  timestamptz not null default now()
);
create index on public.patients (physio);

create table public.codes (
  patient  uuid primary key references public.patients,
  hash     bytea not null unique,
  until    timestamptz not null
);

create table public.wrong_tries (
  user_id  uuid not null references auth.users on delete cascade,
  at       timestamptz not null default now()
);
create index on public.wrong_tries (user_id, at);

create table public.plans (
  id        uuid primary key,
  patient   uuid not null references public.patients,
  version   int not null check (version > 0),
  weekdays  int[] not null,
  note      text not null check (char_length(note) <= 200),
  sent_at   timestamptz not null default now(),
  day       date not null,
  unique (patient, version),
  unique (id, patient),
  -- 1 is Monday. Sorted, and each day once.
  check (cardinality(weekdays) between 1 and 7
    and array_position(weekdays, null) is null
    and weekdays <@ array[1, 2, 3, 4, 5, 6, 7])
);

create table public.plan_items (
  plan         uuid not null references public.plans,
  position     int not null check (position between 1 and 6),
  exercise     text not null references public.exercise_rules,
  side         text not null check (side in ('left', 'right')),
  repetitions  int not null check (repetitions between 1 and 30),
  goal         int not null,
  primary key (plan, position)
);

create table public.sessions (
  id           uuid primary key,
  patient      uuid not null references public.patients,
  plan         uuid not null,
  started_at   timestamptz not null,
  finished_at  timestamptz not null,
  received_at  timestamptz not null default now(),
  day          date not null,
  ending       text not null check (ending in ('done', 'left', 'hurt')),
  print        bytea not null,
  -- A phone's clock may be wrong by years, but every app must be able to read it.
  check (started_at >= '1970-01-01 00:00Z' and finished_at < '2200-01-01 00:00Z'
    and finished_at >= started_at),
  foreign key (plan, patient) references public.plans (id, patient)
);
create index on public.sessions (patient, day);

-- A copy of the plan as it was, with what was really done.
create table public.session_items (
  session      uuid not null references public.sessions,
  position     int not null,
  exercise     text not null,
  side         text not null,
  repetitions  int not null,
  goal         int not null,
  moves        jsonb not null,
  counted      int not null,
  best         int not null,
  primary key (session, position)
);

create table public.hurts (
  session   uuid primary key,
  position  int not null,
  foreign key (session, position) references public.session_items (session, position),
  -- Which movement of that exercise, from 1. 0 is before the first one.
  move      int not null check (move >= 0),
  -- How far that movement went.
  degrees   int not null check (degrees between 0 and 180),
  place     text check (place in ('neck', 'shoulder', 'elbow', 'wrist', 'back', 'hip', 'knee', 'ankle')),
  seen_at   timestamptz
);

-- What is finished stays as it was, for everybody, also for an administrator.
-- Only forget_patient lets a whole patient go.
create function app.stays() returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' and current_setting('fantail.forget', true) = 'yes' then
    return old;
  end if;
  -- The place of a pain, and that it was seen, are added once.
  if tg_op = 'UPDATE' and tg_table_name = 'hurts' then
    if (new.session, new.position, new.move, new.degrees)
         = (old.session, old.position, old.move, old.degrees)
       and (old.place is null or new.place is not distinct from old.place)
       and (old.seen_at is null or new.seen_at is not distinct from old.seen_at) then
      return new;
    end if;
  end if;
  raise exception '% are never changed', tg_table_name;
end $$;

do $$
declare t text;
begin
  foreach t in array array['plans', 'plan_items', 'sessions', 'session_items', 'hurts'] loop
    execute format('create trigger stays before update or delete on public.%I
      for each row execute function app.stays()', t);
    execute format('create trigger stays_whole before truncate on public.%I
      for each statement execute function app.stays()', t);
  end loop;
end $$;

-- Who reads what -----------------------------------------------------------

create function app.readable() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select id from public.patients where physio = (select auth.uid()) or user_id = (select auth.uid())
$$;

create function app.my_physio() returns uuid
language sql stable security definer set search_path = '' as $$
  select physio from public.patients where user_id = (select auth.uid())
$$;

alter table public.exercise_rules enable row level security;
alter table public.physios        enable row level security;
alter table public.patients       enable row level security;
alter table public.codes          enable row level security;
alter table public.wrong_tries    enable row level security;
alter table public.plans          enable row level security;
alter table public.plan_items     enable row level security;
alter table public.sessions       enable row level security;
alter table public.session_items  enable row level security;
alter table public.hurts          enable row level security;

create policy rules_all on public.exercise_rules for select to authenticated using (true);
create policy own on public.physios for select to authenticated
  using (id = (select auth.uid()) or id = (select app.my_physio()));
create policy own on public.patients for select to authenticated
  using (id in (select app.readable()));
create policy own on public.plans for select to authenticated
  using (patient in (select app.readable()));
create policy own on public.plan_items for select to authenticated
  using (plan in (select p.id from public.plans p));
create policy own on public.sessions for select to authenticated
  using (patient in (select app.readable()));
create policy own on public.session_items for select to authenticated
  using (session in (select s.id from public.sessions s));
create policy own on public.hurts for select to authenticated
  using (session in (select s.id from public.sessions s));
-- codes and wrong_tries have no policy: nobody reads them.

-- Reading. These run with the reader's own rights ----------------------------

create function public.who() returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(
    (select jsonb_build_object('role', 'physio', 'name', name, 'clinic', clinic)
       from public.physios where id = (select auth.uid())),
    (select jsonb_build_object('role', 'patient', 'id', p.id, 'name', p.name,
            'physio', f.name, 'clinic', f.clinic)
       from public.patients p join public.physios f on f.id = p.physio limit 1),
    jsonb_build_object('role', 'nobody'))
$$;

-- One patient with every plan and the sessions since [p_since].
create function public.patient_file(p_patient uuid, p_since date) returns jsonb
language sql stable set search_path = '' as $$
  select jsonb_build_object(
    'id', p.id, 'name', p.name, 'connected', p.connected,
    'today', (now() at time zone f.zone)::date,
    'plans', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id, 'version', l.version, 'weekdays', l.weekdays, 'note', l.note, 'day', l.day,
        'items', (select jsonb_agg(jsonb_build_object('exercise', i.exercise, 'side', i.side,
            'repetitions', i.repetitions, 'goal', i.goal) order by i.position)
          from public.plan_items i where i.plan = l.id)) order by l.version), '[]')
      from public.plans l where l.patient = p.id),
    'sessions', (select coalesce(jsonb_agg(jsonb_build_object(
        'id', s.id, 'plan', s.plan, 'day', s.day, 'ending', s.ending,
        'started', s.started_at, 'finished', s.finished_at,
        'items', (select jsonb_agg(jsonb_build_object('exercise', i.exercise, 'side', i.side,
            'repetitions', i.repetitions, 'goal', i.goal, 'moves', i.moves,
            'counted', i.counted, 'best', i.best) order by i.position)
          from public.session_items i where i.session = s.id),
        'hurt', (select jsonb_build_object('position', h.position, 'move', h.move, 'degrees', h.degrees,
            'place', h.place, 'seen', h.seen_at is not null)
          from public.hurts h where h.session = s.id))
        order by s.finished_at desc, s.id), '[]')
      from public.sessions s where s.patient = p.id and s.day >= p_since))
  from public.patients p join public.physios f on f.id = p.physio
  where p.id = p_patient
$$;

create function public.patient_files(p_since date) returns jsonb
language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(public.patient_file(p.id, p_since) order by lower(p.name), p.id), '[]')
  from public.patients p where p.physio = (select auth.uid())
$$;

-- Changing -------------------------------------------------------------------

create function app.no(why text) returns jsonb language sql immutable set search_path = '' as
$$ select jsonb_build_object('refused', why) $$;

create function app.has(p_patient uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select from public.patients where id = p_patient and physio = (select auth.uid()))
$$;

create function public.open_clinic(p_name text, p_clinic text, p_zone text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null or coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false) then
    return app.no('not_yours');
  end if;
  if exists (select from public.patients where user_id = me) then
    return app.no('is_patient');
  end if;
  if char_length(btrim(coalesce(p_name, ''))) not between 1 and 60
     or char_length(btrim(coalesce(p_clinic, ''))) not between 1 and 60
     or not exists (select from pg_catalog.pg_timezone_names where name = p_zone) then
    return app.no('bad');
  end if;
  insert into public.physios values (me, btrim(p_name), btrim(p_clinic), p_zone)
    on conflict (id) do nothing;
  return '{}';
end $$;

create function public.add_patient(p_id uuid, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  -- One at a time for each physio, so that the limit holds.
  perform from public.physios where id = me for update;
  if not found then return app.no('not_yours'); end if;
  if p_id is null or char_length(btrim(coalesce(p_name, ''))) not between 1 and 60 then
    return app.no('bad');
  end if;
  -- The answer got lost, and the name was corrected before the second try.
  update public.patients set name = btrim(p_name) where id = p_id and physio = me;
  if found then return '{}'; end if;
  if (select count(*) from public.patients where physio = me) >= 200 then
    return app.no('full');
  end if;
  insert into public.patients (id, physio, name) values (p_id, me, btrim(p_name))
    on conflict (id) do nothing;
  return case when found then '{}' else app.no('not_yours') end;
end $$;

-- Ten letters and digits, without the ones that look alike. 50 random bits.
create function public.new_code(p_patient uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  letters constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  dice bytea := sha256(convert_to(gen_random_uuid()::text || gen_random_uuid()::text, 'utf8'));
  code text := '';
  ends timestamptz := now() + interval '7 days';
begin
  -- The patient first, here and everywhere: two orders would wait for each other.
  perform from public.patients where id = p_patient and physio = auth.uid() for update;
  if not found then return app.no('not_yours'); end if;
  for i in 0..9 loop
    code := code || substr(letters, (get_byte(dice, i) & 31) + 1, 1);
  end loop;
  insert into public.codes values (p_patient, sha256(convert_to(code, 'utf8')), ends)
    on conflict (patient) do update set hash = excluded.hash, until = excluded.until;
  return jsonb_build_object('code', code, 'until', ends);
end $$;

create function public.use_code(p_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  clean text := translate(upper(regexp_replace(coalesce(p_code, ''), '[\s-]', '', 'g')), 'OIL', '011');
  hashed bytea := sha256(convert_to(clean, 'utf8'));
  found_code public.codes;
begin
  if me is null then return app.no('not_yours'); end if;
  if exists (select from public.physios where id = me) then return app.no('is_physio'); end if;
  -- One try at a time for each person, so that the limit holds.
  perform pg_advisory_xact_lock(hashtextextended('code ' || me::text, 0));
  if (select count(*) from public.wrong_tries
       where user_id = me and at > now() - interval '15 minutes') >= 5 then
    return app.no('wait');
  end if;
  perform from public.patients
   where id = (select patient from public.codes where hash = hashed) for update;
  -- Only now: it may have been used or replaced while we waited.
  select * into found_code from public.codes where hash = hashed;
  if not found then
    insert into public.wrong_tries (user_id) values (me);
    return app.no('wrong');
  end if;
  if found_code.until < now() then return app.no('expired'); end if;
  if exists (select from public.patients where user_id = me and id <> found_code.patient) then
    return app.no('is_patient');
  end if;
  update public.patients set user_id = me where id = found_code.patient;
  delete from public.codes where patient = found_code.patient;
  delete from public.wrong_tries where user_id = me;
  return '{}';
end $$;

-- [p_base] is the version the form was opened with, 0 for the first plan.
create function public.send_plan(p_id uuid, p_patient uuid, p_base int,
  p_weekdays int[], p_note text, p_items jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  last int;
  days int[];
begin
  perform from public.patients where id = p_patient and physio = auth.uid() for update;
  if not found then return app.no('not_yours'); end if;
  select array_agg(distinct d order by d) into days from unnest(p_weekdays) d;
  if exists (select from public.plans where id = p_id and patient = p_patient) then
    -- Twice the same is fine. The same id with something else in it is not.
    return case when exists (
      select from public.plans l where l.id = p_id and l.weekdays = days
         and l.note = btrim(coalesce(p_note, ''))
         and p_items = (select jsonb_agg(jsonb_build_object('exercise', i.exercise, 'side', i.side,
               'repetitions', i.repetitions, 'goal', i.goal) order by i.position)
             from public.plan_items i where i.plan = l.id))
      then '{}' else app.no('different') end;
  end if;
  select coalesce(max(version), 0) into last from public.plans where patient = p_patient;
  if last <> coalesce(p_base, -1) then return app.no('changed'); end if;
  if jsonb_typeof(p_items) is distinct from 'array'
     or jsonb_array_length(p_items) not between 1 and 6 then
    return app.no('bad');
  end if;
  begin
    insert into public.plans (id, patient, version, weekdays, note, day)
      select p_id, p_patient, last + 1, days, btrim(coalesce(p_note, '')),
             (now() at time zone f.zone)::date
        from public.patients p join public.physios f on f.id = p.physio where p.id = p_patient;
    insert into public.plan_items
      select p_id, n, i ->> 'exercise', i ->> 'side',
             (i ->> 'repetitions')::int, (i ->> 'goal')::int
        from jsonb_array_elements(p_items) with ordinality as x (i, n);
    if exists (select from public.plan_items i join public.exercise_rules r using (exercise)
                where i.plan = p_id and i.goal not between r.goal_from and r.goal_to) then
      raise check_violation;
    end if;
  exception when integrity_constraint_violation or data_exception then
    return app.no('bad');
  end;
  return '{}';
end $$;

-- Writes down one pain. A movement that was going on is not in the list yet.
create function app.put_hurt(p_session uuid, h jsonb) returns void
language plpgsql set search_path = '' as $$
begin
  if exists (select from unnest(array['position', 'move', 'degrees']) k
              where jsonb_typeof(h -> k) is distinct from 'number') then
    raise check_violation;
  end if;
  insert into public.hurts (session, position, move, degrees)
    select p_session, i.position, (h ->> 'move')::int, (h ->> 'degrees')::int
      from public.session_items i
     where i.session = p_session and i.position = (h ->> 'position')::int
       and (h ->> 'move')::int <= jsonb_array_length(i.moves) + 1;
  if not found then raise check_violation; end if;
end $$;

-- Takes one finished session. The id comes from the phone, so sending it
-- twice, also at the same moment, keeps it once.
create function public.finish_session(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  who public.patients;
  the_plan public.plans;
  print bytea := sha256(convert_to(p::text, 'utf8'));
  old_print bytea;
  v_id uuid;
  v_start timestamptz;
  v_end timestamptz;
  v_day date;
  v_hurt boolean := coalesce(jsonb_typeof(p -> 'hurt') = 'object', false);
  v_short int;  -- exercises that did not reach their number
  v_over int;   -- exercises with more than their number
  v_moves int;
begin
  -- One at a time for each patient, so that the limit holds, and not while a
  -- code is moving them to another phone.
  select * into who from public.patients where user_id = auth.uid() for update;
  if not found then return app.no('not_yours'); end if;
  begin
    v_id := (p ->> 'id')::uuid;
    v_start := (p ->> 'started')::timestamptz;
    v_end := (p ->> 'finished')::timestamptz;
    select * into the_plan from public.plans
     where id = (p ->> 'plan')::uuid and patient = who.id;
    if not found then return app.no('not_yours'); end if;

    -- The phone's clock may be wrong: not before the plan, not after now.
    select (greatest(least(v_end, now()), the_plan.sent_at) at time zone f.zone)::date
      into v_day from public.physios f where f.id = who.physio;

    if jsonb_typeof(p -> 'items') is distinct from 'array'
       or exists (select from jsonb_array_elements(p -> 'items') i
                   where jsonb_typeof(i) <> 'array' or jsonb_array_length(i) > 300)
       or jsonb_array_length(p -> 'items')
          <> (select count(*) from public.plan_items where plan = the_plan.id) then
      return app.no('bad');
    end if;
    -- A movement is [degrees, milliseconds, what it was]. A full one reached
    -- the goal, and was away from rest for 0.85 seconds.
    if exists (
      select from public.plan_items i
        join public.exercise_rules r using (exercise)
        cross join lateral jsonb_array_elements(p -> 'items' -> (i.position - 1)) m
       where i.plan = the_plan.id and not coalesce(
         jsonb_typeof(m) = 'array' and jsonb_array_length(m) = 3
         and jsonb_typeof(m -> 0) = 'number' and jsonb_typeof(m -> 1) = 'number'
         and (m ->> 0)::int between 0 and 180 and (m ->> 1)::int between 0 and 3600000
         and case m ->> 2
           when 'full' then (m ->> 0)::int >= i.goal - r.tolerance and (m ->> 1)::int >= 850
           else m ->> 2 in ('short', 'fast', 'leaning') end, false)) then
      return app.no('bad');
    end if;

    select count(*) filter (where c.counted < i.repetitions),
           count(*) filter (where c.counted > i.repetitions), sum(c.moves)
      into v_short, v_over, v_moves
      from public.plan_items i
      cross join lateral (
        select count(*) filter (where m ->> 2 = 'full') as counted, count(*) as moves
          from jsonb_array_elements(p -> 'items' -> (i.position - 1)) m) c
     where i.plan = the_plan.id;
    if v_over > 0 or (v_moves = 0 and not v_hurt) then return app.no('bad'); end if;

    -- The print holds the plan, and a plan belongs to one patient.
    select s.print into old_print from public.sessions s where s.id = v_id;
    if found then
      return case when old_print = print then '{"kept": "already"}' else app.no('different') end;
    end if;
    -- Nobody does this many. The rest keeps, and is taken later. Pain goes first.
    if (select count(*) from public.sessions
         where patient = who.id and received_at > now() - interval '24 hours')
       >= (case when v_hurt then 60 else 30 end) then
      return app.no('later');
    end if;

    insert into public.sessions (id, patient, plan, started_at, finished_at, day, ending, print)
      values (v_id, who.id, the_plan.id, v_start, v_end, v_day,
              case when v_hurt then 'hurt' when v_short = 0 then 'done' else 'left' end, print)
      on conflict (id) do nothing;
    -- Somebody else took the same id in this moment.
    if not found then return app.no('different'); end if;

    insert into public.session_items
      select v_id, i.position, i.exercise, i.side, i.repetitions, i.goal,
             p -> 'items' -> (i.position - 1), c.counted, c.best
        from public.plan_items i
        cross join lateral (
          select count(*) filter (where m ->> 2 = 'full') as counted,
                 coalesce(max((m ->> 0)::int), 0) as best
            from jsonb_array_elements(p -> 'items' -> (i.position - 1)) m) c
       where i.plan = the_plan.id;
    if v_hurt then
      perform app.put_hurt(v_id, p -> 'hurt');
    end if;
  exception when integrity_constraint_violation or data_exception then
    return app.no('bad');
  end;
  return '{"kept": "new"}';
end $$;

-- It hurt after all, when the session was already finished. The session stays
-- as it was, the pain is added once.
create function public.say_hurt(p_session uuid, p_hurt jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare mine uuid;
begin
  select id into mine from public.patients where user_id = auth.uid() for update;
  perform from public.sessions where id = p_session and patient = mine;
  if not found then return app.no('not_yours'); end if;
  if exists (select from public.hurts where session = p_session) then
    return case when exists (
      select from public.hurts h where h.session = p_session
         and jsonb_build_object('position', h.position, 'move', h.move, 'degrees', h.degrees) = p_hurt)
      then '{}' else app.no('different') end;
  end if;
  perform app.put_hurt(p_session, p_hurt);
  return '{}';
exception when integrity_constraint_violation or data_exception then
  return app.no('bad');
end $$;

create function public.say_where(p_session uuid, p_place text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare old_place text;
begin
  select h.place into old_place from public.hurts h
    join public.sessions s on s.id = h.session
    join public.patients p on p.id = s.patient
   where h.session = p_session and p.user_id = auth.uid() for update of h;
  if not found then return app.no('not_yours'); end if;
  if old_place = p_place then return '{}'; end if;
  if old_place is not null then return app.no('different'); end if;
  if p_place is null then return app.no('bad'); end if;
  update public.hurts set place = p_place where session = p_session;
  return '{}';
exception when check_violation then
  return app.no('bad');
end $$;

create function public.saw_hurt(p_session uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform from public.sessions s where s.id = p_session and app.has(s.patient);
  if not found then return app.no('not_yours'); end if;
  update public.hurts set seen_at = now() where session = p_session and seen_at is null;
  return '{}';
end $$;

-- Everything about one patient, at once and for good.
create function public.forget_patient(p_patient uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform from public.patients where id = p_patient and physio = auth.uid() for update;
  if not found then return app.no('not_yours'); end if;
  perform set_config('fantail.forget', 'yes', true);
  delete from public.hurts using public.sessions s where session = s.id and s.patient = p_patient;
  delete from public.session_items using public.sessions s where session = s.id and s.patient = p_patient;
  delete from public.sessions where patient = p_patient;
  delete from public.plan_items using public.plans l where plan = l.id and l.patient = p_patient;
  delete from public.plans where patient = p_patient;
  perform set_config('fantail.forget', '', true);
  delete from public.codes where patient = p_patient;
  delete from public.patients where id = p_patient;
  return '{}';
end $$;

-- Rights. A new table or function gets none by itself --------------------------

revoke all on all tables in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon, authenticated;
revoke all on all functions in schema app from public, anon, authenticated;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated;
-- Everybody's right to call a new function can't be taken away for one schema only.
alter default privileges revoke execute on functions from public;

grant select on public.exercise_rules, public.physios, public.plans, public.plan_items,
  public.sessions, public.session_items, public.hurts to authenticated;
grant select (id, physio, name, connected, created_at) on public.patients to authenticated;
grant execute on function app.readable(), app.my_physio() to authenticated;
grant execute on function
  public.who(), public.patient_file(uuid, date), public.patient_files(date),
  public.open_clinic(text, text, text), public.add_patient(uuid, text), public.new_code(uuid),
  public.use_code(text), public.send_plan(uuid, uuid, int, int[], text, jsonb),
  public.finish_session(jsonb), public.say_hurt(uuid, jsonb), public.say_where(uuid, text), public.saw_hurt(uuid),
  public.forget_patient(uuid)
to authenticated;
