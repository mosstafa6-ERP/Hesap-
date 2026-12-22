/// خدمات وهمية ومساعدات الطبقة 3 — بلا أي اعتماد خارجي جديد.
///
/// خرائط الجلسات الجاهزة لكل دور، ومساعد تشغيل متتابع بانتظار النتائج،
/// ومفتشات قراءة على الحالة تُستعمل من اختبارات الطبقات الثلاث حصراً.
/// كل شيء فوق InMemoryDb — لا SharedPreferences ولا تخزين آمن ولا ملفات
/// على القرص في أي اختبار (القاعدة 2).
library;

import 'package:governance/governance.dart';

import 'package:hesab_app/app_state.dart';

import 'demo_data.dart';

/// تشغيل قائمة دوال متتابعة بانتظار اكتمال كل واحدة — لسيناريوهات
/// متعددة الخطوات التي تُبنى أرضيتها دفعة واحدة.
List<Object?> runAllAndAwait(List<Object? Function()> steps) =>
    steps.map((step) => step()).toList();

/// مفتش قراءة: ميزان المراجعة الكامل لحالة التطبيق.
TrialBalance trialBalanceOf(AppState state) =>
    TrialBalance.of(state.db.journalEntries);

/// مفتش قراءة: هل الميزان الشامل متوازن؟ (يُدعى بعد كل عملية مالية).
bool isTrialBalanced(AppState state) => trialBalanceOf(state).isBalanced;

/// مفتش قراءة: أرصدة الصناديق النشطة معرفةً بالمعرف.
Map<String, int> registerBalances(AppState state) => {
      for (final r in state.cash.activeRegisters(branchId: 1))
        r.id: r.balanceMinor,
    };

/// مفتش قراءة: عدد فواتير البيع المُنشأة.
int salesInvoicesCount(AppState state) => state.db.salesInvoices.length;

/// مفتش قراءة: أطوال عدادات الترقيم الحالية — للتحقق من «لا استهلاك دون
/// حاجة» بعد أي رفض.
Map<String, int> sequencePeeks(AppState state, List<String> keys) => {
      for (final k in keys) k: state.db.peekSequence(k),
    };

/// جلسة إعادة استخدام للدور — اختصار فوق الخريطة الجاهزة.
UserSession roleSession(Role role) => sessionOf(role);
