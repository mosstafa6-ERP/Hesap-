/// TestHarness — الأرضية المعزولة الموحدة لكل اختبارات الطبقات الثلاث.
///
/// setUp ينشئ InMemoryDb جديدة حصراً (حالة تطبيق طازجة + بذرة الإقلاع +
/// بيانات demoFullStore)، وtearDown يتخلص من كل المراجع — لا ملفات على
/// القرص ولا pref على الجهاز ولا قاعدة بيانات حقيقية أبداً (القاعدة 2).
/// كل اختبار يعمل معزولاً وقابلاً للتوازي: لا حالة مشتركة بين الاختبارات.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hesab_app/app_state.dart';

import 'demo_data.dart';
import 'fake_services.dart';

/// الأرضية الموحدة — نسخة لكل اختبار على حدة.
class TestHarness {
  AppState? _state;

  /// حالة التطبيق الجاهزة — تُستدعى بعد [setUp] أو [setUpForWidgets] حصراً.
  AppState get state {
    final s = _state;
    if (s == null) {
      throw StateError('TestHarness: استدعِ setUp (أو setUpForWidgets) أولاً');
    }
    return s;
  }

  /// إعداد لاختبارات الخدمة الصرفة (test) — تهيئة حقيقية بلا نطاق ويدجت.
  Future<void> setUp() async {
    _state?.dispose();
    final s = AppState();
    await s.initialize();
    demoFullStore(s);
    _state = s;
  }

  /// إعداد لاختبارات الواجهة (testWidgets) — التهيئة بتوقيت حقيقي عبر
  /// runAsync لأن نطاق FakeAsync يجمّد مؤقتات initialize حتى بالضخ.
  Future<void> setUpForWidgets(WidgetTester tester) async {
    _state?.dispose();
    final s = AppState();
    await tester.runAsync(() => s.initialize());
    await tester.runAsync(() async => demoFullStore(s));
    _state = s;
  }

  /// التخلص الكامل — بلا أثر بعد نهاية كل اختبار.
  void tearDown() {
    _state?.dispose();
    _state = null;
  }

  // ── مساعدات تأكيد مشتركة ──

  /// الميزان الشامل متوازن بعد كل عملية — يُدعى بعد أي كتابة مالية.
  void expectBalanced() {
    final tb = trialBalanceOf(state);
    if (!tb.isBalanced) {
      throw StateError(
          'ميزان غير متوازن بعد العملية: مدين=${tb.totalDebitMinor} '
          'دائن=${tb.totalCreditMinor}');
    }
  }

  /// سلسلة التدقيق الإلحاقية سليمة — تُدعى بعد أي مسار كتابة كامل.
  void expectAuditVerified({bool expectVerified = true}) {
    expect(state.db.audit.verify(), expectVerified,
        reason: 'سلسلة هاش التدقيق الإلحاقية سليمة دائماً');
  }

  /// رصيد صندوق باسمه الحرفي.
  int registerBalance(String registerId) =>
      state.cash.requireActive(registerId).balanceMinor;

  /// كمية صنف حية.
  int itemQty(String itemId) => state.db.items[itemId]!.qty;

  /// دين سلفة موظف من القيود حصراً (د10).
  int advanceOutstandingOf(String employeeId) =>
      state.hrService.advanceOutstanding(employeeId);
}
