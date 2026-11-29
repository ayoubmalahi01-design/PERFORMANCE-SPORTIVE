// Hand-written TypeScript types for the NEW Supabase schema (0001-0011).
// They are prepared for review; regenerate from a live database only after an
// explicitly authorised deployment. No secrets are present here.

export type AppRole = 'platform_owner' | 'director' | 'admin' | 'coach'
export type MembershipStatus = 'pending' | 'active' | 'rejected'
export type InvitationStatus = 'sent' | 'accepted' | 'expired' | 'cancelled' | 'revoked'
export type YearStatus = 'planning' | 'active' | 'closed' | 'archived'
export type ResultStatus = 'pending' | 'performed' | 'exempt'
export type AttendanceStatus = 'present' | 'absent' | 'late'
export type AbsenceReason = 'permission' | 'duty' | 'maladie' | 'exempt' | 'ordinary'
export type Gender = 'male' | 'female'
export type HooperClassification = 'excellent' | 'good' | 'moderate' | 'poor' | 'very_poor'

export interface ProfileRow {
  id: string
  email: string
  full_name: string
  role: AppRole
  legacy_role: string | null
  role_normalized_from: string | null
  role_normalized_at: string | null
  created_at: string
  updated_at: string
}

export interface MembershipRow {
  id: string
  user_id: string
  institution_id: string
  status: MembershipStatus
  email_verified_at: string | null
  approved_by: string | null
  approved_at: string | null
  rejected_by: string | null
  rejected_at: string | null
  rejection_reason: string | null
}

export interface InvitationRow {
  id: string
  email: string
  name: string
  role: AppRole
  institution_id: string | null
  status: InvitationStatus
  expires_at: string
  accepted_at: string | null
  cancelled_at: string | null
  last_sent_at: string
  resend_count: number
}

export interface StudentRow {
  id: string
  institution_id: string
  training_year_id: string | null
  section_id: string | null
  code: string
  first_name_ar: string
  last_name_ar: string
  first_name_fr: string
  last_name_fr: string
  gender: Gender
  birth_date: string | null
  status: 'active' | 'archived'
}

export interface ResultRow {
  id: string
  institution_id: string
  student_id: string
  training_year_id: string
  test_key: 'hold' | 'forearm' | 'abs' | 'navette'
  result_date: string
  raw: number | null
  score: number | null
  mark: number | null
  barme_system: 'sur20' | 'legacy' | 'status_only'
  barme_id: string | null
  barme_version: number | null
  barme_snapshot: Record<string, unknown>
  status: ResultStatus
  excluded: boolean
  navette: Record<string, unknown> | null
  source: 'manual' | 'bulk' | 'status_entry'
}

export interface HooperRow {
  id: string
  institution_id: string
  student_id: string
  training_year_id: string | null
  hooper_date: string
  sleep: number
  fatigue: number
  pain: number
  stress: number
  total: number
  classification: HooperClassification
}

export interface MeasurementRow {
  id: string
  institution_id: string
  student_id: string
  training_year_id: string | null
  measurement_date: string
  weight_kg: number
  height_cm: number
  bmi: number
  bmi_category: string | null
  age_years: number | null
}

export interface AuditLogRow {
  id: string
  institution_id: string | null
  actor_id: string | null
  actor_name: string | null
  actor_context_missing: boolean
  action: string
  entity_type: string
  entity_id: string | null
  old_value: Record<string, unknown> | null
  new_value: Record<string, unknown> | null
  occurred_at: string
  request_id: string | null
}

export interface ClientContext {
  user_id: string | null
  role: AppRole | null
  active: boolean
  institution_ids: string[]
  permissions: string[]
}

export interface Database {
  public: {
    Tables: {
      profiles: { Row: ProfileRow }
      institution_memberships: { Row: MembershipRow }
      invitations: { Row: InvitationRow }
      students: { Row: StudentRow }
      results: { Row: ResultRow }
      hooper: { Row: HooperRow }
      measurements: { Row: MeasurementRow }
      audit_log: { Row: AuditLogRow }
    }
  }
}
