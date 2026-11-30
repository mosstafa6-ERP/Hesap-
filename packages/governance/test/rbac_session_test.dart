import 'package:governance/governance.dart';
import 'package:test/test.dart';

/// اختبارات دورة حياة الجلسة — Zero-Trust: الجلسة لا تعيش إلى الأبد.
void main() {
  final moment = DateTime.utc(2026, 11, 30, 8, 0, 0);

  UserSession openSession({
    Duration duration = const Duration(hours: 12),
    Role role = Role.manager,
    int userId = 1,
  }) =>
      UserSession.open(
        userId: userId,
        role: role,
        deviceId: 'dev-test',
        shiftId: 1,
        branchId: 1,
        duration: duration,
        now: moment,
      );

  /// جلسة منتهية **بالنسبة للزمن الحقيقي** — حتمية أمام RbacGuard الذي
  /// يفحص بالزمن الفعلي: صدرت قبل ساعتين وانتهت قبل ساعة.
  UserSession expiredAgainstRealClock({Role role = Role.manager}) =>
      UserSession.open(
        userId: 7,
        role: role,
        deviceId: 'dev-test',
        shiftId: 1,
        branchId: 1,
        duration: const Duration(hours: 1),
        now: DateTime.now().toUtc().subtract(const Duration(hours: 2)),
      );

  group('UserSession.open', () {
    test('يضبط issuedAt على اللحظة المُمرَّرة', () {
      final s = openSession();
      expect(s.issuedAt, moment);
    });

    test('يضبط expiresAt = issuedAt + المدة', () {
      final s = openSession(duration: const Duration(hours: 8));
      expect(s.expiresAt, moment.add(const Duration(hours: 8)));
    });

    test('الافتراضي 12 ساعة', () {
      final s = openSession();
      expect(
        s.expiresAt!.difference(s.issuedAt!),
        const Duration(hours: 12),
      );
    });

    test('البناء القديم بلا نافذة يبقى صالحاً (توافق)', () {
      const s = UserSession(
        userId: 1,
        role: Role.cashier,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
      );
      expect(s.expiresAt, isNull);
      expect(s.isExpired(moment), isFalse);
    });

    test('بانٍ يرفض مدة صفرية أو سالبة', () {
      expect(
        () => UserSession.open(
          userId: 1,
          role: Role.manager,
          deviceId: 'd',
          shiftId: 1,
          branchId: 1,
          duration: Duration.zero,
        ),
        throwsArgumentError,
      );
      expect(
        () => UserSession.open(
          userId: 1,
          role: Role.manager,
          deviceId: 'd',
          shiftId: 1,
          branchId: 1,
          duration: const Duration(minutes: -1),
        ),
        throwsArgumentError,
      );
    });
  });

  group('isExpired — بالفحص المحقون (حتمي)', () {
    test('قبل الانتهاء → false', () {
      final s = openSession(duration: const Duration(hours: 12));
      expect(s.isExpired(moment.add(const Duration(hours: 11))), isFalse);
    });

    test('عند لحظة الانتهاء بالضبط → true', () {
      final s = openSession(duration: const Duration(hours: 12));
      expect(s.isExpired(moment.add(const Duration(hours: 12))), isTrue);
    });

    test('بعد الانتهاء → true', () {
      final s = openSession(duration: const Duration(hours: 12));
      expect(
        s.isExpired(moment.add(const Duration(hours: 12, minutes: 1))),
        isTrue,
      );
    });

    test('جلسة بلا نافذة لا تنتهي أبداً', () {
      const s = UserSession(
        userId: 1,
        role: Role.manager,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
      );
      expect(s.isExpired(DateTime.utc(2030, 1, 1)), isFalse);
    });

    test('نافذة معكوسة ببناء مباشر تُعامل كمنتهية — فشل مغلَق', () {
      const bad = UserSession(
        userId: 1,
        role: Role.manager,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
        issuedAt: null,
        expiresAt: null,
      );
      expect(bad.isExpired(DateTime.utc(2026, 1, 1)), isFalse);

      // بناء مباشر بنافذة معكوسة: يُقبل بنائياً لكن isExpired يفشل مغلَقاً.
      final inverted = UserSession(
        userId: 1,
        role: Role.manager,
        deviceId: 'd',
        shiftId: 1,
        branchId: 1,
        issuedAt: moment,
        expiresAt: moment.subtract(const Duration(minutes: 1)),
      );
      expect(inverted.isExpired(moment), isTrue);
    });
  });

  group('assertActive', () {
    test('جلسة حية تمرّ بصمت', () {
      final s = openSession();
      s.assertActive(now: moment.add(const Duration(hours: 1)));
    });

    test('جلسة منتهية ترمي SessionExpiredException مع التفاصيل', () {
      final s = openSession(duration: const Duration(hours: 2));
      const op = 'createInvoice';
      expect(
        () => s.assertActive(
          now: moment.add(const Duration(hours: 3)),
          operation: op,
        ),
        throwsA(
          isA<SessionExpiredException>()
              .having((e) => e.userId, 'userId', s.userId)
              .having((e) => e.operation, 'operation', op)
              .having(
                (e) => e.expiredAt,
                'expiredAt',
                moment.add(const Duration(hours: 2)),
              ),
        ),
      );
    });

    test('الرسالة العربية تحمل معرّف المستخدم والعملية', () {
      final s = openSession(userId: 42, duration: const Duration(hours: 1));
      try {
        s.assertActive(
          now: moment.add(const Duration(hours: 2)),
          operation: 'viewProfits',
        );
        fail('لم يُرمَ الاستثناء');
      } on SessionExpiredException catch (e) {
        expect(e.toString(), contains('42'));
        expect(e.toString(), contains('viewProfits'));
      }
    });
  });

  group('RbacGuard مع دورة الحياة (زمن حقيقي)', () {
    test('require يقبل جلسة حية يملك دورها الصلاحية', () {
      final s = UserSession.open(
        userId: 1,
        role: Role.manager,
        deviceId: 'dev',
        shiftId: 1,
        branchId: 1,
        duration: const Duration(hours: 1), // صدرت الآن — حية
      );
      RbacGuard.require(s, Permission.createSale, operation: 'liveSession');
    });

    test('require يرفض جلسة منتهية **حتى للمدير** — قبل فحص الصلاحية', () {
      final s = expiredAgainstRealClock(role: Role.manager);
      expect(
        () => RbacGuard.require(
          s,
          Permission.manageSettings,
          operation: 'audit',
        ),
        throwsA(
          isA<SessionExpiredException>()
              .having((e) => e.userId, 'userId', 7)
              .having((e) => e.operation, 'operation', 'audit'),
        ),
      );
    });

    test('sessionCan يُرجع false لجلسة منتهية رغم امتلاك الصلاحية', () {
      final s = expiredAgainstRealClock(role: Role.cashier);
      expect(RbacGuard.sessionCan(s, Permission.createSale), isFalse);
    });

    test('sessionCan يُرجع true لجلسة حية يملك دورها الصلاحية', () {
      final s = UserSession.open(
        userId: 2,
        role: Role.cashier,
        deviceId: 'dev',
        shiftId: 1,
        branchId: 1,
        duration: const Duration(hours: 1),
      );
      expect(RbacGuard.sessionCan(s, Permission.createSale), isTrue);
    });

    test('الجلسة القديمة بلا نافذة تمرّ بـ require (توافق)', () {
      const s = UserSession(
        userId: 3,
        role: Role.cashier,
        deviceId: 'dev',
        shiftId: 1,
        branchId: 1,
      );
      RbacGuard.require(s, Permission.createSale, operation: 'legacy');
    });
  });
}
