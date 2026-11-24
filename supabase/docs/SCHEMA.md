# Schema reference

This is a hand-written summary of the new schema in `migrations/0001`–`0012`.
It was not generated from a live catalog.

## Enums (`0001`)

| Type | Values |
|---|---|
| `app_role` | `supervisor`, `director`, `admin`, `coach` |
| `membership_status` | `pending`, `active`, `rejected` |
| `invitation_status` | `sent`, `accepted`, `expired`, `cancelled`, `revoked` |
| `year_status` | `planning`, `active`, `closed`, `archived` |
| `result_status` | `pending`, `performed`, `exempt` |
| `attendance_status` | `present`, `absent`, `late` |
| `absence_reason` | `ordinary`, `permission`, `exempt`, `duty` |
| `hooper_classification` | `excellent`, `good`, `moderate`, `poor`, `very_poor` |
| `gender` | `male`, `female` |

## Public tables

### Platform identity (`0002`)

| Table | Purpose / key rules |
|---|---|
| `institutions` | Uppercase unique `code`, multilingual names, logo path, timestamps. |
| `institution_logo_history` | Storage path history per institution; replaced-at marker. |
| `profiles` | One row per `auth.users.id`, lowercase unique email, global role, optional `legacy_role='manager'` normalization metadata. No `institution_id`. |
| `institution_memberships` | Unique `(user_id, institution_id)`; status-specific actor/time fields; email verification required before activation. |
| `supervisor_institution_access` | Explicit per-supervisor grants; trigger rejects non-supervisors. |
| `invitations` | 64-hex SHA-256 token hash only; 7-day TTL; one live invitation per email/institution; terminal fields aligned with status. |
| `invitation_events` | Append-only created/resent/accepted/cancelled/expired/revoked/approval events. |

### Institution configuration (`0003`)

| Table | Purpose / key rules |
|---|---|
| `sections` | Institution-local unique Arabic name; ownership checked by trigger. |
| `training_years` | Unique label, one active year per institution, archived/request fields; deletion only after archive archive row. |
| `test_definitions` | Exactly `hold`, `forearm`, `abs`, `navette`; unique per institution. |
| `sur20_barmes` | Gendered versioned tables; one active per institution/gender; active/archived `levels` immutable; results store snapshots. |
| `legacy_barmes` | Read-only historical BARÈME rows; no new version API. |
| `students` | Active code unique per institution; required Arabic names and gender; birth date validated by trigger; archive via `status`. |
| `student_notes` | Institutional notes with author ownership; distinct from private coach notebook. |
| `test_cancellations` | Unique institution/year/test; preserves historical results but excludes tests from active denominators. |

### Results, health, attendance (`0004`)

| Table | Purpose / key rules |
|---|---|
| `results` | Unique student/test/year/date; BARÈME system/id/version/gender/snapshot; status/excluded; status-only rows carry no raw values. |
| `result_status_history` | Append-only previous/new status, reason, actor and context-missing flag. |
| `attendance` | Unique student/year/date; present/absent/late; four absence reasons; late-minute invariants. |
| `sessions` | Positive duration, end after start, institution/year/section lineage. |
| `rehab_handled` | Unique student/trigger date marker for the five-absence rule. |
| `hooper` | Four indicators `1–7`, total `4–28`, total equals sum, classification derived from total. |
| `measurements` | Positive weight/height, computed BMI formula; category only when age is known and ≥18. |

### Communication, files, notebook (`0005`)

| Table | Purpose / key rules |
|---|---|
| `conversations` | Institution-scoped; participant table is authoritative for access. |
| `conversation_participants` | Unique conversation/user; institution lineage enforced. |
| `messages` | Participant-only reads; sender must be `auth.uid()`; nonblank body. |
| `message_reads` | Unique message/user read receipt. |
| `programs` | Private Storage path, MIME allowlist, ≤8 MiB, version lineage, archived/deletion fields. |
| `coach_notebook` | Owner-only private rows; no report, audit payload, or export reads this table. |

### Audit and retention (`0006`)

| Table | Purpose / key rules |
|---|---|
| `audit_log` | Append-only; institution/actor/action/entity/old/new values; no client write policy. |
| `year_deletion_archive` | Original year metadata, linked counts, requester/deleter, original row, audit preservation. |
| `program_deletion_archive` | Metadata, lineage, original row; storage bytes intentionally retained. |
| `barme_cleanup_log` | Documents each removed ambiguous value; historical results unchanged. |

Private catalog table `app_private.role_permissions` is seeded in `0011`.

## Important lineage constraints

- `app_private.assert_institution_lineage()` runs before insert/update on tables
  carrying referenced institution-owned entities. A row cannot point to a
  student, section, training year, conversation, or SUR20 BARÈME from another
  institution.
- `training_year_id` intentionally has **no restrictive FK**: permanent year
  deletion removes only the live configuration row, while historical rows keep
  the original UUID. New writes require a live, non-archived year; updates to
  historical rows can resolve the UUID from `year_deletion_archive`.
- Soft archive and append-only guards prevent historical erasure through
  ordinary authenticated DML.

## Notes

Live catalog verification is unavailable in this environment. The table names,
constraints, and relationships above are derived from the local SQL source only.
