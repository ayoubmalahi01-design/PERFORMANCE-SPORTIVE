# تقرير الإصلاح المحلي — PERFORMANCE SPORTIVE (2026-11-25)

الحالة: **BLOCKED** (لأسباب بيئية: تعذّر `npm ci` و`npm run build` هنا لعدم وجود شبكة). لا يوجد dist ولا ZIP نهائي جاهز للنشر.

## تعديلات منفّذة
1. حذف `public/_redirects` (كان يحتوي `/* /index.html 200` ويتعارض مع `not_found_handling = single-page-application` → خطأ 100324).
2. `scripts/verify-final-zip.mjs`: إزالة `dist/_redirects` من الملفات المطلوبة (كان سيعيد المشكلة عند كل إصدار).
3. `scripts/verify-static.mjs`: 3 فحوصات جديدة (لا `_redirects` في public ولا في dist، وبقاء إعداد SPA في wrangler).
4. `tests/supabase-rpc-schema.test.js`: العدد المتوقع لـ `verify_jwt = true` من 3 إلى 4 (أُضيفت دالة account-management).

## نتائج الاختبارات
- npm ci: لم يُنفَّذ (لا شبكة).
- npm test: 119 ناجح / 5 فاشل — كلها ERR_MODULE_NOT_FOUND (jszip ×4، @supabase/supabase-js ×1)، أي بسبب غياب node_modules وليس خللاً في الكود.
- verify:static: 47 ناجح / 0 فاشل / 1 متخطّى.
- test:supabase: 244 / 244.
- npm run build: لم يُنفَّذ.

## تحديث 2 — المؤسسات لا تظهر لصاحب المنصة
- الكود يعرض ما يرجعه Supabase فقط؛ إذا حجبت RLS الصفوف تكون النتيجة قائمة فارغة دون خطأ.
- أُضيف في `PlatformOwnerDashboard.jsx` تنبيه واضح عند القائمة الفارغة + زر «إعادة المحاولة» (يستدعي refresh)، وثلاثة مفاتيح ترجمة في `i18n.js`.
- السبب الحقيقي يُحدَّد بفحص القراءة فقط على Supabase (انظر الرد).

## تحديث 3 — تدقيق شامل كمستخدم
- `public/_headers`: أُضيف `https://*.supabase.co` إلى `img-src`. السبب: شعار المؤسسة يُعرض بعد إعادة التحميل عبر رابط موقّع من Supabase Storage، وكانت CSP تحجبه (يظهر فقط مباشرة بعد الرفع).
- فحوصات سليمة: 0 استيراد مكسور، كل وجهات navigate موجودة، كل الصلاحيات المستعملة معرّفة، ترجمة AR/FR/EN كاملة (904 مفتاح)، لا eval ولا innerHTML ولا console.log، الإنتاج لا يعود لوضع تجريبي بصمت.
