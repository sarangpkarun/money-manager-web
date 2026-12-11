import { useState, type ReactNode } from 'react'
import { usePeople } from '@/features/money/queries'
import type { Account, Category } from '@/lib/db'
import { formatMoney } from '@/lib/money'
import { categoryIcon } from '@/lib/palette'
import { Chip } from '@/ui/Chip'
import { Field, inputCls, primaryBtn, secondaryBtn } from '@/ui/Field'
import { Sheet } from '@/ui/Sheet'
import { draftToFilters, filtersToDraft, type FilterDraft } from './filterDraft'
import { Group, PRESETS, toggle } from './FilterSheet'
import type { ActivityFilters } from './filters'

type Part = 'category' | 'account' | 'friend' | 'amount' | 'date'
const TITLES: Record<Part, string> = { category: 'Category', account: 'Account', friend: 'Friend', amount: 'Amount', date: 'Date' }

interface Props {
  filters: ActivityFilters
  accounts: Account[]
  categories: Category[]
  onApply: (f: ActivityFilters) => void
  /** Extra chip(s) shown before the filter chips (the All time toggle). */
  leading?: ReactNode
}

/** Chip row under the search box: each chip opens a small sheet with one filter. Search text and the other filters are kept. */
export function QuickFilters({ filters, accounts, categories, onApply, leading }: Props) {
  const [open, setOpen] = useState<Part | null>(null)
  const people = usePeople().data ?? []
  const personName = people.find((p) => p.id === filters.person)?.name

  const amount = filters.min !== undefined || filters.max !== undefined
    ? `${filters.min !== undefined ? formatMoney(filters.min) : 'Any'} – ${filters.max !== undefined ? formatMoney(filters.max) : 'Any'}`
    : null
  const datePreset = filters.preset ? PRESETS.find((p) => p.value === filters.preset)?.label : undefined
  const date = filters.preset === 'custom' ? [filters.from, filters.to].filter(Boolean).join(' → ') : datePreset
  const label: Record<Part, string | null> = {
    category: filters.categories?.length ? `Category · ${filters.categories.length}` : null,
    account: filters.accounts?.length ? `Account · ${filters.accounts.length}` : null,
    friend: filters.person ? `Friend · ${personName ?? '…'}` : null,
    amount: amount ? `Amount · ${amount}` : null,
    date: date ? `Date · ${date}` : null,
  }

  return (
    <>
      <div className="-mx-4 flex gap-2 overflow-x-auto px-4" role="group" aria-label="Quick filters">
        {leading}
        {(Object.keys(TITLES) as Part[]).map((p) => (
          <Chip key={p} selected={!!label[p]} onClick={() => setOpen(p)} aria-haspopup="dialog">{label[p] ?? TITLES[p]}<span aria-hidden> ▾</span></Chip>
        ))}
      </div>
      {open && (
        <PartSheet part={open} filters={filters} accounts={accounts} categories={categories} people={people.filter((p) => !p.archived || p.id === filters.person)}
                   onApply={onApply} onClose={() => setOpen(null)} />
      )}
    </>
  )
}

function PartSheet({ part, filters, accounts, categories, people, onApply, onClose }: Omit<Props, 'leading'> & {
  part: Part; people: { id: string; name: string }[]; onClose: () => void
}) {
  const [draft, setDraft] = useState<FilterDraft>(() => filtersToDraft(filters))
  const [errors, setErrors] = useState<Record<string, string>>({})
  const set = <K extends keyof FilterDraft>(k: K, v: FilterDraft[K]) => setDraft((d) => ({ ...d, [k]: v }))

  const apply = (d: FilterDraft) => {
    const r = draftToFilters(d, filters.q)
    if (!r.ok) return setErrors(r.errors)
    onApply(r.filters)
    onClose()
  }
  const clear = () => {
    const blank: Partial<FilterDraft> =
      part === 'category' ? { categories: [] } : part === 'account' ? { accounts: [] } : part === 'friend' ? { person: '' }
        : part === 'amount' ? { min: '', max: '' } : { preset: '', from: '', to: '' }
    apply({ ...draft, ...blank })
  }

  return (
    <Sheet open onOpenChange={(o) => !o && onClose()} title={TITLES[part]}>
      <div className="space-y-4 pb-2">
        {part === 'category' && (['expense', 'income'] as const).map((kind) => (
          <Group key={kind} title={kind === 'expense' ? 'Spending category' : 'Income category'}>
            {categories.filter((c) => c.kind === kind && !c.archived).map((c) => (
              <Chip key={c.id} selected={draft.categories.includes(c.id)} onClick={() => set('categories', toggle(draft.categories, c.id))}>
                <span aria-hidden>{categoryIcon(c)}</span>{c.name}
              </Chip>
            ))}
          </Group>
        ))}
        {part === 'account' && (
          <Group title="Account">
            {accounts.filter((a) => !a.archived).map((a) => (
              <Chip key={a.id} selected={draft.accounts.includes(a.id)} onClick={() => set('accounts', toggle(draft.accounts, a.id))}>{a.name}</Chip>
            ))}
          </Group>
        )}
        {part === 'friend' && (
          <Group title="Friend">
            {people.length === 0 && <p className="text-sm text-muted">No friends added yet.</p>}
            {people.map((p) => (
              <Chip key={p.id} selected={draft.person === p.id} onClick={() => set('person', draft.person === p.id ? '' : p.id)}>{p.name}</Chip>
            ))}
          </Group>
        )}
        {part === 'amount' && (
          <div className="grid grid-cols-2 gap-3">
            <Field label="Min amount (₹)" error={errors.min}><input className={inputCls} inputMode="decimal" value={draft.min} onChange={(e) => set('min', e.target.value)} /></Field>
            <Field label="Max amount (₹)" error={errors.max}><input className={inputCls} inputMode="decimal" value={draft.max} onChange={(e) => set('max', e.target.value)} /></Field>
          </div>
        )}
        {part === 'date' && (
          <>
            <Group title="Date">
              {PRESETS.map((p) => <Chip key={p.value || 'month'} selected={draft.preset === p.value} onClick={() => set('preset', p.value)}>{p.label}</Chip>)}
            </Group>
            {draft.preset === 'custom' && (
              <div>
                <div className="grid grid-cols-2 gap-3">
                  <Field label="From"><input type="date" className={inputCls} value={draft.from} onChange={(e) => set('from', e.target.value)} /></Field>
                  <Field label="To"><input type="date" className={inputCls} value={draft.to} onChange={(e) => set('to', e.target.value)} /></Field>
                </div>
                {errors.dates && <p role="alert" className="mt-1 text-sm text-money-red">{errors.dates}</p>}
              </div>
            )}
          </>
        )}
        <div className="grid grid-cols-2 gap-3">
          <button className={secondaryBtn} onClick={clear}>Clear</button>
          <button className={primaryBtn} onClick={() => apply(draft)}>Apply</button>
        </div>
      </div>
    </Sheet>
  )
}
