# PERFORMANCE SPORTIVE — تغييرات Supabase المقترحة (بانتظار الموافقة)

**التاريخ:** 25 نوفمبر 2026  
**الحالة:** **لم يُطبَّق أي تغيير.** كل ما في هذا الملف مقترح أو استعلام قراءة فقط.

---

## 0. قواعد إلزامية

- لا تنفيذ Migration أو SQL على المشروع الحي دون موافقة صريحة.
- لا تغيير جداول أو أعمدة أو RLS أو RPC أو Grants أو Auth أو Storage.
- لا إرسال دعوات حقيقية.
- لا تعليق/استعادة/حذف حسابات حقيقية.
- لا تعديل بيانات المؤسسات أو الطلاب أو النتائج.
- لا مفاتيح أو Tokens أو كلمات مرور في هذا الملف.

---

## 1. تشخيص دخول Platform Owner (قراءة فقط)

هذه الاستعلامات **لا تغيّر شيئاً**. تُنفَّذ في SQL Editor بصلاحية قراءة، أو عبر لوحة Supabase.

### 1.1 تاريخ الترحيلات

```sql
select version, name, inserted_at
from supabase_migrations.schema_migrations
order by version;
```

**المطلوب:** التأكد من وجود `0013`, `0014`, `0015`, `0016`.

### 1.2 حساب Auth والـ Profile

```sql
select
  u.id                as auth_id,
  u.email             as auth_email,
  u.email_confirmed_at,
  u.banned_until,
  u.created_at        as auth_created_at,
  p.id                as profile_id,
  p.email             as profile_email,
  p.full_name,
  p.platform_role,
  p.account_status,
  p.suspended_at,
  p.deleted_at
from auth.users u
left join public.profiles p on p.id = u.id
where u.id = 'beb2a281-9927-4de3-a791-5d734efe84c4';
```

**يجب أن يتحقق:**

- `auth_id = profile_id`.
- `lower(btrim(auth_email)) = lower(btrim(profile_email)) = 'ayoubmalleh772@gmail.com'`.
- `platform_role = 'platform_owner'`.
- `account_status = 'active'`.
- `banned_until` فارغ أو في الماضي.
- `email_confirmed_at` ليس فارغاً.

### 1.3 العضويات

```sql
select id, institution_id, role, status, email_verified_at, approved_by, rejected_by, created_at
from public.institution_memberships
where user_id = 'beb2a281-9927-4de3-a791-5d734efe84c4'
order by created_at desc;
```

**ملاحظة:** Platform Owner لا يحتاج عضوية للوصول إلى لوحة المنصة، لكن العضويات قد تؤثر على `is_active_user()` إذا كان `current_role()` لا يعيد Sentinel.

### 1.4 منح الوصول للمؤسسات

```sql
select institution_id, granted_by, created_at
from public.supervisor_institution_access
where user_id = 'beb2a281-9927-4de3-a791-5d734efe84c4';
```

### 1.5 وجود الدوال والصلاحيات

```sql
select
  n.nspname,
  p.proname,
  p.prosecdef as security_definer,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_can_execute,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anon_can_execute
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'app'
  and p.proname in (
    'my_context',
    'set_account_status',
    'platform_owner_set_institution_access',
    'cancel_invitation',
    'resend_invitation'
  )
order by p.proname;
```

**يجب أن يتحقق:**

- `my_context` موجودة.
- `authenticated_can_execute = true`.
- `anon_can_execute = false` للدوال الحساسة.

### 1.6 RLS على الجداول الحساسة

```sql
select relname, relrowsecurity
from pg_class
where relnamespace = 'public'::regnamespace
  and relname in (
    'profiles',
    'institutions',
    'institution_memberships',
    'coach_notebook',
    'results',
    'attendance',
    'audit_log'
  )
order by relname;
```

**يجب أن يكون `relrowsecurity = true`** لكل هذه الجداول.

### 1.7 محاكاة سياق Owner (اختياري، قراءة فقط)

يمكن تنفيذ هذا داخل Transaction ثم `rollback`:

```sql
begin;

select set_config(
  'request.jwt.claims',
  json_build_object(
    'sub', 'beb2a281-9927-4de3-a791-5d734efe84c4',
    'role', 'authenticated'
  )::text,
  true
);

select set_config(
  'request.jwt.claim.sub',
  'beb2a281-9927-4de3-a791-5d734efe84c4',
  true
);

set local role authenticated;

select app.my_context();

reset role;
rollback;
```

**تحذير:** هذه المحاكاة قد لا تعمل في كل إعدادات Supabase. إن فشلت، لا تعتبرها دليلاً على فشل التطبيق. الهدف قراءة `my_context` فقط، وليس تعديل بيانات.

### 1.8 فحص Exposed Schemas

لا يمكن التحقق منه عبر SQL. افتح:

`Supabase Dashboard > Project Settings > API > Exposed schemas`

**يجب أن يحتوي:** `public` و`app`.

إذا كان `app` غير مكشوف، فإن كل استدعاءات `client.schema('app').rpc(...)` ستفشل، وقد يظهر ذلك كفشل دخول أو فشل تحميل.

### 1.9 تفسير النتائج

| النتيجة | الاحتمال |
|---|---|
| `profile_id` فارغ | لا يوجد Profile مرتبط بحساب Auth |
| `platform_role` فارغ | 0014 لم يطبق أو البريد/UUID لا يطابق |
| `account_status != 'active'` | الحساب معلق/محذوف |
| `banned_until` في المستقبل | الحساب محظور في Auth |
| `my_context` غير موجودة | Migration ناقصة أو Schema غير مكشوف |
| `authenticated_can_execute = false` | Grant ناقص |
| `relrowsecurity = false` | RLS غير مفعّل — خطر أمني |
| كل شيء سليم لكن الدخول يفشل | مشكلة في الواجهة/البيئة/كلمة المرور/الـ Build |

---

## 2. دعم اختبارات مخصصة (Pompe/Perfix)

### 2.1 الوضع الحالي

القيود الحالية تمنع أي مفتاح خارج:

```text
hold, forearm, abs, navette
```

المواضع:

```sql
-- 0003
constraint test_definitions_key_allowed check (key in ('hold','forearm','abs','navette'))

-- 0004
constraint results_test_key_allowed check (test_key in ('hold','forearm','abs','navette'))

-- 0003
constraint test_cancellations_key_allowed check (test_key in ('hold','forearm','abs','navette'))
```

بالإضافة إلى `TEST_KEYS` في `src/lib/db.js`، وربط BARÈME الحالي بـ `sur20_barmes`/`legacy_barmes`.

### 2.2 خياران

| الخيار | الوصف | المخاطر | التوصية |
|---|---|---|---|
| A. وحدة اختبارات مخصصة منفصلة | جداول `custom_test_*` مستقلة، لا تدخل المعدل الرسمي | منخفضة، إضافية | **مفضّل كمرحلة أولى** |
| B. توسيع الاختبارات الرسمية | تعديل CHECK + BARÈME العام + المعدلات | عالية، تمس النتائج التاريخية | لا تُنفَّذ دون تصميم معتمد |

### 2.3 الخيار A — مسودة DDL (غير قابلة للتنفيذ قبل الموافقة)

> **DRAFT — DO NOT RUN.** الحقول والقيود نهائية فقط بعد اعتماد نموذج العمل. لا توجد أي قيم BARÈME أو بيانات اختبار.

```sql
-- DRAFT ONLY — requires approval and RLS review before execution.
create table if not exists public.custom_test_definitions (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  key             text not null,
  name_ar         text not null default '',
  name_fr         text not null default '',
  name_en         text not null default '',
  unit            text,
  direction       text not null check (direction in ('higher_is_better', 'lower_is_better')),
  score_max       numeric check (score_max is null or score_max > 0),
  enabled         boolean not null default true,
  created_by      uuid references public.profiles(id) on delete set null,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (institution_id, key),
  constraint custom_test_key_format check (key ~ '^[a-z][a-z0-9_]{2,31}$')
);

create table if not exists public.custom_test_barmes (
  id              uuid primary key default gen_random_uuid(),
  custom_test_id  uuid not null references public.custom_test_definitions(id) on delete restrict,
  version         integer not null check (version > 0),
  gender          public.gender,
  thresholds      jsonb not null default '[]'::jsonb,
  active          boolean not null default false,
  archived        boolean not null default false,
  created_by      uuid references public.profiles(id) on delete set null,
  created_at      timestamptz not null default now(),
  unique (custom_test_id, version, gender),
  constraint custom_test_barme_not_active_and_archived check (not (active and archived))
);

create table if not exists public.custom_test_results (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references public.institutions(id) on delete restrict,
  student_id      uuid not null references public.students(id) on delete restrict,
  training_year_id uuid not null,
  custom_test_id  uuid not null references public.custom_test_definitions(id) on delete restrict,
  result_date     date not null,
  raw             numeric,
  score           numeric,
  barme_id        uuid references public.custom_test_barmes(id) on delete set null,
  barme_version   integer,
  barme_snapshot  jsonb not null default '{}'::jsonb,
  recorded_by     uuid references public.profiles(id) on delete set null,
  recorded_at     timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  unique (student_id, custom_test_id, training_year_id, result_date),
  constraint custom_test_raw_nonnegative check (raw is null or raw >= 0),
  constraint custom_test_score_nonnegative check (score is null or score >= 0)
);
```

**ناقص عمداً:** سياسات RLS وGrants. لا يجوز إنشاء الجداول بدون سياسات مكافئة لسياسات `results` و`coach_notebook`. يجب إضافتها في نفس Migration بعد اعتماد مصفوفة الصلاحيات.

### 2.4 التأثير

- **إيجابي:** دعم اختبارات إضافية دون كسر الاختبارات الرسمية أو المعدلات.
- **سلبي:** يحتاج واجهة جديدة، تقارير، تصدير، واختبارات.
- **على البيانات الحالية:** لا تغيير؛ الجداول جديدة.
- **على المعدل العام:** لا يدخل تلقائياً؛ قرار منفصل.

### 2.5 المخاطر

- RLS غير مكتمل → تسريب بيانات بين المؤسسات.
- BARÈME غير معتمد → نتائج مضللة.
- خلط الاختبارات المخصصة بالرسمية → فساد دلالات المعدل.
- `thresholds` كـ JSONB بلا تحقق كافٍ → قيم شاذة.

### 2.6 التراجع

```sql
-- Rollback only if the objects were created and contain no needed data.
drop table if exists public.custom_test_results;
drop table if exists public.custom_test_barmes;
drop table if exists public.custom_test_definitions;
```

**تحذير:** لا تنفّذ Rollback بعد إدخال بيانات حقيقية دون نسخة احتياطية.

### 2.7 الخيار B — ما سيتطلبه

إذا أراد صاحب المشروع إدخال Pompe/Perfix كاختبارات رسمية:

1. اعتماد مفاتيح جديدة وقيم BARÈME.
2. تعديل CHECK constraints في `test_definitions`, `results`, `test_cancellations`.
3. تحديث `TEST_KEYS` وواجهات الإدخال والتقارير.
4. تحديث `performanceFromResults` والمعدلات.
5. ترحيل النتائج التاريخية إن وجدت.
6. اختبارات تحقق لكل حالة.

**لا تُنفَّذ قبل اعتماد نموذج العمل.** أي محاولة لتخمين القيم ممنوعة.

---

## 3. تغليف `MASTER_SETUP.sql` (بدون تغيير قاعدة البيانات)

### المشكلة

`MASTER_SETUP.sql` يحتوي `0001–0013` فقط. `0014` يتطلب حساب Owner موجوداً، و`0015–0016` ترقيات للمشروع الحي.

### المقترح

إنشاء ملفين منفصلين:

1. `MASTER_SETUP.sql` — Bootstrap لمشروع جديد فارغ (`0001–0013`).
2. `HOSTED_UPGRADE_0014_0016.sql` — ترقية موحدة للمشروع الحي، مع فحوصات Preflight و`begin/commit`.

### التأثير

- لا تغيير على قاعدة البيانات.
- تقليل خطر تشغيل Bootstrap ناقص أو ترقية مكررة.

### المخاطر

- إذا تم توليد الملف الموحد دون مراجعة، قد يعيد تطبيق أشياء موجودة.
- `0014` يرمي استثناءً إذا لم يجد حساب Owner؛ هذا سلوك آمن لكن يجب توثيقه.

### التراجع

لا يوجد تغيير قاعدة بيانات. حذف الملف الجديد إن لم يُعتمد.

---

## 4. قرار مطلوب: نطاق تعليق الحساب

### الوضع

`profiles.account_status` عام (Global). إذا عُلِّق حساب عضو في مؤسسة A، تنقطع صلاحيته أيضاً في المؤسسة B.

### هل هذا مقصود؟

- إذا كان Platform Owner يدير الحسابات عالمياً: نعم.
- إذا كان مدير المؤسسة يجب أن يعلّق العضوية داخل مؤسسته فقط: لا.

### المقترح

عدم تغيير أي شيء الآن. توثيق القرار:

- **الخيار 1 (الحالي):** تعليق عالمي بواسطة Platform Owner فقط.
- **الخيار 2:** إضافة `institution_memberships.status = 'suspended'` وتعليق محلي.

الخيار 2 يحتاج Migration وRLS وواجهة. لا يُنفَّذ دون موافقة.

---

## 5. فحص Exposed Schemas (إعداد Dashboard وليس SQL)

**المسار:** `Project Settings > API > Exposed schemas`.

**المطلوب:** `public`, `app`.

**لماذا:** كل RPC في التطبيق يستخدم `client.schema('app').rpc(...)`. إذا لم يكن `app` مكشوفاً، تفشل الدعوات و`my_context` ودورة حياة الحسابات.

**لا يمكن إصلاحه من SQL.** هو إعداد لوحة تحكم.

---

## 6. خطة التحقق بعد أي موافقة

1. نسخة احتياطية / Snapshot.
2. تنفيذ SQL في Transaction مع `rollback` أولاً.
3. فحص `schema_migrations`.
4. فحص Grants وRLS.
5. اختبار بحساب اختبار وليس حساب Owner.
6. اختبار الدوران: Platform Owner / Director / Admin / Coach.
7. اختبار العزل بين مؤسستين.
8. اختبار الدفتر الخاص من مدربين مختلفين.
9. توثيق النتائج في `TEST_RESULTS.md`.

---

## 7. الخلاصة

- لا يوجد تغيير Supabase منفذ.
- الأولوية القصوى هي تشخيص دخول Owner باستعلامات القراءة فقط.
- دعم Pompe/Perfix يحتاج قراراً في نموذج العمل، وليس مجرد تعديل CHECK.
- أي تغيير في RLS أو Auth أو Storage يحتاج موافقة صريحة.
