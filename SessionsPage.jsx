import React, { useMemo, useState } from 'react'
import { CalendarPlus, Clock3 } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { todayISO } from '../lib/calc.js'
import { addSession, sectionName } from '../lib/db.js'
import {
  Badge, Button, Card, Empty, Field, Input, Modal, PageHeader, Select
} from '../components/ui.jsx'

function durationBetween(start, end) {
  if (!start || !end) return null
  const [sh, sm] = start.split(':').map(Number)
  const [eh, em] = end.split(':').map(Number)
  return eh * 60 + em - (sh * 60 + sm)
}

export default function SessionsPage() {
  const { db, user, institutionId, lang, t, mutate, toast, canDo } = useApp()
  const sections = (db.sections || []).filter(s => s.institutionId === institutionId)
  const [open, setOpen] = useState(false)
  const [form, setForm] = useState({ sectionId: sections[0]?.id || '', date: todayISO(), start: '09:00', end: '10:00' })
  const [error, setError] = useState('')

  const sessions = useMemo(
    () => (db.sessions || [])
      .filter(s => s.institutionId === institutionId)
      .sort((a, b) => `${b.date}${b.start}`.localeCompare(`${a.date}${a.start}`)),
    [db, institutionId]
  )

  const preview = durationBetween(form.start, form.end)

  const save = async event => {
    event.preventDefault()
    setError('')
    if (!preview || preview <= 0) {
      setError(t('sessions.invalidTime'))
      return
    }
    const result = await mutate((draft, actor) => addSession(draft, actor, form))
    if (result.ok) {
      toast(t('common.saved'))
      setOpen(false)
    } else {
      setError(t('errors.requiredFields'))
    }
  }

  return (
    <div className="page">
      <PageHeader
        title={t('sessions.title')}
        subtitle={t('sessions.subtitle')}
        actions={canDo('sessions.write') ? <Button icon={CalendarPlus} onClick={() => setOpen(true)}>{t('sessions.addSession')}</Button> : null}
      />

      <Card>
        {sessions.length === 0 ? <Empty text={t('sessions.noSessions')} icon={Clock3} /> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>{t('sessions.date')}</th>
                  <th>{t('common.section')}</th>
                  <th>{t('sessions.coachName')}</th>
                  <th>{t('sessions.startTime')}</th>
                  <th>{t('sessions.endTime')}</th>
                  <th>{t('sessions.durationMin')}</th>
                </tr>
              </thead>
              <tbody>
                {sessions.map(session => (
                  <tr key={session.id}>
                    <td>{session.date}</td>
                    <td>{sectionName((db.sections || []).find(s => s.id === session.sectionId), lang)}</td>
                    <td>{session.coachName}</td>
                    <td>{session.start}</td>
                    <td>{session.end}</td>
                    <td><Badge tone="info">{session.durationMin} {t('common.minutes')}</Badge></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Modal
        open={open}
        title={t('sessions.addSession')}
        onClose={() => setOpen(false)}
        footer={(
          <>
            <Button variant="ghost" onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
            <Button type="submit" form="session-form">{t('common.save')}</Button>
          </>
        )}
      >
        <form id="session-form" className="form-stack" onSubmit={save}>
          <Field label={t('common.section')} required>
            <Select value={form.sectionId} onChange={e => setForm({ ...form, sectionId: e.target.value })} required>
              {sections.map(section => <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>)}
            </Select>
          </Field>
          <Field label={t('sessions.date')} required>
            <Input type="date" value={form.date} onChange={e => setForm({ ...form, date: e.target.value })} required />
          </Field>
          <div className="form-grid">
            <Field label={t('sessions.startTime')} required>
              <Input type="time" value={form.start} onChange={e => setForm({ ...form, start: e.target.value })} required />
            </Field>
            <Field label={t('sessions.endTime')} required>
              <Input type="time" value={form.end} onChange={e => setForm({ ...form, end: e.target.value })} required />
            </Field>
          </div>
          <Field label={t('sessions.coachName')}>
            <Input value={user.name} readOnly />
          </Field>
          <div className="inline-summary">
            <span>{t('sessions.durationMin')}: <strong>{preview && preview > 0 ? preview : '—'}</strong></span>
          </div>
          {error ? <div className="form-error">{error}</div> : null}
        </form>
      </Modal>
    </div>
  )
}
