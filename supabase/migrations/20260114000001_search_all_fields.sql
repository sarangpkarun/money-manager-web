-- Activity search across all fields: the free-text filter `q` also matches the friend's name and an exact amount (rupees),
-- and a new `person` filter narrows to one friend. activity_summary also returns how many rows matched.

create or replace function public.filter_transactions(p_filters jsonb) returns setof public.transactions
language sql stable security invoker set search_path = public as $$
  select t.* from public.transactions t
  where (p_filters->>'from' is null or t.date >= (p_filters->>'from')::date)
    and (p_filters->>'to' is null or t.date <= (p_filters->>'to')::date)
    and (p_filters->'kinds' is null or t.kind::text in (select jsonb_array_elements_text(p_filters->'kinds')))
    and (p_filters->'accounts' is null or t.account_id::text in (select jsonb_array_elements_text(p_filters->'accounts'))
         or t.to_account_id::text in (select jsonb_array_elements_text(p_filters->'accounts')))
    and (p_filters->'categories' is null or t.category_id::text in (select jsonb_array_elements_text(p_filters->'categories')))
    and (p_filters->>'min' is null or t.amount_paise >= (p_filters->>'min')::bigint)
    and (p_filters->>'max' is null or t.amount_paise <= (p_filters->>'max')::bigint)
    and (p_filters->>'place' is null or t.place ilike '%' || (p_filters->>'place') || '%')
    and (p_filters->>'others' is distinct from 'pending' or exists (
           select 1 from public.entries oe join public.schedule_items os on os.entry_id = oe.id
           where oe.source_txn_id = t.id and oe.kind = 'on_behalf' and oe.status = 'open' and os.due_paise > os.paid_paise))
    and (p_filters->>'person' is null or exists (
           select 1 from public.entries pe
           where pe.person_id = (p_filters->>'person')::uuid and pe.status <> 'cancelled' and (pe.source_txn_id = t.id or pe.id = t.entry_id)))
    and (p_filters->>'tag' is null or (p_filters->>'tag') = any (t.tags))
    and (p_filters->>'q' is null or
         (coalesce(t.title, '') || ' ' || coalesce(t.place, '') || ' ' || coalesce(t.notes, '')) ilike '%' || (p_filters->>'q') || '%'
         or exists (select 1 from unnest(t.tags) g where g ilike '%' || (p_filters->>'q') || '%')
         or exists (select 1 from public.accounts a where a.id in (t.account_id, t.to_account_id) and a.name ilike '%' || (p_filters->>'q') || '%')
         or exists (select 1 from public.categories c where c.id = t.category_id and c.name ilike '%' || (p_filters->>'q') || '%')
         or exists (select 1 from public.entries fe join public.people fp on fp.id = fe.person_id
                    where fe.status <> 'cancelled' and (fe.source_txn_id = t.id or fe.id = t.entry_id) and fp.name ilike '%' || (p_filters->>'q') || '%')
         or ((p_filters->>'q') ~ '^\s*\d{1,12}([.]\d{1,2})?\s*$'
             and t.amount_paise = round(trim(p_filters->>'q')::numeric * 100)))
$$;

create or replace function public.activity_summary(p_filters jsonb default '{}') returns jsonb
language sql stable security invoker set search_path = public as $$
  with f as (select * from public.filter_transactions(coalesce(p_filters, '{}'::jsonb))),
  per as (
    select account_id,
           coalesce(sum(amount_paise - for_other_paise) filter (where kind = 'expense'), 0)::bigint as spent,
           coalesce(sum(amount_paise) filter (where kind = 'income'), 0)::bigint as received
    from f where kind in ('expense', 'income') group by account_id
  )
  select jsonb_build_object(
    'spent', coalesce((select sum(spent) from per), 0),
    'received', coalesce((select sum(received) from per), 0),
    'net', coalesce((select sum(received - spent) from per), 0),
    'count', (select count(*) from f),
    'by_account', coalesce((select jsonb_agg(jsonb_build_object('account_id', p.account_id, 'name', a.name,
                    'spent', p.spent, 'received', p.received) order by a.sort, a.name)
                  from per p join public.accounts a on a.id = p.account_id), '[]'::jsonb))
$$;
