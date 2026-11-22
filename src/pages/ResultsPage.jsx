import React, { useMemo, useState } from 'react'
import { Download, FileSpreadsheet, Lock } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { formatScore } from '../lib/calc.js'
import {
  listStudents, sectionName, setResultStatus, statusHistoryFor, studentName
} from '../lib/db.js'
import { testLabel } from '../lib/reports.js'
import { downloadXlsx } from '../lib/office.js'
import {
  Badge, Button, Card, Empty, Field, PageHeader, Select
} from '../components/ui.jsx'

export default function ResultsPage() {
  const { db, institutionId, lang, t, mutate, toast, canDo } = useApp()
  const students = listStudents(db, institutionId)
  const sections = (db.sections || []).filter(s => s.institutionId === institutionId)
  const [sectionFilter, setSectionFilter] = useState('')
  const [studentFilter, setStudentFilter] = useState('')
  const [testFilter, setTestFilter] = useState('')

  const rows = useMemo(() => {
    const scopedStudents = students.filter(student => {
      if (sectionFilter && student.sectionId !== sectionFilter) return false
      if (studentFilter && student.id !== studentFilter) return false
      return true
    })
    const ids = new Set(scopedStudents.map(s => s.id))
    return (db.results || [])
      .filter(r => r.institutionId === institutionId && ids.has(r.studentId))
      .filter(r => !testFilter || r.testKey === testFilter)
      .sort((a, b) => `${b.date}${b.recordedAt}`.localeCompare(`${a.date}${a.recordedAt}`))
      .map(result => ({ result, student: scopedStudents.find(s => s.id === result.studentId) }))
      .filter(row => row.student)
  }, [db, institutionId, students, sectionFilter, studentFilter, testFilter])

  const exportRows = async () => {
    const header = [
      t('students.studentCode'), t('common.name'), t('common.section'), t('common.date'),
      t('nav.tests'), t('students.rawResult'), t('students.assignedScore'),
      t('results.mark'), t('results.warning'), t('results.barmeVersion'), t('common.status')
    ]
    const data = rows.map(({ result, student }) => [
      student.code,
      studentName(student, lang),
      sectionName((db.sections || []).find(s => s.id === student.sectionId), lang),
      result.date,
      testLabel(result.testKey, lang),
      result.raw,
      result.score === null ? t('tests.unscored') : result.score,
      result.mark ?? '—',
      result.warning || '—',
      result.barmeVersion ? `SUR20 v${result.barmeVersion} (${result.barmeGender || '—'})` : '—',
      t(result.status === 'exempt' ? 'results.markExempt' : result.status === 'pending' ? 'results.markPending' : 'results.markPerformed')
    ])
    try {
      await downloadXlsx([{
        name: t('results.title'),
        rows: [header, ...data],
        headerRows: 1,
        widths: [16, 24, 18, 14, 24, 14, 16, 14, 18, 20, 14],
        rtl: lang === 'ar'
      }], `resultats-${new Date().toISOString().slice(0, 10)}.xlsx`)
      toast(t('reports.exported'))
    } catch (error) {
      console.error(error)
      toast(t('reports.exportError'), 'error')
    }
  }

  const changeStatus = async (result, status) => {
    const reason = window.prompt(t('results.statusReason')) || ''
    const res = await mutate((draft, actor) => setResultStatus(draft, actor, result.id, status, reason))
    if (res.ok) toast(t('common.saved'))
    else toast(t('errors.forbidden'), 'error')
  }

  return (
    <div className="page">
      <PageHeader
        title={t('results.title')}
        subtitle={t('results.subtitle')}
        actions={canDo('reports.export') ? <Button variant="soft" icon={FileSpreadsheet} onClick={exportRows}>{t('results.export')}</Button> : null}
      />

      <Card>
        <div className="toolbar">
          <Field label={t('common.section')}>
            <Select value={sectionFilter} onChange={e => setSectionFilter(e.target.value)}>
              <option value="">{t('common.allSections')}</option>
              {sections.map(section => <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>)}
            </Select>
          </Field>
          <Field label={t('tests.selectStudent')}>
            <Select value={studentFilter} onChange={e => setStudentFilter(e.target.value)}>
              <option value="">{t('results.allStudents')}</option>
              {students.map(student => <option key={student.id} value={student.id}>{studentName(student, lang)} — {student.code}</option>)}
            </Select>
          </Field>
          <Field label={t('tests.selectTest')}>
            <Select value={testFilter} onChange={e => setTestFilter(e.target.value)}>
              <option value="">{t('results.allTests')}</option>
              {['hold', 'forearm', 'abs', 'navette'].map(key => <option key={key} value={key}>{testLabel(key, lang)}</option>)}
            </Select>
          </Field>
        </div>

        {!canDo('results.write') ? (
          <p className="muted small"><Lock size={14} /> {t('tests.viewOnly')}</p>
        ) : null}

        {rows.length === 0 ? <Empty text={t('results.noResults')} /> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>{t('common.date')}</th>
                  <th>{t('common.name')}</th>
                  <th>{t('nav.tests')}</th>
                  <th>{t('students.rawResult')}</th>
                  <th>{t('students.assignedScore')}</th>
                  <th>{t('results.mark')}</th>
                  <th>{t('results.warning')}</th>
                  <th>{t('results.barmeVersion')}</th>
                  <th>{t('results.status')}</th>
                  <th>{t('common.actions')}</th>
                </tr>
              </thead>
              <tbody>
                {rows.map(({ result, student }) => (
                  <tr key={result.id}>
                    <td>{result.date}</td>
                    <td>{studentName(student, lang)}<br /><small>{student.code}</small></td>
                    <td>
                      {testLabel(result.testKey, lang)}
                      {result.testKey === 'navette' && result.navette ? (
                        <><br /><small>{formatScore(result.navette.speedKmh)} km/h · {formatScore(result.navette.speedMs, 3)} m/s</small></>
                      ) : null}
                    </td>
                    <td>{result.raw}</td>
                    <td>
                      {result.score === null
                        ? <Badge tone="warning">{t('tests.unscored')}</Badge>
                        : <strong>{formatScore(result.score)}</strong>}
                      {result.excluded ? <Badge tone="warning">{t('students.excluded')}</Badge> : null}
                    </td>
                    <td>{result.mark ?? '—'}</td>
                    <td><small>{result.warning || '—'}</small></td>
                    <td>
                      {result.barmeVersion
                        ? <Badge tone="info">SUR20 v{result.barmeVersion} · {result.barmeGender || '—'}</Badge>
                        : <Badge tone="warning">{t('results.versionMissing')}</Badge>}
                    </td>
                    <td>
                      <Badge tone={result.status === 'performed' ? 'success' : result.status === 'pending' ? 'warning' : 'neutral'}>
                        {t(result.status === 'exempt' ? 'results.markExempt' : result.status === 'pending' ? 'results.markPending' : 'results.markPerformed')}
                      </Badge>
                      {statusHistoryFor(db, result.id).length > 0 ? (
                        <details>
                          <summary className="muted small">{t('results.statusHistory')}</summary>
                          {statusHistoryFor(db, result.id).map(entry => (
                            <small key={entry.id} dir="auto">
                              {entry.at} · {entry.previousStatus} → {entry.newStatus}
                              {entry.reason ? ` · ${entry.reason}` : ''}
                            </small>
                          ))}
                        </details>
                      ) : null}
                    </td>
                    <td>
                      {canDo('results.write') ? (
                        <div className="row-actions">
                          <Button size="sm" variant="ghost" onClick={() => changeStatus(result, 'performed')}>{t('results.markPerformed')}</Button>
                          <Button size="sm" variant="ghost" onClick={() => changeStatus(result, 'pending')}>{t('results.markPending')}</Button>
                          <Button size="sm" variant="ghost" onClick={() => changeStatus(result, 'exempt')}>{t('results.markExempt')}</Button>
                        </div>
                      ) : <span className="muted">—</span>}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <p className="muted small">{t('results.historical')} · {t('results.unscoredNotice')}</p>
      </Card>
    </div>
  )
}
