import test from 'node:test'
import assert from 'node:assert/strict'

import {
  DEMO_PASSWORD,
  INVITATION_TTL_MS,
  MEMBERSHIP_STATUSES,
  activeTrainingYear,
  addHooper,
  addSession,
  addMeasurement,
  approveMembership,
  assertInstitutionAccess,
  buildSeed,
  cancelInvitation,
  createInvitation,
  institutionIdFor,
  invitationForToken,
  invitationsForActor,
  normalizeDB,
  pendingMembersForActor,
  rejectMembership,
  resendInvitation,
  saveAttendance,
  studentById,
  acceptInvitation
} from '../src/lib/db.js'
import {
  COACH_INSTITUTIONAL_WRITE_EXCEPTIONS,
  COACH_PRIVATE_ACTIONS,
  LEGACY_BLOCKED_ACTIONS,
  PERMISSIONS,
  ROLE_KEYS,
  ROLE_LABEL_KEYS,
  can,
  canAccessInstitution,
  canInviteRole,
  isInstitutionRole,
  isMembershipActive,
  isPlatformSupervisor,
  isPlatformOwner,
  mutationInstitutionId,
  normalizeRole,
  visibleInstitutionIds
} from '../src/lib/permissions.js'
import { makeT, translations } from '../src/lib/i18n.js'

function user(db, id) {
  return db.users.find(item => item.id === id)
}

test('only four official roles exist and manager has no visible role choice', () => {
  assert.deepEqual([...ROLE_KEYS], ['platform_owner', 'director', 'admin', 'coach'])
  assert.deepEqual(Object.keys(PERMISSIONS), [...ROLE_KEYS])
  assert.deepEqual(Object.keys(ROLE_LABEL_KEYS), [...ROLE_KEYS])
  assert.equal(ROLE_KEYS.includes('manager'), false)
  assert.equal(ROLE_LABEL_KEYS.manager, undefined)
  assert.equal(translations.en['role.manager'], undefined, 'no translated manager role is exposed')
  assert.equal(makeT('en')('role.manager'), 'role.manager', 'missing key is never presented as a role label')
  assert.deepEqual(LEGACY_BLOCKED_ACTIONS, {}, 'legacy per-role blocking is retired')
  assert.equal(Object.isFrozen(LEGACY_BLOCKED_ACTIONS), true)

  assert.equal(normalizeRole('manager'), 'director')
  assert.equal(normalizeRole('director'), 'director')
  assert.equal(normalizeRole('supervisor'), 'platform_owner')
  assert.equal(can({ id: 'not-owner', email: 'other@example.com', role: 'platform_owner' }, 'platform.users.write'), false)
  assert.equal(normalizeRole('unknown'), 'unknown')
  const owner = { id: 'beb2a281-9927-4de3-a791-5d734efe84c4', email: 'ayoubmalleh772@gmail.com', role: 'platform_owner' }
  assert.equal(isPlatformOwner(owner), true)
  assert.equal(isPlatformOwner({ ...owner, id: 'different-user' }), false)
  assert.equal(isPlatformOwner({ ...owner, email: 'someone@example.com' }), false)
})

test('legacy manager records normalize to director while keeping identity and metadata', async () => {
  const db = await buildSeed()
  const legacy = {
    id: 'legacy-manager-1',
    email: 'legacy.manager@demo.tn',
    name: 'Legacy Manager',
    role: 'manager',
    institutionId: 'inst-main',
    institutionAccess: ['inst-second'],
    membershipStatus: 'active'
  }
  db.users.push(legacy)

  normalizeDB(db)

  assert.equal(legacy.role, 'director')
  assert.equal(legacy.id, 'legacy-manager-1', 'identifier is preserved')
  assert.equal(legacy.email, 'legacy.manager@demo.tn', 'email is preserved')
  assert.equal(legacy.name, 'Legacy Manager')
  assert.equal(legacy.institutionId, 'inst-main')
  assert.deepEqual(legacy.institutionAccess, ['inst-second'])
  assert.equal(legacy.legacyRole, 'manager')
  assert.equal(legacy.roleNormalizedFrom, 'manager')
  assert.ok(legacy.roleNormalizedAt)
  assert.equal(can(legacy, 'years.write'), true, 'director rights apply after normalization')
  assert.equal(canInviteRole(legacy, 'admin', 'inst-main'), true)
  assert.equal(canInviteRole(legacy, 'director', 'inst-main'), false)
  assert.equal(ROLE_KEYS.includes(legacy.role), true)

  const audit = db.audit.find(entry => entry.action === 'normalize_role')
  assert.ok(audit)
  assert.deepEqual(audit.oldValue, { legacyManagerAccounts: 1 })
  assert.deepEqual(audit.newValue, { role: 'director', accounts: 1 })
})

test('coach can log own sessions, attendance and Hooper, view audit, and keep a private notebook', async () => {
  const db = await buildSeed()
  const coach = user(db, 'u-coach')
  const year = activeTrainingYear(db, 'inst-main')

  assert.deepEqual([...COACH_INSTITUTIONAL_WRITE_EXCEPTIONS], ['hooper.write', 'attendance.write', 'sessions.write'])
  assert.deepEqual([...COACH_PRIVATE_ACTIONS], ['notebook.write'])
  assert.equal(can(coach, 'hooper.write'), true)
  assert.equal(can(coach, 'attendance.write'), true)
  assert.equal(can(coach, 'sessions.write'), true)
  assert.equal(can(coach, 'audit.read'), true)
  assert.equal(can(coach, 'notebook.write'), true)
  assert.equal(can(coach, 'reports.view'), true)
  assert.equal(can(coach, 'years.view'), true)
  for (const action of PERMISSIONS.director) {
    if (['hooper.write', 'attendance.write', 'sessions.write', 'audit.read', 'reports.view', 'years.view'].includes(action)) continue
    assert.equal(can(coach, action), false, `coach must not inherit director action ${action}`)
  }
  for (const action of ['platform.users.write', 'platform.invitations.write', 'platform.audit.read']) {
    assert.equal(can(coach, action), false)
  }

  const hooper = addHooper(db, coach, {
    studentId: 'st-1', date: '2026-03-01', trainingYearId: year.id,
    sleep: 2, fatigue: 2, pain: 2, stress: 2
  })
  assert.equal(hooper.ok, true)
  const attendance = saveAttendance(db, coach, {
    date: '2026-03-01', sectionId: 'sec-1', trainingYearId: year.id,
    records: [{ studentId: 'st-1', status: 'present' }]
  })
  assert.equal(attendance.ok, true)
  const session = addSession(db, coach, {
    date: '2026-03-01', sectionId: 'sec-1', trainingYearId: year.id, start: '08:00', end: '09:00'
  })
  assert.equal(session.ok, true)
  assert.equal(session.session.coachId, coach.id)
  assert.equal(session.session.coachName, coach.name)
  assert.equal(addMeasurement(db, coach, {
    studentId: 'st-1', date: '2026-03-01', weightKg: 50, heightCm: 160
  }).error, 'forbidden', 'measurements are not a coach write exception')
})

test('director, admin and supervisor boundaries remain exact', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const admin = user(db, 'u-admin')
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')

  for (const action of ['years.write', 'tests.cancel', 'institutions.write', 'invitations.write', 'users.write', 'results.write']) {
    assert.equal(can(director, action), true, `director must have ${action}`)
  }
  for (const action of ['platform.institutions.write', 'platform.users.write', 'platform.audit.read', 'notebook.write']) {
    assert.equal(can(director, action), false)
  }

  for (const action of ['bulk.write', 'users.write', 'invitations.write', 'results.write', 'barme.write']) {
    assert.equal(can(admin, action), true, `admin must have ${action}`)
  }
  for (const action of ['years.write', 'tests.cancel', 'institutions.write', 'notebook.write']) {
    assert.equal(can(admin, action), false)
  }

  for (const action of ['platform.institutions.write', 'platform.users.write', 'platform.invitations.write', 'platform.audit.read', 'programs.write', 'reports.view', 'years.view']) {
    assert.equal(can(supervisor, action), true, `supervisor must have ${action}`)
  }
  for (const action of ['students.write', 'results.write', 'barme.write', 'users.write', 'invitations.write', 'notebook.write', 'tests.cancel', 'years.write']) {
    assert.equal(can(supervisor, action), false)
  }
  assert.equal(isPlatformSupervisor(supervisor), true)
  assert.equal(isInstitutionRole(supervisor), false)
  assert.equal(isInstitutionRole(director), true)
  assert.equal(isMembershipActive(director), true)
})

test('invitation authority cannot delegate upward or cross institutions', async () => {
  const db = await buildSeed()
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')
  const director = user(db, 'u-director')
  const admin = user(db, 'u-admin')
  const coach = user(db, 'u-coach')

  for (const role of ['director', 'admin', 'coach']) {
    assert.equal(canInviteRole(supervisor, role, 'inst-main'), true)
  }
  assert.equal(canInviteRole(supervisor, 'platform_owner', 'inst-main'), false)
  assert.equal(canInviteRole(supervisor, 'manager', 'inst-main'), true, 'legacy manager maps to director')
  assert.equal(canInviteRole(supervisor, 'unknown', 'inst-main'), false)

  assert.equal(canInviteRole(director, 'admin', 'inst-main'), true)
  assert.equal(canInviteRole(director, 'coach', 'inst-main'), true)
  assert.equal(canInviteRole(director, 'director', 'inst-main'), false)
  assert.equal(canInviteRole(director, 'coach', 'inst-second'), false)
  assert.equal(canInviteRole(admin, 'coach', 'inst-main'), true)
  assert.equal(canInviteRole(admin, 'admin', 'inst-main'), false)
  assert.equal(canInviteRole(admin, 'coach', 'inst-second'), false)
  assert.equal(canInviteRole(coach, 'coach', 'inst-main'), false)

  const pendingSupervisor = { ...supervisor, membershipStatus: 'pending' }
  assert.equal(canInviteRole(pendingSupervisor, 'coach', 'inst-main'), false)
  assert.equal(isMembershipActive(pendingSupervisor), false)
  assert.deepEqual(MEMBERSHIP_STATUSES, ['pending', 'active', 'rejected'])
})

test('invitations persist only a token hash and expose the raw token once', async () => {
  const db = await buildSeed()
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')
  const created = await createInvitation(db, supervisor, {
    email: 'New.Director@Demo.tn', name: 'New Director', role: 'manager', institutionId: 'inst-main'
  })

  assert.equal(created.ok, true)
  assert.match(created.token, /^[0-9a-f]{64}$/)
  assert.equal(created.invitation.role, 'director', 'legacy invited role is normalized')
  assert.equal(created.invitation.email, 'new.director@demo.tn')
  assert.equal(created.invitation.status, 'sent')
  assert.equal(created.invitation.tokenHash, undefined, 'the hash is not returned to callers')
  assert.match(db.invitations[0].tokenHash, /^[0-9a-f]{64}$/)
  assert.notEqual(db.invitations[0].tokenHash, created.token)
  assert.equal(JSON.stringify(db).includes(created.token), false, 'the raw token is never stored')
  assert.equal(created.inviteUrl.includes(created.token), true)
  assert.equal((await invitationForToken(db, created.token)).id, created.invitation.id)
  assert.equal(await invitationForToken(db, 'not-the-token'), null)
  assert.ok(Math.abs(Date.parse(created.invitation.expiresAt) - Date.parse(created.invitation.createdAt) - INVITATION_TTL_MS) < 1000)
  assert.equal(INVITATION_TTL_MS, 7 * 24 * 60 * 60 * 1000)
})

test('expired invitations cannot be resolved for acceptance', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const created = await createInvitation(db, director, {
    email: 'expired@demo.tn', name: 'Expired User', role: 'coach'
  })
  assert.equal(created.ok, true)
  const stored = db.invitations[0]
  stored.expiresAt = new Date(Date.now() - 1000).toISOString()

  const resolved = await invitationForToken(db, created.token)
  assert.equal(resolved.status, 'expired')
  const accepted = await acceptInvitation(db, created.token, { password: DEMO_PASSWORD })
  assert.deepEqual({ ok: accepted.ok, error: accepted.error }, { ok: false, error: 'expired' })
  assert.equal(db.users.some(item => item.email === 'expired@demo.tn'), false)
})

test('resending an invitation rotates the token and invalidates the previous one', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const created = await createInvitation(db, director, {
    email: 'rotate@demo.tn', name: 'Rotate User', role: 'coach'
  })
  const oldHash = db.invitations[0].tokenHash

  const resent = await resendInvitation(db, director, created.invitation.id)
  assert.equal(resent.ok, true)
  assert.notEqual(resent.token, created.token)
  assert.notEqual(db.invitations[0].tokenHash, oldHash)
  assert.equal(await invitationForToken(db, created.token), null)
  assert.equal((await invitationForToken(db, resent.token)).id, created.invitation.id)
  assert.equal(db.invitations[0].status, 'sent')
  assert.ok(db.audit.some(entry => entry.action === 'invitation_resend'))
})

test('cancelling an invitation removes its token and blocks further use', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const created = await createInvitation(db, director, {
    email: 'cancel@demo.tn', name: 'Cancel User', role: 'coach'
  })

  const cancelled = cancelInvitation(db, director, created.invitation.id)
  assert.equal(cancelled.ok, true)
  assert.equal(cancelled.invitation.status, 'cancelled')
  assert.equal(cancelled.invitation.tokenHash, undefined)
  assert.equal(db.invitations[0].tokenHash, null)
  assert.equal(await invitationForToken(db, created.token), null)
  const accepted = await acceptInvitation(db, created.token, { password: DEMO_PASSWORD })
  assert.equal(accepted.error, 'token')
  assert.equal((await resendInvitation(db, director, created.invitation.id)).error, 'invalid_state')
  assert.equal(cancelInvitation(db, director, created.invitation.id).error, 'invalid_state')
  assert.ok(db.audit.some(entry => entry.action === 'invitation_cancel'))
})

test('acceptance is single-use, creates a pending member and requires supervisor approval', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const admin = user(db, 'u-admin')
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')
  const created = await createInvitation(db, director, {
    email: 'pending@demo.tn', name: 'Pending Coach', role: 'coach'
  })

  const accepted = await acceptInvitation(db, created.token, { password: DEMO_PASSWORD })
  assert.equal(accepted.ok, true)
  assert.equal(accepted.user.membershipStatus, 'pending')
  assert.equal(accepted.user.role, 'coach')
  assert.equal(accepted.user.institutionId, 'inst-main')
  assert.equal(accepted.user.invitationId, created.invitation.id)
  assert.ok(accepted.user.emailVerifiedAt)
  assert.equal(db.invitations[0].status, 'accepted')
  assert.equal((await acceptInvitation(db, created.token, { password: DEMO_PASSWORD })).error, 'invalid_state')
  assert.ok(db.audit.some(entry => entry.action === 'membership_pending'))

  assert.equal(approveMembership(db, director, accepted.user.id).error, 'forbidden')
  assert.equal(approveMembership(db, admin, accepted.user.id).error, 'forbidden')
  const approved = approveMembership(db, supervisor, accepted.user.id)
  assert.equal(approved.ok, true)
  assert.equal(approved.user.membershipStatus, 'active')
  assert.equal(approved.user.approvedBy, supervisor.id)
  assert.equal(can(approved.user, 'hooper.write'), true)
  assert.equal(canAccessInstitution(approved.user, 'inst-main'), true)
  assert.ok(db.audit.some(entry => entry.action === 'membership_approve'))
  assert.equal(approveMembership(db, supervisor, accepted.user.id).error, 'invalid_state')
})

test('pending and rejected members have no permissions or institution scope', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')
  const created = await createInvitation(db, director, {
    email: 'scope@demo.tn', name: 'Scope Coach', role: 'coach'
  })
  const accepted = await acceptInvitation(db, created.token, { password: DEMO_PASSWORD })
  const pending = accepted.user

  assert.equal(isMembershipActive(pending), false)
  assert.equal(can(pending, 'reports.view'), false)
  assert.equal(can(pending, 'hooper.write'), false)
  assert.equal(can(pending, 'notebook.write'), false)
  assert.deepEqual(visibleInstitutionIds(pending), [])
  assert.equal(institutionIdFor(pending), null)
  assert.equal(mutationInstitutionId(pending, 'inst-main'), null)
  assert.equal(assertInstitutionAccess(pending, 'inst-main'), null)
  assert.equal(studentById(db, 'st-1', pending), null)
  assert.equal((await createInvitation(db, pending, {
    email: 'blocked@demo.tn', name: 'Blocked', role: 'coach'
  })).error, 'forbidden')
  assert.deepEqual(pendingMembersForActor(db, pending), [])

  const rejected = rejectMembership(db, supervisor, pending.id, 'not approved')
  assert.equal(rejected.ok, true)
  assert.equal(rejected.user.membershipStatus, 'rejected')
  assert.equal(rejected.user.rejectionReason, 'not approved')
  assert.equal(can(rejected.user, 'reports.view'), false)
  assert.equal(visibleInstitutionIds(rejected.user).length, 0)
  assert.equal(studentById(db, 'st-1', rejected.user), null)
  assert.ok(db.audit.some(entry => entry.action === 'membership_reject' && entry.newValue.reason === 'not approved'))
  assert.equal(rejectMembership(db, supervisor, pending.id).error, 'invalid_state')
})

test('invitations and pending members are listed only for the entitled actor', async () => {
  const db = await buildSeed()
  const director = user(db, 'u-director')
  const director2 = user(db, 'u-manager2')
  const admin = user(db, 'u-admin')
  const supervisor = user(db, 'beb2a281-9927-4de3-a791-5d734efe84c4')

  const first = await createInvitation(db, director, { email: 'list1@demo.tn', name: 'List One', role: 'coach' })
  const second = await createInvitation(db, director, { email: 'list2@demo.tn', name: 'List Two', role: 'admin' })
  const accepted = await acceptInvitation(db, second.token, { password: DEMO_PASSWORD })

  assert.deepEqual(
    invitationsForActor(db, director).map(item => item.id).sort(),
    [first.invitation.id, second.invitation.id].sort(),
    'an inviter sees exactly the invitations they created'
  )
  assert.deepEqual(invitationsForActor(db, director2), [])
  assert.deepEqual(invitationsForActor(db, admin), [])
  assert.equal(invitationsForActor(db, supervisor).length, 2)
  assert.deepEqual(pendingMembersForActor(db, director), [])
  assert.deepEqual(pendingMembersForActor(db, admin), [])
  assert.deepEqual(pendingMembersForActor(db, supervisor).map(item => item.id), [accepted.user.id])
  assert.ok(invitationsForActor(db, supervisor).every(item => item.tokenHash === undefined))
  assert.equal(JSON.stringify(invitationsForActor(db, supervisor)).includes(first.token), false)
  assert.equal(JSON.stringify(invitationsForActor(db, supervisor)).includes(second.token), false)
})
