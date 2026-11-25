# PERFORMANCE SPORTIVE — النواقص والمخاطر المتبقية

**التاريخ:** 25 نوفمبر 2026  
**الحالة:** النسخة مبنية ومختبرة محلياً، لكنها **ليست جاهزة للإنتاج** بعد.

---

## 1. جدول الأولويات

| # | العنصر | الخطورة | الحالة | ما يلزم |
|---:|---|---|---|---|
| 1 | دخول Platform Owner | **حرجة** | مفتوح | بيانات الحساب والخطأ الفعلي وفحص `app.my_context()` |
| 2 | التحقق من Supabase الحي | **عالية** | مفتوح | قراءة Migration history وRLS/RPC/Storage/Edge |
| 3 | اختبارات Pompe/Perfix المخصصة | **عالية** | غير منفذ | قرار مجال عمل + Migration إضافية معتمدة |
| 4 | اختبارات E2E/متصفح/جوال | **عالية** | غير منفذ | أداة E2E أو اختبار قبول يدوي |
| 5 | حجم الحزمة 2.2 MB | متوسطة | غير معالج | Code splitting اختياري |
| 6 | `MASTER_SETUP` لا يشمل 0014–0016 | متوسطة | موثق | قرار تغليف/توثيق |
| 7 | تعارض أرقام Patch/Migration | متوسطة | موثق | مراجعة بشرية عند التطبيق |
| 8 | لا Git repo / لا Commit | منخفضة | مفتوح | تهيئة Git عند الموافقة |
| 9 | `dist/` محلي فقط | منخفضة | مقصود | لا يُعتبر نشراً |

---

## 2. دخول Platform Owner — تحليل مفتوح

### 2.1 الوضع

الحساب موجود ونشط في Supabase، لكن صاحب المنصة لا يستطيع الدخول. لم يتم تقديم:

- نص الخطأ الظاهر في الواجهة.
- هل الفشل في `signInWithPassword` أم بعد نجاح Auth.
- قيمة `profiles.platform_role`.
- قيمة `profiles.account_status`.
- حالة `institution_memberships`.
- نتيجة `app.my_context()`.
- هل المشروع الحي يحتوي Migration `0013–0016` فعلاً.
- هل Schema `app` مكشوف في Data API.

بدون هذه البيانات، أي “إصلاح” سيكون تخميناً وقد يضر بحساب حقيقي.

### 2.2 المسار البرمجي

1. `LoginPage` → `AppContext.login`.
2. `authService.signInWithPassword` → Supabase Auth.
3. `authService.getContext` → `client.schema('app').rpc('my_context')`.
4. `dbAdapter.loadSnapshot` → قراءة profiles/memberships/access.
5. `mapUser` يحدد `role` و`membershipStatus`.
6. إذا لم يكن `active` → توجيه إلى `awaiting-approval`.

### 2.3 الأسباب المحتملة (بدون ترجيح)

| الاحتمال | ما يجب فحصه |
|---|---|
| Schema `app` غير مكشوف في Data API | إعدادات Supabase > API > Exposed schemas |
| `app.my_context()` غير موجود أو غير ممنوح | `pg_proc` + Grants |
| `profiles.platform_role` فارغ أو مختلف | استعلام profile |
| بريد profile مختلف عن بريد Auth (حالة أحرف/مسافات) | مقارنة `lower(btrim(email))` |
| UUID profile لا يطابق UUID Auth | مقارنة `auth.users.id` و`profiles.id` |
| `account_status` ليس `active` | استعلام profile |
| العضوية `pending`/`rejected` | `institution_memberships.status` |
| لا توجد مؤسسات مرئية | `supervisor_institution_access` |
| كلمة المرور أو تأكيد البريد | `auth.users` + رسالة الخطأ |
| الحساب محظور | `banned_until` |
| Build قديم يستخدم مفتاحاً/URL خاطئاً | متغيرات البيئة في النشر |

### 2.4 ما تم تجهيزه

استعلامات تشخيص **قراءة فقط** في `SUPABASE_PENDING_CHANGES.md`. لا تغيّر أي بيانات.

### 2.5 المطلوب من صاحب المشروع

أرسل:

1. نص الخطأ كما يظهر (Screenshot أو رسالة).
2. هل تصل إلى صفحة “قيد الموافقة” أم تبقى في صفحة الدخول؟
3. نتيجة الاستعلامات التشخيصية.
4. تأكيد أن الموقع المنشور يستخدم نفس مشروع Supabase `dnauaplmyccplqxfjzur`.

---

## 3. التحقق من Supabase الحي

### 3.1 ما لم يُتحقق منه

- تطبيق `0013–0016` فعلياً وترتيبها.
- وجود الأعمدة `account_status`, `suspended_at`, `deleted_at`.
- صحة `app_private.is_active_user()`.
- Grants على `app.set_account_status`.
- RLS على `coach_notebook` و`institutions` و`results`.
- Storage buckets وسياساتها.
- Edge Functions المنشورة وإصداراتها.
- كشف Schema `app` في PostgREST.

### 3.2 لماذا لا يمكن حلها محلياً

- لا اتصال بـ Supabase.
- لا تنفيذ SQL مسموح.
- لا بيانات اعتماد إدارية.
- لا يجوز تغيير RLS/Auth/Storage دون موافقة.

### 3.3 المخاطر

- قد يعمل البناء محلياً بينما تفشل القراءات/الكتابات على المشروع الحي.
- قد تختلف سياسات RLS بين المصدر والمشروع.
- قد تكون Edge Function قديمة ولا تتوافق مع `platform_owner`.

---

## 4. اختبارات Pompe وPerfix المخصصة

### 4.1 الوضع الحالي

النموذج يدعم أربعة مفاتيح فقط:

```text
hold, forearm, abs, navette
```

القيد موجود في:

- `test_definitions.key` → `check (key in ('hold','forearm','abs','navette'))`
- `results.test_key` → نفس القيد
- `test_cancellations.test_key` → نفس القيد
- واجهة `src/lib/db.js` → `TEST_KEYS` ثابتة

لا يوجد جدول BARÈME عام لأي اختبار مخصص. `sur20_barmes.levels` و`legacy_barmes` مرتبطان بالنموذج الحالي.

### 4.2 لماذا لم يُنفَّذ

- لا يوجد نموذج مجال معتمد لـ Pompe/Perfix.
- لا توجد قيم BARÈME معتمدة.
- تغيير القيود قد يفتح مفاتيح غير صالحة أو يكسر النتائج التاريخية.
- إضافة اختبارات دون قواعد تنقيط تعني نتائج بلا معنى.

### 4.3 ما يلزم قبل التنفيذ

1. تعريف الاختبار: الاسم، الوحدة، الاتجاه (أعلى/أقل أفضل)، طريقة القياس.
2. تعريف BARÈME: الجنس، الفئة، العتبات، الدرجات، الإصدار.
3. قرار: هل الاختبار رسمي يدخل المعدل العام أم إضافي لا يدخل؟
4. تصميم Migration إضافية + RLS + واجهة + تقارير + اختبارات.
5. موافقة صريحة قبل أي تطبيق.

التفاصيل المقترحة في `SUPABASE_PENDING_CHANGES.md`.

---

## 5. الاختبارات التشغيلية

### 5.1 ما هو موجود

- 151 اختبار وحدة.
- 45 فحصاً ثابتاً للتطبيق.
- 244 فحصاً ثابتاً لـ Supabase.
- بناء إنتاجي ناجح.

### 5.2 ما هو ناقص

- لا Playwright/Cypress.
- لا اختبار متصفح حقيقي.
- لا اختبار جوال/تابلت.
- لا اختبار RTL بصري.
- لا اختبار Lighthouse/PWA.
- لا اختبار قبول يدوي موثق.

### 5.3 الأثر

قد تظهر أخطاء في:

- التنقل بين الصفحات.
- النماذج والتحقق.
- الاستجابة على الشاشات الصغيرة.
- تحميل Service Worker.
- تحميل الخطوط/الأيقونات.
- سلوك RTL/LTR.

---

## 6. حجم الحزمة

```text
dist/assets/index-CmvlakOC.js   2,202.58 kB │ gzip: 796.87 kB
```

- ليست مشكلة وظيفية.
- قد تؤثر على سرعة التحميل على شبكات ضعيفة.
- الحل الاختياري: تقسيم الصفحات/المكتبات الثقيلة عبر Dynamic Import.
- أي تغيير هنا يحتاج اختبار قبول لأنه يغير ترتيب التحميل.

---

## 7. تغليف `MASTER_SETUP.sql`

- يتضمن `0001–0013` فقط.
- `0014` يتطلب وجود حساب Owner مسبقاً، ولا يصلح لمشروع فارغ.
- `0015` و`0016` ترقيات للمشروع الحي.
- الخطر: تشغيل `MASTER_SETUP` على مشروع حي أو الاعتقاد أنه يكفي لمشروع جديد.

**التوصية:** إبقاء Bootstrap منفصلاً عن ترقيات المشروع الحي، وإضافة ملف ترقية موحد `0014–0016` بعد مراجعة بشرية.

---

## 8. تعارض أرقام Patch وMigration

- `patches/0013_coach_sessions_audit_notebook.sql`
- `patches/0014_sessions_rls_initplan_fix.sql`

مستقلة عن:

- `migrations/0013_add_platform_owner_role.sql`
- `migrations/0014_platform_owner_identity.sql`

تم توضيح ذلك في `supabase/patches/README.md`. يبقى الخطر البشري عند التطبيق اليدوي.

---

## 9. الوثائق التاريخية

يوجد 42 ملف Markdown، بعضها يصف حالات سابقة (قبل 0016، قبل تثبيت الاعتماديات، قبل البناء). تم تحديث الوثائق الحالية الأساسية، لكن بعض تقارير المهام السابقة بقيت كسجل تاريخي.

**الخطر:** قارئ جديد قد يخلط بين حالة قديمة وحالة حالية.  
**التوصية:** الاعتماد على `FINAL_BUILD_STATUS.md` و`TEST_RESULTS.md` كمرجع الحالة الحالية.

---

## 10. Git والنشر

- مساحة العمل ليست Git repo.
- لا Commit، لا Branch، لا Push.
- لا نشر Cloudflare.
- `dist/` محلي وليس منشوراً.

**قبل GitHub:** مراجعة التغييرات، إنشاء فرع، Commit واضح، وعدم رفع `node_modules` أو `dist` أو `.env.production` إن كان يحتوي مفتاحاً حقيقياً (هو Publishable وليس Secret، لكن السياسة تحدد ذلك).

**قبل Cloudflare:** اختبار Build منشور، اختبار PWA، اختبار Supabase حي، وحل مشكلة Owner.

---

## 11. الخلاصة

المشروع في حالة **“Source Validated / Build Passing / Runtime Unverified”**.

لا يوجد دليل على عيب برمجي إضافي داخل النطاق المحلي. المخاطر المتبقية معظمها تشغيلية أو تتعلق بقاعدة البيانات الحية، ولا يمكن حلها بأمان دون بيانات وموافقة.
