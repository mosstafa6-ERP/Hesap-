// ===================================================================
// اختبار هجومي (Red Team) — T5: عبث بالجرد والقيود المتوازنة
// الهجمات: قيد غير متوازن، جرد صنف محذوف، كميات سالبة، صلاحية
//          غير مصرحة، صنف غير موجود، جرد فارغ — كلها مرفوضة.
// ===================================================================
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';
import 'package:test/test.dart';

import '../helpers/test_env.dart';

void main() {
  group('هجوم: التوازن المحاسبي للقيود', () {
    test('بناء قيد زيادات غير متوازن → StateError بالبناء', () {
      expect(
        () => StocktakeEntry(
          id: 'ATK-1',
          kind: StocktakeEntryKind.surplus,
          debit: const StocktakeEntrySide(
            account: 'inventory',
            totalMinor: 500,
            lines: [
              StocktakeEntryLine(
                productId: 1,
                qtyDelta: 5,
                unitCostMinor: 100,
                valueMinor: 500,
              ),
            ],
          ),
          credit: const StocktakeEntrySide(
            account: 'stocktake_surplus_income',
            totalMinor: 400, // لا يطابق المدين — عبث
            lines: [
              StocktakeEntryLine(
                productId: 0,
                qtyDelta: 0,
                unitCostMinor: 0,
                valueMinor: 400,
              ),
            ],
          ),
          createdAtUtc: DateTime.utc(2026, 12, 5),
        ),
        throwsA(isA<StateError>()),
        reason: 'التوازن شرط بناء — لا يمكن أن يولد النظام قيداً غير متوازن.',
      );
    });

    test('بناء قيد بقيمة صفر → StateError', () {
      expect(
        () => StocktakeEntry.surplus(
          id: 'ATK-2',
          lines: const [],
        ),
        throwsA(isA<StateError>()),
        reason: 'لا قيد بلا أطراف أو بقيمة غير موجبة.',
      );
    });
  });

  group('هجوم: تنفيذ الجرد', () {
    test('الكاشير يجري جرداً → AccessDenied', () async {
      final db = seededDb();
      await expectLater(
        inventory.submitStocktake(
          cashierSession,
          reason: 'جرد غير مصرح',
          counted: const [StocktakeLine(productId: 1, countedQty: 100)],
          db: db,
        ),
        throwsA(isA<AccessDeniedException>()),
        reason: 'الكاشير لا يملك adjustInventory.',
      );
      expect(db.movements, isEmpty, reason: 'لا أثر للعملية المرفوضة');
    });

    test('جرد صنف محذوف منطقياً → StateError', () async {
      final db = seededDb();
      await inventory.deleteProduct(
        managerSession,
        productId: 2,
        reason: 'منتهي الصلاحية',
        db: db,
      );
      await expectLater(
        inventory.submitStocktake(
          storekeeperSession,
          reason: 'جرد يشمل محذوفاً',
          counted: const [StocktakeLine(productId: 2, countedQty: 10)],
          db: db,
        ),
        throwsA(isA<StateError>()),
        reason: 'المحذوف منطقياً لا يُجرد — لا تجديد رصيد لكيان ملغى.',
      );
    });

    test('كمية معدودة سالبة → NegativeAmountException', () async {
      final db = seededDb();
      await expectLater(
        inventory.submitStocktake(
          storekeeperSession,
          reason: 'جرد بكمية سالبة',
          counted: const [StocktakeLine(productId: 1, countedQty: -5)],
          db: db,
        ),
        throwsA(isA<NegativeAmountException>()),
      );
    });

    test('جرد صنف غير موجود → ProductNotFoundException', () async {
      final db = seededDb();
      await expectLater(
        inventory.submitStocktake(
          storekeeperSession,
          reason: 'جرد بصنف وهمي',
          counted: const [StocktakeLine(productId: 777, countedQty: 3)],
          db: db,
        ),
        throwsA(isA<ProductNotFoundException>()),
      );
    });

    test('جرد بلا سطور → ArgumentError', () async {
      final db = seededDb();
      await expectLater(
        inventory.submitStocktake(
          storekeeperSession,
          reason: 'جرد فارغ',
          counted: const [],
          db: db,
        ),
        throwsArgumentError,
      );
    });
  });

  group('هجوم: الإلحاقية', () {
    test('حركات المخزون وقيود الجرد قوائم قراءة فقط — لا تُفرَّغ ولا تُعدّل',
        () async {
      final db = seededDb();
      await inventory.submitStocktake(
        storekeeperSession,
        reason: 'جرد للفحص',
        counted: const [StocktakeLine(productId: 1, countedQty: 103)],
        db: db,
      );
      expect(db.movements.length, 1);
      expect(db.stocktakeEntries.length, 1);
      // محاولة المسح عبر القائمة المُعادة تفشل وقت التشغيل.
      expect(
        () => db.movements.clear(),
        throwsA(isA<UnsupportedError>()),
        reason: 'List.unmodifiable — الإلحاقية مفروضة بالبناء.',
      );
      expect(
        () => db.stocktakeEntries.clear(),
        throwsA(isA<UnsupportedError>()),
      );
    });
  });
}
