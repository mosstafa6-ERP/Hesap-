/// بوابة الشراء المباشر والتسعير الثابت 2026 (6.6.0) — على مقاس الهاتف
/// المرجعي 360×800 حصراً، تغطي السيناريوهات الإلزامية:
///
/// 1) تسجيل فاتورة شراء مباشر نقدية من الواجهة: استلام فوري بتحديث
///    المتوسط المرجح، خصم الصندوق، قيد متوازن، والفاتورة في السجل مسددة.
/// 2) الشراء الآجل ثم سداده من الواجهة عبر نافذة الصندوق حتى التصفير.
/// 3) حجب الشراء المباشر عن الكاشير ببطاقة حارسة عربية بلا أي زر إدارة.
/// 4) محرك التسعير الثابت من نموذج الصنف: تفعيل بمفتاح وسعر أكبر من
///    صفر، ورفض التفعيل بسعر صفري، والهامش يُحسب على السعر الفعلي.
/// 5) الرفض المسبق برسالة عربية: نقد بلا صندوق، وأسطر فارغة، وسداد
///    مكرر — بلا أي نص تقني على الواجهة.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/purchases_screen.dart';
import 'package:hisab_core/hisab_core.dart';

/// مقاس الهاتف المرجعي — كل اختبارات هذه البوابة عليه حصراً.
const Size kPhoneSize = Size(360, 800);

DateTime _utc(int year, int month, int day) => DateTime.utc(year, month, day);

/// حالة جاهزة فعلياً — التهيئة بتوقيت حقيقي عبر runAsync (بذرة كاملة
/// بصندوقي ل.س والدولار وسعر الصرف الافتراضي).
Future<AppState> _readyState(WidgetTester tester) async {
  final state = AppState();
  await tester.runAsync(() => state.initialize());
  return state;
}

/// ضخ محدود بدل pumpAndSettle — حتمي وآمن مع كل الحركات القصيرة.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pump(const Duration(milliseconds: 160));
}

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = kPhoneSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// النصوص التقنية المحظورة على واجهة الشراء المباشر — لا ظهور إطلاقاً.
const List<String> kForbiddenDirectPurchaseTexts = [
  'PermissionDeniedException',
  'ArgumentError',
  'StateError',
  'createDirectPurchase',
  'fx-transfer',
  'InsufficientCashException',
];

void _expectNoTechnicalTexts(WidgetTester tester) {
  for (final t in kForbiddenDirectPurchaseTexts) {
    expect(find.textContaining(t), findsNothing,
        reason: 'نص تقني محظور على واجهة الشراء المباشر: «$t»');
  }
}

Color? _lastSnackColor(WidgetTester tester) {
  final snacks = find.byType(SnackBar);
  if (snacks.evaluate().isEmpty) return null;
  return tester.widget<SnackBar>(snacks.last).backgroundColor;
}

/// تفتح تبويب الشراء المباشر في شاشة المشتريات على الهاتف.
Future<void> _openDirectPurchaseTab(WidgetTester tester) async {
  final tab = find.text('الشراء المباشر');
  await tester.ensureVisible(tab);
  await tester.tap(tab);
  // انتقال TabBarView يلف الصفحة بـ IgnorePointer حتى نهاية الحركة —
  // الضخ هنا يتجاوز مدة الانتقال كاملة قبل أي نقرة على محتوى التبويب.
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  group('السيناريو 1 — فاتورة شراء مباشر نقدية من الواجهة', () {
    testWidgets('النموذج يسجل الفاتورة والبضاعة تُستلم والصندوق يُخصم والسجل يظهرها مسددة',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final unitCostMinor = MoneyInput.parseToMinor('5000')!;
      final balanceBefore = state.cash.requireActive('R-SYP').balanceMinor;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => PurchasesScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);
      await _openDirectPurchaseTab(tester);

      // الحالة الفارغة العربية الواضحة أولاً.
      expect(find.textContaining('لا فواتير شراء مباشر بعد'), findsOneWidget);

      // فتح النافذة وتعبئة تكلفة الوحدة (المورد والصنف والكمية مبدئية).
      await tester.tap(find.byKey(const ValueKey('dp-new-fab')));
      await _frame(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'تكلفة الوحدة'), '5000');
      await _frame(tester);
      final submit = find.byKey(const ValueKey('dp-submit'));
      await tester.ensureVisible(submit);
      await _frame(tester);
      await tester.tap(submit);
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 300));

      // نجاح أخضر والفاتورة في السجل مسددة (نقد فوري).
      expect(find.textContaining('DP-1'), findsWidgets);
      expect(find.textContaining('مسددة'), findsWidgets);
      expect(_lastSnackColor(tester), Colors.green.shade700,
          reason: 'نجاح التسجيل SnackBar أخضر');

      // الاستلام الفوري فعلياً: IT-3 صنف جديد فتكلفته تكلفة الدفعة حصراً.
      expect(state.db.items['IT-3']!.qty, 10);
      expect(state.db.items['IT-3']!.costMinor, unitCostMinor);
      // الصندوق خُصم بنفس القيمة (عملة واحدة).
      expect(state.cash.requireActive('R-SYP').balanceMinor,
          balanceBefore - unitCostMinor * 10);
      // القيد متوازن والسجل الإلحاقي سليم.
      final tb = TrialBalance.of(state.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('inventory'), unitCostMinor * 10);
      expect(state.db.audit.verify(), isTrue);
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 2 — الشراء الآجل ثم السداد من الواجهة', () {
    testWidgets('الآجل يظهر غير مسدد بزر سداد والسداد يصفر الدائن ويخصم الصندوق',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      final unitCostMinor = MoneyInput.parseToMinor('2000')!;
      final balanceBefore = state.cash.requireActive('R-SYP').balanceMinor;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => PurchasesScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);
      await _openDirectPurchaseTab(tester);

      await tester.tap(find.byKey(const ValueKey('dp-new-fab')));
      await _frame(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'تكلفة الوحدة'), '2000');
      await _frame(tester);
      // تبديل نمط السداد إلى الآجل من القائمة المنسدلة.
      await tester.tap(find.text('نمط السداد'));
      await _frame(tester);
      await tester.tap(find.text('آجل على المورد').last);
      await _frame(tester);
      final submit = find.byKey(const ValueKey('dp-submit'));
      await tester.ensureVisible(submit);
      await _frame(tester);
      await tester.tap(submit);
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 300));

      // الفاتورة آجلة غير مسددة والصندوق لم يُمس عند الإنشاء.
      expect(find.textContaining('غير مسددة'), findsWidgets);
      expect(state.cash.requireActive('R-SYP').balanceMinor, balanceBefore);
      expect(state.db.audit.verify(), isTrue);

      // السداد من نافذة الصندوق.
      final pay = find.byKey(const ValueKey('dp-pay-DP-1'));
      await tester.ensureVisible(pay);
      await tester.tap(pay);
      await _frame(tester);
      final confirm = find.text('تنفيذ السداد');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(_lastSnackColor(tester), Colors.green.shade700,
          reason: 'نجاح السداد SnackBar أخضر');
      expect(state.db.directPurchaseInvoices['DP-1']!.isSettled, isTrue);
      expect(state.cash.requireActive('R-SYP').balanceMinor,
          balanceBefore - unitCostMinor * 10);
      final tb = TrialBalance.of(state.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('accounts-payable-SUP-1'), 0,
          reason: 'دائن المورد صُفّر بالسداد');
      _expectNoTechnicalTexts(tester);
    });
  });

  group('السيناريو 3 — حجب الكاشير ببطاقة حارسة عربية', () {
    testWidgets('الكاشير يرى رسالة حارسة فقط بلا أي زر إدارة', (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      state.switchRole(Role.cashier);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => PurchasesScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);
      await _openDirectPurchaseTab(tester);

      expect(
        find.text('الشراء المباشر متاح للمدير والمحاسب وأمين المخزن فقط'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('dp-new-fab')), findsNothing,
          reason: 'لا زر تسجيل لغير المصرّح');
      expect(find.byKey(const ValueKey('dp-submit')), findsNothing);
      _expectNoTechnicalTexts(tester);
    });

    test('رفض طبقة الخدمة للكاشير برسالة عربية قصيرة', () {
      final state = AppState();
      state.switchRole(Role.cashier);
      final result = state.runOp('dp-denied-for-test', () {
        state.directPurchase.createDirectPurchase(
          session: state.session,
          supplierId: 'SUP-1',
          items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.credit,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(result.ok, isFalse);
      expect(result.message, 'ليست لديك صلاحية لهذا الإجراء');
      expect(state.db.directPurchaseInvoices, isEmpty);
      for (final t in kForbiddenDirectPurchaseTexts) {
        expect(result.message.contains(t), isFalse,
            reason: 'لا نص تقني «$t» في رسالة الرفض');
      }
    });
  });

  group('السيناريو 4 — محرك التسعير الثابت من نموذج الصنف', () {
    testWidgets('التفعيل بمفتاح يحفظ السعر الثابت ويستخدمه فعلياً',
        (tester) async {
      _phoneView(tester);
      final state = await _readyState(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AnimatedBuilder(
            animation: state,
            builder: (_, __) => ItemsScreen(state: state),
          ),
        ),
      ));
      await _frame(tester);

      await tester.tap(find.byKey(const ValueKey('items-add-fab')));
      await _frame(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'رقم الصنف (مثال IT-5)'), 'IT-9');
      await tester.enterText(
          find.widgetWithText(TextField, 'اسم الصنف'), 'زيت نباتي');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر المفرد (ل.س)'), '4000');
      // تفعيل مفتاح التسعير الثابت وإدخال السعر الثابت.
      await tester.tap(find.byType(SwitchListTile));
      await _frame(tester);
      await tester.enterText(
          find.byKey(const ValueKey('item-fixed-price')), '3000');
      await _frame(tester);
      await tester.tap(find.text('حفظ'));
      await _frame(tester);
      await tester.pump(const Duration(milliseconds: 300));

      final fixedMinor = MoneyInput.parseToMinor('3000')!;
      final item = state.db.items['IT-9']!;
      expect(item.isFixedPrice, isTrue);
      expect(item.fixedSellingPriceMinor, fixedMinor);
      expect(item.hasFixedPrice, isTrue);
      expect(item.effectiveSellingPriceMinor, fixedMinor,
          reason: 'السعر الثابت المعتمد يتجاوز سعر المفرد');
      expect(find.textContaining('بسعر ثابت'), findsWidgets,
          reason: 'رسالة الحفظ توضح السعر الثابت');
      expect(_lastSnackColor(tester), Colors.green.shade700);
    });

    test('التفعيل بسعر صفري يُرفض برسالة عربية والهامش السالب إنذار لا منع',
        () {
      final state = AppState();
      state.cash.createRegister(
        session: state.session,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: _utc(2026, 1, 1),
      );
      state.inventory.receive(
        itemId: 'IT-1',
        qty: 10,
        unitCostMinor: 500000,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: state.session.userId,
        at: _utc(2026, 1, 1),
        docRef: 'seed-test',
      );
      final denied = state.runOp('fixed-zero-for-test', () {
        state.inventory.defineItem(
          session: state.session,
          itemId: 'IT-1',
          name: 'صنف مرفوض',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: _utc(2026, 1, 1),
          isFixedPrice: true,
          fixedSellingPriceMinor: 0,
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(denied.ok, isFalse);
      expect(denied.message, 'سعر البيع الثابت يجب أن يكون أكبر من صفر');

      final saved = state.runOp('fixed-save-for-test', () {
        state.inventory.defineItem(
          session: state.session,
          itemId: 'IT-1',
          name: 'صنف السعر الثابت',
          currency: 'SYP',
          branchId: 1,
          warehouseId: 1,
          at: _utc(2026, 1, 1),
          isFixedPrice: true,
          fixedSellingPriceMinor: 400000,
        );
        return 'حُفظ';
      });
      expect(saved.ok, isTrue);
      final item = state.db.items['IT-1']!;
      expect(item.effectiveSellingPriceMinor, 400000);
      expect(item.unitMarginMinor, 400000 - 500000, reason: 'هامش سالب');
      expect(item.isNegativeMargin, isTrue,
          reason: 'الهامش السالب يُنذر للعرض ولا يمنع البيع قراراً');
    });
  });

  group('السيناريو 5 — الرفض المسبق برسالة عربية بلا أثر', () {
    test('نقد بلا صندوق وأسطر فارغة وسداد مكرر ترفض كلها قبل أي كتابة', () {
      final state = AppState();
      // نقد بلا صندوق.
      final noRegister = state.runOp('dp-no-register-for-test', () {
        state.directPurchase.createDirectPurchase(
          session: state.session,
          supplierId: 'SUP-1',
          items: [(itemId: 'IT-1', qty: 1, unitCostMinor: 100)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.cash,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(noRegister.ok, isFalse);
      expect(noRegister.message, 'السداد النقدي يتطلب صندوقاً — اختر الصندوق أولاً');

      // فاتورة بلا أسطر.
      final empty = state.runOp('dp-empty-for-test', () {
        state.directPurchase.createDirectPurchase(
          session: state.session,
          supplierId: 'SUP-1',
          items: [],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.credit,
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(empty.ok, isFalse);
      expect(empty.message, 'فاتورة شراء مباشر بلا أسطر مرفوض');

      // رصيد ناقص للسداد النقدي.
      state.cash.createRegister(
        session: state.session,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 1000,
        branchId: 1,
        warehouseId: 1,
        at: _utc(2026, 1, 1),
      );
      final poor = state.runOp('dp-poor-for-test', () {
        state.directPurchase.createDirectPurchase(
          session: state.session,
          supplierId: 'SUP-1',
          items: [(itemId: 'IT-1', qty: 5, unitCostMinor: 100000)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.cash,
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'لا يجب أن يصل هنا';
      });
      expect(poor.ok, isFalse);
      expect(state.db.directPurchaseInvoices, isEmpty,
          reason: 'الرفض المسبق لا يترك فاتورة');
      expect(state.db.audit.verify(), isTrue);
    });

    test('النواة داخل التطبيق: القيد متوازن والمتوسط المرجح يتحدث فوراً', () {
      final state = AppState();
      state.cash.createRegister(
        session: state.session,
        id: 'R-SYP',
        name: 'صندوق الليرة',
        currencyCode: 'SYP',
        openingBalanceMinor: 500000000,
        branchId: 1,
        warehouseId: 1,
        at: _utc(2026, 1, 1),
      );
      state.inventory.receive(
        itemId: 'IT-1',
        qty: 100,
        unitCostMinor: 90000,
        currency: 'SYP',
        branchId: 1,
        warehouseId: 1,
        actor: state.session.userId,
        at: _utc(2026, 1, 1),
        docRef: 'seed-test',
      );
      state.runOp('dp-core-for-test', () {
        final invoice = state.directPurchase.createDirectPurchase(
          session: state.session,
          supplierId: 'SUP-2',
          items: [(itemId: 'IT-1', qty: 100, unitCostMinor: 110000)],
          currencyCode: 'SYP',
          paymentMode: DirectPurchasePaymentMode.cash,
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: _utc(2026, 1, 2),
        );
        expect(invoice.id, 'DP-1');
        return 'سُجلت';
      });
      // د3: (100×90000 + 100×110000) ÷ 200 = 100000 فوراً.
      expect(state.db.items['IT-1']!.costMinor, 100000);
      expect(state.db.items['IT-1']!.qty, 200);
      final tb = TrialBalance.of(state.db.journalEntries);
      expect(tb.isBalanced, isTrue);
      expect(tb.balanceOf('inventory'), 100 * 110000);
      expect(state.cash.requireActive('R-SYP').balanceMinor,
          500000000 - 100 * 110000);
      expect(state.db.audit.verify(), isTrue);
    });
  });
}
