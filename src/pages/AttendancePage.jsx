import React, { useEffect, useMemo, useState } from 'react'
import { Activity, CalendarCheck, Save, UserCheck } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { todayISO } from '../lib/calc.js'
import {
  listStudents, markRehabHandled, saveAttendance, sectionName, studentName, studentSummary
} from '../lib/db.js'
import {
  Badge, Button, Card, Empty, Field, Input, PageHeader, Select, Stat
} from '../components/ui.jsx'

export default function AttendancePage() {
  const { db, institutionId, lang, t, mutate, toast, canDo } = useApp()
  const sections = (db.sections || []).filter(s => s.institutionId === institutionId)
  const [date, setDate] = useState(todayISO())
  const [sectionId, setSectionId] = useState(sections[0]?.id || '')
  const [draft, setDraft] = useState({})
  const [busy, setBusy] = useState(false)

  const students = useMemo(
    () => listStudents(db, institutionId).filter(s => s.sectionId === sectionId),
    [db, institutionId, sectionId]
  )

  useEffect(() => {
    const next = {}
    for (const student of students) {
      const existing = (db.attendance || []).find(a => a.studentId === student.id && a.date === date)
      next[student.id] = existing
        ? { status: existing.status, absenceReason: existing.absenceReason || 'ordinary', minutesLate: existing.minutesLate || 0 }
        : { status: 'present', absenceReason: 'ordinary', minutesLate: 0 }
    }
    setDraft(next)
  }, [students, date, db])

  const summary = useMemo(() => {
    const values = Object.values(draft)
    return {
      present: values.filter(v => v.status === 'present').length,
      absent: values.filter(v => v.status === 'absent').length,
      late: values.filter(v => v.status === 'late').length
    }
  }, [draft])

  const rehabRows = useMemo(
    () => students
      .map(student => ({ student, summary: studentSummary(db, student) }))
      .filter(row => row.summary.rehab.markerSessionsLeft > 0),
    [students, db]
  )

  const setRow = (studentId, patch) => {
    setDraft(current => ({ ...current, [studentId]: { ...current[studentId], ...patch } }))
  }

  const markAllPresent = () => {
    const next = {}
    for (const student of students) {
      next[student.id] = { ...(draft[student.id] || {}), status: 'present', absenceReason: 'ordinary', minutesLate: 0 }
    }
    setDraft(next)
  }

  const markHandled = async ({ student, summary: studentState }) => {
    const result = await mutate((draftDB, actor) => markRehabHandled(
      draftDB, actor, student.id, studentState.rehab.triggeredAt
    ))
    if (result.ok) toast(t('attendance.handledSaved'))
    else toast(t('errors.forbidden'), 'error')
  }

  const save = async () => {
    setBusy(true)
    const records = students.map(student => ({
      studentId: student.id,
      status: draft[student.id]?.status || 'present',
      absenceReason: draft[student.id]?.absenceReason || 'ordinary',
      minutesLate: draft[student.id]?.minutesLate || 0
    }))
    const result = await mutate((draftDB, actor) => saveAttendance(draftDB, actor, { date, sectionId, records }))
    setBusy(false)
    if (result.ok) toast(`${t('attendance.savedCount')}: ${result.saved}`)
    else toast(t('errors.forbidden'), 'error')
  }

  return (
    <div className="page">
      <PageHeader
        title={t('attendance.title')}
        subtitle={t('attendance.subtitle')}
        actions={canDo('attendance.write') ? <Button icon={Save} onClick={save} disabled={busy}>{t('attendance.saveAttendance')}</Button> : null}
      />

      <div className="stats-grid">
        <Stat icon={UserCheck} label={t('attendance.presentCount')} value={summary.present} tone="success" />
        <Stat icon={CalendarCheck} label={t('attendance.lateCount')} value={summary.late} tone="warning" />
        <Stat icon={Activity} label={t('attendance.absentCount')} value={summary.absent} tone="danger" />
      </div>

      {rehabRows.length > 0 ? (
        <div className="banner banner-warning">
          <Activity size={20} />
          <div>
            <strong>{t('attendance.rehabTitle')}</strong>
            <p>{t('attendance.rehabBody')}</p>
            <div className="chip-row">
              {rehabRows.map(row => (
                <div className="rehab-chip" key={row.student.id}>
                  <Badge tone={row.summary.rehab.handled ? 'success' : 'danger'}>
                    {studentName(row.student, lang)} · {row.summary.rehab.markerSessionsLeft}/2
                  </Badge>
                  {row.summary.rehab.handled ? (
                    <Badge tone="success">{t('attendance.handled')}</Badge>
                  ) : canDo('attendance.write') ? (
                    <Button size="sm" variant="soft" onClick={() => markHandled(row)}>
                      {t('attendance.markHandled')}
                    </Button>
                  ) : null}
                </div>
              ))}
            </div>
          </div>
        </div>
      ) : null}

      <Card>
        <div className="toolbar">
          <Field label={t('attendance.pickDate')}>
            <Input type="date" value={date} onChange={e => setDate(e.target.value)} />
          </Field>
          <Field label={t('common.section')}>
            <Select value={sectionId} onChange={e => setSectionId(e.target.value)}>
              {sections.map(section => <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>)}
            </Select>
          </Field>
          {canDo('attendance.write') ? (
            <Button variant="soft" icon={UserCheck} onClick={markAllPresent}>{t('attendance.markAllPresent')}</Button>
          ) : null}
        </div>

        {students.length === 0 ? <Empty text={t('attendance.noRecords')} /> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>{t('attendance.student')}</th>
                  <th>{t('attendance.status')}</th>
                  <th>{t('attendance.reason')}</th>
                  <th>{t('attendance.minutesLate')}</th>
                  <th>{t('attendance.consecutiveAbsences')}</th>
                </tr>
              </thead>
              <tbody>
                {students.map(student => {
                  const row = draft[student.id] || { status: 'present', absenceReason: 'ordinary', minutesLate: 0 }
                  const state = studentSummary(db, student)
                  return (
                    <tr key={student.id}>
                      <td><strong>{studentName(student, lang)}</strong><br /><small>{student.code}</small></td>
                      <td>
                        <Select
                          value={row.status}
                          disabled={!canDo('attendance.write')}
                          onChange={e => setRow(student.id, { status: e.target.value })}
                        >
                          <option value="present">{t('attendance.presentCount')}</option>
                          <option value="late">{t('attendance.lateCount')}</option>
                          <option value="absent">{t('attendance.absentCount')}</option>
                        </Select>
                      </td>
                      <td>
                        <Select
                          value={row.absenceReason}
                          disabled={!canDo('attendance.write') || row.status !== 'absent'}
                          onChange={e => setRow(student.id, { absenceReason: e.target.value })}
                        >
                          <option value="ordinary">{t('attendance.absenceOrdinary')}</option>
                          <option value="permission">{t('attendance.absencePermission')}</option>
                          <option value="exempt">{t('attendance.absenceExempt')}</option>
                          <option value="duty">{t('attendance.absenceDuty')}</option>
                        </Select>
                      </td>
                      <td>
                        <Input
                          type="number"
                          min="0"
                          style={{ maxWidth: 90 }}
                          value={row.minutesLate}
                          disabled={!canDo('attendance.write') || row.status !== 'late'}
                          onChange={e => setRow(student.id, { minutesLate: e.target.value })}
                        />
                      </td>
                      <td>
                        {state.rehab.markerSessionsLeft > 0
                          ? <Badge tone="danger">{state.rehab.markerSessionsLeft}/2</Badge>
                          : <span className="muted">{state.rehab.consecutiveAbsences}</span>}
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )}
      </Card>
    </div>
  )
}
