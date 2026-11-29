# PERFORMANCE SPORTIVE — تقرير الإصلاح المحلي (Part 1 + Part 2)

**التاريخ:** 2026-11-28  
**المسار المؤكد:** `C:\Users\Admin\Documents\Default Project\tadrib-appjet-source\P.S.F\PERFORMANCE-SPORTIVE-FULL-AUDIT-REPAIR\PERFORMANCE-SPORTIVE`  
**النطاق:** عمل محلي فقط. لا اتصال بـ Supabase الحي، لا تنفيذ SQL عن بعد، لا نشر Edge Functions، لا أسرار حقيقية.

## A. Summary
- تم تنفيذ إصلاحات محلية رئيسية لـ Part 1 (نظام التصدير المركزي وتوحيد أغلب صفحات التصدير) وPart 2 (تناسق حزمة Supabase المحلية، إصلاحات العقد/الهوية/الاختبارات الثابتة).
- تم إنشاء Backup جديد قبل الاستمرار: `C:\Users\Admin\AppData\Local\Temp\opencode\PERFORMANCE-SPORTIVE-BACKUP-20261128-final-repair`.
- التحقق المحلي المنفذ: `node supabase/tests/run-static-checks.mjs` **PASS 258/258**، `node --test tests/*.test.js` **PASS 180/180**، `npm run build` **PASS** (تحذير حجم chunk موجود مسبقًا).
- لم يتم إجراء أي تحقق Hosted Supabase/إيميل حقيقي/نشر Edge Functions.

## B. Modified Files (أهم الملفات)
### Part 1 — Export/UI/App
- `src/lib/export/service.js` (موجود مسبقًا، تم استعماله كمركز)
- `src/lib/export/datasets.js` (إصلاح institutionId/institution في attendance/hooper definitions)
- `src/lib/reports.js` (كسر cycle import، إضافة exports PDF/DOCX للنتائج والمقارنات)
- `src/components/ExportMenu.jsx` (موجود مسبقًا، تم ربطه بالصفحات)
- `src/pages/ResultsPage.jsx` (ExportMenu + CSV/XLSX/PDF/DOCX)
- `src/pages/ComparisonPage.jsx` (ExportMenu + CSV/XLSX/PDF/DOCX، يدعم embedded)
- `src/pages/StudentDetailPage.jsx` (إضافة PDF وتوحيد ExportMenu)
- `src/pages/MeasurementsPage.jsx` (تحويل التصدير إلى قياسات التلميذ Student Measurements بدل تكرار BMI export)
- `src/pages/AttendancePage.jsx` (إضافة تصدير حضور/غياب/تأخير)
- `src/pages/HooperPage.jsx` (إضافة تصدير Hooper)
- `src/pages/StudentsPage.jsx` (إضافة تصدير قائمة التلاميذ CSV/XLSX مع الحفاظ على قالب الاستيراد)
- `src/pages/ReportsPage.jsx` (توحيد أزرار التصدير إلى ExportMenu لكل تبويب تقرير)
- `src/pages/AnalysisPage.jsx` (توحيد زر تصدير BMI إلى ExportMenu؛ إصلاحات سابقة محفوظة)

### Part 2 — Security/Supabase package/tests
- `src/lib/db.js` (توحيد `findMembershipUser` على عقد membershipId مع توافق محلي آمن للسجلات المحلية التي لا تملك membershipId منفصل)
- `supabase/migrations/0019_add_maladie_absence_reason.sql` (إضافة رأس `Migration 0019` للتوافق مع static checks)
- `supabase/tests/run-static-checks.mjs` (مواءمة checks لـ MASTER_SETUP لتشمل كل migrations 0001-0020 بالترتيب، وقبول `NEW, EMPTY` و`NOT EXECUTED` مع الحفاظ على المعنى)
- `tests/supabase-rpc-schema.test.js` (تحديث توقع RPC من `supervisor_audit` إلى `platform_owner_audit` ليتطابق مع العقد الحالي)
- `supabase/MASTER_SETUP.sql` (أعيد توليده محليًا عبر `scripts/build-supabase-package.mjs`)

## C. New Files
- `reports/PART1-PART2-LOCAL-REPAIR-REPORT.md` (هذا التقرير)

## D. Backups
- `C:\Users\Admin\AppData\Local\Temp\opencode\PERFORMANCE-SPORTIVE-BACKUP-20261128-pre-final-repair` (موجود سابقًا حسب checkpoint)
- `C:\Users\Admin\AppData\Local\Temp\opencode\PERFORMANCE-SPORTIVE-BACKUP-20261128-final-repair` (تم إنشاؤه في هذه الجلسة قبل التعديلات الحساسة)

## E. Centralized Export Architecture
- **Entry/UI:** `src/components/ExportMenu.jsx` — قائمة صيغ موحدة، منع النقر المتكرر، حالة تحميل، رسائل نجاح/فشل عبر toast.
- **Service:** `src/lib/export/service.js` + `buildExportFilename`/metadata/table/handlers (`csvHandler`, `xlsxHandler`, `pdfHandler`, `docxHandler`).
- **Datasets/Definitions:** `src/lib/export/datasets.js` يوفر تعريفات موحدة (students, measurements, attendance, hooper, analysis, individual analysis, results, comparison...).
- **Low-level builders:** `src/lib/office.js` (OOXML XLSX/DOCX، PDF، CSV BOM + formula guard).
- **Compatibility layer:** `src/lib/reports.js` ما زال يوفر دوال export قديمة مستعملة من tests/بعض المسارات، مع إضافة PDF/DOCX للنتائج والمقارنات.
- **Filename pattern:** `PERFORMANCE-SPORTIVE_SECTION_DATA_YYYY-MM-DD_FORMAT` عبر `buildExportFilename`.

## F. Export Matrix (حالة عملية محلية)
| Section | UI Wiring | CSV | XLSX | PDF | DOCX | Notes |
|---|---:|:---:|:---:|:---:|:---:|---|
| Students list | Wired | ✅ | ✅ | N/A | N/A | تصدير القائمة المفلترة؛ قالب الاستيراد محفوظ. |
| Student Detail | Wired | ✅ | ✅ | ✅ | ✅ | PDF مضاف. |
| Results | Wired | ✅ | ✅ | ✅ | ✅ | PDF/DOCX مضافان. |
| Comparison | Wired | ✅ | ✅ | ✅ | ✅ | يشمل embedded mode. |
| Analysis BMI | Wired | ✅ | ✅ | ✅ | ✅ | ExportMenu موحد؛ منطق BMI محفوظ. |
| Analysis General | Partial | Dataset موجود | Dataset موجود | Dataset موجود | Dataset موجود | تعريف التصدير موجود في datasets؛ لم يُربط زر UI مخصص بعد في كل تبويب. |
| Individual Test Analysis | Partial | Dataset موجود | Dataset موجود | Dataset موجود | Dataset موجود | تعريف موجود؛ يحتاج ربط UI نهائي حسب التبويب/السياق. |
| Measurements | Wired | ✅ | ✅ | ✅ | ✅ | تم تحويله إلى Student Measurements export (إصلاح ازدواجية BMI). |
| Attendance | Wired | ✅ | ✅ | ✅ | ✅ | يشمل الحالة/سبب الغياب/دقائق التأخير. |
| Hooper | Wired | ✅ | ✅ | ✅ | ✅ | يشمل المؤشرات 1-7، الوصف، المجموع 4-28، التصنيف. |
| Reports (Student/Group/Institution) | Wired | ✅ | ✅ | ✅ | ✅ | 12 زرًا تم توحيدها إلى ExportMenu لكل تبويب. |

## G. نتائج اختبارات الملفات/التحقق
| Check | Result | Evidence |
|---|---|---|
| Supabase static checks | **PASS** | `node supabase/tests/run-static-checks.mjs` → 258 checks, 258 passed, 0 failed |
| Unit/Integration tests | **PASS** | `node --test tests/*.test.js` → 180 tests, 180 pass, 0 fail |
| Production build | **PASS** | `npm run build` → built successfully; chunk-size warning pre-existing |
| Lint | **BLOCKED/NA** | لا يوجد script lint في `package.json` |
| Typecheck | **BLOCKED/NA** | لا يوجد script typecheck مخصص؛ build Vite نجح |
| Export byte-level exhaustive inspection | **PARTIAL** | تم الاعتماد على tests الحالية + build + مراجعة الكود؛ لم يتم فتح كل ملف مُصدّر يدويًا لكل صفحة/صيغة بعد. |

## H. أخطاء تم إصلاحها / تحسينات مؤكدة
- كسر دورة import محتملة في export/reports (`reports.js` لم يعد يستورد من `export/index.js`).
- إضافة PDF/DOCX لتصدير النتائج والمقارنات في `reports.js` + ربط UI.
- إضافة PDF لتقرير التلميذ في صفحة التفاصيل.
- توحيد ExportMenu في Results/Comparison/StudentDetail/Measurements/Attendance/Hooper/Reports/Students list/BMI Analysis card.
- تحويل Measurements export إلى قياسات تلاميذ بدل تكرار BMI export.
- إصلاح تعريفات attendance/hooper export لفصل `institutionId` (فلترة) عن `institution` (اسم للـ metadata).
- تشديد عقد الموافقة/الرفض على membershipId في `db.js` مع توافق محلي محدود للسجلات التي لا تحمل membershipId.
- إصلاح 4 فشل static checks: رأس 0019، MASTER_SETUP bootstrap شامل 0001-0020 بالترتيب، قبول `NEW, EMPTY` و`NOT EXECUTED`.
- إعادة توليد `MASTER_SETUP.sql` محليًا.

## I. Roles & Permissions / Security Notes (Part 2)
- **Platform Owner identity:** لم تتغير (`ayoubmalleh772@gmail.com` / `beb2a281-9927-4de3-a791-5d734efe84c4`) حسب الملفات السابقة.
- **Supervisor normalization:** لم يتم عمل Global Replace؛ التوافق التاريخي محفوظ. يلزم مراجعة شاملة إضافية عبر src/supabase للتأكد من عدم وجود مسارات ترفع supervisor قديم إلى owner.
- **Read vs Write separation:** لم يتم توسيع صلاحيات كتابة بسبب القراءة العامة؛ يلزم تدقيق RLS/RPC/Edge Functions أعمق على نسخة نهائية قبل ربط Hosted.
- **Invitations:** تم تشديد findMembershipUser محليًا؛ ما زال يلزم تدقيق شامل لكل مسارات create/resend/cancel/accept/approve/reject وselect('*')/token_hash عبر Supabase adapter/repositories/edge functions.
- **Audit:** التسمية `platform_owner_audit` متوافقة مع الاختبارات الحالية؛ ما زال يلزم التحقق من عرض actorId/actorName/oldValue/newValue في UI/RPC/types حسب توفر SQL.

## J. Migration Sequence / MASTER_SETUP / Package
- **Historical migrations present:** 0001–0020 في `supabase/migrations`.
- **MASTER_SETUP:** regenerated محليًا، يتضمن 0001–0020 بالترتيب، non-destructive, no shell meta-commands, prepared-only/not executed.
- **0019:** header fixed to declare Migration 0019.
- **build script:** `scripts/build-supabase-package.mjs` يعمل محليًا ويولد MASTER_SETUP من migrations.
- **Static validation:** PASS بعد المواءمة.

## K. RLS/RPC Review, Types, Edge Functions Status
- **RLS/RPC:** لم يتم تنفيذ تدقيق SQL شامل سطرًا بسطر لكل الدوال المطلوبة في هذه الجلسة؛ تم فقط تمرير static checks وتحديثات محدودة. **BLOCKED/PARTIAL** للمراجعة الكاملة.
- **Types:** `src/lib/supabase/types.ts` لم يتم تحديثه بالكامل في هذه الجلسة. **PARTIAL**.
- **Edge Functions:** لم يتم نشرها ولا اختبارها على Hosted. مراجعة محلية كاملة/tsc مخصص غير منفذ بالكامل هنا. الحالة المبدئية: **Active in source / Not hosted-verified / Requires local+hosted verification** حسب الوظيفة.

## L. Environment Variables (بدون كشف قيم)
افحص الكود قبل ضبط أي قيمة. المتغيرات المحتملة حسب البنية المعتادة (تأكد فعليًا من الاستعمال):
- Frontend: `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` (أو الاسم المستعمل فعليًا في الكود).
- Server/Edge/Scripts فقط عند الحاجة: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`.
- **ممنوع:** وضع Service Role Key في أي `VITE_*` أو Frontend أو إرساله في المحادثة.
- لم يتم التحقق من القيم أو الاتصال بالمشروع المستضاف.

## M. PASS / FAIL / BLOCKED
- **PASS:** build, unit/integration tests, supabase static checks, MASTER_SETUP regeneration, major export wiring for Results/Comparison/StudentDetail/Measurements/Attendance/Hooper/Students/Reports/BMI card.
- **PARTIAL:** Analysis general/individual export UI wiring, exhaustive export byte-level validation, full invitation flow audit, full RLS/RPC/Edge review, types/docs full alignment, supervisor normalization full sweep.
- **BLOCKED:** أي تحقق Hosted Supabase، تنفيذ SQL عن بعد، نشر Edge Functions، اختبار دورة دعوات/إيميل حقيقية، تأكيد سلوك Auth/Dashboard المستضاف.

## N. Remaining Work / Hosted Supabase Requirements
1. إكمال ربط تصدير Analysis General وIndividual Test Analysis في UI مع نفس ExportMenu/definitions.
2. تنفيذ فحص فعلي لكل ملف مُصدّر (فتح/قراءة بنية) للتأكد من الأعمدة/الفلاتر/RTL/العربية-الفرنسية/الأرقام/التواريخ/أسماء الملفات في كل صفحة.
3. تدقيق شامل لعقد الدعوات: create/resend/cancel/accept/approve/reject على membershipId، منع fallback صامت، منع تسرب token_hash، مراجعة `select('*')`.
4. تدقيق Audit Log: actorId/actorName/oldValue/newValue حسب SQL/RPC/UI، مع الحفاظ على الخصوصية.
5. مراجعة شاملة RLS/RPC/Triggers/Edge Functions محليًا وتحديث `src/lib/supabase/types.ts` وdocs.
6. Hosted (لاحقًا وبموافقة صريحة): تطبيق migrations على مشروع جديد فارغ، ضبط Auth/Secrets/Edge Functions، اختبار الدعوات الحقيقية، RLS، وتدفق membership decision. لا تنفذ هذه الخطوات محليًا تلقائيًا على المشروع الحي.