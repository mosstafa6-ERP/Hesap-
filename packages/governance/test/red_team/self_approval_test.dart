import 'package:governance/governance.dart';
import 'package:test/test.dart';

import '../helpers/fake_transaction.dart';

/// **اختبار هجومي: الاعتماد الذاتي** — محاولة صانع المستند اعتماد عمله.
///
/// الميثاق: المستند فوق الحد يتطلب موافقة **شخص ثانٍ**. الاختراق:
/// مدير واحد يصنع الطلب ثم يعتمده بنفسه → يجب أن يُرفض.
/// (فصل المهام Maker-Checker — AGENT.md 2026)
void main() {
  late MakerCheckerService svc;
  late FakeTransaction txn;

  setUp(() {
    svc = const MakerCheckerService(
      thresholdMinor: 100000, // 1000.00 بوحدات صغرى
      thresholdCurrency: 'SAR',
    );
    txn = FakeTransaction()..isOpen = true;
  });

  PendingApproval selfMadeDoc({String id = 'doc-self', int makerId = 1}) =>
      PendingApproval(
        id: id,
        documentType: 'purchase',
        makerId: makerId,
        amountMinor: 150000, // فوق الحد → بانتظار الاعتماد
        currencyCode: 'SAR',
        status: ApprovalStatus.pendingApproval,
        createdAt: DateTime.utc(2026, 11, 30),
      );

  UserSession sessionOf({required int id}) => UserSession(
        userId: id,
        role: Role.manager,
        deviceId: 'dev-mgr',
        shiftId: 1,
        branchId: 1,
      );

  group('هجوم: الاعتماد الذاتي', () {
    test('المدير يصنع ويعتمد بنفسه → SelfApprovalException', () async {
      // المدير #1 صانع الطلب — يحاول اعتماده بجلسته.
      final doc = selfMadeDoc(makerId: 1);
      final attacker = sessionOf(id: 1); // نفس الصانع
      expect(
        () => svc.approve(doc: doc, approver: attacker, txn: txn),
        throwsA(isA<SelfApprovalException>()),
      );
    });

    test('حتى مع صلاحية الاعتماد — القرار الذاتي مرفوض', () async {
      // نقطة الاختراق الأساسية: الصلاحية موجودة، لكن فصل المهام يمنع.
      final doc = selfMadeDoc(makerId: 1, id: 'doc-self-2');
      final attacker = sessionOf(id: 1);
      await expectLater(
        svc.approve(doc: doc, approver: attacker, txn: txn),
        throwsA(
          isA<SelfApprovalException>()
              .having((e) => e.makerId, 'makerId', 1)
              .having((e) => e.deciderId, 'deciderId', 1)
              .having((e) => e.documentId, 'documentId', 'doc-self-2'),
        ),
      );
    });

    test('رفض عملك بنفسه مرفوض أيضاً — الرفض قرار', () async {
      final doc = selfMadeDoc(makerId: 1, id: 'doc-self-3');
      final attacker = sessionOf(id: 1);
      expect(
        () => svc.reject(
          doc: doc,
          approver: attacker,
          txn: txn,
          reason: 'أرفض طلبي',
        ),
        throwsA(isA<SelfApprovalException>()),
      );
    });

    test('المستند يبقى بانتظار الاعتماد بعد محاولة الاعتماد الذاتي', () async {
      // الرفض يجب أن يترك الحالة كما هي — لا تلوّث البيانات.
      final doc = selfMadeDoc(makerId: 1, id: 'doc-self-4');
      final attacker = sessionOf(id: 1);
      try {
        await svc.approve(doc: doc, approver: attacker, txn: txn);
        fail('نجح الاختراق — يجب أن يفشل');
      } on SelfApprovalException {
        expect(doc.status, ApprovalStatus.pendingApproval);
        expect(doc.approverId, isNull);
      }
    });

    test('الرسالة العربية تصف المخالفة بوضوح', () async {
      final doc = selfMadeDoc(makerId: 1, id: 'doc-self-5');
      final attacker = sessionOf(id: 1);
      try {
        await svc.approve(doc: doc, approver: attacker, txn: txn);
        fail('لم يُرمَ الاستثناء');
      } on SelfApprovalException catch (e) {
        expect(e.toString(), contains('شخص ثانٍ'));
        expect(e.toString(), contains('#1'));
      }
    });
  });

  group('السلوك الصحيح يبقى سليماً', () {
    test('مدير ثانٍ (شخص آخر عن الصانع) يعتمد بنجاح', () async {
      // الصانع #8 (كاشير)، المدير #1 يعتمد — هذا المسار الصحيح.
      final doc = selfMadeDoc(makerId: 8);
      final secondPerson = sessionOf(id: 1);
      final approved = await svc.approve(
        doc: doc,
        approver: secondPerson,
        txn: txn,
      );
      expect(approved.status, ApprovalStatus.approved);
      expect(approved.approverId, 1);
      expect(approved.isApproved, isTrue);
    });

    test('مُقرِّر مختلف عن الصانع يرفض بنجاح مع السبب', () async {
      final doc = selfMadeDoc(makerId: 8, id: 'doc-reject');
      final secondPerson = sessionOf(id: 1);
      final rejected = await svc.reject(
        doc: doc,
        approver: secondPerson,
        txn: txn,
        reason: 'سعر غير منطقي',
      );
      expect(rejected.status, ApprovalStatus.rejected);
      expect(rejected.rejectionReason, 'سعر غير منطقي');
    });
  });
}
