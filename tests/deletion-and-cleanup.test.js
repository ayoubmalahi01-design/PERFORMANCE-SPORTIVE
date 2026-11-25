import test from 'node:test'
import assert from 'node:assert/strict'

import {
  addProgram,
  addResult,
  archiveProgram,
  archiveTrainingYear,
  auditFor,
  buildSeed,
  closeTrainingYear,
  permanentlyDeleteProgram,
  permanentlyDeleteTrainingYear,
  removeAmbiguousBarmeValues,
  replaceProgram,
  requestTrainingYearDeletion
} from '../src/lib/db.js'
import { installSur20 } from './_fixtures.mjs'

function user(db, id) {
  return db.users.find(item => item.id === id)
}

function programFile(overrides = {}) {
  return {
    title: 'Programme de test',
    description: 'Synthetic fixture',
    fileName: 'programme.pdf',
    mimeType: 'application/pdf',
    size: 1024,
    dataUrl: 'data:application/pdf;base64,JVBERi0xLjQK',
    ...overrides
  }
}

test('program archive stays reversible until an explicit permanent deletion', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const created = addProgram(db, director, { institutionId: 'inst-main', ...programFile() })
  assert.equal(created.ok, true)

  const archived = archiveProgram(db, director, created.program.id)
  assert.equal(archived.ok, true)
  const stored = db.programs.find(item => item.id === created.program.id)
  assert.equal(stored.archived, true)
  assert.ok(stored.archivedAt)
  assert.equal(stored.archivedBy, director.id)
  assert.equal(db.programHistoryArchives.length, 0, 'archiving is not a permanent deletion')
  assert.equal(archiveProgram(db, director, created.program.id).error, 'archived')

  const deleted = permanentlyDeleteProgram(db, director, created.program.id, {
    confirmation: 'PERMANENT_DELETE',
    reason: 'replaced by a newer programme'
  })
  assert.equal(deleted.ok, true)
  assert.deepEqual(deleted.affectedFiles, ['programme.pdf'])
  assert.equal(db.programs.some(item => item.id === created.program.id), false)
  assert.equal(db.programHistoryArchives.length, 1)
  assert.equal(db.programHistoryArchives[0].programId, created.program.id)
  assert.equal(db.programHistoryArchives[0].institutionId, 'inst-main')
  assert.equal(db.programHistoryArchives[0].version, 1)
  assert.equal(db.programHistoryArchives[0].fileName, 'programme.pdf')
  assert.equal(db.programHistoryArchives[0].deletedBy, director.id)
  assert.equal(db.programHistoryArchives[0].reason, 'replaced by a newer programme')
  assert.equal(auditFor(db, 'inst-main').some(entry => entry.action === 'permanent_delete' && entry.entityId === created.program.id), true)
})

test('permanent program deletion requires director or admin, exact confirmation and institution scope', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const admin = user(db, 'u-admin')
  const coach = user(db, 'u-coach')
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')
  const otherDirector = user(db, 'u-manager2')
  const created = addProgram(db, director, { institutionId: 'inst-main', ...programFile() })
  const foreign = addProgram(db, otherDirector, {
    institutionId: 'inst-second',
    ...programFile({ fileName: 'foreign.pdf', title: 'Programme étranger' })
  })
  assert.equal(created.ok, true)
  assert.equal(foreign.ok, true)
  const confirmation = { confirmation: 'PERMANENT_DELETE' }

  for (const actor of [coach, supervisor]) {
    assert.equal(permanentlyDeleteProgram(db, actor, created.program.id, confirmation).error, 'forbidden')
  }
  assert.equal(permanentlyDeleteProgram(db, director, created.program.id, { confirmation: 'DELETE' }).error, 'confirmation')
  assert.equal(permanentlyDeleteProgram(db, director, created.program.id, {}).error, 'confirmation')
  assert.equal(permanentlyDeleteProgram(db, director, 'missing-program', confirmation).error, 'notfound')
  assert.equal(permanentlyDeleteProgram(db, director, foreign.program.id, confirmation).error, 'forbidden')
  assert.equal(db.programs.some(item => item.id === created.program.id), true)
  assert.equal(db.programHistoryArchives.length, 0)

  assert.equal(permanentlyDeleteProgram(db, admin, created.program.id, confirmation).ok, true)
  assert.equal(db.programs.some(item => item.id === created.program.id), false)
  assert.equal(db.programHistoryArchives.length, 1)
})

test('permanent program deletion keeps superseded versions and lineage in the historical archive', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const first = addProgram(db, director, {
    institutionId: 'inst-main',
    ...programFile({ fileName: 'v1.pdf', title: 'Programme v1' })
  })
  assert.equal(first.ok, true)
  const second = replaceProgram(db, director, first.program.id, programFile({
    fileName: 'v2.pdf',
    title: 'Programme v2',
    fileNameFr: 'v2-fr.pdf'
  }))
  assert.equal(second.ok, true)
  assert.equal(second.program.version, 2)
  second.program.fileNameFr = 'v2-fr.pdf'

  const deleted = permanentlyDeleteProgram(db, director, second.program.id, {
    confirmation: 'PERMANENT_DELETE',
    reason: 'version 2 withdrawn'
  })
  assert.equal(deleted.ok, true)
  assert.deepEqual(deleted.affectedFiles, ['v2.pdf', 'v2-fr.pdf'])
  assert.equal(db.programs.some(item => item.id === second.program.id), false)

  const retained = db.programs.find(item => item.id === first.program.id)
  assert.equal(retained.archived, true)
  assert.equal(retained.replacedBy, second.program.id)

  const archive = db.programHistoryArchives.find(item => item.programId === second.program.id)
  assert.ok(archive)
  assert.equal(archive.replacesId, first.program.id)
  assert.equal(archive.version, 2)
  assert.equal(archive.fileName, 'v2.pdf')
  assert.equal(archive.reason, 'version 2 withdrawn')
  assert.equal(archive.dataUrl, undefined, 'the deleted file payload is not retained in metadata')
})

test('year deletion requests are non-destructive and active years cannot be permanently deleted', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const admin = user(db, 'u-admin')
  const coach = user(db, 'u-coach')
  const year = db.trainingYears.find(item => item.id === 'year-main-demo')
  const confirmation = { confirmation: 'PERMANENT_DELETE' }

  assert.equal(permanentlyDeleteTrainingYear(db, admin, year.id, confirmation).error, 'forbidden')
  assert.equal(permanentlyDeleteTrainingYear(db, coach, year.id, confirmation).error, 'forbidden')
  assert.equal(permanentlyDeleteTrainingYear(db, director, year.id, { confirmation: 'DELETE' }).error, 'confirmation')
  assert.equal(permanentlyDeleteTrainingYear(db, director, year.id, confirmation).error, 'active_year')

  assert.equal(requestTrainingYearDeletion(db, coach, year.id).error, 'forbidden')
  assert.equal(requestTrainingYearDeletion(db, director, year.id).error, 'active_year')
  assert.equal(closeTrainingYear(db, director, year.id).ok, true)
  const requested = requestTrainingYearDeletion(db, director, year.id)
  assert.equal(requested.ok, true)
  assert.equal(year.deletionPending, true)
  assert.equal(year.deletionRequestedBy, director.id)
  assert.equal(db.trainingYears.some(item => item.id === year.id), true)
  assert.equal(db.yearHistoryArchives.length, 0)
  assert.equal(requestTrainingYearDeletion(db, director, 'missing-year').error, 'notfound')
})

test('director-only permanent year deletion preserves all linked historical records', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  installSur20(db, director)
  const yearId = 'year-main-demo'
  const result = addResult(db, director, {
    institutionId: 'inst-main',
    trainingYearId: yearId,
    studentId: 'st-1',
    testKey: 'hold',
    raw: 22,
    date: '2026-03-01'
  })
  assert.equal(result.ok, true)
  db.attendance.push({ id: 'att-history', institutionId: 'inst-main', trainingYearId: yearId, studentId: 'st-1', date: '2026-03-01', status: 'present' })
  db.hooper.push({ id: 'hooper-history', institutionId: 'inst-main', trainingYearId: yearId, studentId: 'st-1', date: '2026-03-01', sleep: 2, fatigue: 2, pain: 2, stress: 2 })

  const archived = archiveTrainingYear(db, director, yearId)
  assert.equal(archived.ok, true)
  assert.equal(archived.year.status, 'archived')
  assert.equal(archived.year.archived, true)
  assert.equal(permanentlyDeleteTrainingYear(db, director, yearId, { confirmation: 'PERMANENT_DELETE' }).error, 'deletion_not_requested')
  assert.equal(requestTrainingYearDeletion(db, director, yearId).ok, true)

  const relatedBefore = {
    students: db.students.filter(item => item.trainingYearId === yearId).length,
    results: db.results.filter(item => item.trainingYearId === yearId).length,
    attendance: db.attendance.filter(item => item.trainingYearId === yearId).length,
    hooper: db.hooper.filter(item => item.trainingYearId === yearId).length,
    measurements: (db.measurements || []).filter(item => item.trainingYearId === yearId).length,
    sessions: (db.sessions || []).filter(item => item.trainingYearId === yearId).length,
    reports: (db.reports || []).filter(item => item.trainingYearId === yearId).length
  }
  assert.ok(relatedBefore.results >= 1, 'the linked historical result is counted')
  assert.ok(relatedBefore.attendance >= 1, 'the linked historical attendance is counted')
  assert.ok(relatedBefore.hooper >= 1, 'the linked historical Hooper record is counted')

  const deleted = permanentlyDeleteTrainingYear(db, director, yearId, {
    confirmation: 'PERMANENT_DELETE',
    reason: 'year closed'
  })
  assert.equal(deleted.ok, true)
  assert.deepEqual(deleted.relatedRecordCounts, relatedBefore)
  assert.equal(db.trainingYears.some(item => item.id === yearId), false)

  const archive = db.yearHistoryArchives.find(item => item.deletedYearId === yearId)
  assert.ok(archive)
  assert.equal(archive.institutionId, 'inst-main')
  assert.equal(archive.status, 'archived')
  assert.equal(archive.archived, true)
  assert.equal(archive.historicalRecordsPreserved, true)
  assert.deepEqual(archive.relatedRecordCounts, relatedBefore)
  assert.equal(archive.reason, 'year closed')
  assert.ok(archive.deletedAt)
  assert.equal(archive.deletedBy, director.id)

  assert.equal(db.results.some(item => item.id === result.result.id), true)
  assert.equal(db.results.find(item => item.id === result.result.id).trainingYearId, yearId, 'historical results keep their original year')
  assert.equal(db.attendance.some(item => item.id === 'att-history'), true)
  assert.equal(db.hooper.some(item => item.id === 'hooper-history'), true)
  assert.equal(auditFor(db, 'inst-main').some(entry =>
    entry.action === 'permanent_delete' && entry.entity === 'training_year' && entry.entityId === yearId
  ), true)
})

test('ambiguous BARÈME cleanup removes only demonstrably invalid active values and documents each removal', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const coach = user(db, 'u-coach')
  const barmes = installSur20(db, director)
  const active = barmes.male
  const archived = barmes.female

  archived.active = false
  archived.archived = true
  archived.levels.hold[10] = -99

  active.levels.hold[10] = -5
  active.levels.abs[9] = 20
  active.levels.abs[10] = 20
  const resultSnapshot = JSON.stringify(db.results)
  const archivedSnapshot = JSON.stringify(archived.levels)

  assert.equal(removeAmbiguousBarmeValues(db, coach, { institutionId: 'inst-main' }).error, 'forbidden')
  assert.equal(removeAmbiguousBarmeValues(db, director, { institutionId: 'inst-second' }).error, 'forbidden')
  assert.equal(removeAmbiguousBarmeValues(db, director, { institutionId: 'inst-main', barmeId: 'unknown' }).removed.length, 0)

  const cleaned = removeAmbiguousBarmeValues(db, director, { institutionId: 'inst-main', barmeId: active.id })
  assert.equal(cleaned.ok, true)
  assert.equal(cleaned.removed.length, 3)
  assert.deepEqual(
    new Set(cleaned.removed.map(item => item.reason)),
    new Set(['invalid_or_contradictory_active_cell'])
  )
  assert.ok(cleaned.removed.some(item => item.testKey === 'hold' && item.mark === 10 && item.value === -5))
  assert.ok(cleaned.removed.some(item => item.testKey === 'abs' && item.mark === 9 && item.value === 20))
  assert.ok(cleaned.removed.some(item => item.testKey === 'abs' && item.mark === 10 && item.value === 20))

  assert.equal(active.levels.hold[10], null)
  assert.equal(active.levels.abs[9], null)
  assert.equal(active.levels.abs[10], null, 'both sides of a contradictory pair are ambiguous')
  assert.equal(active.levels.hold[9], 20, 'valid neighbouring cells are preserved')
  assert.equal(active.levels.hold[11], 24, 'valid neighbouring cells are preserved')
  assert.equal(JSON.stringify(archived.levels), archivedSnapshot, 'archived BARÈME values are never changed')
  assert.equal(JSON.stringify(db.results), resultSnapshot, 'historical results are never changed')

  const cleanup = db.ambiguousBarmeCleanupLog.find(item => item.id === cleaned.cleanupId)
  assert.ok(cleanup)
  assert.equal(cleanup.institutionId, 'inst-main')
  assert.equal(cleanup.actorId, director.id)
  assert.equal(cleanup.removed.length, 3)
  assert.equal(auditFor(db, 'inst-main').some(entry => entry.action === 'remove_ambiguous_barme_values' && entry.entityId === active.id), true)

  const secondPass = removeAmbiguousBarmeValues(db, director, { institutionId: 'inst-main', barmeId: active.id })
  assert.equal(secondPass.removed.length, 0)
  assert.equal(secondPass.note, 'no_ambiguous_active_values_found')
})

test('ambiguous legacy BARÈME rows are cleaned without touching archived history', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const active = {
    id: 'legacy-active',
    institutionId: 'inst-main',
    gender: 'male',
    version: 3,
    active: true,
    archived: false,
    rows: [
      { forearm: 10, navette: 1, hold: 10, abs: 10, assigned: 'abc' },
      { forearm: 20, navette: 2, hold: 20, abs: 20, assigned: 8 },
      { forearm: 20, navette: 3, hold: 30, abs: 30, assigned: 12 }
    ]
  }
  const archived = {
    id: 'legacy-archived',
    institutionId: 'inst-main',
    gender: 'male',
    version: 2,
    active: false,
    archived: true,
    rows: [{ forearm: 10, navette: 1, hold: 10, abs: 10, assigned: 'invalid-but-historical' }]
  }
  db.barmes.push(active, archived)
  const archivedSnapshot = JSON.stringify(archived.rows)

  const cleaned = removeAmbiguousBarmeValues(db, director, { institutionId: 'inst-main', barmeId: active.id })
  assert.equal(cleaned.ok, true)
  assert.equal(cleaned.removed.length, 3)
  assert.ok(cleaned.removed.some(item => item.reason === 'invalid_assigned_score' && item.value === 'abc'))
  assert.equal(cleaned.removed.filter(item => item.reason === 'contradictory_duplicate_threshold').length, 2)
  assert.equal(active.rows[0].assigned, null)
  assert.equal(active.rows[1].assigned, null)
  assert.equal(active.rows[2].assigned, null)
  assert.equal(JSON.stringify(archived.rows), archivedSnapshot, 'archived legacy rows stay unchanged')
})
