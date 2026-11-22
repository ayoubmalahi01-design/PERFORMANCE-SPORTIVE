import React, { useMemo, useState } from 'react'
import {
  Archive, ClipboardList, Pencil, Plus, Search, UserRound, Users
} from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { formatScore } from '../lib/calc.js'
import {
  addStudent, archiveStudent, listStudents, sectionName, studentName,
  studentSummary, updateStudent
} from '../lib/db.js'
import {
  Badge, Button, Card, Empty, Field, Input, Modal, PageHeader, Select
} from '../components/ui.jsx'

const EMPTY_FORM = {
  id: null,
  code: '',
  firstNameAr: '',
  lastNameAr: '',
  firstNameFr: '',
  lastNameFr: '',
  gender: 'male',
  sectionId: '',
  birthDate: ''
}

export default function StudentsPage() {
  const { db, institutionId, lang, t, navigate, mutate, toast, canDo } = useApp()
  const [search, setSearch] = useState('')
  const [sectionFilter, setSectionFilter] = useState('')
  const [genderFilter, setGenderFilter] = useState('')
  const [form, setForm] = useState(null)
  const [error, setError] = useState('')

  const sections = (db.sections || []).filter(s => s.institutionId === institutionId)

  const rows = useMemo(() => {
    const all = listStudents(db, institutionId)
    const term = search.trim().toLowerCase()
    return all
      .filter(student => {
        if (sectionFilter && student.sectionId !== sectionFilter) return false
        if (genderFilter && student.gender !== genderFilter) return false
        if (!term) return true
        return [student.code, studentName(student, lang), studentName(student, 'fr'), studentName(student, 'ar')]
          .some(value => String(value || '').toLowerCase().includes(term))
      })
      .map(student => ({ student, summary: studentSummary(db, student) }))
      .sort((a, b) => a.student.code.localeCompare(b.student.code))
  }, [db, institutionId, search, sectionFilter, genderFilter, lang])

  const openAdd = () => {
    setError('')
    setForm({ ...EMPTY_FORM, sectionId: sections[0]?.id || '' })
  }

  const openEdit = student => {
    setError('')
    setForm({
      id: student.id,
      code: student.code,
      firstNameAr: student.firstNameAr,
      lastNameAr: student.lastNameAr,
      firstNameFr: student.firstNameFr,
      lastNameFr: student.lastNameFr,
      gender: student.gender,
      sectionId: student.sectionId,
      birthDate: student.birthDate || ''
    })
  }

  const save = async event => {
    event.preventDefault()
    setError('')
    const payload = {
      code: form.code,
      firstNameAr: form.firstNameAr,
      lastNameAr: form.lastNameAr,
      firstNameFr: form.firstNameFr,
      lastNameFr: form.lastNameFr,
      gender: form.gender,
      sectionId: form.sectionId,
      birthDate: form.birthDate || null
    }
    const result = await mutate((draft, actor) => (
      form.id
        ? updateStudent(draft, actor, form.id, payload)
        : addStudent(draft, actor, { ...payload, institutionId })
    ))
    if (!result.ok) {
      if (result.error === 'duplicate') setError(t('students.duplicateCode'))
      else if (result.error === 'forbidden') setError(t('errors.forbidden'))
      else setError(t('errors.requiredFields'))
      return
    }
    toast(t('common.saved'))
    setForm(null)
  }

  const archive = async student => {
    if (!window.confirm(t('students.deleteConfirm'))) return
    const result = await mutate((draft, actor) => archiveStudent(draft, actor, student.id))
    if (result.ok) toast(t('common.saved'))
    else toast(t('errors.forbidden'), 'error')
  }

  return (
    <div className="page">
      <PageHeader
        title={t('students.title')}
        subtitle={t('students.subtitle')}
        actions={canDo('students.write') ? (
          <Button icon={Plus} onClick={openAdd}>{t('students.addStudent')}</Button>
        ) : null}
      />

      <Card>
        <div className="toolbar">
          <div className="search-box">
            <Search size={16} />
            <input
              className="input"
              placeholder={t('students.searchPlaceholder')}
              value={search}
              onChange={e => setSearch(e.target.value)}
            />
          </div>
          <Select value={sectionFilter} onChange={e => setSectionFilter(e.target.value)}>
            <option value="">{t('common.allSections')}</option>
            {sections.map(section => (
              <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>
            ))}
          </Select>
          <Select value={genderFilter} onChange={e => setGenderFilter(e.target.value)}>
            <option value="">{t('students.allGenders')}</option>
            <option value="male">{t('common.male')}</option>
            <option value="female">{t('common.female')}</option>
          </Select>
        </div>

        {rows.length === 0 ? <Empty text={t('students.noStudents')} icon={Users} /> : (
          <div className="table-wrap">
            <table className="data-table">
              <thead>
                <tr>
                  <th>{t('students.studentCode')}</th>
                  <th>{t('common.name')}</th>
                  <th>{t('common.section')}</th>
                  <th>{t('common.gender')}</th>
                  <th>{t('students.strengthAvg')}</th>
                  <th>{t('students.navetteAvg')}</th>
                  <th>{t('students.generalAvg')}</th>
                  <th>{t('measurements.bmi')}</th>
                  <th>{t('common.actions')}</th>
                </tr>
              </thead>
              <tbody>
                {rows.map(({ student, summary }) => {
                  // studentSummary sorts measurements newest-first, so index 0 is the latest BMI.
                  const latestMeasurement = summary.measurements[0]
                  return (
                    <tr key={student.id} className="clickable" onClick={() => navigate('student', student.id)}>
                      <td><code>{student.code}</code></td>
                      <td>
                        <div className="cell-person">
                          <UserRound size={16} />
                          <span>{studentName(student, lang)}</span>
                          {summary.notes.length > 0 ? <span className="dot" title={t('common.notes')} /> : null}
                        </div>
                      </td>
                      <td>{sectionName((db.sections || []).find(s => s.id === student.sectionId), lang)}</td>
                      <td>{student.gender === 'male' ? t('common.male') : t('common.female')}</td>
                      <td>{formatScore(summary.performance.strengthAverage)}</td>
                      <td>{formatScore(summary.performance.navetteAverage)}</td>
                      <td>
                        {summary.performance.generalAverage === null
                          ? <Badge tone="warning">{t('students.incomplete')}</Badge>
                          : <strong>{formatScore(summary.performance.generalAverage)}</strong>}
                      </td>
                      <td>{latestMeasurement ? latestMeasurement.bmi : '—'}</td>
                      <td onClick={e => e.stopPropagation()}>
                        <div className="row-actions">
                          <Button size="sm" variant="ghost" icon={ClipboardList} onClick={() => navigate('student', student.id)}>{t('students.viewCard')}</Button>
                          {canDo('students.write') ? (
                            <button className="icon-btn" title={t('common.edit')} onClick={() => openEdit(student)}><Pencil size={15} /></button>
                          ) : null}
                          {canDo('students.delete') ? (
                            <button className="icon-btn danger" title={t('common.delete')} onClick={() => archive(student)}><Archive size={15} /></button>
                          ) : null}
                        </div>
                      </td>
                    </tr>
                  )
                })}
              </tbody>
            </table>
          </div>
        )}
      </Card>

      <Modal
        open={Boolean(form)}
        title={form?.id ? t('students.editStudent') : t('students.addStudent')}
        onClose={() => setForm(null)}
        wide
        footer={(
          <>
            <Button variant="ghost" onClick={() => setForm(null)}>{t('common.cancel')}</Button>
            <Button type="submit" form="student-form">{t('common.save')}</Button>
          </>
        )}
      >
        {form ? (
          <form id="student-form" onSubmit={save} className="form-grid">
            <Field label={t('students.studentCode')} required>
              <Input value={form.code} onChange={e => setForm({ ...form, code: e.target.value })} required />
            </Field>
            <Field label={t('common.section')} required>
              <Select value={form.sectionId} onChange={e => setForm({ ...form, sectionId: e.target.value })} required>
                <option value="">{t('common.select')}</option>
                {sections.map(section => <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>)}
              </Select>
            </Field>
            <Field label={`${t('students.firstName')} (AR)`} required>
              <Input value={form.firstNameAr} onChange={e => setForm({ ...form, firstNameAr: e.target.value })} required />
            </Field>
            <Field label={`${t('students.lastName')} (AR)`} required>
              <Input value={form.lastNameAr} onChange={e => setForm({ ...form, lastNameAr: e.target.value })} required />
            </Field>
            <Field label={`${t('students.firstName')} (FR)`} required>
              <Input value={form.firstNameFr} onChange={e => setForm({ ...form, firstNameFr: e.target.value })} required />
            </Field>
            <Field label={`${t('students.lastName')} (FR)`} required>
              <Input value={form.lastNameFr} onChange={e => setForm({ ...form, lastNameFr: e.target.value })} required />
            </Field>
            <Field label={t('common.gender')} required>
              <Select value={form.gender} onChange={e => setForm({ ...form, gender: e.target.value })}>
                <option value="male">{t('common.male')}</option>
                <option value="female">{t('common.female')}</option>
              </Select>
            </Field>
            <Field label={t('students.birthDate')}>
              <Input type="date" value={form.birthDate} onChange={e => setForm({ ...form, birthDate: e.target.value })} />
            </Field>
            {error ? <div className="form-error span-2">{error}</div> : null}
          </form>
        ) : null}
      </Modal>
    </div>
  )
}
