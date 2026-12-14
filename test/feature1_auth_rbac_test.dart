/// الميزة 1 — الدخول والصلاحيات (RBAC): حسابات، جلسات، حارس مركزي، تدقيق.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  tearDown(Rbac.clearDenyHooks);

  group('الميزة 1 — الدخول والصلاحيات (RBAC)', () {
    test('بوابة الإقلاع تنشئ المدير والدخول يعيد جلسة صحيحة مع تدقيق', () {
      final db = InMemoryDb();
      final auth = AuthService(audit: db.audit, salt: 'test-salt');
      final ownerPwd = 'hesab-owner-1';
      auth.bootstrapAdmin(
        userId: 'owner',
        displayName: 'مالك النظام',
        password: ownerPwd,
      );
      final session = auth.login(userId: 'owner', password: ownerPwd);

      expect(session.userId, 'owner');
      expect(session.role, Role.manager);
      expect(session.branchId, 1);
      final actions = db.audit.rows.map((r) => r.action).toList();
      expect(actions, contains('user-registered'));
      expect(actions, contains('login-success'));
      expect(db.audit.verify(), isTrue);
    });

    test('كلمة مرور خاطئة أو مستخدم مجهول يرفضان مع سطر تدقيق لكل فشل', () {
      final db = InMemoryDb();
      final auth = AuthService(audit: db.audit, salt: 'test-salt');
      final ownerPwd = 'hesab-owner-1';
      auth.bootstrapAdmin(
          userId: 'owner', displayName: 'مالك النظام', password: ownerPwd);

      expect(
        () => auth.login(userId: 'owner', password: 'not-the-pass'),
        throwsA(isA<AuthFailedException>()),
      );
      expect(
        () => auth.login(userId: 'ghost', password: ownerPwd),
        throwsA(isA<AuthFailedException>()),
      );

      final failed = db.audit.rows
          .where((r) => r.action == 'login-failed')
          .toList();
      expect(failed.length, 2);
      expect(failed.first.payload['reason'], 'bad-credentials');
      expect(failed.last.payload['reason'], 'unknown-user');
      expect(db.audit.verify(), isTrue);
    });

    test('المدير يسجّل كاشيراً وجلسة الدخول تُطبَّق فعلياً في طبقة الخدمة', () {
      final h = Harness();
      h.seedRegisters();
      final ownerPwd = 'hesab-owner-1';
      final cashierPwd = 'cashier-pass-1';
      h.auth.bootstrapAdmin(
          userId: 'owner', displayName: 'مالك النظام', password: ownerPwd);
      final managerSession = h.auth.login(userId: 'owner', password: ownerPwd);
      h.auth.registerUser(
        actor: managerSession,
        userId: 'c-9',
        displayName: 'كاشير الفرع الأول',
        role: Role.cashier,
        password: cashierPwd,
      );
      final cashierSession = h.auth.login(userId: 'c-9', password: cashierPwd);

      expect(cashierSession.role, Role.cashier);
      expect(Rbac.has(cashierSession, Permission.sell), isTrue);
      expect(Rbac.has(cashierSession, Permission.manageCashRegisters), isFalse);
      expect(Rbac.has(cashierSession, Permission.manageUsers), isFalse);

      // جلسة الكاشير تُرفض من إنشاء الصناديق داخل المعاملة الذرّية:
      expect(
        () => h.db.run('reg', (db) => h.cash.createRegister(
              session: cashierSession,
              id: 'R-X',
              name: 'صندوق غير مصرح',
              currencyCode: 'SYP',
              branchId: 1,
              warehouseId: 1,
              at: Harness.t,
            )),
        throwsA(isA<PermissionDeniedException>()),
      );
      // وجلسة المدير العائدة من login تُنشئ الصندوق فعلاً:
      final created = h.db.run('reg', (db) => h.cash.createRegister(
            session: managerSession,
            id: 'R-2',
            name: 'صندوق ثانٍ',
            currencyCode: 'EUR',
            branchId: 1,
            warehouseId: 1,
            at: Harness.t,
          ));
      expect(created.currencyCode, 'EUR');
      expect(h.db.audit.verify(), isTrue);
    });

    test('تسجيل مستخدم من غير المدير يُرفض في طبقة الخدمة عبر الخطاف', () {
      final h = Harness();
      final denials = <PermissionDeniedException>[];
      Rbac.addDenyHook(denials.add);
      final ownerPwd = 'hesab-owner-1';
      final cashierPwd = 'cashier-pass-1';
      h.auth.bootstrapAdmin(
          userId: 'owner', displayName: 'مالك النظام', password: ownerPwd);
      final cashierSession = UserSession(
          userId: 'c-1', role: Role.cashier, branchId: 1);

      expect(
        () => h.auth.registerUser(
          actor: cashierSession,
          userId: 'x-1',
          displayName: 'محاول غير مصرح',
          role: Role.accountant,
          password: cashierPwd,
        ),
        throwsA(isA<PermissionDeniedException>()),
      );
      expect(denials.length, 1);
      expect(denials.single.permission, Permission.manageUsers);
      expect(h.auth.userCount, 1); // المدير فقط — لا أثر للتسجيل المرفوض
    });

    test('تغيير كلمة المرور يسري والدخول بالقديمة يفشل بعد ذلك', () {
      final h = Harness();
      final ownerPwd = 'hesab-owner-1';
      final oldPwd = 'old-pass-1234';
      final newPwd = 'new-pass-5678';
      h.auth.bootstrapAdmin(
          userId: 'owner', displayName: 'مالك النظام', password: ownerPwd);
      final managerSession = h.auth.login(userId: 'owner', password: ownerPwd);
      h.auth.registerUser(
        actor: managerSession,
        userId: 'a-2',
        displayName: 'محاسب',
        role: Role.accountant,
        password: oldPwd,
      );
      expect(
        h.auth.verifyCredentials(userId: 'a-2', password: oldPwd),
        isTrue,
      );

      h.auth.changePassword(
          actor: managerSession, userId: 'a-2', newPassword: newPwd);

      expect(
        h.auth.verifyCredentials(userId: 'a-2', password: newPwd),
        isTrue,
      );
      expect(
        () => h.auth.login(userId: 'a-2', password: oldPwd),
        throwsA(isA<AuthFailedException>()),
      );
      expect(
        h.auth.login(userId: 'a-2', password: newPwd).role,
        Role.accountant,
      );
    });
  });
}
