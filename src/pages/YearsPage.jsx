import React, { useMemo, useState } from 'react'
import {
  Archive, CalendarCheck, CheckCircle2, Lock, Plus, ShieldCheck, Trash2, XCircle
} from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { ALL_TEST_KEYS } from '../lib/calc.js'
import {
  activateTrainingYear, archiveTrainingYear, cancelTest, closeTrainingYear,
  createTrainingYear, listTrainingYears, permanentlyDeleteTrainingYear,
  requestTrainingYearDeletion
} from '../lib/db.js'
import { normalizeRole } from '../lib/permissions.js'
import { testLabel } from '../lib/reports.js'
import {
  Badge, Button, Card, Empty, Field, InlineNote, Input, Modal, PageHeader, Select, Textarea
} from '../components/ui.jsx'

function statusTone(status, archived) {
  if (archived || status === 'archived') return 'neutral'
  if (status === 'active') return 'success'
  if (status === 'closed') return 'info'
  return 'warning'
}

const RELATED_COUNT_KEYS = [
  'students', 'results', 'attendance', 'hooper', 'measurements', 'sessions', 'reports'
]

export default function YearsPage() {
  const { db, institutionId, lang, t, mutate, toast, canDo, user } = useApp()
  const years = useMemo(
    () => listTrainingYears(db, institutionId, { includeArchived: true }),
    [db, institutionId]
  )
  const cancellations = useMemo(
    () => (db.testCancellations || [])
      .filter(entry => entry.institutionId === institutionId)
      .sort((a, b) => String(b.at).localeCompare(String(a.at))),
    [db, institutionId]
  )
  const [label, setLabel] = useState('')
  const [startDate, setStartDate] = useState('')
  const [endDate, setEndDate] = useState('')
  const [cancelYearId, setCancelYearId] = useState('')
  const [cancelTestKey, setCancelTestKey] = useState('hold')
  const [cancelReason, setCancelReason] = useState('')
  const [deleteTarget, setDeleteTarget] = useState(null)
  const [deleteReason, setDeleteReason] = useState('')
  const [deleteConfirmation, setDeleteConfirmation] = useState('')
  const [deleteError, setDeleteError] = useState('')
  const [deleteResult, setDeleteResult] = useState(null)
  const [deleteBusy, setDeleteBusy] = useState(false)
  const editable = canDo('years.write')
  const canCancel = canDo('tests.cancel')
  // Only the director may request deletion; management rights alone are not enough.
  const isDirector = normalizeRole(user?.role) === 'director'
  const canRequestDeletion = isDirector && editable
  const canPermanentlyDelete = canRequestDeletion

  const run = async (mutator, successKey) => {
    const result = await mutate(mutator)
    if (result.ok) toast(t(successKey))
    else toast(t('errors.forbidden'), 'error')
    return result
  }

  const create = async event => {
    event.preventDefault()
    const result = await run((draft, actor) => createTrainingYear(draft, actor, {
      institutionId, label, startDate, endDate
    }), 'common.saved')
    if (result.ok) {
      setLabel('')
      setStartDate('')
      setEndDate('')
    }
  }

  const cancel = async event => {
    event.preventDefault()
    const result = await run((draft, actor) => cancelTest(draft, actor, {
      institutionId,
      trainingYearId: cancelYearId,
      testKey: cancelTestKey,
      reason: cancelReason
    }), 'common.saved')
    if (result.ok) setCancelReason('')
  }

  const requestDeletion = async year => {
    if (!window.confirm(t('years.deletionNote'))) return
    await run((draft, actor) => requestTrainingYearDeletion(draft, actor, year.id), 'common.saved')
  }

  const openPermanentDelete = year => {
    setDeleteTarget(year)
    setDeleteReason('')
    setDeleteConfirmation('')
    setDeleteError('')
  }

  const closePermanentDelete = () => {
    setDeleteTarget(null)
    setDeleteReason('')
    setDeleteConfirmation('')
    setDeleteError('')
  }

  const relatedCountsPreview = yearId => Object.fromEntries(
    RELATED_COUNT_KEYS.map(key => [key, (db[key] || []).filter(item => item.trainingYearId === yearId).length])
  )

  const permanentlyDelete = async event => {
    event.preventDefault()
    if (!deleteTarget || !canPermanentlyDelete) return
    if (deleteConfirmation !== 'PERMANENT_DELETE') {
      setDeleteError(t('years.confirmMismatch'))
      return
    }
    setDeleteBusy(true)
    const result = await mutate((draft, actor) => permanentlyDeleteTrainingYear(draft, actor, deleteTarget.id, {
      confirmation: 'PERMANENT_DELETE',
      reason: deleteReason
    }))
    setDeleteBusy(false)
    if (!result.ok) {
      setDeleteError(result.error === 'active_year' ? t('years.activeYearBlocked') : t('errors.forbidden'))
      return
    }
    setDeleteResult({ label: deleteTarget.label, counts: result.relatedRecordCounts })
    closePermanentDelete()
    toast(t('years.permanentDone'))
  }

  return (
    <div className="page">
      <PageHeader title={t('years.title')} subtitle={t('years.subtitle')} />

      {!editable ? (
        <InlineNote tone="warning"><ShieldCheck size={16} /> {t('years.viewOnly')}</InlineNote>
      ) : null}
      <InlineNote tone="info"><Lock size={16} /> {t('years.historyPreserved')}</InlineNote>
      {canRequestDeletion ? (
        <InlineNote tone="warning"><Lock size={16} /> {t('years.deletionNote')}</InlineNote>
      ) : null}

      <div className="grid-2">
        <Card title={t('years.listTitle')} subtitle={t('years.listSubtitle')}>
          {years.length === 0 ? <Empty text={t('years.noYears')} icon={CalendarCheck} /> : (
            <div className="table-wrap">
              <table className="data-table compact">
                <thead>
                  <tr>
                    <th>{t('years.label')}</th>
                    <th>{t('common.dateRange')}</th>
                    <th>{t('common.status')}</th>
                    <th>{t('common.actions')}</th>
                  </tr>
                </thead>
                <tbody>
                  {years.map(year => (
                    <tr key={year.id}>
                      <td>
                        <strong>{year.label}</strong>
                        {year.archived ? <><br /><small>{t('years.archivedAt', { date: String(year.archivedAt || '').slice(0, 10) })}</small></> : null}
                      </td>
                      <td><small>{year.startDate || '—'} — {year.endDate || '—'}</small></td>
                      <td>
                        <Badge tone={statusTone(year.status, year.archived)}>{t(`years.${year.archived ? 'archived' : year.status}`)}</Badge>
                        {year.deletionPending ? <><br /><Badge tone="warning">{t('years.deletionPending')}</Badge></> : null}
                      </td>
                      <td>
                        {editable && !year.archived ? (
                          <div className="row-actions">
                            {year.status !== 'active' ? (
                              <Button size="sm" variant="ghost" icon={CheckCircle2} onClick={() => run((draft, actor) => activateTrainingYear(draft, actor, year.id), 'common.saved')}>
                                {t('years.activate')}
                              </Button>
                            ) : null}
                            {year.status === 'active' ? (
                              <Button size="sm" variant="ghost" icon={XCircle} onClick={() => run((draft, actor) => closeTrainingYear(draft, actor, year.id), 'common.saved')}>
                                {t('years.close')}
                              </Button>
                            ) : null}
                            <Button size="sm" variant="ghost" icon={Archive} onClick={() => run((draft, actor) => archiveTrainingYear(draft, actor, year.id), 'common.saved')}>
                              {t('years.archive')}
                            </Button>
                            {canRequestDeletion && !year.deletionPending && (year.status !== 'active' || year.archived) ? (
                              <Button size="sm" variant="danger" icon={Lock} onClick={() => requestDeletion(year)}>
                                {t('years.requestDeletion')}
                              </Button>
                            ) : null}
                          </div>
                        ) : null}
                        {canPermanentlyDelete && year.archived && year.deletionPending ? (
                          <div className="row-actions">
                            <Button size="sm" variant="danger" icon={Trash2} onClick={() => openPermanentDelete(year)}>
                              {t('years.permanentDelete')}
                            </Button>
                          </div>
                        ) : null}
                        {!((editable && !year.archived) || (canPermanentlyDelete && year.archived && year.deletionPending)) ? <span className="muted">—</span> : null}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </Card>

        {editable ? (
          <Card title={t('years.create')} subtitle={t('years.createSubtitle')}>
            <form className="form-stack" onSubmit={create}>
              <Field label={t('years.label')} required>
                <Input value={label} onChange={event => setLabel(event.target.value)} placeholder="2026-2027" required />
              </Field>
              <div className="form-grid">
                <Field label={t('years.startDate')}>
                  <Input type="date" value={startDate} onChange={event => setStartDate(event.target.value)} />
                </Field>
                <Field label={t('years.endDate')}>
                  <Input type="date" value={endDate} onChange={event => setEndDate(event.target.value)} />
                </Field>
              </div>
              <Button type="submit" icon={Plus}>{t('years.create')}</Button>
            </form>
          </Card>
        ) : null}
      </div>

      {deleteResult ? (
        <Card title={t('years.permanentDelete')} subtitle={deleteResult.label}>
          <InlineNote tone="info"><Lock size={16} /> {t('years.historyPreserved')}</InlineNote>
          <p className="muted small">{t('years.affectedRecords', { count: RELATED_COUNT_KEYS.reduce((sum, key) => sum + (deleteResult.counts[key] || 0), 0) })}</p>
          <div className="inline-summary">
            {RELATED_COUNT_KEYS.map(key => (
              <span key={key}>{t(`years.related.${key}`, { count: deleteResult.counts[key] || 0 })}</span>
            ))}
          </div>
        </Card>
      ) : null}

      <Card title={t('years.cancelTitle')} subtitle={t('years.cancelSubtitle')}>
        {canCancel ? (
          <form className="form-stack" onSubmit={cancel}>
            <div className="form-grid">
              <Field label={t('years.label')} required>
                <Select value={cancelYearId} onChange={event => setCancelYearId(event.target.value)} required>
                  <option value="">{t('common.select')}</option>
                  {years.filter(year => !year.archived).map(year => <option key={year.id} value={year.id}>{year.label}</option>)}
                </Select>
              </Field>
              <Field label={t('years.test')} required>
                <Select value={cancelTestKey} onChange={event => setCancelTestKey(event.target.value)} required>
                  {ALL_TEST_KEYS.map(key => <option key={key} value={key}>{testLabel(key, lang)}</option>)}
                </Select>
              </Field>
            </div>
            <Field label={t('years.reason')}>
              <Textarea value={cancelReason} onChange={event => setCancelReason(event.target.value)} rows={2} />
            </Field>
            <Button type="submit" variant="warning" icon={XCircle}>{t('years.cancelTest')}</Button>
          </form>
        ) : <InlineNote tone="warning">{t('years.viewOnly')}</InlineNote>}
      </Card>

      <Card title={t('years.cancelledTitle')} subtitle={t('years.cancelledSubtitle')}>
        {cancellations.length === 0 ? <Empty text={t('years.noCancellations')} icon={Archive} /> : (
          <div className="table-wrap">
            <table className="data-table compact">
              <thead>
                <tr>
                  <th>{t('years.label')}</th>
                  <th>{t('years.test')}</th>
                  <th>{t('years.reason')}</th>
                  <th>{t('common.by')}</th>
                  <th>{t('audit.timestamp')}</th>
                </tr>
              </thead>
              <tbody>
                {cancellations.map(entry => {
                  const year = years.find(item => item.id === entry.trainingYearId)
                  return (
                    <tr key={entry.id}>
                      <td>{year?.label || '—'}</td>
                      <td>{testLabel(entry.testKey, lang)}</td>
                      <td>{entry.reason || '—'}</td>
                      <td>{entry.cancelledByName || '—'}</td>
                      <td><small>{entry.at}</small></td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Modal
        open={Boolean(deleteTarget)}
        title={t('years.permanentDelete')}
        onClose={closePermanentDelete}
        footer={(
          <>
            <Button variant="ghost" onClick={closePermanentDelete}>{t('common.cancel')}</Button>
            <Button type="submit" form="year-permanent-delete-form" variant="danger" icon={Trash2} disabled={deleteBusy || deleteConfirmation !== 'PERMANENT_DELETE'}>
              {t('years.permanentDelete')}
            </Button>
          </>
        )}
      >
        {deleteTarget ? (
          <form id="year-permanent-delete-form" className="form-stack" onSubmit={permanentlyDelete}>
            <InlineNote tone="warning"><ShieldCheck size={16} /> {t('years.permanentConfirm')}</InlineNote>
            <p className="muted small"><strong>{deleteTarget.label}</strong></p>
            <div className="inline-summary">
              {RELATED_COUNT_KEYS.map(key => (
                <span key={key}>{t(`years.related.${key}`, { count: relatedCountsPreview(deleteTarget.id)[key] })}</span>
              ))}
            </div>
            <p className="muted small">{t('years.historyPreserved')}</p>
            <Field label={t('years.reason')}>
              <Textarea rows={2} value={deleteReason} onChange={event => setDeleteReason(event.target.value)} />
            </Field>
            <Field label={t('years.confirmPhrase')} required>
              <Input value={deleteConfirmation} onChange={event => { setDeleteConfirmation(event.target.value); setDeleteError('') }} placeholder="PERMANENT_DELETE" required />
            </Field>
            {deleteError ? <div className="form-error">{deleteError}</div> : null}
          </form>
        ) : null}
      </Modal>
    </div>
  )
}
