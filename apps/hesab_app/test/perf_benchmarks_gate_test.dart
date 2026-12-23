/// بوابة الأداء — 7.3.0+77 (قياسات إلزامية بحدود زمنية صارمة).
///
/// القياس على المسارات الفعلية للنواة حصراً:
/// • 16 قاعدة الأفكار (InsightsService = قواعد التنبيهات الموثقة 1..11 +
///   القواعد التحليلية 12..16) على 10,000 صنف و50,000 فاتورة بقيودها —
///   حد 3 ثوانٍ.
/// • جمع 500+ تنبيه وترتيبها الحتمي (ما يُبنى عليه «فتح شاشة التنبيهات»)
///   — حد 300 مللي ثانية.
/// • تجميع شعارات الوكيل من التنبيهات نفسها — حد 50 مللي ثانية.
/// • إنشاء فاتورة 10 بنود عبر المسار الكامل (قيود متوازنة + حركة مخزون
///   لكل بند + سطر تدقيق): ملاحظة موثقة — ختم ZATCA عرض حالة فقط بقرار
///   نشر مؤجل موثق، وطابور مزامنة خارجي غير موجود في النواة إطلاقاً،
///   فالقياس على المسار المكتبي الفعلي كاملاً — حد 250 مللي ثانية.
/// • ميزان المراجعة على 50,000 سطر قيد — حد ثانية واحدة.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:governance/governance.dart';

import 'package:hisab_core/hisab_core.dart';

import 'fixtures/demo_data.dart';
import 'fixtures/fake_services.dart';
import 'fixtures/test_harness.dart';

void main() {
  final h = TestHarness();

  setUp(() async {
    await h.setUp();
  });
  tearDown(h.tearDown);

  group('16 قاعدة الأفكار على 10k صنف + 50k فاتورة — ≤ 3 ثوانٍ', () {
    test('المحرك يجمع ويرتب حتماً ضمن الحد وعدد القواعد 16 حصراً', () {
      final db = InMemoryDb();
      final insights = InsightsService(db, AlertService(db));
      expect(InsightsService.ruleCount, 16,
          reason: 'عدد القواعد الموثق: 11 تنبيهية + 5 تحليلية');

      // 10,000 صنف متوازن (بلا تنبيهات أصلاً — عين على سرعة الفحص).
      for (var i = 0; i < 10000; i++) {
        db.items['IT-B$i'] = ItemState(
          id: 'IT-B$i',
          name: 'صنف الأداء $i',
          qty: 50,
          costMinor: 500,
          currency: 'SYP',
          minQty: 5,
          retailPriceMinor: 1000,
        );
      }
      // 50,000 فاتورة مدفوعة بقيد يومية متوازن لكل واحدة (100k سطر).
      final at = demoAt;
      for (var i = 0; i < 50000; i++) {
        db.salesInvoices['INV-B$i'] = SalesInvoiceState(
          id: 'INV-B$i',
          customerId: null,
          lines: [
            SaleLine(
              itemId: 'IT-B${i % 10000}',
              qty: 1,
              unitPriceMinor: 1000,
              costSnapshotMinor: 500,
            ),
          ],
          currencyCode: 'SYP',
          exchangeRateMicro: 1000000,
          branchId: 1,
          warehouseId: 1,
          registerId: 'R-B',
          paidMinor: 1000,
          status: SalesInvoiceStatus.paid,
          createdBy: 'bench',
          createdAt: at,
        );
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-B$i',
          at: at,
          docType: 'cash-sale',
          docId: 'INV-B$i',
          lines: [
            JournalLine(
              account: 'cash-SYP-R-B',
              debitMinor: 1000,
              branchId: 1,
              warehouseId: 1,
            ),
            JournalLine(
              account: 'sales-revenue',
              creditMinor: 1000,
              branchId: 1,
              warehouseId: 1,
            ),
          ],
        ));
      }
      expect(db.journalEntries.length, 50000);

      final watch = Stopwatch()..start();
      final result = insights.collect(asOf: at);
      watch.stop();

      expect(watch.elapsedMilliseconds, lessThanOrEqualTo(3000),
          reason: '16 قاعدة على 10k صنف + 50k فاتورة (100k سطر قيد) '
              'أنتجت في ${watch.elapsedMilliseconds} مللي ثانية');
      // البيانات نظيفة بالبناء: حارس التوازن (قاعدة 13) لا يلتقط شيئاً
      // والنتيجة قائمة مرتبة حتماً.
      expect(result.every((i) => i.rule != 13), isTrue,
          reason: 'قيود متوازنة بالبناء فلا فساد بنيوي ملتقطاً');
      for (var i = 1; i < result.length; i++) {
        final prev = result[i - 1];
        final cur = result[i];
        final ordered = prev.rule < cur.rule ||
            (prev.rule == cur.rule && prev.ref.compareTo(cur.ref) <= 0);
        expect(ordered, isTrue,
            reason: 'الترتيب الحتمي (قاعدة ← مرجع) محفوظ على الحجم الكبير');
      }
    });
  });

  group('500+ تنبيه تُجمع وترتب ≤ 300 مللي ثانية', () {
    test('نفاد 500 صنف ينتج 500 تنبيه حرج مرتبة ضمن الحد', () {
      final db = InMemoryDb();
      final alerts = AlertService(db);
      final at = demoAt;
      for (var i = 0; i < 500; i++) {
        db.items['IT-A$i'] = ItemState(
          id: 'IT-A$i',
          name: 'صنف نافد $i',
          qty: 0,
          costMinor: 500,
          currency: 'SYP',
        );
      }

      final watch = Stopwatch()..start();
      final items = alerts.collect(asOf: at);
      watch.stop();

      expect(items.length, greaterThanOrEqualTo(500),
          reason: '500 تنبيه نفاد على الأقل');
      expect(watch.elapsedMilliseconds, lessThanOrEqualTo(300),
          reason: 'الجمع والترتيب الكامل في ${watch.elapsedMilliseconds} '
              'مللي ثانية');
      // الترتيب الحتمي: كل الحرَج أولاً ثم النوع ثم المرجع.
      expect(items.first.severity, AlertSeverity.critical);
      expect(items.first.kind, AlertKind.outOfStock);
    });
  });

  group('تحديث شعار الوكيل ≤ 50 مللي ثانية', () {
    test('التجميع من 500 تنبيه يبقى ضمن الحد', () {
      final db = InMemoryDb();
      final alerts = AlertService(db);
      final badges = AgentBadgeService(db, alerts);
      final at = demoAt;
      for (var i = 0; i < 500; i++) {
        db.items['IT-BG$i'] = ItemState(
          id: 'IT-BG$i',
          name: 'صنف شارة $i',
          qty: 0,
          costMinor: 500,
          currency: 'SYP',
        );
      }

      final watch = Stopwatch()..start();
      final summary = badges.badges(asOf: at);
      watch.stop();

      expect(watch.elapsedMilliseconds, lessThanOrEqualTo(50),
          reason: 'الشعارات تجمعت في ${watch.elapsedMilliseconds} مللي ثانية');
      expect(summary.badges, isNotEmpty);
      expect(summary.badges.first.kind, AlertKind.outOfStock);
      expect(summary.badges.first.count, 500);
    });
  });

  group('فاتورة 10 بنود عبر المسار الكامل ≤ 250 مللي ثانية', () {
    test('قيود متوازنة + حركة مخزون لكل بند + سطر تدقيق ضمن الحد', () {
      final cashier = demoCashierSession();
      final ids = <String>['IT-D1', 'IT-D2', 'IT-D3'];
      final lines = <({String itemId, int qty, int unitPriceMinor})>[
        for (var i = 0; i < 10; i++)
          (itemId: ids[i % ids.length], qty: 1, unitPriceMinor: 1000 + i),
      ];

      final watch = Stopwatch()..start();
      final invoice = h.state.sales.sellCash(
        session: cashier,
        items: lines,
        registerId: 'R-SYP',
        branchId: 1,
        warehouseId: 1,
        at: demoAt,
      );
      watch.stop();

      expect(invoice.lines.length, 10);
      expect(watch.elapsedMilliseconds, lessThanOrEqualTo(250),
          reason: 'فاتورة 10 بنود (قيود + حركات + تدقيق) أنشئت في '
              '${watch.elapsedMilliseconds} مللي ثانية');
      // القيدان المتوازنان (البيع + COGS) وحركة مخزون لكل بند سجلا فعلاً.
      trialBalanceOf(h.state).assertBalanced();
      expect(
        h.state.db.journalEntries
            .where((e) => e.docId == invoice.id)
            .length,
        2,
        reason: 'قيد البيع وقيد تكلفة البضاعة المبيعة',
      );
      expect(h.state.db.movements.length, greaterThanOrEqualTo(10),
          reason: 'حركة مخزون لكل بند من العشرة');
      h.expectAuditVerified();
    });
  });

  group('ميزان المراجعة على 50,000 سطر قيد ≤ ثانية واحدة', () {
    test('التجميع بالحسابات متوازن وسريع', () {
      final db = InMemoryDb();
      final at = demoAt;
      // 25,000 قيد متوازن بسطرين = 50,000 سطر حصراً.
      for (var i = 0; i < 25000; i++) {
        db.journalEntries.add(JournalEntry.balanced(
          id: 'JE-T$i',
          at: at,
          docType: 'bench',
          docId: 'DOC-$i',
          lines: [
            JournalLine(
              account: 'cash-SYP-R-B',
              debitMinor: 1000 + (i % 7),
              branchId: 1,
              warehouseId: 1,
            ),
            JournalLine(
              account: 'sales-revenue',
              creditMinor: 1000 + (i % 7),
              branchId: 1,
              warehouseId: 1,
            ),
          ],
        ));
      }
      var lineCount = 0;
      for (final e in db.journalEntries) {
        lineCount += e.lines.length;
      }
      expect(lineCount, 50000);

      final watch = Stopwatch()..start();
      final tb = TrialBalance.of(db.journalEntries);
      watch.stop();

      expect(watch.elapsedMilliseconds, lessThanOrEqualTo(1000),
          reason: 'ميزان 50k سطر جُمع في ${watch.elapsedMilliseconds} '
              'مللي ثانية');
      expect(tb.isBalanced, isTrue);
      // صافي الحسابين متقابلان: مدين الصندوق يقابله دائن الإيراد.
      expect(
        tb.balanceOf('cash-SYP-R-B') + tb.balanceOf('sales-revenue'),
        0,
        reason: 'أرصدة الحسابين تُلغي بعضها بالضبط',
      );
    });
  });
}
