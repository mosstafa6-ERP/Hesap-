/// الميزة 14 — الأصول الثابتة والمصروفات (بطاقة T16): تسجيل أصول، إهلاك
/// شهري تلقائي بقيد، سندات مصروفات بمراكز تكلفة، وتقرير مركز التكلفة.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hisab_core/hisab_core.dart';

import 'harness.dart';

void main() {
  test('تسجيل أصل ثابت بقيد متوازن عبر الصندوق مع رفض العهدة السخيفة والكاشير', () {
    final h = Harness()..seedRegisters();
    final before = h.db.cashRegisters['R-SYP']!.balanceMinor;
    final asset = h.db.run('asset', (db) {
      return h.assets.createAsset(
        session: h.manager,
        name: 'سيارة توصيل',
        category: 'vehicles',
        costMinor: 12000000,
        salvageMinor: 1000000,
        usefulLifeMonths: 24,
        registerId: 'R-SYP',
        at: Harness.t,
      );
    });
    expect(asset.id, 'FA-000001');
    expect(asset.depreciableBaseMinor, 11000000);
    // القسط الشهري: 11000000 ÷ 24 = 458333.33 → 458333 (تحت النصف).
    expect(asset.monthlyDepreciationMinor, 458333);
    // الصندوق خفض بالتكلفة.
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, before - 12000000);
    // القيد: مدين fixed-assets / دائن الصندوق.
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.balanceOf('fixed-assets'), 12000000);
    // القيمة العهدة ≥ التكلفة ترفض.
    expect(
      () => h.db.run('bad-salvage', (db) {
        h.assets.createAsset(
          session: h.manager,
          name: 'أصل سخيف',
          category: 'misc',
          costMinor: 1000000,
          salvageMinor: 1000000,
          usefulLifeMonths: 12,
          registerId: 'R-SYP',
          at: Harness.t,
        );
      }),
      throwsA(isA<ArgumentError>()),
    );
    // الكاشير محجوب (manageAssets للمدير والمحاسب حصراً).
    expect(
      () => h.db.run('rbac', (db) {
        h.assets.createAsset(
          session: h.cashier,
          name: 'ممنوع',
          category: 'misc',
          costMinor: 100000,
          usefulLifeMonths: 12,
          registerId: 'R-SYP',
          at: Harness.t,
        );
      }),
      throwsA(isA<PermissionDeniedException>()),
    );
  });

  test('الإهلاك الشهري: قسط بالتقريب وقيد متوازن وتكرار الشهر يرفض وقبل البداية يرفض', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.assets.createAsset(
        session: h.manager,
        name: 'حاسوب',
        category: 'it-equipment',
        costMinor: 10000000,
        salvageMinor: 400000,
        usefulLifeMonths: 12,
        registerId: 'R-SYP',
        startPeriod: DateTime.utc(2026, 12, 1),
        at: Harness.t,
      );
    });
    // إهلاك قبل شهر البداية يرفض.
    expect(
      () => h.db.run('early', (db) {
        h.assets.postMonthlyDepreciation(
          session: h.manager,
          assetId: 'FA-000001',
          periodMonth: DateTime.utc(2026, 11, 1),
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('قبل شهر بدايته'))),
    );
    final d1 = h.db.run('dep1', (db) {
      return h.assets.postMonthlyDepreciation(
        session: h.manager,
        assetId: 'FA-000001',
        periodMonth: DateTime.utc(2026, 12, 31),
        at: Harness.t,
      );
    });
    // القسط: (10000000 − 400000) ÷ 12 = 800000 بالضبط.
    expect(d1.amountMinor, 800000);
    expect(d1.accumulatedAfterMinor, 800000);
    // تكرار نفس الشهر يرفض.
    expect(
      () => h.db.run('dep-dup', (db) {
        h.assets.postMonthlyDepreciation(
          session: h.manager,
          assetId: 'FA-000001',
          periodMonth: DateTime.utc(2026, 12, 31),
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('مُرحَّل مسبقاً'))),
    );
    // المجمع من القيود حصراً (د10).
    expect(h.assets.accumulatedDepreciationOf('FA-000001'), 800000);
    // القيد متوازن: مدين expense-depreciation / دائن المجمع.
    final entry = h.db.journalEntries
        .lastWhere((e) => e.docType == 'depreciation');
    expect(entry.totalDebitMinor, entry.totalCreditMinor);
    expect(entry.lines.first.account, 'expense-depreciation');
  });

  test('اكتمال الإهلاك: آخر قسط يساوي المتبقي وبعد الاكتمال يرفض والتعطيل يُقبل', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.assets.createAsset(
        session: h.manager,
        name: 'أصل صغير',
        category: 'furniture',
        costMinor: 10000001,
        salvageMinor: 0,
        usefulLifeMonths: 12,
        registerId: 'R-SYP',
        startPeriod: DateTime.utc(2026, 1, 1),
        at: Harness.t,
      );
    });
    var last = 0;
    var months = 0;
    for (var i = 0; i < 24; i++) {
      final record = h.db.run('dep-$i', (db) {
        return h.assets.postMonthlyDepreciation(
          session: h.manager,
          assetId: 'FA-000001',
          periodMonth: DateTime.utc(2026, 1 + i, 28),
          at: Harness.t,
        );
      });
      last = record.amountMinor;
      months++;
      if (record.accumulatedAfterMinor == 10000001) break;
    }
    // القسط الشهري: 10000001 ÷ 12 = 833333.42 → 833333 (فقط .42 < .5).
    expect(h.db.fixedAssets['FA-000001']!.monthlyDepreciationMinor, 833333);
    // آخر قسط = المتبقي: 11 × 833333 = 9166663 والمتبقي 833338 > 833333
    // فتستمر الدفعات حتى يكتمل المجموع في القسط الأخير بالمتبقي 833335.
    expect(months, 13);
    expect(last, 10000001 - 12 * 833333);
    expect(h.assets.accumulatedDepreciationOf('FA-000001'), 10000001);
    // بعد الاكتمال يرفض.
    expect(
      () => h.db.run('dep-after', (db) {
        h.assets.postMonthlyDepreciation(
          session: h.manager,
          assetId: 'FA-000001',
          periodMonth: DateTime.utc(2028, 1, 28),
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('مُهلك بالكامل'))),
    );
    // التعطيل يُقبل بعد اكتمال الإهلاك.
    final deactivated = h.db.run('deactivate', (db) {
      return h.assets.deactivateAsset(
        session: h.manager,
        assetId: 'FA-000001',
        reason: 'استبعد من الخدمة',
        at: Harness.t,
      );
    });
    expect(deactivated.isDeleted, isTrue);
  });

  test('سند مصروف بمرجع مركز تكلفة: قيد متوازن ورفض مركز مجهول وتقرير مجمّع', () {
    final h = Harness()..seedRegisters();
    h.db.run('centers', (db) {
      h.expenses.createCostCenter(
        session: h.manager,
        name: 'الفرع الرئيسي',
        at: Harness.t,
      );
      h.expenses.createCostCenter(
        session: h.manager,
        name: 'المستودع الشمالي',
        at: Harness.t,
      );
    });
    final before = h.db.cashRegisters['R-SYP']!.balanceMinor;
    h.db.run('vouchers', (db) {
      h.expenses.createExpenseVoucher(
        session: h.accountant,
        category: 'rent',
        amountMinor: 1500000,
        registerId: 'R-SYP',
        costCenterId: 'CC-0001',
        memo: 'إيجار ديسمبر',
        at: Harness.t,
      );
      h.expenses.createExpenseVoucher(
        session: h.accountant,
        category: 'utilities',
        amountMinor: 500000,
        registerId: 'R-SYP',
        costCenterId: 'CC-0001',
        memo: 'كهرباء وماء',
        at: Harness.t,
      );
    });
    // الصندوق خفض بمجموع السندتين.
    expect(h.db.cashRegisters['R-SYP']!.balanceMinor, before - 2000000);
    // القيود: مدين expense-rent وexpense-utilities / دائن الصندوق.
    final tb = TrialBalance.of(h.db.journalEntries);
    expect(tb.balanceOf('expense-rent'), 1500000);
    expect(tb.balanceOf('expense-utilities'), 500000);
    // تقرير مراكز التكلفة.
    final rows = h.expenses.expensesByCostCenter();
    expect(rows.length, 1);
    expect(rows.first.costCenterId, 'CC-0001');
    expect(rows.first.totalMinor, 2000000);
    expect(rows.first.voucherCount, 2);
    // مركز مجهول يرفض.
    expect(
      () => h.db.run('bad-center', (db) {
        h.expenses.createExpenseVoucher(
          session: h.accountant,
          category: 'rent',
          amountMinor: 100000,
          registerId: 'R-SYP',
          costCenterId: 'CC-9999',
          memo: 'مرفوض',
          at: Harness.t,
        );
      }),
      throwsA(isA<StateError>().having((e) => e.message, 'm', contains('CC-9999'))),
    );
    // فئة غير لاتينية ترفض.
    expect(
      () => h.db.run('bad-slug', (db) {
        h.expenses.createExpenseVoucher(
          session: h.accountant,
          category: 'إيجار',
          amountMinor: 100000,
          registerId: 'R-SYP',
          costCenterId: 'CC-0001',
          memo: 'مرفوض',
          at: Harness.t,
        );
      }),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('القوائم المالية مع الأصول: ميزانية متوازنة بصافي القيمة الدفترية + ذرّية', () {
    final h = Harness()..seedRegisters();
    h.db.run('setup', (db) {
      h.assets.createAsset(
        session: h.manager,
        name: 'ثلاجة عرض',
        category: 'equipment',
        costMinor: 6000000,
        salvageMinor: 0,
        usefulLifeMonths: 12,
        registerId: 'R-SYP',
        startPeriod: DateTime.utc(2026, 12, 1),
        at: Harness.t,
      );
      h.assets.postMonthlyDepreciation(
        session: h.manager,
        assetId: 'FA-000001',
        periodMonth: DateTime.utc(2026, 12, 31),
        at: Harness.t,
      );
    });
    // الميزانية عند نهاية الشهر: متوازنة والأصول تحمل صافي القيمة الدفترية.
    final bs = BalanceSheet.of(
      h.db.journalEntries,
      asOf: DateTime.utc(2026, 12, 31, 23, 59),
    );
    expect(bs.isBalanced, isTrue);
    // صافي الأصل: 6000000 − 500000 = 5500000 ضمن otherAssets
    // (الصناديق في cashMinor والمخزون في inventoryMinor حصراً).
    expect(bs.otherAssetsMinor, 5500000);
    // إهلاك الشهر في المصاريف: يخفض صافي الربح.
    final is12 = IncomeStatement.of(
      h.db.journalEntries,
      from: DateTime.utc(2026, 12, 1),
      to: DateTime.utc(2026, 12, 31, 23, 59),
    );
    // المصاريف تشمل expense-depreciation 500000 وexpense-withdrawal لا شيء هنا.
    expect(is12.netProfitMinor, -500000);
    // الذرّية: فشل سند داخل معاملة يترك صفر أثر على السندات والتدقيق.
    final vouchersLen = h.db.expenseVouchers.length;
    final auditLen = h.db.audit.length;
    expect(
      () => h.db.run('atomic-expense', (db) {
        h.expenses.createCostCenter(
          session: h.manager,
          name: 'مركز مؤقت',
          at: Harness.t,
        );
        h.expenses.createExpenseVoucher(
          session: h.accountant,
          category: 'marketing',
          amountMinor: 999999999,
          registerId: 'R-SYP',
          costCenterId: 'CC-0001',
          memo: 'يفوق الرصيد',
          at: Harness.t,
        );
      }),
      throwsA(isA<InsufficientCashException>()),
    );
    expect(h.db.expenseVouchers.length, vouchersLen);
    expect(h.db.audit.length, auditLen);
    expect(h.db.audit.verify(), isTrue);
    expect(h.db.costCenters.containsKey('CC-0002'), isFalse);
  });
}
