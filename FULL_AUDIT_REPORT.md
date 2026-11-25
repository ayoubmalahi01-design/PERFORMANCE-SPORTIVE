# PERFORMANCE SPORTIVE — تقرير التدقيق الشامل

**تاريخ التدقيق:** 25 نوفمبر 2026  
**المصدر:** `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip`  
**SHA-256 للمصدر:** `64827E14DDA64FDB76EFBDC0177C7B512CF9D7BED468A4A55B3BE94520322BB4`  
**مساحة العمل:** `P.S.F/PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR/PERFORMANCE-SPORTIVE`  
**نطاق التدقيق:** نسخة محلية مستقلة فقط. لم يتم الاتصال بـ Supabase أو Cloudflare أو GitHub، ولم تُنفَّذ أي Migration أو تغيير بيانات.

---

## 1. الملخص التنفيذي

النسخة المصدرية الحالية سليمة بنيوياً وقابلة للبناء والإختبار محلياً:

- `npm ci`: ناجح — 57 حزمة، 0 ثغرات.
- `npm test`: ناجح — **151/151** اختباراً.
- `npm run verify:static`: ناجح — **45/45** فحصاً.
- `npm run test:supabase`: ناجح — **244/244** فحصاً.
- `npm run build`: ناجح — Vite 8.3.8، 2,391 وحدة، 23 ملفاً في `dist/`.

تم إصلاح عيب واحد مؤكد في الاختبارات: توقّع عدد دوال Edge ذات `verify_jwt = true` كان 3 بينما العدد الفعلي 4 بعد إضافة `account-management`. كما تم تحديث الوثائق المتقادمة التي كانت تصف حالة قديمة.

**لكن النسخة ليست جاهزة للإنتاج بعد.** السبب ليس فشل البناء، بل أن سلوك Supabase الحي (Schema، RLS، RPC، Storage، Edge Functions، Auth) لم يُختبر من هذه البيئة، ومشكلة دخول Platform Owner لم تُحل بعد لعدم توفر بيانات الحساب والخطأ الفعلي.

---

## 2. المصدر ومساحة العمل

| العنصر | القيمة |
|---|---|
| ملف المصدر | `PERFORMANCE-SPORTIVE-UPDATED-SOURCE-2026-11-25.zip` |
| حجم المصدر | 5,131,961 بايت |
| SHA-256 | `64827E14DDA64FDB76EFBDC0177C7B512CF9D7BED468A4A55B3BE94520322BB4` |
| عدد الملفات بعد الاستخراج | 173 ملفاً |
| عدد المجلدات | 29 مجلداً |
| جذر المشروع داخل الأرشيف | `PERFORMANCE-SPORTIVE/` |
| مساحة العمل المستقلة | `PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR/PERFORMANCE-SPORTIVE` |
| المصدر الأصلي | لم يُعدَّل ولم يُستبدل |

تم استخراج الأرشيف داخل مجلد جديد لم يكن موجوداً مسبقاً. جميع أعمال الفحص والإصلاح والتوثيق تمت داخل نسخة العمل هذه فقط.

---

## 3. ما تم فحصه فعلياً

### 3.1 بنية التطبيق

| المكوّن | العدد / الملاحظة |
|---|---|
| صفحات الواجهة | 23 صفحة في `src/pages/` |
| مكوّنات مشتركة | `charts.jsx` و`ui.jsx` |
| وحدات منطق الأعمال | `calc.js`, `analysis.js`, `db.js`, `permissions.js`, `reports.js`, `office.js`, `student-import.js`, `xlsx.js`, `i18n.js` |
| طبقة Supabase | `supabaseClient.js`, `authService.js`, `dbAdapter.js`, `repositories.js`, `invitationService.js`, `accountService.js`, `errors.js` |
| ملفات SQL | 16 Migration في `supabase/migrations/` + `MASTER_SETUP.sql` + Patch قديم |
| Edge Functions | 4 دوال: `invitation-email`, `invitation-expiry`, `membership-decision`, `account-management` + `_shared` |
| اختبارات الوحدة | 15 ملف `.test.js`، مجموعها 151 اختباراً |
| فحوصات ثابتة | `scripts/verify-static.mjs` و`supabase/tests/run-static-checks.mjs` |
| PWA والأصول | `public/manifest.webmanifest`, `public/sw.js`, أيقونات وخطوط Cairo |
| وثائق المشروع | 42 ملف Markdown في المصدر + 6 تقارير جديدة |

### 3.2 المسارات التي تم تتبعها

- تهيئة التطبيق في `AppContext.jsx`: وضع Supabase مقابل وضع `localStorage` التجريبي.
- تسجيل الدخول عبر `authService.signInWithPassword` ثم `app.my_context()`.
- تحميل البيانات عبر `dbAdapter.loadSnapshot` و`repositories`.
- استدعاءات `app.*` عبر `client.schema('app').rpc(...)` وقراءات `public.*` عبر `.from(...)`.
- مسارات الدعوات: إنشاء، إعادة إرسال، إلغاء، قبول، موافقة، رفض.
- مسارات الحسابات: تعليق، استعادة، حذف نهائي بشكل Tombstone.
- مسارات الطلاب والنتائج والحضور والحصص والدفتر الخاص.
- مسارات BARÈME وإصداراته وحفظ Snapshot تاريخي.
- مسارات التقارير والتحليل والمقارنات ومقياس Hooper.
- إعدادات المؤسسة والسنة والبرامج والاختبارات.
- إعدادات PWA وService Worker وRTL.

**حدود مهمة:** هذا تتبع للمسارات البرمجية وربطها، وليس اختبار نقر فعلي على كل زر في متصفح حقيقي. الاختبارات التشغيلية للواجهة والجوال لم تُنفَّذ.

---

## 4. المعمارية ومنطق التنفيذ

### 4.1 وضعان للتشغيل

1. **وضع Supabase:** يُفعَّل عند وجود `VITE_SUPABASE_URL` و`VITE_SUPABASE_ANON_KEY` صالحين. الجلسة تُحفظ في `ps_supabase_auth`، والقراءات تمر عبر RLS، والكتابات عبر RPC.
2. **وضع تجريبي محلي:** يُستخدم عند غياب الإعداد أو عند `VITE_DATA_MODE=local`. البيانات تُحفظ في `localStorage` ولا يُدَّعى أي اتصال حقيقي.

في بناء الإنتاج، غياب إعداد Supabase لا يؤدي إلى الرجوع الصامت إلى الحسابات التجريبية؛ بل تظهر حالة `configuration_error`.

### 4.2 فصل الصلاحيات

- قرارات الصلاحيات النهائية في قاعدة البيانات: `app_private.current_role()`, `is_active_user()`, `has_permission()`, `can_access_institution()`, `role_for_institution()`.
- الواجهة تستخدم `src/lib/permissions.js` لعرض/إخفاء العناصر، لكنها ليست مصدر الحقيقة.
- دوال `app.*` تستدعيها الواجهة عبر Schema Selector واسم دالة بدون نقطة.
- RLS على جداول `public.*` يمنع تجاوز الواجهة.

### 4.3 Edge Functions

- `invitation-email`: تتحقق من JWT، تستدعي RPC الدعوة، ثم تستخدم Supabase Auth `inviteUserByEmail()`؛ لا SMTP خارجي.
- `invitation-expiry`: تنظيف/انتهاء الدعوات.
- `membership-decision`: التحقق من قرار Platform Owner وتسجيله.
- `account-management`: تتطلب Platform Owner محدد، وتستخدم Auth Admin ban/unban ثم RPC `app.set_account_status`.
- مفتاح Service Role يُقرأ من بيئة الخادم فقط، ولا يوجد في الواجهة.

---

## 5. الأدوار والصلاحيات

### 5.1 الأدوار العامة

| الدور | النطاق | أهم الصلاحيات |
|---|---|---|
| `platform_owner` | منصة كاملة | إدارة المؤسسات، دعوات المنصة، الموافقة على العضويات، صلاحيات المنصة، دورة حياة الحسابات |
| `director` | مؤسسة واحدة | إدارة المؤسسة، السنوات، BARÈME، البرامج، النتائج الرسمية، الإلغاءات، دعوة Admin/Coach |
| `admin` | مؤسسة واحدة | عمليات بيانات المؤسسة، الطلاب، النتائج، الحضور، الدعوات المحدودة |
| `coach` | مؤسسة واحدة | قراءة بيانات المؤسسة، دفتر خاص، Hooper، الحضور/الغياب، الحصص |

`manager` القديم يُطبَّع إلى `director`. الدور الداخلي `supervisor` يبقى Sentinel توافقياً في SQL فقط، ولا يُعرض في الواجهة ولا يمكن منحه لعضوية أو دعوة.

### 5.2 هوية Platform Owner

- البريد: `ayoubmalleh772@gmail.com`.
- UUID: `beb2a281-9927-4de3-a791-5d734efe84c4`.
- القيد `profiles_platform_role_check` في `0014` يمنع أي حساب آخر من حمل `platform_role = platform_owner`.
- `app.my_context()` يعرض `platform_owner` للعميل بينما تستخدم الدوال الداخلية `supervisor` كـ Sentinel.
- `0015` يقصر الموافقة/الرفض على هوية Owner الدقيقة، ويقصر منح صلاحية الوصول للمؤسسات على Owner.
- `0016` يقصر تعليق/استعادة/حذف الحسابات على Owner، ويمنع Owner من تعليق/حذف نفسه.

### 5.3 مصفوفة الدعوات

| المُرسِل | يمكنه دعوة |
|---|---|
| `platform_owner` | `director`, `admin`, `coach` |
| `director` | `admin`, `coach` |
| `admin` | `coach` |
| `coach` | لا أحد |

المصفوفة مطبقة في `src/lib/permissions.js` وفي SQL عبر `app_private.can_invite_role`، وليست مجرد تعطيل زر في الواجهة.

### 5.4 عزل المؤسسات

- `app_private.accessible_institution_ids()` يجمع عضويات نشطة فقط، أو منحاً صريحة للـ Platform Owner.
- `app_private.can_access_institution()` يتحقق من العضوية النشطة أو المنح الصريح.
- العضويات `pending` و`rejected` تفشل مغلقة.
- Platform Owner لا يحصل على وصول تلقائي لبيانات المؤسسات الخاصة؛ يحتاج منحاً صريحاً أو مؤسسة أنشأها.

### 5.5 خصوصية دفتر المدرب

سياسات `coach_notebook` الأربع (Select/Insert/Update/Delete) تشترط:

```sql
owner_id = auth.uid()
and app_private.has_permission('notebook.write', institution_id)
```

أي أن المدرب لا يستطيع قراءة أو تعديل دفتر مدرب آخر، والمدير لا يحصل على وصول تلقائي للدفتر. هذا مطبق في قاعدة البيانات وليس في الواجهة فقط.

### 5.6 دورة حياة الحسابات

- الحالات: `active`, `suspended`, `deleted`.
- `is_active_user()` ترفض المحسوب فوراً إذا كانت الحالة `suspended` أو `deleted`.
- الحذف النهائي Tombstone: يبقى UUID والمراجع التاريخية، يُحظر Auth user، يُغيَّر بريده إلى عنوان غير قابل للتسليم، وتُزال PII من profile الحي.
- لا يمكن استعادة حساب `deleted`.
- لا يمكن تعليق إلا حساب `active`، ولا استعادة إلا حساب `suspended`.

---

## 6. حالة الوظائف الأساسية

| المجال | الحالة في الكود | دليل / ملاحظة |
|---|---|---|
| تسجيل الدخول والجلسات | موجود | `authService`, `AppContext`, `my_context` |
| المؤسسات والعضويات | موجود | RLS + RPC + شاشات الإدارة |
| الدعوات وقبولها | موجود | RPC + Edge Function + Supabase Auth |
| الطلاب | موجود | صفحات وخدمات واختبارات |
| الاختبارات الرسمية | موجودة | `hold`, `forearm`, `abs`, `navette` |
| BARÈME SUR 20 | موجود | إصدارات + Snapshot تاريخي |
| النتائج والمعدلات | موجود | فصل الخام عن المحوّل، اختبارات حسابية |
| الحضور والغياب والتأخر | موجود | صفحات وخدمات واختبارات |
| التأهيل | موجود | قواعد العلامات والغياب |
| الحصص وسجل التدقيق | موجود | RPC وصفحات |
| دفتر المدرب الخاص | موجود | RLS مالك فقط |
| التقارير وPDF | موجود | Cairo fonts + ToUnicode |
| التحليل والمقارنات | موجود | `analysis.js` واختبارات |
| مقياس Hooper | موجود | 1–7 وتوصيفات معتمدة |
| السنوات والبرامج | موجود | إدارة وحذف مدقق |
| إعدادات PWA | موجود | Manifest + Service Worker |
| التخزين والشعارات | موجود | Buckets وسياسات |
| اختبارات مخصصة (Pompe/Perfix) | **غير موجود** | مفاتيح الاختبارات مقيدة بأربعة قيم |
| دورة حياة الحسابات | موجود | 0016 + `account-management` |

---

## 7. Supabase وEdge Functions وCloudflare

### 7.1 الحالة المسجلة

السجل الداخلي للمشروع يذكر أن:

- المشروع `dnauaplmyccplqxfjzur` يعمل بـ Postgres 17.11.
- Migration `0013`–`0016` مطبقة.
- `invitation-email` v5 و`account-management` v1 و`invitation-expiry` v2 و`membership-decision` v2 منشورة.
- `app_private.is_active_user()` ترفض الحسابات المعلقة/المحذوفة.

**هذه الحالة لم يتم التحقق منها مباشرة من مساحة العمل هذه.** لا يوجد اتصال بـ Supabase ولا تنفيذ SQL.

### 7.2 سلسلة الترحيلات

- `0001`–`0012`: Bootstrap لمشروع جديد فارغ.
- `0013`: إضافة قيمة `platform_owner` إلى enum.
- `0014`: ربط هوية Owner وفرض القيد.
- `0015`: توافق Runtime وقصر الموافقات/المنح على Owner.
- `0016`: دورة حياة الحسابات.

`MASTER_SETUP.sql` يتضمن `0001`–`0013` فقط. لا يجوز تشغيله على المشروع الحي. `0014`–`0016` ترقيات منفصلة.

### 7.3 تعارض أرقام Patch وMigration

يوجد ملفان قديمان:

- `patches/0013_coach_sessions_audit_notebook.sql`
- `patches/0014_sessions_rls_initplan_fix.sql`

هذه أرقام Patch مستقلة تماماً عن:

- `migrations/0013_add_platform_owner_role.sql`
- `migrations/0014_platform_owner_identity.sql`

تم توضيح ذلك في `supabase/patches/README.md` لتجنب التطبيق الخاطئ.

### 7.4 Cloudflare

لا يوجد في المصدر أي نشر أو إعداد Cloudflare حقيقي. `public/_headers` و`public/_redirects` جاهزان كأصول ثابتة، لكن لم يتم اختبار استضافة Cloudflare أو قواعد الأمان الخاصة بها.

---

## 8. نتائج الفحص الآلي

| الأمر | النتيجة | التفاصيل |
|---|---|---|
| `npm ci` | PASS | 57 حزمة، 58 مدققة، 0 ثغرات |
| `npm test` | PASS | 151 اختباراً، 0 فشل، 0 تخطي |
| `npm run verify:static` | PASS | 45/45، 0 فشل |
| `npm run test:supabase` | PASS | 244/244، 0 فشل |
| `npm run build` | PASS | 2,391 وحدة، 23 ملفاً، تحذير حجم الحزمة فقط |

تفاصيل إضافية في `TEST_RESULTS.md`.

---

## 9. الإصلاحات المنفذة

1. **إصلاح اختبار قديم:** `tests/supabase-rpc-schema.test.js` كان يتوقع 3 دوال بـ `verify_jwt = true`، بينما `supabase/config.toml` يحتوي 4 بعد إضافة `account-management`. تم تصحيح التوقع إلى 4.
2. **تحديث وثائق متقادمة:** `README.md`, `README_AR.md`, `SOURCE_PACKAGE_README_AR.md`, `supabase/README.md`, `supabase/patches/README.md`, `supabase/functions/README.md`, `PLATFORM_OWNER_RELEASE_NOTES_2026-11-25.md`, `BUILD_STATUS.md`, `EXECUTION_SUMMARY_2026-11-25.md`, `supabase/docs/TESTING.md`, `supabase/docs/VALIDATION.md`, `supabase/docs/PRODUCTION_SYNC_2026-11-25.md`, `supabase/docs/FRONTEND_INTEGRATION.md`, `supabase/docs/EXECUTION_GUIDE.md`, `supabase/docs/AUTH_INVITATION_WORKFLOW.md`, `supabase/docs/DEPENDENCY_CONFLICT_REPORT.md`.
3. **إنشاء التقارير الستة المطلوبة** داخل مساحة العمل.

لم يتم تغيير أي كود تطبيق أو SQL أو سياسة RLS أو Edge Function.

---

## 10. المخاطر والنواقص

| الخطورة | العنصر | الأثر |
|---|---|---|
| حرجة | دخول Platform Owner غير محلول | قد يمنع صاحب المنصة من الوصول رغم وجود الحساب |
| عالية | عدم التحقق من Supabase الحي | قد تختلف RLS/RPC/Storage/Edge عن المصدر |
| عالية | اختبارات مخصصة غير موجودة | Pompe/Perfix غير مدعومين في النموذج الحالي |
| عالية | لا اختبارات E2E/متصفح/جوال | لا دليل على سلامة التفاعل الفعلي وRTL |
| متوسطة | حجم الحزمة 2.2 MB | أداء أبطأ على الشبكات الضعيفة |
| متوسطة | `MASTER_SETUP` لا يشمل 0014–0016 | خطر تشغيل Bootstrap ناقص على مشروع جديد |
| متوسطة | تعارض أرقام Patch/Migration | تم توثيقه لكن يبقى مصدر لبس |
| منخفضة | `dist/` محلي فقط | ليس نشراً ولا حزمة إنتاج معتمدة |
| منخفضة | لا Git repo | لا يوجد Commit/PR/Push |

تفاصيل المعالجة في `REMAINING_ISSUES.md`.

---

## 11. الحكم النهائي

- **سلامة المصدر:** جيدة. لا أخطاء بناء أو استيراد أو اختبارات محلية.
- **البناء الإنتاجي:** ناجح محلياً.
- **الجاهزية للإنتاج:** غير مكتملة.
- **الجاهزية لـ GitHub:** المصدر متماسك، لكن يلزم قرار المستخدم ومراجعة النواقص قبل الدفع.
- **الجاهزية لـ Cloudflare:** غير جاهزة؛ يلزم اختبار قبول حقيقي وبيانات Supabaseحية.
- **أكبر خطر:** عدم القدرة على إثبات سلوك Supabase الحي، ومشكلة دخول Owner.

**لا يمكن اعتبار هذه النسخة نسخة إنتاجية نهائية حتى يتم حل مشكلة دخول Owner والتحقق من الترحيلات والسياسات والدوال على المشروع الحي.**
