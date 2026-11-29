import 'package:governance/governance.dart';
import 'package:test/test.dart';

import 'helpers/fake_transaction.dart';

void main() {
  late MakerCheckerService svc;
  late FakeTransaction txn;

  setUp(() {
    svc = const MakerCheckerService(
      thresholdMinor: 100000, // 1000.00 بوحدات صغرى (2 منزلة)
      thresholdCurrency: 'SAR',
    );
    txn = FakeTransaction()..isOpen = true;
  });

  PendingApproval makeDoc({
    int amount = 150000,
    ApprovalStatus status = ApprovalStatus.pendingApproval,
    int makerId = 8,
  }) =>
      PendingApproval(
        id: 'doc-1',
        documentType: 'purchase',
        makerId: makerId,
        amountMinor: amount,
        currencyCode: 'SAR',
        status: status,
        createdAt: DateTime.utc(2026, 11, 1),
      );

  UserSession managerSession({int id = 1}) => UserSession(
        userId: id,
        role: Role.manager,
        deviceId: 'dev-mgr',
        shiftId: 1,
        branchId: 1,
      );

  UserSession cashierSession({int id = 8}) => UserSession(
        userId: id,
        role: Role.cashier,
        deviceId: 'dev-cash',
        shiftId: 1,
        branchId: 1,
      );

  group('routeOnCreate', () {
    test('مبلغ فوق الحد → PendingApproval', () {
      final s = svc.routeOnCreate(
        amountMinor: 150000,
        currencyCode: 'SAR',
        makerRole: Role.storekeeper,
      );
      expect(s, ApprovalStatus.pendingApproval);
    });

    test('مبلغ تحت الحد → Draft', () {
      final s = svc.routeOnCreate(
        amountMinor: 50000,
        currencyCode: 'SAR',
        makerRole: Role.storekeeper,
      );
      expect(s, ApprovalStatus.draft);
    });

    test('عملة مختلفة عن حد الإعداد → Draft', () {
      final s = svc.routeOnCreate(
        amountMinor: 9999999,
        currencyCode: 'USD',
        makerRole: Role.storekeeper,
      );
      expect(s, ApprovalStatus.draft);
    });
  });

  group('approve', () {
    test('المدير يعتمد مستنداً معلَّقاً', () async {
      final doc = makeDoc();
      final approved = await svc.approve(
        doc: doc,
        approver: managerSession(),
        txn: txn,
      );
      expect(approved.status, ApprovalStatus.approved);
      expect(approved.approverId, 1);
      expect(approved.decidedAt, isNotNull);
      // سُجِّل في audit_log.
      expect(txn.auditCount, 1);
      expect(txn.lastAuditRow!['operation'], 'approveDocument');
      expect(txn.lastAuditRow!['after_state'], 'approved');
    });

    test('الكاشير لا يعتمد — AccessDenied', () {
      expect(
        () => svc.approve(
          doc: makeDoc(),
          approver: cashierSession(),
          txn: txn,
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });

    test('المحاسب لا يعتمد — AccessDenied', () {
      const accountant = UserSession(
        userId: 4,
        role: Role.accountant,
        deviceId: 'dev-acc',
        shiftId: 1,
        branchId: 1,
      );
      expect(
        () => svc.approve(
          doc: makeDoc(),
          approver: accountant,
          txn: txn,
        ),
        throwsA(isA<AccessDeniedException>()),
      );
    });
  });

  group('reject', () {
    test('المدير يرفض مستنداً معلَّقاً مع سبب', () async {
      final rejected = await svc.reject(
        doc: makeDoc(),
        approver: managerSession(),
        txn: txn,
        reason: 'أسعار غير منطقية',
      );
      expect(rejected.status, ApprovalStatus.rejected);
      expect(rejected.rejectionReason, 'أسعار غير منطقية');
      expect(txn.auditCount, 1);
      expect(txn.lastAuditRow!['after_state'], 'rejected');
    });
  });

  group('assertApproved (بوابة الترحيل)', () {
    test('معتمد يمرّ', () {
      final doc = makeDoc(status: ApprovalStatus.approved);
      expect(() => MakerCheckerService.assertApproved(doc), returnsNormally);
    });

    test('معلَّق يُرفض — لا ترحيل قبل الاعتماد', () {
      expect(
        () => MakerCheckerService.assertApproved(makeDoc()),
        throwsA(isA<StateError>()),
      );
    });

    test('مسودة تُرفض', () {
      expect(
        () => MakerCheckerService.assertApproved(
          makeDoc(status: ApprovalStatus.draft),
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}
