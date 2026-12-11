-- Activity rows for lent / borrowed money (and their repayments) carry the friend's name, so the list can show who it is with
-- instead of only the title. person_name is null for ordinary transactions.

drop function public.search_transactions(jsonb, int, jsonb);

create function public.search_transactions(p_filters jsonb default '{}', p_limit int default 50, p_cursor jsonb default null)
returns table (
  id uuid, kind public.txn_kind, amount_paise bigint, date date, account_id uuid, account_name text,
  to_account_id uuid, to_account_name text, category_id uuid, category_name text, category_icon text,
  category_color text, title text, place text, notes text, tags text[], for_other_paise bigint,
  entry_id uuid, created_at timestamptz, others jsonb, person_name text
)
language sql stable security invoker set search_path = public as $$
  select t.id, t.kind, t.amount_paise, t.date, t.account_id, a.name, t.to_account_id, ta.name,
         t.category_id, c.name, c.icon, c.color, t.title, t.place, t.notes, t.tags, t.for_other_paise,
         t.entry_id, t.created_at, case when t.for_other_paise > 0 then public._txn_others(t.id) else '[]'::jsonb end,
         ep.name
  from public.filter_transactions(coalesce(p_filters, '{}'::jsonb)) t
  left join public.accounts a on a.id = t.account_id
  left join public.accounts ta on ta.id = t.to_account_id
  left join public.categories c on c.id = t.category_id
  left join public.entries e on e.id = t.entry_id
  left join public.people ep on ep.id = e.person_id
  where p_cursor is null
     or (t.date, t.created_at, t.id) < ((p_cursor->>'date')::date, (p_cursor->>'created_at')::timestamptz, (p_cursor->>'id')::uuid)
  order by t.date desc, t.created_at desc, t.id desc
  limit least(greatest(p_limit, 1), 200)
$$;
