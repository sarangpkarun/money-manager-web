-- Calendar shows every transaction: lent/borrowed money and their repayments (debt_out / debt_in) were left out.
-- Spent/received totals are unchanged (they only sum expense and income); the per-day count now includes debts.

create or replace function public.calendar_month(p_month text, p_today date, p_filters jsonb default '{}') returns jsonb
language plpgsql stable security invoker set search_path = public as $$
declare
  v_start date;
  v_end date;
  v_f jsonb;
begin
  if p_month is null or p_month !~ '^\d{4}-(0[1-9]|1[0-2])$' then
    raise exception 'invalid month %', p_month using errcode = '22023';
  end if;
  if p_today is null then raise exception 'p_today is required' using errcode = '22023'; end if;
  v_start := (p_month || '-01')::date;
  v_end := (v_start + interval '1 month' - interval '1 day')::date;
  v_f := (coalesce(p_filters, '{}'::jsonb) - 'from' - 'to') || jsonb_build_object('from', v_start, 'to', v_end);

  return (
    with t as (
      select f.id, f.kind, f.amount_paise, f.date, f.account_id, f.to_account_id, f.category_id, f.title, f.place, f.notes, f.tags,
             f.for_other_paise, f.entry_id, f.created_at
      from public.filter_transactions(v_f) f
    ),
    d as (
      select date,
             coalesce(sum(amount_paise - for_other_paise) filter (where kind = 'expense'), 0)::bigint as spent,
             coalesce(sum(amount_paise) filter (where kind = 'income'), 0)::bigint as received,
             count(*)::int as txn_count
      from t group by date
    ),
    ranked as (
      select t.*, row_number() over (partition by t.date order by t.created_at desc, t.id desc) as rn from t
    ),
    dues as (
      select coalesce(sum(s.due_paise - s.paid_paise) filter (where s.due_paise > s.paid_paise), 0)::bigint as total,
             coalesce(sum(s.due_paise - s.paid_paise) filter (where s.due_paise > s.paid_paise and s.due_date < p_today), 0)::bigint as overdue
      from public.schedule_items s join public.entries e on e.id = s.entry_id
      where e.status <> 'cancelled' and s.due_date < '9999-12-31' and s.due_date between v_start and v_end
    )
    select jsonb_build_object(
      'month', p_month, 'start', v_start, 'end', v_end,
      'totals', jsonb_build_object(
        'spent', (select coalesce(sum(spent), 0) from d), 'received', (select coalesce(sum(received), 0) from d),
        'dues_paise', (select total from dues), 'overdue_paise', (select overdue from dues)),
      'days', coalesce((select jsonb_agg(jsonb_build_object('date', date, 'spent', spent, 'received', received, 'txn_count', txn_count) order by date) from d), '[]'::jsonb),
      'items', public._calendar_items(v_start, v_end),
      'txns', coalesce((
        select jsonb_agg(jsonb_build_object(
          'id', r.id, 'kind', r.kind, 'amount_paise', r.amount_paise, 'date', r.date,
          'account_id', r.account_id, 'account_name', a.name, 'to_account_id', r.to_account_id, 'to_account_name', ta.name,
          'category_id', r.category_id, 'category_name', c.name, 'category_icon', c.icon, 'category_color', c.color,
          'title', r.title, 'place', r.place, 'notes', r.notes, 'tags', r.tags, 'for_other_paise', r.for_other_paise,
          'entry_id', r.entry_id, 'created_at', r.created_at,
          'others', case when r.for_other_paise > 0 then public._txn_others(r.id) else '[]'::jsonb end) order by r.date desc, r.created_at desc, r.id desc)
        from ranked r
        left join public.accounts a on a.id = r.account_id
        left join public.accounts ta on ta.id = r.to_account_id
        left join public.categories c on c.id = r.category_id
        where r.rn <= 25), '[]'::jsonb),
      'notes', public._calendar_notes(v_start, v_end))
  );
end $$;
