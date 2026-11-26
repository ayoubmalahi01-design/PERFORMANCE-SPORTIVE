import React, { useMemo, useState } from 'react'
import { HeartPulse, Plus } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { hooperIndicatorDescriptor, hooperTotal, todayISO } from '../lib/calc.js'
import {
  addHooper, listStudents, studentName, studentSummary
} from '../lib/db.js'
import { classificationLabel } from '../lib/reports.js'
import { LineChart } from '../components/charts.jsx'
import {
  Badge, Button, Card, Empty, Field, InlineNote, Input, PageHeader, Select
} from '../components/ui.jsx'

const INDICATORS = [
  ['sleep', 'hooper.sleep'],
  ['fatigue', 'hooper.fatigue'],
  ['pain', 'hooper.pain'],
  ['stress', 'hooper.stress']
]

const DESCRIPTOR_KEYS = {
  low: 'hooper.indicator.low',
  moderate: 'hooper.indicator.moderate',
  high: 'hooper.indicator.high',
  severe: 'hooper.indicator.severe',
  // Pain level 7 is explicitly "very severe" with the approved i18n key.
  very_severe: 'hooper.very_severe'
}

function descriptorText(indicator, value, t) {
  const descriptor = hooperIndicatorDescriptor(indicator, value)
  return descriptor ? t(DESCRIPTOR_KEYS[descriptor] || 'common.none') : ''
}

export default function HooperPage() {
  const { db, institutionId, lang, t, mutate, toast, canDo } = useApp()
  const canWrite = canDo('hooper.write')
  const students = listStudents(db, institutionId)
  const [studentId, setStudentId] = useState(students[0]?.id || '')
  const [form, setForm] = useState({ date: todayISO(), sleep: '1', fatigue: '1', pain: '1', stress: '1' })
  const student = students.find(s => s.id === studentId)
  const summary = student ? studentSummary(db, student) : null

  const preview = useMemo(() => hooperTotal({
    sleep: Number(form.sleep),
    fatigue: Number(form.fatigue),
    pain: Number(form.pain),
    stress: Number(form.stress)
  }), [form])

  const trend = useMemo(() => {
    if (!summary) return []
    const points = [...summary.hooper]
      .sort((a, b) => String(a.date).localeCompare(String(b.date)))
      .map(record => ({ date: record.date, value: record.total }))
    return points.length ? [{ name: t('hooper.total'), color: '#a8425a', points }] : []
  }, [summary, t])

  const save = async event => {
    event.preventDefault()
    if (!student) return
    const result = await mutate((draft, actor) => addHooper(draft, actor, {
      studentId: student.id,
      date: form.date,
      sleep: Number(form.sleep),
      fatigue: Number(form.fatigue),
      pain: Number(form.pain),
      stress: Number(form.stress)
    }))
    if (result.ok) toast(t('hooper.saved'))
    else toast(t('hooper.invalid'), 'error')
  }

  return (
    <div className="page">
      <PageHeader title={t('hooper.title')} subtitle={t('hooper.subtitle')} />

      <InlineNote>{t('hooper.scaleNote')} — {t('hooper.indicatorHelp')}</InlineNote>

      <div className="grid-2">
        {canWrite ? <Card title={t('hooper.addAssessment')}>
          <form className="form-stack" onSubmit={save}>
            <Field label={t('hooper.selectStudent')} required>
              <Select value={studentId} onChange={e => setStudentId(e.target.value)}>
                {students.map(item => <option key={item.id} value={item.id}>{studentName(item, lang)} — {item.code}</option>)}
              </Select>
            </Field>
            <Field label={t('hooper.date')} required>
              <Input type="date" value={form.date} onChange={e => setForm({ ...form, date: e.target.value })} />
            </Field>
            {INDICATORS.map(([key, label]) => (
              <Field key={key} label={t(label)} hint={descriptorText(key, form[key], t)}>
                <Select value={form[key]} onChange={e => setForm({ ...form, [key]: e.target.value })}>
                  {[1, 2, 3, 4, 5, 6, 7].map(level => <option key={level} value={level}>{level}</option>)}
                </Select>
                {key === 'pain' && Number(form.pain) === 7 ? (
                  <Badge tone="danger">{t('hooper.very_severe')}</Badge>
                ) : null}
              </Field>
            ))}
            <div className="inline-summary">
              <span>{t('hooper.total')}: <strong>{preview.total ?? '—'}</strong></span>
              <span>{t('hooper.classification')}: <strong>{classificationLabel(preview.classification, lang)}</strong></span>
              <span>{t('hooper.totalRange')}</span>
            </div>
            <Button type="submit" icon={Plus}>{t('hooper.saveAssessment')}</Button>
          </form>
          <p className="muted small">{t('hooper.notMedical')}</p>
        </Card> : null}

        <Card title={t('hooper.trend')}>
          <LineChart series={trend} emptyLabel={t('reports.noCharts')} />
          <p className="muted small">{t('hooper.totalRange')}</p>
        </Card>
      </div>

      <Card title={t('hooper.history')} subtitle={student ? studentName(student, lang) : ''}>
        {!summary || summary.hooper.length === 0 ? <Empty text={t('hooper.noAssessments')} icon={HeartPulse} /> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>{t('common.date')}</th>
                  <th>{t('hooper.sleep')}</th>
                  <th>{t('hooper.fatigue')}</th>
                  <th>{t('hooper.pain')}</th>
                  <th>{t('hooper.stress')}</th>
                  <th>{t('hooper.total')}</th>
                  <th>{t('hooper.classification')}</th>
                </tr>
              </thead>
              <tbody>
                {summary.hooper.map(record => (
                  <tr key={record.id}>
                    <td>{record.date}</td>
                    {[
                      ['sleep', record.sleep],
                      ['fatigue', record.fatigue],
                      ['pain', record.pain],
                      ['stress', record.stress]
                    ].map(([key, value]) => (
                      <td key={key}>
                        {value}<br /><small>{descriptorText(key, value, t)}</small>
                        {key === 'pain' && Number(value) === 7 ? <><br /><Badge tone="danger">{t('hooper.very_severe')}</Badge></> : null}
                      </td>
                    ))}
                    <td><strong>{record.total}</strong></td>
                    <td>
                      <Badge tone={['excellent', 'good'].includes(record.classification) ? 'success' : record.classification === 'moderate' ? 'warning' : 'danger'}>
                        {classificationLabel(record.classification, lang)}
                      </Badge>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Card>
    </div>
  )
}
