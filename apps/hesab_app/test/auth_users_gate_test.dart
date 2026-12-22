/// بوابة المستخدمين الحقيقية — 7.0.0+74 (اختبارات إلزامية للمهمة).
///
/// يغطي هذا الملف التسع نقاط الإلزامية للمهمة:
/// 1) أول تشغيل بلا مستخدمين → شاشة إنشاء المالك (بلا «مالك-النظام»).
/// 2) إنشاء مالك بـ username فريد → الانتقال إلى onboarding الدولة الموجود.
/// 3) دخول بكلمة مرور صحيحة → جلسة صحيحة + سطر تدقيق login-success.
/// 4) كلمة مرور خاطئة → رفض عربي + سطر تدقيق login-failed + العدّ يزيد.
/// 5) إضافة كاشير بواسطة المدير → الكاشير يرى فقط (الرئيسية + POS + الفواتير).
/// 6) محاولة الكاشير فتح الإعدادات برمجياً → PermissionDeniedException من الخدمة.
/// 7) تعطيل كاشير → لا يستطيع الدخول بعدها.
/// 8) منع تعطيل آخر مدير نشط → رسالة عربية واضحة.
/// 9) AuditLog يسجل userId الحقيقي (لا «مالك-النظام») بعد كل عملية.
///
/// ووحدات إضافية: سياسة PIN/كلمة المرور، القفل الأُسّي واستعادته من
/// التخزين الآمن، وسلامة الرسم على مقاس 360×800 للشاشتين الجديدتين.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/core/auth/login_guard.dart';
import 'package:hesab_app/core/auth/session_store.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/screens/login_screen.dart';
import 'package:hesab_app/screens/owner_setup_screen.dart';
import 'package:hesab_app/widgets/app_sidebar.dart';

/// مقاس الهاتف المرجعي — فيزيائي 1080×1920 بكثافة 3.0 = منطقي 360×800.
const Size kPhonePhysical = Size(1080, 1920);
const double kPhoneDpr = 3.0;

void _phoneView(WidgetTester tester) {
  tester.view.physicalSize = kPhonePhysical;
  tester.view.devicePixelRatio = kPhoneDpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// حالة مؤهّلة (البوابة مفعّلة) فوق مخزن جلسة ذاكرة — تهيئة بتوقيت
/// حقيقي عبر runAsync (نطاق FakeAsync يجمّد مؤقتات initialize).
Future<AppState> _gatedState(WidgetTester tester) async {
  final state = AppState(authGateEnabled: true, secureKvForTest: MemoryKv());
  await tester.runAsync(() => state.initialize());
  return state;
}

/// حالة مؤهّلة بلا إطار — للاختبارات الصرفة (بلا واجهة).
Future<AppState> _gatedStatePlain() async {
  final state = AppState(authGateEnabled: true, secureKvForTest: MemoryKv());
  await state.initialize();
  return state;
}

/// ضخ محدود بدل pumpAndSettle — حتمي وآمن مع الحركات القصيرة.
Future<void> _frame(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 160));
  await tester.pump(const Duration(milliseconds: 160));
}

/// إنشاء المالك عبر الواجهة الفعلية (حقول الشاشة نفسها).
Future<void> _createOwnerViaUi(WidgetTester tester,
    {String username = 'المالك'}) async {
  await tester.enterText(
      find.byKey(const ValueKey('owner-name-field')), 'صاحب المتجر');
  await tester.enterText(
      find.byKey(const ValueKey('owner-username-field')), username);
  await tester.enterText(
      find.byKey(const ValueKey('owner-password-field')), 'password123');
  await tester.enterText(
      find.byKey(const ValueKey('owner-confirm-field')), 'password123');
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('owner-create-button')));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// الدخول عبر الواجهة الفعلية (حقول شاشة الدخول وزر الدخول).
Future<void> _loginViaUi(WidgetTester tester,
    {required String username, required String secret}) async {
  await tester.enterText(
      find.byKey(const ValueKey('login-username-field')), username);
  await tester.enterText(
      find.byKey(const ValueKey('login-secret-field')), secret);
  await tester.pump();
  await tester.tap(find.byKey(const ValueKey('login-submit-button')));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

const String _ownerName = 'صاحب المتجر';
const String _ownerId = 'المالك';
const String _ownerPassword = 'password123';
const String _cashierId = 'كاشير-1';
const String _cashierPin = '5577';

void main() {
  group('1) أول تشغيل بلا مستخدمين — مسار إنشاء المالك حصراً', () {
    testWidgets('شاشة إنشاء المالك تظهر ولا يُنشأ «مالك-النظام» تلقائياً',
        (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      expect(state.db.users, isEmpty);
      expect(state.authPhase, AuthUiPhase.ownerSetup);

      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      expect(find.byType(OwnerSetupScreen), findsOneWidget);
      expect(find.text('إنشاء حساب المالك'), findsOneWidget);
      expect(find.byKey(const ValueKey('owner-create-button')), findsOneWidget);
      // بلا جلسة افتراضية وبلا بذرة قبل الدخول — صفر صفوف «مالك-النظام»:
      expect(
        state.db.audit.rows.where((r) => r.actor == 'مالك-النظام'),
        isEmpty,
      );
      expect(tester.takeException(), isNull,
          reason: 'شاشة إنشاء المالك بلا أي استثناء رسم على 360×800');
    });
  });

  group('2) إنشاء المالك — username فريد والانتقال إلى onboarding الموجود',
      () {
    testWidgets('الإنشاء عبر الشاشة ينشئ المالك ويشغّل البذرة ويحفظ الجلسة',
        (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await _createOwnerViaUi(tester);

      // اللوحة عبر onboarding الدولة الموجود (بطاقة أول تشغيل + جلسة مدير):
      expect(state.authPhase, AuthUiPhase.shell);
      expect(state.session.userId, _ownerId);
      expect(state.session.role, Role.manager);
      expect(state.db.users.keys, contains(_ownerId));
      expect(state.firstRunSeedCreated, isTrue);
      // بذرة أول تشغيل كاملة (الصندوقان والصنفان):
      expect(state.db.cashRegisters.keys,
          containsAll(<String>['R-SYP', 'R-USD']));
      // الجلسة محفوظة في التخزين الآمن:
      expect(await SessionStore.loadUserId(state.secureKv), _ownerId);
      // username فريد: المحاولة الثانية مرفوضة برسالة عربية بلا تكرار:
      final dup = await state.createOwnerAccount(
        displayName: 'محاولة ثانية',
        username: _ownerId,
        password: 'password456',
      );
      expect(dup.ok, isFalse);
      expect(dup.message, contains('يوجد مستخدمون'));
      expect(state.db.users.length, 1);
      expect(tester.takeException(), isNull,
          reason: 'اللوحة بعد إنشاء المالك بلا أي استثناء رسم');
    });
  });

  group('3) الدخول بكلمة مرور صحيحة — جلسة صحيحة + AuditLog', () {
    testWidgets('شاشة الدخول تُنتج جلسة حقيقية وصف تدقيق ناجح', (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      final created = await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      expect(created.ok, isTrue);
      await state.logout();
      expect(state.authPhase, AuthUiPhase.login);

      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      expect(find.byType(LoginScreen), findsOneWidget);
      // بطاقة المستخدم المحلي: الاسم + الدور + آخر استخدام:
      expect(find.byKey(ValueKey('login-user-card-$_ownerId')), findsOneWidget);
      expect(find.textContaining(_ownerName), findsWidgets);

      await _loginViaUi(tester, state,
          username: _ownerId, secret: _ownerPassword);

      expect(state.authPhase, AuthUiPhase.shell);
      expect(state.session.userId, _ownerId);
      expect(state.session.role, Role.manager);
      expect(state.session.branchId, 1);
      // سطر تدقيق الدخول الناجح:
      expect(
        state.db.audit.rows.any((r) =>
            r.action == 'login-success' &&
            r.actor == _ownerId &&
            r.docRef == _ownerId),
        isTrue,
      );
      expect(state.db.audit.verify(), isTrue);
      // الجلسة محفوظة — الإقلاع القادم يستعيدها:
      expect(await SessionStore.loadUserId(state.secureKv), _ownerId);
    });
  });

  group('4) كلمة مرور خاطئة — رفض عربي + AuditLog + عدّ يزيد', () {
    testWidgets('الرفض على الشاشة مع سطر تدقيق وعدّاد المحاولات',
        (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      await state.logout();
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await _loginViaUi(tester, state, username: _ownerId, secret: 'wrongpass');

      // لا جلسة والبقاء في شاشة الدخول برسالة عربية:
      expect(state.authPhase, AuthUiPhase.login);
      expect(find.textContaining('كلمة المرور غير صحيحة'), findsOneWidget);
      // سطر تدقيق الفشل + العدّ يزيد:
      expect(
        state.db.audit.rows
            .any((r) => r.action == 'login-failed' && r.actor == _ownerId),
        isTrue,
      );
      expect(state.loginGuard.consecutiveFailures, 1);
      // سلسلة الهاش ما زالت سليمة بعد صف الفشل:
      expect(state.db.audit.verify(), isTrue);
      // المستخدم غير الموجود أيضاً يزيد العدّ (حماية موحدة):
      final unknown = await state.loginWithCredentials(
          username: 'مجهول', secret: 'whatever1');
      expect(unknown.ok, isFalse);
      expect(state.loginGuard.consecutiveFailures, 2);
    });
  });

  group('5) الكاشير الجديد يرى فقط (الرئيسية + نقطة البيع + الفواتير)', () {
    testWidgets('إضافة كاشير بواسطة المدير ثم حجب أقسامه في الشريط الجانبي',
        (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      final added = state.registerEmployee(
        displayName: 'كاشير المتجر',
        username: _cashierId,
        role: Role.cashier,
        secret: _cashierPin,
      );
      expect(added.ok, isTrue);
      await state.logout();
      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      await _loginViaUi(tester, state,
          username: _cashierId, secret: _cashierPin);

      expect(state.authPhase, AuthUiPhase.shell);
      expect(state.session.role, Role.cashier);
      expect(state.session.userId, _cashierId);

      // الشريط الجانبي (Drawer على الهاتف) بأقسامه الثلاثة حصراً:
      final scaffold =
          tester.state<ScaffoldState>(find.byType(Scaffold).first);
      scaffold.openDrawer();
      await _frame(tester);
      final sidebar = find.byType(AppSidebar);
      expect(sidebar, findsOneWidget);
      expect(
        find.descendant(of: sidebar, matching: find.text('لوحة القيادة 2026')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('نقطة البيع')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('الفواتير')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('الإعدادات')),
        findsNothing,
        reason: 'الكاشير لا يرى الإعدادات',
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('الحوكمة والنسخ')),
        findsNothing,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('الموارد البشرية')),
        findsNothing,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('التقارير')),
        findsNothing,
      );
      // مصفوفة canSee نفسها:
      expect(state.canSee(AppSection.dashboard), isTrue);
      expect(state.canSee(AppSection.pos), isTrue);
      expect(state.canSee(AppSection.invoices), isTrue);
      expect(state.canSee(AppSection.settings), isFalse);
      expect(state.canSee(AppSection.governance), isFalse);
      expect(state.canSee(AppSection.hr), isFalse);
      expect(state.canSee(AppSection.reports), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('6) محاولة الكاشير فتح الإعدادات برمجياً — رفض من الخدمة', () {
    test('عملية الإعدادات (سعر الصرف) ترمي PermissionDeniedException من الخدمة',
        () async {
      final state = await _gatedStatePlain();
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      final added = state.registerEmployee(
        displayName: 'كاشير المتجر',
        username: _cashierId,
        role: Role.cashier,
        secret: _cashierPin,
      );
      expect(added.ok, isTrue);
      await state.logout();
      final login = await state.loginWithCredentials(
          username: _cashierId, secret: _cashierPin);
      expect(login.ok, isTrue);

      // أ) الخدمة: أعمق عملية في الإعدادات مرفوضة برفض الطبقة الخدمية:
      expect(
        () => state.cash.setExchangeRate(
          session: state.session,
          fromCurrency: 'USD',
          toCurrency: 'SYP',
          rateMicro: 14500000000,
          at: DateTime.now().toUtc(),
        ),
        throwsA(isA<PermissionDeniedException>()),
      );

      // ب) الانتقال البرمجي للقسم محجوب — بلا انتقال ولا استثناء:
      state.selectSection(AppSection.settings);
      expect(state.selectedSection, AppSection.dashboard);
      // سطر تدقيق الرفض بمعرف المستخدم الحقيقي:
      expect(
        state.db.audit.rows.any((r) =>
            r.action == 'section-denied' && r.actor == _cashierId),
        isTrue,
      );
      expect(state.db.audit.verify(), isTrue);
    });
  });

  group('7) تعطيل كاشير — لا يدخل بعدها', () {
    test('التعطيل منطقي مع سطر تدقيق والدخول مرفوض بعد التعطيل', () async {
      final state = await _gatedStatePlain();
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      state.registerEmployee(
        displayName: 'كاشير المتجر',
        username: _cashierId,
        role: Role.cashier,
        secret: _cashierPin,
      );

      final disabled = state.setUserActive(username: _cashierId, active: false);
      expect(disabled.ok, isTrue);
      expect(disabled.message, contains('عُطّل'));
      // التعطيل منطقي: الصف باقٍ بالحالة معطّل ولا حذف فعلي:
      expect(state.db.users.keys, contains(_cashierId));
      expect(state.db.users[_cashierId]!.isActive, isFalse);
      expect(state.db.users[_cashierId]!.deleted, isFalse);
      // سطر تدقيق التعطيل بمعرف المالك الحقيقي:
      expect(
        state.db.audit.rows.any((r) =>
            r.action == 'user-disabled' &&
            r.docRef == _cashierId &&
            r.actor == _ownerId),
        isTrue,
      );

      await state.logout();
      final login = await state.loginWithCredentials(
          username: _cashierId, secret: _cashierPin);
      expect(login.ok, isFalse);
      expect(login.message, contains('معطّل'));
      expect(state.authPhase, AuthUiPhase.login);
      // سطر تدقيق فشل الدخول بسبب التعطيل:
      expect(
        state.db.audit.rows.any((r) =>
            r.action == 'login-failed' &&
            r.docRef == _cashierId &&
            r.actor == _cashierId),
        isTrue,
      );
    });
  });

  group('8) منع تعطيل آخر مدير نشط — رسالة عربية واضحة', () {
    test('المدير الوحيد لا يُعطّل ولا يُنزل دوره حتى بنفسه', () async {
      final state = await _gatedStatePlain();
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );

      final refused = state.setUserActive(username: _ownerId, active: false);
      expect(refused.ok, isFalse);
      expect(refused.message, contains('آخر مدير نشط'));
      // المستخدم ما زال نشطاً ولا صف تعطيل في التدقيق:
      expect(state.db.users[_ownerId]!.isActive, isTrue);
      expect(
        state.db.audit.rows.any((r) => r.action == 'user-disabled'),
        isFalse,
      );

      // إنشاء مدير ثانٍ يجعل التعطيل ممكناً:
      final second = state.registerEmployee(
        displayName: 'مدير ثانٍ',
        username: 'مدير-2',
        role: Role.manager,
        secret: 'password222',
      );
      expect(second.ok, isTrue);
      final allowed = state.setUserActive(username: _ownerId, active: false);
      expect(allowed.ok, isTrue);
    });

    test('تغيير دور آخر مدير إلى غير مدير محجوب بنفس الحماية', () async {
      final state = await _gatedStatePlain();
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      final refused = state.updateUserProfile(
        username: _ownerId,
        role: Role.cashier,
      );
      expect(refused.ok, isFalse);
      expect(refused.message, contains('آخر مدير نشط'));
      expect(state.db.users[_ownerId]!.role, Role.manager);
    });
  });

  group('9) AuditLog يسجل userId الحقيقي — لا «مالك-النظام» بعد كل عملية',
      () {
    test('بيع كامل بعد دخول حقيقي يحمل المالك في كل صفوفه', () async {
      final state = await _gatedStatePlain();
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      // عملية بيع حقيقية فوق البذرة (الجلسة الحقيقية هي الممثل):
      final sold = state.runOp('gate-sale', () {
        state.sales.sellCash(
          session: state.session,
          items: const [(itemId: 'IT-1', qty: 1, unitPriceMinor: 100)],
          registerId: 'R-SYP',
          branchId: 1,
          warehouseId: 1,
          at: DateTime.now().toUtc(),
        );
        return 'تم البيع';
      });
      expect(sold.ok, isTrue);
      // صفر صفوف «مالك-النظام» في التدقيق كله:
      expect(
        state.db.audit.rows.where((r) => r.actor == 'مالك-النظام'),
        isEmpty,
      );
      // آخر صف بعد البيع يحمل المالك الحقيقي حصراً:
      expect(state.db.audit.rows.last.actor, _ownerId);
      // وصفوف إدارة المستخدمين كلها بمعرفات حقيقية:
      expect(
        state.db.audit.rows
            .every((r) => r.actor != 'مالك-النظام' && r.actor.isNotEmpty),
        isTrue,
      );
      expect(state.db.audit.verify(), isTrue);
    });
  });

  group('وحدات صرفة — سياسة الدخول والقفل الأُسّي', () {
    test('PIN التشغيلي: 4–8 أرقام ويمنع 1234/0000/التسلسل/التكرار', () {
      expect(() => PasswordPolicy.validatePin('5577'), returnsNormally);
      expect(() => PasswordPolicy.validatePin('999888'), returnsNormally);
      expect(() => PasswordPolicy.validatePin('123'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('123456789'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('12a4'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('1234'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('0000'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('4321'), throwsArgumentError);
      expect(() => PasswordPolicy.validatePin('1111'), throwsArgumentError);
    });

    test('كلمة مرور المدير/المحاسب: 6 أحرف على الأقل', () {
      expect(
        () => PasswordPolicy.validateCredential(
            role: Role.manager, password: 'password123'),
        returnsNormally,
      );
      expect(
        () => PasswordPolicy.validateCredential(
            role: Role.accountant, password: 'abc12'),
        throwsArgumentError,
      );
    });

    test('القفل الأُسّي: 5 أخطاء متتالية تقفل والنجاح يصفّر', () async {
      final guard = LoginAttemptGuard(persistence: MemoryKv());
      for (var i = 0; i < LoginAttemptGuard.maxConsecutiveFailures; i++) {
        expect(guard.isLocked, isFalse, reason: 'محاولة ${i + 1} قبل القفل');
        await guard.recordFailure();
      }
      expect(guard.isLocked, isTrue);
      expect(guard.remainingLockSeconds, greaterThan(0));
      expect(guard.remainingLockSeconds,
          lessThanOrEqualTo(LoginAttemptGuard.baseLockSeconds));
      await guard.reset();
      expect(guard.isLocked, isFalse);
      expect(guard.consecutiveFailures, 0);
    });

    test('حالة القفل تُستعاد من التخزين الآمن (نفس الجهاز)', () async {
      final kv = MemoryKv();
      final guard = LoginAttemptGuard(persistence: kv);
      for (var i = 0; i < 3; i++) {
        await guard.recordFailure();
      }
      final restored = LoginAttemptGuard(persistence: kv);
      await restored.restore();
      expect(restored.consecutiveFailures, 3);
      expect(restored.isLocked, isFalse);
    });
  });

  group('سلامة الرسم على 360×800 للشاشتين الجديدتين', () {
    testWidgets('شاشة الدخول: المستخدم المعطل لا تظهر له بطاقة إطلاقاً',
        (tester) async {
      _phoneView(tester);
      final state = await _gatedState(tester);
      await state.createOwnerAccount(
        displayName: _ownerName,
        username: _ownerId,
        password: _ownerPassword,
      );
      state.registerEmployee(
        displayName: 'كاشير المتجر',
        username: _cashierId,
        role: Role.cashier,
        secret: _cashierPin,
      );
      state.setUserActive(username: _cashierId, active: false);
      await state.logout();

      await tester.pumpWidget(HesabApp(appState: state));
      await _frame(tester);

      // البطاقات للنشطين حصراً — المعطل محجوب عن شاشة الدخول كلياً
      // (الدخول يبقى ممكناً له عبر «دخول بحساب آخر» ليُرفض من الخدمة):
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(
        find.byKey(ValueKey('login-user-card-$_ownerId')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('login-user-card-$_cashierId')),
        findsNothing,
      );
      expect(tester.takeException(), isNull,
          reason: 'شاشة الدخول بلا أي استثناء رسم على 360×800');
    });
  });
}
