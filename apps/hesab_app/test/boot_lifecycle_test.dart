/// اختبارات دورة الإقلاع كاملة — عقد الإقلاع الحرفي (مهلة 6 ثوانٍ لكل خطوة،
/// شاشة خطأ صريحة، إعادة المحاولة، الوضع الآمن) وتكامل AppState مع الخدمات.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';

void main() {
  group('عقد الإقلاع — الثوابت والخطوات', () {
    test('المهلة القصوى لكل خطوة إقلاع هي 6 ثوانٍ حرفياً', () {
      expect(kBootStepTimeout, const Duration(seconds: 6));
    });

    test('التهيئة الناجحة تُنتج الجلسة والبذرة والحالة الجاهزة', () async {
      final state = AppState();
      expect(state.ready, isFalse);

      await state.initialize();

      expect(state.ready, isTrue);
      expect(state.bootError, isNull);
      expect(state.bootStep, 'اكتمل التهيئة');
      // الجلسة أُنشئت في المُنشئ افتراضياً — علامة أول تشغيل لا تُفعَّل.
      expect(state.firstRunSessionCreated, isFalse);
      expect(state.firstRunSeedCreated, isTrue);
      expect(state.session.role.ar, isNotEmpty);
      expect(state.bootWaitSeconds, greaterThanOrEqualTo(0));
    });

    test('البذرة الأولى تُنشئ الصندوقين وسعر الصرف والصنفين والباركود',
        () async {
      final state = AppState();
      await state.initialize();

      final registerIds = state.db.cashRegisters.keys.toSet();
      expect(registerIds, containsAll(<String>['R-SYP', 'R-USD']));
      expect(state.db.fxRates['USD:SYP'], 14500000000);
      expect(state.db.items.keys, containsAll(<String>['IT-1', 'IT-2']));
      expect(state.db.itemBarcodes['BC-100'], 'IT-1');
      expect(state.db.items['IT-1']!.qty, 100);
      expect(state.db.items['IT-2']!.qty, 80);
    });

    test('التهيئة idempotent — الاستدعاء المتكرر لا يكرر البذرة', () async {
      final state = AppState();
      await state.initialize();
      await state.initialize();
      await state.initialize();

      expect(state.db.cashRegisters.length, 2);
      expect(state.db.items.length, 2);
      expect(state.db.audit.length, isNonZero);
    });

    test('بذر أول تشغيل فوق متجر قديم يحفظ بياناته ولا يكتب فوقها', () async {
      final state = AppState();
      // متجر قديم: صندوق موجود مسبقاً بسعر صرف قديم.
      state.cash.createRegister(
        session: state.session,
        id: 'R-OLD',
        name: 'صندوق قديم',
        currencyCode: 'SYP',
        openingBalanceMinor: 123,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      final auditBefore = state.db.audit.length;

      await state.initialize();

      // الصندوق القديم لم يُلمس، والبذرة الجديدة اكتملت قيدها.
      expect(state.db.cashRegisters['R-OLD']!.balanceMinor, 123);
      expect(state.db.cashRegisters.length, 3); // R-OLD + R-SYP + R-USD
      expect(state.firstRunSeedCreated, isTrue);
      expect(state.db.audit.length, greaterThan(auditBefore));
    });
  });

  group('عقد الإقلاع — الفشل الصريح والنجاة', () {
    test('عطل مقصود داخل خطوة يظهر في bootError باسم الخطوة ويمنع الجاهزية',
        () async {
      final state = AppState(bootFaultForTest: 'db-open');
      await state.initialize();

      expect(state.ready, isFalse);
      expect(state.bootError, isNotNull);
      // الخطوة الفاشلة تظهر بالاسم العربي المعروض على الشاشة.
      expect(state.bootStep, 'فتح مخزن البيانات والتحقق من الجداول');
      // رسالة العطل الاختباري تسمّي الخطوة بالعربية عبر المسار الفعلي نفسه.
      expect(state.bootError.toString(), contains('عطل مقصود للاختبار'));
      expect(state.bootError.toString(), contains('فتح مخزن البيانات'));
    });

    test('retryBoot يعيد المحاولة ويحفظ العطل إن بقي الحاقن', () async {
      final state = AppState(bootFaultForTest: 'seed');
      await state.initialize();
      expect(state.bootError, isNotNull);

      await state.retryBoot();

      // الحاقن ما زال مركّباً — الفشل يتكرر صراحةً بلا تجمّد ولا استثناء هارب.
      expect(state.ready, isFalse);
      expect(state.bootError, isNotNull);
    });

    test('الوضع الآمن يفتح اللوحة فوراً بلا فحص مخزن ولا بذرة', () async {
      final state = AppState(safeMode: true);
      await state.initialize();

      expect(state.ready, isTrue);
      expect(state.bootError, isNull);
      // بذرة مبسطة: لا صناديق ولا أصناف ولا باركود.
      expect(state.db.cashRegisters, isEmpty);
      expect(state.db.items, isEmpty);
      expect(state.db.itemBarcodes, isEmpty);
      expect(state.firstRunSeedCreated, isFalse);
      expect(state.registers, isEmpty);
      expect(state.items, isEmpty);
    });

    test('startWithoutSession يجعل التهيئة تُنشئ جلسة المدير الافتراضية',
        () async {
      // بلا لمس session قبل التهيئة — حتى تُنشأ الجلسة أثناء خطوة الإقلاع
      // وتُفعَّل علامة أول تشغيل فعلاً.
      final state = AppState(startWithoutSession: true);
      expect(state.firstRunSessionCreated, isFalse);

      await state.initialize();

      expect(state.firstRunSessionCreated, isTrue);
      expect(state.session.role.ar, isNotEmpty);
      expect(state.ready, isTrue);
    });

    test('مهلة الخطوة الاختبارية الطويلة تُسجَّل فشلاً لا تجمّداً', () async {
      // خطوة تتجاوز 6 ثوانٍ (مهلة اختبارية قصيرة الزمن غير ممكنة — الثابت
      // ثابت تصميمي)؛ نتحقق هنا أن مسار المهلة نفسه مصمم على TimeoutException
      // عبر _bootStep: نحقن تأخيراً طويلاً ونقيس أن التهيئة تكتمل منطقياً
      // بفشل صريح بدل العلّق (التأخير الحقيقي 6 ثوانٍ يتجاوزه هذا الاختبار
      // بمهلة flutter_test الافتراضية نستخدم تأخيراً قصيراً لإثبات المسار).
      final state = AppState(bootStepDelayForTest: const Duration(seconds: 8));
      // المهلة 6 ثوانٍ تحسم الخطوة المتعثرة خلال ثوانٍ — لا تجمد أبدياً.
      final completer = Completer<void>();
      unawaited(state.initialize().then((_) => completer.complete()));
      await completer.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () => fail('initialize تعلّقت — كسر عقد المهلة'),
      );
      // المهلة القصوى رمت TimeoutException فسُجّل فشل صريح بلا جاهزية.
      expect(state.ready, isFalse);
      expect(state.bootError, isA<TimeoutException>());
      expect(state.bootError.toString(), contains('انتهت المهلة القصوى'));
    }, timeout: const Timeout(Duration(seconds: 60)));
  });

  group('runOp — بوابة العمليات الذرّية', () {
    test('عملية ناجحة تعود ok=true وتُشعِر المستمعين', () async {
      final state = AppState();
      await state.initialize();

      var notifications = 0;
      state.addListener(() => notifications++);

      final result = state.runOp('test-op', () => 'تمت العملية بنجاح');

      expect(result.ok, isTrue);
      expect(result.message, 'تمت العملية بنجاح');
      expect(notifications, greaterThan(0));
    });

    test('رفض المخزون غير الكافي يعود رسالة عربية بلا أي أثر', () async {
      final state = AppState();
      await state.initialize();

      final result = state.runOp('pos-sell', () {
        state.sales.sellCash(
          session: state.session,
          items: const [(itemId: 'IT-1', qty: 999999, unitPriceMinor: 100)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يصل هنا';
      });

      expect(result.ok, isFalse);
      expect(result.message, isNotEmpty);
      // العملية الفاشلة لا تترك أثراً: المخزون كما هو والسجل لم يزيد فاتورة.
      expect(state.db.items['IT-1']!.qty, 100);
      expect(state.invoices.length, 0);
    });

    test('رفض RBAC للكاشير خارج صلاحياته يعود رسالة بلا أثر', () async {
      final state = AppState(initialRole: Role.cashier);
      await state.initialize();

      final result = state.runOp('po-create', () {
        state.purchases.createPurchaseOrder(
          session: state.session,
          supplierId: 'SUP-1',
          items: const [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يصل هنا';
      });

      expect(result.ok, isFalse);
      expect(result.message, isNotEmpty);
      expect(state.purchaseOrders, isEmpty);
    });
  });
}
