import test from 'node:test'
import assert from 'node:assert/strict'

import { buildPdf } from '../src/lib/office.js'
import { can } from '../src/lib/permissions.js'
import { addResult, buildSeed } from '../src/lib/db.js'
import { installSur20 } from './_fixtures.mjs'
import {
  buildGroupReport,
  buildInstitutionReport,
  exportGroupXlsx,
  exportInstitutionCsv,
  exportStudentCsv
} from '../src/lib/reports.js'

async function fixture() {
  const db = await buildSeed()
  const director = db.users.find(user => user.id === 'u-director')
  const otherManager = db.users.find(user => user.id === 'u-manager2')
  const supervisor = db.users.find(user => user.id === 'u-super')
  const coach = db.users.find(user => user.id === 'u-coach')
  installSur20(db, director, 'inst-main')
  installSur20(db, otherManager, 'inst-second')
  for (const [testKey, raw] of [['hold', 22], ['forearm', 22], ['abs', 22], ['navette', 8]]) {
    addResult(db, director, { studentId: 'st-1', testKey, date: '2026-03-01', raw, shuttles: 8 })
  }
  addResult(db, otherManager, { studentId: 'st-7', testKey: 'hold', date: '2026-03-01', raw: 10 })
  return { db, director, otherManager, supervisor, coach }
}

test('institution report includes only the requested institution and its sections', async () => {
  const { db, director, supervisor } = await fixture()
  const report = buildInstitutionReport(db, 'inst-main', 'en', { actor: director })

  assert.equal(report.institutionId, 'inst-main')
  assert.equal(report.counts.studentsIncluded, 6)
  assert.ok(report.students.every(card => card.student.id !== 'st-7' && card.student.id !== 'st-8'))
  assert.ok(report.sections.every(section => ['sec-1', 'sec-2'].includes(section.id)))
  assert.equal(report.group.denominator, report.students.length)
  assert.ok(report.chartData.sections.every(section => ['Section 1', 'Section 2'].includes(section.label)))

  assert.throws(
    () => buildInstitutionReport(db, 'inst-second', 'en', { actor: director }),
    /forbidden/
  )
  assert.throws(
    () => buildInstitutionReport(db, 'inst-main', 'en', { actor: supervisor }),
    /forbidden/
  )

  const scopedSupervisor = { ...supervisor, institutionAccess: ['inst-main'] }
  const scoped = buildInstitutionReport(db, 'inst-main', 'en', {
    actor: scopedSupervisor,
    override: 'inst-main'
  })
  assert.equal(scoped.institutionId, 'inst-main')
  assert.throws(
    () => buildInstitutionReport(db, 'inst-second', 'en', {
      actor: scopedSupervisor,
      override: 'inst-second'
    }),
    /forbidden/
  )
})

test('export entry points reject missing rights, missing actor and cross-institution students', async () => {
  const { db, director, coach } = await fixture()
  const students = db.students.filter(student => student.institutionId === 'inst-main')
  const student = students.find(item => item.id === 'st-1')
  const foreign = db.students.find(item => item.id === 'st-7')

  assert.equal(can(coach, 'reports.view'), true)
  assert.equal(can(coach, 'reports.export'), false)

  assert.throws(() => exportStudentCsv(db, student, 'en', {}), /forbidden/)
  assert.throws(() => exportStudentCsv(db, student, 'en', { actor: coach }), /forbidden/)
  await assert.rejects(
    () => exportGroupXlsx(db, students, 'en', { actor: coach, institutionId: 'inst-main' }),
    /forbidden/
  )
  await assert.rejects(
    () => exportGroupXlsx(db, [student, foreign], 'en', { actor: director, institutionId: 'inst-main' }),
    /cross-institution/
  )
  await assert.rejects(
    () => exportGroupXlsx(db, [foreign], 'en', { actor: director, institutionId: 'inst-main' }),
    /cross-institution/
  )
  await assert.rejects(
    () => exportGroupXlsx(db, students, 'en', { actor: director, institutionId: 'inst-second' }),
    /forbidden/
  )

  // An authorised director export must build successfully (downloadBytes is a
  // no-op under Node, but report assembly and serialisation still run).
  assert.doesNotThrow(
    () => exportInstitutionCsv(db, 'inst-main', 'en', { actor: director })
  )
})

test('group report exposes explicit complete, incomplete and denominator counts', async () => {
  const { db, director } = await fixture()
  const students = db.students.filter(student => student.institutionId === 'inst-main')
  const report = buildGroupReport(db, students, 'en', {
    actor: director,
    institutionId: 'inst-main'
  })

  assert.equal(report.group.denominator, students.length)
  assert.equal(report.group.completeCount, 1)
  assert.equal(report.group.incompleteCount, students.length - 1)
  assert.equal(report.group.completeCount + report.group.incompleteCount, report.group.denominator)
  assert.equal(report.students.length, report.group.denominator)
  assert.equal(report.incompleteStudents.length, report.group.incompleteCount)
})

// A tiny JPEG (1x1, SOI ... EOI) used only to exercise the PDF byte writer.
// Canvas rasterisation itself is browser-only and is not exercised here.
const TINY_JPEG_BASE64 = '/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwcJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPDIzNP/bAEMBCQkJDAsMGA0NGDIeHjc5NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2Njf/wAALCAABAAEBAREA/8QAFAABAQAAAAAAAAAAAAAAAAAAAAv/xAAUEAEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AmAA//9k='

test('buildPdf emits a valid PDF skeleton with image XObjects and a correct xref', () => {
  const jpeg = Uint8Array.from(Buffer.from(TINY_JPEG_BASE64, 'base64'))
  assert.equal(jpeg[0], 0xff)
  assert.equal(jpeg[1], 0xd8)
  assert.equal(jpeg[jpeg.length - 2], 0xff)
  assert.equal(jpeg[jpeg.length - 1], 0xd9)

  const bytes = buildPdf([{ jpeg, width: 1, height: 1 }], 'تقرير')
  const text = Buffer.from(bytes).toString('latin1')

  assert.ok(bytes instanceof Uint8Array)
  assert.match(text, /^%PDF-1\.4/)
  assert.match(text, /\/Type \/Catalog/)
  assert.match(text, /\/Type \/Pages \/Count 1/)
  assert.match(text, /\/Type \/Page\b/)
  assert.match(text, /\/Subtype \/Image/)
  assert.match(text, /\/Filter \/DCTDecode/)
  assert.match(text, new RegExp(`/Length ${jpeg.length}`))
  assert.match(text, /\/Im1 Do/)
  assert.match(text, /\/Title <FEFF[0-9A-F]+>/)
  assert.ok(Buffer.from(bytes).includes(Buffer.from(jpeg)), 'JPEG bytes must be embedded verbatim')

  const match = text.match(/startxref\n(\d+)/)
  assert.ok(match)
  const xrefOffset = Number(match[1])
  assert.equal(text.slice(xrefOffset, xrefOffset + 4), 'xref')
  assert.match(text.slice(xrefOffset), /0000000000 65535 f/)
  assert.ok(text.trimEnd().endsWith('%%EOF'))

  const multiPage = Buffer.from(
    buildPdf([
      { jpeg, width: 1, height: 1 },
      { jpeg, width: 1, height: 1 }
    ], 'Two pages')
  ).toString('latin1')
  assert.match(multiPage, /\/Type \/Pages \/Count 2/)
  assert.match(multiPage, /\/Im1 Do/)
  assert.match(multiPage, /\/Im1 Do/)
})
