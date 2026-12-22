/// بوابة تفعيل الشاشات والأوامر — ERP 2026 (6.4.0+68):
///
/// 1) تنظيم الشاشات: بطاقات اللوحة بأربع مجموعات عملية بترتيب دورة
///    العمل (التشغيل ← الجهات ← المال ← الإدارة) — التغطية كاملة للـ
///    15 قسماً، والنقر يفتح القسم الصحيح، والمجموعات مُعنونة على الشاشة.
/// 2) زر «إضافة فاتورة»: الأمر المضاف على شاشة الفواتير — نافذة إنشاء
///    حية بأسطر متعددة عبر النواة حصراً: النقدي يُنشئ فاتورة مرقّمة
///    ويحصّل فوراً في الصندوق (الرصيد يزيد بالدقة الحرفية)، والآجل
///    يتطلب عميل مسجّلاً ويفتح ذمته.
/// 3) الباركود المجهول في نقطة البيع لم يبق طريقاً مسدوداً: نافذة ربط
///    فوري بصنف عبر الخدمة المختبرة، وبعد الربط الصنف يدخل السلة
///    مباشرة والباركود يعمل في كل المسارات اللاحقة.
/// 4) «طباعة باركود» صارت ملصقاً حقيقياً: أشرطة Code 39 بمواصفة
///    ISO 16388 (جدول الـ 43 حرفاً متحقَّق قاعده بالاختبار نفسه) +
///    النص المقروء + زر نسخ.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/screens/dashboard_screen.dart';
import 'package:hesab_app/screens/invoices_screen.dart';
import 'package:hesab_app/screens/items_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/version.dart';
import 'package:hesab_app/widgets/barcode_label.dart';

const _manager = UserSession(
  userId: 'مالك-النظام',
  role: Role.manager,
  branchId: 1,
);

void main() {
  // ── 1) تنظيم الشاشات — المجموعات والتغطية والترتيب ──

  test('تنظيم اللوحة: أربع مجموعات عملية والتغطية كاملة والترتيب التشغيلي',
      () {
    // المجموعات الأربع بعناوينها الحرفية.
    expect(kDashboardGroups.map((g) => g.title), [
      'التشغيل اليومي',
      'الجهات والأصناف',
      'المال والتقارير',
      'الإدارة والحوكمة',
    ]);
    // القائمة المستوية تغطي كل الأقسام عدا اللوحة نفسها — بلا تكرار.
    final sections = kDashboardCards.map((c) => c.section).toList();
    expect(sections.length, AppSection.values.length - 1,
        reason: '15 بطاقة لكل الأقسام عدا dashboard');
    expect(sections.toSet().length, sections.length, reason: 'بلا تكرار');
    expect(sections.toSet(),
        AppSection.values.where((s) => s != AppSection.dashboard).toSet());
    // الترتيب التشغيلي: المبيعات أول الفواتير ثانياً، والوكيل الذكي أخيراً.
    expect(sections.first, AppSection.pos);
    expect(sections[1], AppSection.invoices);
    expect(sections.last, AppSection.aiAgent);
  });

  testWidgets('تنظيم اللوحة: شبكة الأقسام نافذة «جميع الأقسام» عند الطلب',
      (tester) async {
    // منذ 6.4.0: الشاشة الرئيسية بلا شبكة بطاقات — النافذة تُفتح من زر
    // «المزيد/الأقسام» وتعرض المجموعات الأربع والنقر يفتح القسم الصحيح.
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    AppSection? opened;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DashboardScreen(
          state: state,
          onOpenPos: () {},
          onOpenSection: (s) => opened = s,
        ),
      ),
    ));
    // الشاشة الرئيسية بلا شبكة الأقسام إطلاقاً — المجموعات ليست عليها.
    expect(find.text('التشغيل اليومي'), findsNothing);
    expect(find.text('الجهات والأصناف'), findsNothing);
    expect(find.text('المال والتقارير'), findsNothing);
    expect(find.text('الإدارة والحوكمة'), findsNothing);

    // زر «المزيد/الأقسام» يفتح نافذة جميع الأقسام بالمجموعات الأربع —
    // تمرير المحتوى إلى نهايته أولاً ليبعد الزر عن نطاق الـ FAB العائم.
    final scroller = find.byType(SingleChildScrollView).first;
    await tester.drag(scroller, const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.ensureVisible(
        find.byKey(const ValueKey('dashboard-all-sections')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('dashboard-all-sections')),
        warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('جميع الأقسام'), findsOneWidget);
    expect(find.text('التشغيل اليومي'), findsOneWidget);
    expect(find.text('الجهات والأصناف'), findsOneWidget);
    expect(find.text('المال والتقارير'), findsOneWidget);
    expect(find.text('الإدارة والحوكمة'), findsOneWidget);

    // بطاقة الفواتير داخل النافذة حصراً وتفتح شاشة الفواتير وتغلق النافذة.
    final tile = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('الفواتير'),
    ).first;
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(opened, AppSection.invoices,
        reason: 'الفواتير بطاقة تشغيلية تفتح شاشتها مباشرة من النافذة');
    expect(find.text('جميع الأقسام'), findsNothing,
        reason: 'النافذة تُغلق بعد اختيار القسم');
  });

  // ── 2) زر إضافة فاتورة — إنشاء نقدي حي بالدقة الحرفية ──

  testWidgets('إضافة فاتورة: زر الإنشاء ينشئ فاتورة نقدية ويحصّل فوراً',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    final balanceBefore =
        state.db.cashRegisters['R-SYP']!.balanceMinor; // 200000000
    expect(state.invoices, isEmpty);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: InvoicesScreen(state: state)),
    ));
    // الحالة الفارغة تحمل زر الإنشاء من أول لحظة.
    expect(find.text('لا فواتير بعد'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-invoice-empty')));
    await tester.pumpAndSettle();
    expect(find.text('إضافة فاتورة جديدة'), findsOneWidget);

    // سطر الصنف: اختيار الصنف من القائمة الحية.
    await tester.tap(find.byKey(const ValueKey('pick-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('IT-1').last);
    await tester.pumpAndSettle();
    // الكمية 1 (افتراضية) والسعر 150.25.
    await tester.enterText(find.byKey(const ValueKey('line-price')), '150.25');
    await tester.tap(find.byKey(const ValueKey('add-line')));
    await tester.pumpAndSettle();
    expect(find.textContaining('الإجمالي: 150.25'), findsOneWidget);

    // الإنشاء عبر النواة داخل runOp — معاملة ذرّية واحدة. زر الإنشاء
    // أسفل محتوى النافذة القابلة للتمرير — إظهاره قبل النقر حصراً.
    await tester.ensureVisible(find.byKey(const ValueKey('create-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-invoice')));
    await tester.pumpAndSettle();

    // الفاتورة حية مرقّمة والإجمالي 15025 والحصّل فوري بالدقة الحرفية.
    expect(state.invoices.length, 1);
    final inv = state.invoices.first;
    expect(inv.id, startsWith('INV-'));
    expect(inv.totalMinor, 15025);
    expect(inv.currencyCode, 'SYP');
    expect(inv.status, SalesInvoiceStatus.paid);
    final balanceAfter = state.db.cashRegisters['R-SYP']!.balanceMinor;
    expect(balanceAfter - balanceBefore, 15025,
        reason: 'التحصيل الفوري في الصندوق بالدقة الحرفية نفسها');
    // والرسالة العربية على الشاشة صريحة.
    expect(find.textContaining('أُنشئت فاتورة نقدية'), findsOneWidget);
  });

  testWidgets('إضافة فاتورة: الآجل يتطلب عميلاً ويفتح ذمته بلا تحصيل',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    // عميل مسجّل حقيقي عبر الخدمة — بحد ائتماني واسع لدورة الآجل.
    state.customersService.createCustomer(
      session: _manager,
      actor: _manager.userId,
      name: 'عميل الآجل',
      currency: 'SYP',
      creditLimitMinor: 100000000,
    );
    final balanceBefore = state.db.cashRegisters['R-SYP']!.balanceMinor;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: InvoicesScreen(state: state)),
    ));
    await tester.tap(find.byKey(const ValueKey('add-invoice-empty')));
    await tester.pumpAndSettle();
    // اختيار النوع آجل.
    await tester.tap(find.byKey(const ValueKey('kind-credit')));
    await tester.pumpAndSettle();
    expect(find.text('الفاتورة الآجلة تتطلب اختيار العميل أولاً'),
        findsOneWidget);
    // اختيار العميل.
    await tester.tap(find.byKey(const ValueKey('pick-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('عميل الآجل').last);
    await tester.pumpAndSettle();
    // سطر الصنف.
    await tester.tap(find.byKey(const ValueKey('pick-item')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('IT-2').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('line-qty')), '2');
    await tester.enterText(find.byKey(const ValueKey('line-price')), '300');
    await tester.tap(find.byKey(const ValueKey('add-line')));
    await tester.pumpAndSettle();
    // زر الإنشاء أسفل محتوى النافذة القابلة للتمرير — إظهاره قبل النقر.
    await tester.ensureVisible(find.byKey(const ValueKey('create-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('create-invoice')));
    await tester.pumpAndSettle();

    expect(state.invoices.length, 1);
    final inv = state.invoices.first;
    expect(inv.status, SalesInvoiceStatus.credit);
    expect(inv.customerId, startsWith('CUST-'));
    // الآجل لا يحصّل: الصندوق لم يتحرك ولا نقطة.
    expect(state.db.cashRegisters['R-SYP']!.balanceMinor, balanceBefore);
    expect(inv.totalMinor, 60000); // 2 × 300.00 بالوحدة المصغرة
  });

  // ── 3) الباركود المجهول في نقطة البيع — ربط فوري من الشاشة ──

  testWidgets('الباركود: المجهول يُربط فوراً ثم يدخل السلة مباشرة',
      (tester) async {
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    expect(state.transfers.findByBarcode('NEW-77'), isNull);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PosScreen(state: state)),
    ));
    // مسح باركود غير مسجّل.
    await tester.enterText(find.byType(TextField).first, 'NEW-77');
    await tester.tap(find.byIcon(Icons.add_shopping_cart));
    await tester.pumpAndSettle();
    // نافذة الربط الفوري ظهرت بدل الرسالة المسدودة القديمة.
    expect(find.textContaining('باركود غير مسجّل — NEW-77'), findsOneWidget);
    // الصنف الافتراضي أول صنف حي (IT-1) — الربط مباشرة.
    await tester.tap(find.byKey(const ValueKey('bind-confirm')));
    await tester.pumpAndSettle();

    // الباركود مسجّل في النواة فعلاً ويعيد الصنف الصحيح.
    expect(state.transfers.findByBarcode('NEW-77'), 'IT-1');
    // والرسالة المجمعة تؤكد الربط والإضافة معاً.
    expect(find.textContaining('رُبط الباركود'), findsOneWidget);
    expect(find.textContaining('أُضيف للسلة'), findsOneWidget,
        reason: 'الصنف أُضيف للسلة بعد الربط فوراً');
  });

  // ── 4) طباعة باركود حقيقية — ملصق Code 39 قابل للمسح ──

  test('جدول Code 39: الأحرف الـ 44 (43 قابلة للترميز + بداية/نهاية) مطابقة لمواصفة ISO 16388', () {
    // 43 حرفاً قابلاً للترميز + رمز البداية/النهاية «*».
    expect(kCode39Patterns.length, 44);
    const weights = [1, 2, 4, 7, 0]; // أوزان الشريطين (11→10)
    var checked = 0;
    kCode39Patterns.forEach((ch, pat) {
      expect(pat.length, 9, reason: 'كل حرف 9 عناصر — $ch');
      for (var i = 0; i < 9; i++) {
        expect('01'.contains(pat[i]), isTrue,
            reason: 'العناصر 0/1 حصراً — $ch');
      }
      // التناوب: مواضع الأشرطة 0,2,4,6,8 والفراغات 1,3,5,7.
      final bars = [0, 2, 4, 6, 8].map((i) => int.parse(pat[i])).toList();
      final spaces = [1, 3, 5, 7].map((i) => int.parse(pat[i])).toList();
      final wideBars = bars.where((b) => b == 1).length;
      final wideSpaces = spaces.where((s) => s == 1).length;
      if ('\$/+%'.contains(ch)) {
        // العلامات الأربع المضافة: بلا أشرطة عريضة و3 فراغات عريضة.
        expect(wideBars, 0, reason: '$ch');
        expect(wideSpaces, 3, reason: '$ch');
      } else {
        // التصميم الأصلي: 2 شريط عريض + 1 فراغ عريض.
        expect(wideBars, 2, reason: '$ch');
        expect(wideSpaces, 1, reason: '$ch');
        // قيمة الشريطين بميزان 2-out-of-5 (11 تعادل 10).
        var v = 0;
        for (var i = 0; i < 5; i++) {
          if (bars[i] == 1) v += weights[i];
        }
        final value = v == 11 ? 10 : v;
        // موضع الفراغ العريض يحدد المجموعة: 1→+30 و2→أرقام و3→A-J و4→K-T.
        final group = spaces.indexOf(1) + 1;
        switch (group) {
          case 2: // أرقام: القيمة = الرقم (10 تعني 0)
            final idx = '0123456789'.indexOf(ch);
            if (idx >= 0) expect(value % 10, idx, reason: '$ch');
          case 3: // A-J: القيمة 1..10 مع التحويل 10..19
            final idx = 'ABCDEFGHIJ'.indexOf(ch);
            if (idx >= 0) expect(value + 9, 10 + idx, reason: '$ch');
          case 4: // K-T
            final idx = 'KLMNOPQRST'.indexOf(ch);
            if (idx >= 0) expect(value + 19, 20 + idx, reason: '$ch');
          case 1: // +30: U-Z و -. والمسافة و* (بلا قيمة تحقق)
            final idx = 'UVWXYZ-. '.indexOf(ch);
            if (idx >= 0) {
              expect(value + 29, 30 + idx, reason: '$ch');
            } else if (ch == '*') {
              // رمز البداية/النهاية: قيمة 10 ومجموعة +30 حصراً.
              expect(value, 10, reason: '*');
            }
        }
        checked++;
      }
    });
    expect(checked, 40,
        reason: '40 حرفاً بالتصميم الأصلي (10+26+-+.+مسافة+*) + 4 علامات');
  });

  test('ترميز Code 39: الأبنية الصحيحة ورفض الخارج عن الأبجدية', () {
    // «A» ← *A* = 3 أحرف × 9 عناصر + فاصلان = 29 عرضاً.
    final a = code39Encode('A')!;
    expect(a.length, 29);
    // بداية «*»: نمط 010010100 → [1,3,1,1,3,1,3,1,1].
    expect(a.sublist(0, 9), [1, 3, 1, 1, 3, 1, 3, 1, 1]);
    // الفاصل بين الأحرف فراغ ضيق واحد (العرض 1).
    expect(a[9], 1);
    expect(a[19], 1);
    // نهاية «*» أيضاً بنمطه.
    expect(a.sublist(20, 29), [1, 3, 1, 1, 3, 1, 3, 1, 1]);
    // التناوب الصارم: مواضع الأشرطة والفراغات بالتبادل.
    for (var i = 0; i < a.length; i++) {
      // كل عنصر عرض صحيح 1 أو 3 — التحقق الهيكلي.
      expect(a[i] == 1 || a[i] == 3, isTrue);
    }
    // الحروف الصغيرة تُرفع تلقائياً.
    expect(code39Encode('a'), code39Encode('A'));
    // الخارج عن الأبجدية والفارغ — null بلا رمية.
    expect(code39Encode(''), isNull);
    expect(code39Encode('A@B'), isNull);
    // باركود البذرة يرمَّز كاملاً.
    expect(code39Encode('BC-100'), isNotNull);
  });

  testWidgets('طباعة باركود: زر الطباعة يعرض ملصق Code 39 حقيقياً',
      (tester) async {
    // مقاس الهاتف المرجعي — بطاقات الأصناف (الجدول على العريض فقط).
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = AppState();
    await tester.runAsync(() => state.initialize());
    await tester.pumpWidget(MaterialApp(
      home: ItemsScreen(state: state),
    ));
    // واجهة 2026: فتح تفاصيل الصنف أولاً — أزراره الفرعية في Sheet حصراً.
    expect(find.text('طباعة باركود'), findsNothing,
        reason: 'لا صف كبسولات — الأزرار داخل نافذة التفاصيل');
    await tester.tap(find.byKey(const ValueKey('item-card-IT-1')));
    await tester.pumpAndSettle();
    final printBtn = find.text('طباعة باركود');
    expect(printBtn, findsOneWidget);
    // بلاطة الطباعة أسفل محتوى نافذة التفاصيل القابلة للتمرير على
    // 360×800 — إظهارها قبل النقر حصراً.
    await tester.ensureVisible(printBtn);
    await tester.pumpAndSettle();
    await tester.tap(printBtn);
    await tester.pumpAndSettle();
    // الملصق الحقيقي ظهر: أشرطة + النص المقروء + زر نسخ.
    expect(find.textContaining('باركودات الصنف'), findsOneWidget);
    expect(find.byKey(const ValueKey('barcode-label')), findsOneWidget);
    expect(find.byKey(const ValueKey('barcode-bars')), findsOneWidget);
    expect(find.text('*BC-100*'), findsOneWidget);
    expect(find.byKey(const ValueKey('copy-barcode-BC-100')), findsOneWidget);
    // الرسّام يحمل باركود IT-1 البذري فعلياً.
    final customPaint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byKey(const ValueKey('barcode-label')),
        matching: find.byType(CustomPaint),
      ).first,
    );
    final painter = customPaint.painter! as Code39Painter;
    expect(painter.code, 'BC-100');
  });

  // ── 5) اتساق الإصدار ──

  test('اتساق الإصدار: 6.7.0+72 في pubspecين وversion.dart والإطار ASCII',
      () {
    expect(kAppVersion, '6.7.0');
    expect(kAppBuild, 72);
    // pubspec التطبيق (من الجذر أو من التطبيق حسب مكان التشغيل).
    final appPubspec = File('apps/hesab_app/pubspec.yaml').existsSync()
        ? File('apps/hesab_app/pubspec.yaml').readAsStringSync()
        : File('pubspec.yaml').readAsStringSync();
    expect(appPubspec, contains('version: 6.7.0+72'));
    // pubspec الجذر عند التشغيل من الجذر.
    final rootPubspec = File('pubspec.yaml');
    if (rootPubspec.existsSync()) {
      expect(rootPubspec.readAsStringSync(), contains('version: 6.7.0+72'));
    }
    // الإطار الأول ASCII يحمل رقم البناء الحقيقي.
    expect(kAsciiBootTitle, 'HESAB+ BUILD 72');
  });
}
