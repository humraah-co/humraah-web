-- Admission requirements and International and exchange, for universities.
--
-- The public profile already has both sections, but nothing to fill them
-- with, so they always showed "to be confirmed". Each gets an English
-- column and an Urdu one beside it. Both are plain text, one point per
-- line, like how_to_apply. Empty (null) keeps the placeholder; an empty
-- Urdu column means "not translated yet" and the Urdu page shows the
-- English, with a note.
--
-- Row-level security is unchanged. These are columns on the same rows, so
-- the same policies (anyone reads published rows; team members edit) and
-- the same table grants apply to them.
--
-- save_university is replaced with the same code as in
-- 20261025000001_urdu_content.sql plus the four new fields, so researchers
-- and admins save them like the rest. It stays security invoker and still
-- refuses anyone who isn't an active team member. The activity log is
-- written by the table's trigger, so these edits are logged as before.
--
-- Safe to run again: columns are added only if missing, and the function is
-- replaced in place.

alter table public.universities
  add column if not exists admission_requirements text,
  add column if not exists admission_requirements_ur text,
  add column if not exists international_exchange text,
  add column if not exists international_exchange_ur text;

create or replace function public.save_university(p_id uuid, p_values jsonb, p_programmes jsonb)
returns uuid
language plpgsql
security invoker
set search_path = ''
as $$
declare
  cols text[] := array[
    'slug', 'name', 'short_name', 'city', 'campuses_note', 'province', 'type', 'hec_recognised',
    'women_only', 'has_hostel', 'need_based_aid', 'admission_test', 'website_url', 'admissions_url',
    'overview', 'how_to_apply', 'required_documents', 'fee_min_pkr', 'fee_max_pkr', 'fee_note',
    'admissions_window', 'source_url', 'status', 'admission_requirements', 'international_exchange',
    'name_ur', 'campuses_note_ur', 'overview_ur', 'how_to_apply_ur', 'required_documents_ur',
    'fee_note_ur', 'admissions_window_ur', 'admission_test_ur', 'admission_requirements_ur',
    'international_exchange_ur'];
  v jsonb;
  cur public.universities;
  rec public.universities;
  progs jsonb;
  cur_progs jsonb;
  entry_id uuid := p_id;
begin
  if not public.is_team_member() then
    raise exception 'Only team members can edit entries' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_programmes, '[]'::jsonb)) <> 'array' then
    raise exception 'Programmes must be a list' using errcode = '22023';
  end if;

  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into v
  from jsonb_each(coalesce(p_values, '{}'::jsonb)) where key = any(cols);

  select coalesce(jsonb_agg(jsonb_build_object(
      'field_id', (p ->> 'field_id')::uuid,
      'name', btrim(p ->> 'name'),
      'level', coalesce(nullif(btrim(p ->> 'level'), ''), 'Undergraduate'),
      'entry_requirements', nullif(btrim(p ->> 'entry_requirements'), ''),
      'entry_test', nullif(btrim(p ->> 'entry_test'), ''),
      'entry_requirements_ur', nullif(btrim(p ->> 'entry_requirements_ur'), ''),
      'entry_test_ur', nullif(btrim(p ->> 'entry_test_ur'), '')) order by ord), '[]'::jsonb)
  into progs
  from jsonb_array_elements(coalesce(p_programmes, '[]'::jsonb)) with ordinality as t(p, ord);

  if entry_id is null then
    -- New entries start as drafts; publishing is a second step below.
    rec := jsonb_populate_record(null::public.universities, v);
    insert into public.universities (
      slug, name, short_name, city, campuses_note, province, type, hec_recognised, women_only,
      has_hostel, need_based_aid, admission_test, website_url, admissions_url, overview, how_to_apply,
      required_documents, fee_min_pkr, fee_max_pkr, fee_note, admissions_window, source_url, status,
      admission_requirements, international_exchange,
      name_ur, campuses_note_ur, overview_ur, how_to_apply_ur, required_documents_ur, fee_note_ur,
      admissions_window_ur, admission_test_ur, admission_requirements_ur, international_exchange_ur)
    values (
      rec.slug, rec.name, rec.short_name, rec.city, rec.campuses_note, rec.province, rec.type,
      coalesce(rec.hec_recognised, false), coalesce(rec.women_only, false), rec.has_hostel,
      rec.need_based_aid, rec.admission_test, rec.website_url, rec.admissions_url, rec.overview,
      rec.how_to_apply, coalesce(rec.required_documents, '{}'), rec.fee_min_pkr, rec.fee_max_pkr,
      rec.fee_note, rec.admissions_window, rec.source_url, 'draft',
      rec.admission_requirements, rec.international_exchange,
      rec.name_ur, rec.campuses_note_ur, rec.overview_ur, rec.how_to_apply_ur, rec.required_documents_ur,
      rec.fee_note_ur, rec.admissions_window_ur, rec.admission_test_ur, rec.admission_requirements_ur,
      rec.international_exchange_ur)
    returning * into cur;
    entry_id := cur.id;
    cur_progs := '[]'::jsonb;
  else
    select * into cur from public.universities where id = entry_id for update;
    if not found then
      raise exception 'This entry no longer exists' using errcode = 'P0002';
    end if;
    if cur.status = 'archived' then
      raise exception 'Archived entries can''t be edited. Restore it first' using errcode = '42501';
    end if;
    rec := jsonb_populate_record(cur, v);

    -- Leaving "published" happens first, so a save that moves an entry to
    -- drafts can also untick something only published entries need (HEC).
    if cur.status = 'published' and rec.status is not null and rec.status <> 'published' then
      update public.universities set status = rec.status where id = entry_id;
      cur.status := rec.status;
    end if;

    select coalesce(jsonb_agg(jsonb_build_object(
        'field_id', field_id, 'name', name, 'level', level,
        'entry_requirements', entry_requirements, 'entry_test', entry_test,
        'entry_requirements_ur', entry_requirements_ur, 'entry_test_ur', entry_test_ur) order by sort_order, created_at), '[]'::jsonb)
    into cur_progs
    from public.programmes where university_id = entry_id;

    -- Programme changes alone still touch the university, so they're logged.
    if (to_jsonb(rec) - 'status') is distinct from (to_jsonb(cur) - 'status') or progs is distinct from cur_progs then
      update public.universities set
        slug = rec.slug, name = rec.name, short_name = rec.short_name, city = rec.city,
        campuses_note = rec.campuses_note, province = rec.province, type = rec.type,
        hec_recognised = rec.hec_recognised, women_only = rec.women_only, has_hostel = rec.has_hostel,
        need_based_aid = rec.need_based_aid, admission_test = rec.admission_test,
        website_url = rec.website_url, admissions_url = rec.admissions_url, overview = rec.overview,
        how_to_apply = rec.how_to_apply, required_documents = rec.required_documents,
        fee_min_pkr = rec.fee_min_pkr, fee_max_pkr = rec.fee_max_pkr, fee_note = rec.fee_note,
        admissions_window = rec.admissions_window, source_url = rec.source_url,
        admission_requirements = rec.admission_requirements,
        international_exchange = rec.international_exchange,
        name_ur = rec.name_ur, campuses_note_ur = rec.campuses_note_ur, overview_ur = rec.overview_ur,
        how_to_apply_ur = rec.how_to_apply_ur, required_documents_ur = rec.required_documents_ur,
        fee_note_ur = rec.fee_note_ur, admissions_window_ur = rec.admissions_window_ur,
        admission_test_ur = rec.admission_test_ur,
        admission_requirements_ur = rec.admission_requirements_ur,
        international_exchange_ur = rec.international_exchange_ur
      where id = entry_id;
    end if;
  end if;

  if progs is distinct from cur_progs then
    delete from public.programmes where university_id = entry_id;
    insert into public.programmes (
      university_id, field_id, name, level, entry_requirements, entry_test, entry_requirements_ur,
      entry_test_ur, sort_order)
    select entry_id, (p ->> 'field_id')::uuid, p ->> 'name', p ->> 'level', p ->> 'entry_requirements',
      p ->> 'entry_test', p ->> 'entry_requirements_ur', p ->> 'entry_test_ur', ord::int
    from jsonb_array_elements(progs) with ordinality as t(p, ord);
  end if;

  if rec.status is not null and rec.status is distinct from cur.status then
    update public.universities set status = rec.status where id = entry_id;
  end if;

  return entry_id;
end;
$$;

-- create or replace keeps the existing grants (authenticated only); stated
-- again so a fresh database ends up the same.
revoke execute on function public.save_university(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.save_university(uuid, jsonb, jsonb) to authenticated;
