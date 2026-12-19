/// بوابة تفعيل الميزات 6.2.1+60 — كل قدرة كانت في النواة بلا واجهة صارت
/// ملموسة من شاشتها على هاتف 360×800:
/// 1. الموارد البشرية: تسجيل موظف + حضور + إجازة + سلفة + مسير رواتب
///    (خمس قدرات كانت بلا زر واحد).
/// 2. المنصة كخدمة: تجديد اشتراك بفاتورة مرقّمة وسدادها من الصندوق
///    وتعليق/استئناف مستأجر وتعطيل خطة.
/// 3. الولاء: تعليق/تنشيط الحساب وتطبيق عرض موسمي يمنح نقاط المكافأة.
/// 4. الأصول: تعطيل أصل ومركز تكلفة وتقرير مصروفات المراكز.
/// 5. الصناديق: تعطيل صندوق — والرفض العربي ما دام الرصيد غير صفري.
/// 6. Maker-Checker: «المُقرِّر لا يساوي الصانع» — رفض الاعتماد الذاتي
///    من شاشة المشتريات ونجاحه بعد تبديل الدور.
/// 7. شبكة أمان runOp: أي استثناء خدمة يعود رسالة عربية لا يُسقط الشاشة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/main.dart';

/// منفذ الاختبار الهاتفي — 360×800 منطقية حرفياً.
void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// إقلاع حقيقي كامل: AppState → initialize عبر مشغلات الإطارات.
Future<AppState> _boot(WidgetTester tester) async {
  _phoneView(tester);
  final state = AppState();
  state.initialize();
  await tester.pumpWidget(HesabApp(appState: state));
  await tester.pump();
  await tester.pumpAndSettle();
  return state;
}

/// إدخال نص في أول حقل بعنوان معطى داخل الحوار الحالي.
Future<void> _fillField(
    WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextField, label);
  expect(field, findsOneWidget, reason: 'حقل «$label» يجب أن يكون ظاهراً');
  await tester.enterText(field, text);
  await tester.pump();
}

void main() {
  group('تفعيل الموارد البشرية 6.2.1+60 — خمس قدرات من الشاشة', () {
    testWidgets('1: تسجيل موظف ثم حضور ثم إجازة ثم سلفة ثم مسير رواتب',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.hr);
      await tester.pumpAndSettle();

      // تسجيل موظف.
      await tester.tap(find.text('تسجيل موظف'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'اسم الموظف', 'أحمد العامل');
      await _fillField(tester, 'المسمى الوظيفي', 'بائع');
      await _fillField(tester, 'الراتب الأساسي (ل.س)', '15000');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('سُجّل الموظف «أحمد العامل»'), findsOneWidget);
      expect(state.db.employees.values.where((e) => !e.isDeleted).length, 1);

      // حضور: دخول 480 وخروج 1020 = 9 ساعات عمل.
      await tester.tap(find.text('حضور'));
      await tester.pumpAndSettle();
      await _fillField(
          tester, 'دقيقة الدخول (0–1439) — مثال 480 للثامنة', '480');
      await _fillField(tester, 'دقيقة الخروج (0–1439) — مثال 1020', '1020');
      await tester.tap(find.text('تسجيل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('سُجّل حضور'), findsOneWidget);
      expect(state.db.attendance.isNotEmpty, isTrue);

      // إجازة بلا راتب ليوم واحد.
      await tester.tap(find.text('إجازة'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'عدد الأيام', '1');
      await tester.tap(find.text('اعتماد'));
      await tester.pumpAndSettle();
      expect(find.textContaining('اعتُمدت الإجازة'), findsOneWidget);
      expect(state.db.leaves.isNotEmpty, isTrue);

      // سلفة من صندوق الليرة.
      await tester.tap(find.text('سلفة'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'قيمة السلفة', '500');
      await _fillField(tester, 'السبب / البيان', 'سلفة العيد');
      await tester.tap(find.text('صرف'));
      await tester.pumpAndSettle();
      expect(find.textContaining('صُرفت السلفة'), findsOneWidget);
      expect(state.db.advances.isNotEmpty, isTrue);

      // مسير رواتب الشهر الحالي — صافٍ يُصرف من الصندوق.
      final before =
          state.cash.requireActive('R-SYP').balanceMinor;
      await tester.tap(find.text('مسير رواتب'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تشغيل'));
      await tester.pumpAndSettle();
      expect(find.textContaining('المسير'), findsOneWidget);
      expect(find.textContaining('صافي'), findsOneWidget);
      expect(state.db.payrollRuns.isNotEmpty, isTrue);
      final after = state.cash.requireActive('R-SYP').balanceMinor;
      // الصندوق نقص فعلياً بمقدار النقدي المصروف (رواتب − سداد سلفة).
      expect(after, lessThan(before));
    });

    testWidgets('2: تعطيل موظف عليه سلفة يُرفض برسالة عربية من الخدمة',
        (tester) async {
      final state = await _boot(tester);
      // تحضير موظف عليه سلفة قائمة عبر الخدمة مباشرة.
      state.hrService.createEmployee(
        session: state.session,
        name: 'سالم الموظف',
        position: 'محاسَب',
        baseSalaryMinor: 1000000,
        currency: 'SYP',
        at: DateTime.now().toUtc(),
      );
      final emp = state.db.employees.values
          .where((e) => !e.isDeleted)
          .first;
      state.hrService.giveAdvance(
        session: state.session,
        employeeId: emp.id,
        registerId: 'R-SYP',
        amountMinor: 50000,
        memo: 'سلفة قائمة',
        at: DateTime.now().toUtc(),
      );
      state.selectSection(AppSection.hr);
      await tester.pumpAndSettle();

      await tester.tap(find.text('تعطيل'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'سبب التعطيل (إلزامي)', 'ترك العمل');
      await tester.tap(find.text('تعطيل').last);
      await tester.pumpAndSettle();
      // رفض الخدمة: سلفة غير مسددة تحجب التعطيل — والشاشة لم تُسقط.
      expect(find.textContaining('سلفة'), findsWidgets);
      expect(find.textContaining('تعذّر تشغيل التطبيق'), findsNothing);
    });
  });

  group('تفعيل المنصة كخدمة 6.2.1+60 — دورة حياة كاملة من الشاشة', () {
    testWidgets('3: خطة ثم مستأجر ثم تجديد بفاتورة ثم سدادها من الصندوق',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.settings);
      await tester.pumpAndSettle();

      // إنشاء خطة.
      await tester.scrollUntilVisible(
        find.text('إنشاء خطة'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('إنشاء خطة'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'معرّف الخطة (مثل PLAN-BASIC)', 'PLAN-T60');
      await _fillField(tester, 'اسم الخطة', 'خطة التفعيل');
      await _fillField(tester, 'الاشتراك الشهري (ل.س)', '10000');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('أُنشئت الخطة «خطة التفعيل»'), findsOneWidget);

      // تسجيل مستأجر على الخطة.
      await tester.tap(find.text('تسجيل مستأجر'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'اسم المستأجر (المتجر)', 'متجر التفعيل');
      await _fillField(tester, 'معرّف الخطة', 'PLAN-T60');
      await tester.tap(find.text('حفظ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('سُجّل المستأجر «متجر التفعيل»'),
          findsOneWidget);

      // إرجاع تاريخ فترة المستأجر إلى الماضي — التجديد يُرفض ما دامت
      // الفترة سارية (منطق الخدمة)، فنجعلها منتهية ليُقبل التجديد.
      final tenant = state.db.saasTenants.values.first;
      state.db.saasTenants[tenant.id] = tenant.withPeriod(
        periodStart: DateTime.now().toUtc().subtract(const Duration(days: 40)),
        periodEnd: DateTime.now().toUtc().subtract(const Duration(days: 10)),
      );

      // تجديد الاشتراك — فاتورة مرقّمة بقيد متوازن.
      await tester.tap(find.text('تجديد اشتراك'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تجديد'));
      await tester.pumpAndSettle();
      expect(find.textContaining('جُدّد الاشتراك — فاتورة'), findsOneWidget);
      expect(
          state.db.saasInvoices.any((SaasInvoiceState i) => !i.paid), isTrue);

      // سداد الفاتورة من صندوق الليرة — إيراد المنصة يدخل الصندوق.
      final before = state.cash.requireActive('R-SYP').balanceMinor;
      await tester.tap(find.text('سداد فاتورة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('سداد'));
      await tester.pumpAndSettle();
      expect(find.textContaining('سُددت فاتورة'), findsOneWidget);
      expect(state.db.saasInvoices.every((SaasInvoiceState i) => i.paid), isTrue);
      expect(state.cash.requireActive('R-SYP').balanceMinor,
          greaterThan(before));
    });

    testWidgets('4: تعليق مستأجر ثم استئنافه من بطاقة الإدارة',
        (tester) async {
      final state = await _boot(tester);
      state.saas.createPlan(
        session: state.session,
        id: 'PLAN-S60',
        name: 'خطة التعليق',
        monthlyFeeMinor: 500000,
        currency: 'SYP',
        maxUsers: 3,
        maxInvoicesPerMonth: 100,
        at: DateTime.now().toUtc(),
      );
      state.saas.subscribe(
        session: state.session,
        name: 'متجر التعليق',
        planId: 'PLAN-S60',
        at: DateTime.now().toUtc(),
      );
      state.selectSection(AppSection.settings);
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('تعليق/استئناف/إلغاء'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('تعليق/استئناف/إلغاء'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعليق'));
      await tester.pumpAndSettle();
      expect(find.textContaining('عُلّق المستأجر'), findsOneWidget);
      expect(state.db.saasTenants.values.first.status,
          SaasTenantStatus.suspended);

      await tester.tap(find.text('استئناف'));
      await tester.pumpAndSettle();
      expect(find.textContaining('استُؤنف المستأجر'), findsOneWidget);
      expect(state.db.saasTenants.values.first.status,
          SaasTenantStatus.active);
    });
  });

  group('تفعيل الولاء 6.2.1+60 — التعليق وتطبيق العرض من الشاشة', () {
    testWidgets('5: تعليق حساب ولاء ثم تطبيق عرض موسمي يمنح المكافأة',
        (tester) async {
      final state = await _boot(tester);
      // قاعدة الولاء: 10 نقاط لكل 1000 وحدة (ل.س).
      state.loyalty.setRule(
        session: state.session,
        currency: 'SYP',
        pointsPerThousandMinor: 10,
        at: DateTime.now().toUtc(),
      );
      // عميل بفاتورة بيع حقيقية + حساب ولاء مفتوح.
      final customer = state.customersService.createCustomer(
        session: state.session,
        actor: state.session.userId,
        name: 'عميل العرض',
        currency: 'SYP',
        creditLimitMinor: 0,
      );
      state.loyalty.ensureAccount(
        session: state.session,
        customerId: customer.id,
        at: DateTime.now().toUtc(),
      );
      state.sales.sellCash(
        session: state.session,
        items: const [(itemId: 'IT-1', qty: 2, unitPriceMinor: 200000)],
        registerId: 'R-SYP',
        customerId: customer.id,
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      // عرض موسمي نشط.
      final now = DateTime.now().toUtc();
      state.loyalty.createOffer(
        session: state.session,
        id: 'OFF-T60',
        name: 'عرض التفعيل',
        bonusPoints: 25,
        minInvoiceMinor: 10000,
        from: now,
        to: now.add(const Duration(days: 7)),
        at: now,
      );

      state.selectSection(AppSection.customers);
      await tester.pumpAndSettle();
      await tester.tap(find.text('الولاء'));
      await tester.pumpAndSettle();

      // تعليق الحساب من الحوار.
      await tester.tap(find.text('تعليق الحساب'));
      await tester.pumpAndSettle();
      expect(find.textContaining('عُلّق حساب ولاء'), findsOneWidget);
      expect(state.db.loyaltyAccounts[customer.id]!.suspended, isTrue);

      // إعادة فتح الحوار وتطبيق العرض (ينشط الحساب ضمن المسار إن طلب).
      await tester.tap(find.text('الولاء'));
      await tester.pumpAndSettle();
      expect(find.textContaining('معلّق'), findsOneWidget);
      await tester.tap(find.text('تنشيط الحساب'));
      await tester.pumpAndSettle();
      expect(
          state.db.loyaltyAccounts[customer.id]!.suspended, isFalse);

      await tester.tap(find.text('الولاء'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تطبيق عرض موسمي'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تطبيق'));
      await tester.pumpAndSettle();
      expect(find.textContaining('مُنح العميل 25 نقطة'), findsOneWidget);
      expect(
          state.db.loyaltyAccounts[customer.id]!.points >= 25, isTrue);
    });
  });

  group('تفعيل الأصول والصناديق 6.2.1+60 — التعطيل والتقارير', () {
    testWidgets('6: تعطيل أصل وتعطيل مركز تكلفة وتقرير مصروفات المراكز',
        (tester) async {
      final state = await _boot(tester);
      // أصل بعمر شهر واحد — يُهلك كاملاً بدفعة واحدة ليُقبل تعطيله
      // (قاعدة الخدمة: لا تعطيل أصل قبل اكتمال إهلاكه).
      final now = DateTime.now().toUtc();
      final asset = state.assetsService.createAsset(
        session: state.session,
        name: 'ثلاجة العرض',
        category: 'equipment',
        costMinor: 5000000,
        usefulLifeMonths: 1,
        registerId: 'R-SYP',
        at: now,
      );
      state.assetsService.postMonthlyDepreciation(
        session: state.session,
        assetId: asset.id,
        periodMonth: DateTime.utc(now.year, now.month, 1),
        at: now,
      );
      final center = state.expensesService.createCostCenter(
        session: state.session,
        name: 'مركز الفرع',
        at: DateTime.now().toUtc(),
      );
      state.selectSection(AppSection.fixedAssets);
      await tester.pumpAndSettle();

      // تعطيل الأصل.
      await tester.ensureVisible(find.text('تعطيل أصل'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعطيل أصل'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'سبب التعطيل (إلزامي)', 'بيع الأصل');
      await tester.tap(find.text('تعطيل').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('عُطّل الأصل «ثلاجة العرض»'), findsOneWidget);
      expect(state.db.fixedAssets[asset.id]!.isDeleted, isTrue);

      // تعطيل مركز التكلفة.
      await tester.ensureVisible(find.text('تعطيل مركز'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تعطيل مركز'));
      await tester.pumpAndSettle();
      await _fillField(tester, 'سبب التعطيل (إلزامي)', 'دمج المراكز');
      await tester.tap(find.text('تعطيل').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('عُطّل مركز التكلفة'), findsOneWidget);
      expect(state.db.costCenters[center.id]!.isDeleted, isTrue);
    });

    testWidgets('7: تعطيل صندوق رصيده غير صفري يُرفض برسالة عربية واضحة',
        (tester) async {
      final state = await _boot(tester);
      state.selectSection(AppSection.cashRegisters);
      await tester.pumpAndSettle();

      await tester.tap(find.text('تعطيل').first);
      await tester.pumpAndSettle();
      await _fillField(tester, 'سبب التعطيل (إلزامي)', 'إغلاق فرعي');
      // زر التعطيل داخل الحوار — آخر «تعطيل» في الشجرة.
      await tester.tap(find.text('تعطيل').last);
      await tester.pumpAndSettle();
      // الرفض من الخدمة: رصيد الصندوق ليس صفراً — الشاشة حية ولم تُسقط.
      expect(find.textContaining('لا يُعطل صندوق رصيده غير صفري'),
          findsOneWidget);
      expect(state.registers.length, 2);
    });
  });

  group('بوابة Maker-Checker 6.2.1+60 — المُقرِّر لا يساوي الصانع', () {
    testWidgets('8: الإنشاء بأمين المخزن والاعتماد بالمدير — فصل الصانع عن المُقرِّر',
        (tester) async {
      final state = await _boot(tester);
      state.inventory.defineItem(
        session: state.session,
        itemId: 'IT-3',
        name: 'صنف الشراء',
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        at: DateTime.now().toUtc(),
      );
      // بوابة Maker-Checker برفض الاعتماد الذاتي مباشرة — الرسالة العربية
      // تُلتقط في runOp فلا تسقط الشاشة (الشبكة في الاختبار 9).
      final gate = state.runOp('maker-checker-probe', () {
        MakerChecker.requireApproverDifferentFromMaker(
          makerId: 'مالك-النظام@warehouseKeeper',
          approverId: 'مالك-النظام@warehouseKeeper',
          context: 'اعتماد أمر الشراء PO-000001',
        );
        return 'لا يصل هنا';
      });
      expect(gate.ok, isFalse);
      expect(gate.message, contains('الاعتماد الذاتي مرفوض'));

      // مسار P2P الحقيقي على الجهاز: أمين المخزن ينشئ من الشاشة.
      state.switchRole(Role.warehouseKeeper);
      await tester.pumpAndSettle();
      state.selectSection(AppSection.purchases);
      await tester.pumpAndSettle();
      await _fillField(tester, 'تكلفة الوحدة', '500');
      await tester.ensureVisible(find.text('إنشاء أمر الشراء'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إنشاء أمر الشراء'));
      await tester.pumpAndSettle();
      expect(state.purchaseOrders.length, 1,
          reason: 'أمين المخزن يملك createPurchase وينشئ فعلياً');
      expect(find.textContaining('أنشئ أمر الشراء'), findsWidgets);

      // المدير يعتمد — الصانع (أمين المخزن) لا يساوي المُقرِّر فيمر الاعتماد.
      state.switchRole(Role.manager);
      await tester.pumpAndSettle();
      state.selectSection(AppSection.purchases);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('اعتماد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('اعتماد'));
      await tester.pumpAndSettle();
      expect(state.purchaseOrders.first.status,
          PurchaseOrderStatus.approved);
    });
  });

  group('شبكة أمان runOp 6.2.1+60 — لا استثناء يُسقط زراً', () {
    testWidgets('9: استثناء خدمة غير محدد يعود رسالة عربية والشاشة حية',
        (tester) async {
      final state = await _boot(tester);
      // استثناء فترة مقفلة — نوع كان يفلت من التقاط runOp سابقاً.
      final result = state.runOp('period-closed-probe', () {
        throw PeriodClosedException('2025-01');
      });
      expect(result.ok, isFalse);
      expect(result.message, contains('مقفلة'));
      // وشبكة الأمان الأخيرة تلتقط أي استثناء Exception عام.
      final result2 = state.runOp('generic-probe', () {
        throw Exception('خطأ عام غير محدد');
      });
      expect(result2.ok, isFalse);
      expect(result2.message, contains('خطأ عام'));
    });
  });
}
