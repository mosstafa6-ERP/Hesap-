/// الأصول الثابتة والمصروفات — بطاقة T16 (تسجيل أصول، إهلاك شهري تلقائي،
/// سندات مصروفات بمراكز تكلفة).
///
/// البند الإلزامي 8: تسجيل أصول ثابتة بقيد متوازن (مدين fixed-assets /
/// دائن الصندوق عند الشراء النقدي)، إهلاك شهري تلقائي بقيد (مدين
/// expense-depreciation / دائن accumulated-depreciation-<id>) — قسط واحد
/// لكل شهر لكل أصل، القسط الشهري = القاعدة القابلة للإهلاك ÷ العمر بالأشهر
/// بتقريب نصف وحدة لأعلى، وآخر قسط = المتبقي كي لا يتجاوز المجمع القاعدة،
/// وسندات مصروفات بمراكز تكلفة (مدين expense-<فئة> / دائن الصندوق) بعدد
/// مركز التكلفة في كل سند وتقرير مجمّع.
/// - المال int بالوحدة الصغرى حصراً عبر [IntAudit] — لا double (القاعدة 1).
/// - المجمع المشتق من القيود حصراً (د10) — سجل الدفعات لمنع التكرار فقط.
/// - الصلاحية: manageAssets (المدير والمحاسب) — الرفض في طبقة الخدمة.
/// - كل عملية ذرّية داخل [InMemoryDb.run] مع سطر تدقيق (القاعدة 8).
library;

import 'package:governance/governance.dart';

import 'cash_register.dart';
import 'in_memory_db.dart';

/// حالة أصل ثابت — غير قابلة للتعديل، تُستبدل بنسخة عند كل تحديث.
class FixedAssetState {
  final String id;
  final String name;
  final String category;

  /// التكلفة الأصلية بالوحدة المصغرة (int حصراً).
  final int costMinor;

  /// القيمة العهدة (الخردة) — أقل من التكلفة حصراً.
  final int salvageMinor;

  /// العمر الإنتاجي بالأشهر — موجب حصراً.
  final int usefulLifeMonths;
  final DateTime startPeriod;
  final String currency;
  final int branchId;
  final int warehouseId;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  const FixedAssetState({
    required this.id,
    required this.name,
    required this.category,
    required this.costMinor,
    required this.salvageMinor,
    required this.usefulLifeMonths,
    required this.startPeriod,
    required this.currency,
    required this.branchId,
    required this.warehouseId,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;

  /// القاعدة القابلة للإهلاك: التكلفة − العهدة.
  int get depreciableBaseMinor => costMinor - salvageMinor;

  /// حساب الإهلاك المجمع — دائن بطبيعته.
  String get accumulatedAccount => 'accumulated-depreciation-$id';

  /// القسط الشهري الثابت: القاعدة ÷ العمر بالأشهر بتقريب نصف وحدة لأعلى (د2).
  int get monthlyDepreciationMinor =>
      IntAudit.roundHalfUpDiv(depreciableBaseMinor, usefulLifeMonths);
}

/// سجل دفعة إهلاك — لمنع تكرار الشهر نفسه لكل أصل.
class DepreciationRecord {
  final String assetId;
  final String period;

  /// القسط المرحَّل في هذا الشهر.
  final int amountMinor;

  /// المجمع بعد هذه الدفعة — مشتق من القيود لحظة الترحيل.
  final int accumulatedAfterMinor;
  final DateTime at;

  const DepreciationRecord({
    required this.assetId,
    required this.period,
    required this.amountMinor,
    required this.accumulatedAfterMinor,
    required this.at,
  });
}

/// مركز تكلفة — حذف منطقي حصراً.
class CostCenterState {
  final String id;
  final String name;
  final DateTime createdAt;
  final SoftDeleteState deletion;

  const CostCenterState({
    required this.id,
    required this.name,
    required this.createdAt,
    this.deletion = const SoftDeleteState(),
  });

  bool get isDeleted => deletion.isDeleted;
}

/// سند مصروف بمرجع مركز تكلفة إلزامي.
class ExpenseVoucher {
  final String id;
  final String category;
  final int amountMinor;
  final String registerId;
  final String currency;
  final String costCenterId;
  final String memo;
  final String actor;
  final DateTime at;

  const ExpenseVoucher({
    required this.id,
    required this.category,
    required this.amountMinor,
    required this.registerId,
    required this.currency,
    required this.costCenterId,
    required this.memo,
    required this.actor,
    required this.at,
  });
}

/// سطر تقرير مصاريف مركز تكلفة.
class CostCenterExpenseRow {
  final String costCenterId;
  final String costCenterName;
  final int totalMinor;
  final int voucherCount;

  const CostCenterExpenseRow({
    required this.costCenterId,
    required this.costCenterName,
    required this.totalMinor,
    required this.voucherCount,
  });
}

/// خدمة الأصول الثابتة — كل دالة تُستدعى داخل [InMemoryDb.run] (ذرّية).
class FixedAssetsService {
  final InMemoryDb db;
  final CashRegisterService cash;

  FixedAssetsService(this.db, this.cash);

  /// تسجيل أصل ثابت ودفع ثمنه نقدياً من الصندوق: قيد متوازن مدين
  /// fixed-assets / دائن الصندوق عبر بوابة المسحوب (الرصيد الكافي).
  FixedAssetState createAsset({
    required UserSession session,
    required String name,
    required String category,
    required int costMinor,
    int salvageMinor = 0,
    required int usefulLifeMonths,
    required String registerId,
    DateTime? startPeriod,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    IntAudit.requirePositive(costMinor, name: 'costMinor');
    IntAudit.requireIntMoney(salvageMinor, name: 'salvageMinor');
    if (salvageMinor >= costMinor) {
      throw ArgumentError('القيمة العهدة يجب أن تكون أقل من التكلفة');
    }
    if (usefulLifeMonths <= 0) {
      throw ArgumentError('العمر الإنتاجي بالأشهر موجب حصراً');
    }
    if (name.trim().isEmpty) {
      throw ArgumentError('اسم الأصل إلزامي');
    }
    final slug = _categorySlug(category);
    final register = db.cashRegisters[registerId];
    if (register == null || register.isDeleted) {
      throw StateError('الصندوق «$registerId» غير موجود أو معطل');
    }
    final assetId = 'FA-${db.nextSequence('fixed-asset').toString().padLeft(6, '0')}';
    final asset = FixedAssetState(
      id: assetId,
      name: name.trim(),
      category: slug,
      costMinor: costMinor,
      salvageMinor: salvageMinor,
      usefulLifeMonths: usefulLifeMonths,
      startPeriod: DateTime.utc(
        (startPeriod ?? at).year,
        (startPeriod ?? at).month,
        1,
      ),
      currency: register.currencyCode,
      branchId: register.branchId,
      warehouseId: register.warehouseId,
      createdAt: at,
    );
    // القيد والخفض الذري عبر المسحوب بحساب الأصل (يفرض الرصيد الكافي).
    cash.withdraw(
      session: session,
      registerId: registerId,
      amountMinor: costMinor,
      memo: 'شراء أصل ثابت $assetId: ${asset.name}',
      at: at,
      account: 'fixed-assets',
    );
    db.fixedAssets[assetId] = asset;
    db.audit.append(
      actor: session.userId,
      action: 'fixed-asset-created',
      docType: 'fixed-asset',
      docRef: assetId,
      payload: {
        'name': asset.name,
        'category': slug,
        'costMinor': costMinor,
        'salvageMinor': salvageMinor,
        'usefulLifeMonths': usefulLifeMonths,
        'registerId': registerId,
        'monthlyDepreciationMinor': asset.monthlyDepreciationMinor,
      },
      at: at,
    );
    return asset;
  }

  /// تعطيل أصل (حذف منطقي — القاعدة 2) — يُرفض قبل اكتمال الإهلاك.
  FixedAssetState deactivateAsset({
    required UserSession session,
    required String assetId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    final asset = _requireActive(assetId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب التعطيل إلزامي');
    }
    final accumulated = _accumulatedOf(assetId);
    if (accumulated < asset.depreciableBaseMinor) {
      throw StateError('لا يُعطَّل أصل قبل اكتمال إهلاكه — المجمع $accumulated '
          'من أصل ${asset.depreciableBaseMinor}');
    }
    final updated = FixedAssetState(
      id: asset.id,
      name: asset.name,
      category: asset.category,
      costMinor: asset.costMinor,
      salvageMinor: asset.salvageMinor,
      usefulLifeMonths: asset.usefulLifeMonths,
      startPeriod: asset.startPeriod,
      currency: asset.currency,
      branchId: asset.branchId,
      warehouseId: asset.warehouseId,
      createdAt: asset.createdAt,
      deletion: SoftDeleteState.deleted(
        deletedAt: at,
        deletedBy: session.userId,
        deletedReason: reason,
      ),
    );
    db.fixedAssets[assetId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'fixed-asset-deactivated',
      docType: 'fixed-asset',
      docRef: assetId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// الأصول النشطة (للواجهات).
  List<FixedAssetState> activeAssets() {
    final list = db.fixedAssets.values.where((a) => !a.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// الإهلاك المجمع للأصل — من القيود حصراً (د10).
  int accumulatedDepreciationOf(String assetId) => _accumulatedOf(assetId);

  /// ترحيل إهلاك شهر لأصل واحد: قسط واحد لكل شهر (التكرار يرفض)، ولا
  /// إهلاك قبل شهر البداية، والقسط = الأقل بين الشهري الثابت والمتبقي،
  /// وبعد اكتمال القاعدة يرفض (أصل مُهلك بالكامل).
  DepreciationRecord postMonthlyDepreciation({
    required UserSession session,
    required String assetId,
    required DateTime periodMonth,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    final asset = _requireActive(assetId);
    final period = _periodKeyOf(periodMonth);
    final key = '$assetId:$period';
    if (db.depreciationRuns.containsKey(key)) {
      throw StateError('إهلاك $period للأصل $assetId مُرحَّل مسبقاً '
          '(${db.depreciationRuns[key]!.amountMinor}) — لا تكرار');
    }
    final startKey = _periodKeyOf(asset.startPeriod);
    if (period.compareTo(startKey) < 0) {
      throw StateError('لا يُهلك الأصل $assetId قبل شهر بدايته $startKey');
    }
    final accumulated = _accumulatedOf(assetId);
    final remaining = asset.depreciableBaseMinor - accumulated;
    if (remaining <= 0) {
      throw StateError('الأصل $assetId مُهلك بالكامل — لا إهلاك إضافي');
    }
    final amount =
        asset.monthlyDepreciationMinor < remaining
            ? asset.monthlyDepreciationMinor
            : remaining;
    db.journalEntries.add(JournalEntry.balanced(
      id: 'JE-${db.nextSequence('journal')}',
      at: at,
      docType: 'depreciation',
      docId: '$assetId:$period',
      lines: [
        JournalLine(
          account: 'expense-depreciation',
          debitMinor: amount,
          branchId: asset.branchId,
          warehouseId: asset.warehouseId,
          memo: 'إهلاك شهري $period للأصل $assetId',
        ),
        JournalLine(
          account: asset.accumulatedAccount,
          creditMinor: amount,
          branchId: asset.branchId,
          warehouseId: asset.warehouseId,
          memo: 'مجمع إهلاك $assetId حتى $period',
        ),
      ],
    ));
    final record = DepreciationRecord(
      assetId: assetId,
      period: period,
      amountMinor: amount,
      accumulatedAfterMinor: accumulated + amount,
      at: at,
    );
    db.depreciationRuns[key] = record;
    db.audit.append(
      actor: session.userId,
      action: 'depreciation-posted',
      docType: 'depreciation',
      docRef: key,
      payload: {
        'assetId': assetId,
        'period': period,
        'amountMinor': amount,
        'accumulatedAfterMinor': record.accumulatedAfterMinor,
      },
      at: at,
    );
    return record;
  }

  int _accumulatedOf(String assetId) {
    final tb = TrialBalance.of(db.journalEntries);
    final net = tb.balanceOf('accumulated-depreciation-$assetId');
    return net <= 0 ? -net : net;
  }

  FixedAssetState _requireActive(String assetId) {
    final asset = db.fixedAssets[assetId];
    if (asset == null) {
      throw StateError('الأصل غير موجود ($assetId) — سجّله أولاً');
    }
    if (asset.isDeleted) {
      throw DeletedEntityException(
          'fixed-asset', assetId, asset.deletion.deletedReason ?? '');
    }
    return asset;
  }
}

/// خدمة سندات المصروفات ومراكز التكلفة — ذرّية عبر [InMemoryDb.run].
class ExpenseService {
  final InMemoryDb db;
  final CashRegisterService cash;

  ExpenseService(this.db, this.cash);

  /// إنشاء مركز تكلفة بترقيم CC-XXXX — بصلاحية manageAssets.
  CostCenterState createCostCenter({
    required UserSession session,
    required String name,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    if (name.trim().isEmpty) {
      throw ArgumentError('اسم مركز التكلفة إلزامي');
    }
    final id = 'CC-${db.nextSequence('cost-center').toString().padLeft(4, '0')}';
    final center = CostCenterState(
      id: id,
      name: name.trim(),
      createdAt: at,
    );
    db.costCenters[id] = center;
    db.audit.append(
      actor: session.userId,
      action: 'cost-center-created',
      docType: 'cost-center',
      docRef: id,
      payload: {'name': center.name},
      at: at,
    );
    return center;
  }

  /// تعطيل مركز تكلفة (حذف منطقي — القاعدة 2).
  CostCenterState deactivateCostCenter({
    required UserSession session,
    required String costCenterId,
    required String reason,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    final center = _requireActiveCenter(costCenterId);
    if (reason.trim().isEmpty) {
      throw ArgumentError('سبب التعطيل إلزامي');
    }
    final updated = CostCenterState(
      id: center.id,
      name: center.name,
      createdAt: center.createdAt,
      deletion: SoftDeleteState.deleted(
        deletedAt: at,
        deletedBy: session.userId,
        deletedReason: reason,
      ),
    );
    db.costCenters[costCenterId] = updated;
    db.audit.append(
      actor: session.userId,
      action: 'cost-center-deactivated',
      docType: 'cost-center',
      docRef: costCenterId,
      payload: {'reason': reason},
      at: at,
    );
    return updated;
  }

  /// مراكز التكلفة النشطة (للواجهات).
  List<CostCenterState> activeCostCenters() {
    final list = db.costCenters.values.where((c) => !c.isDeleted).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return List.unmodifiable(list);
  }

  /// سند مصروف نقدي بمرجع مركز تكلفة إلزامي: قيد متوازن مدين
  /// expense-<فئة> / دائن الصندوق عبر بوابة المسحوب.
  ExpenseVoucher createExpenseVoucher({
    required UserSession session,
    required String category,
    required int amountMinor,
    required String registerId,
    required String costCenterId,
    required String memo,
    required DateTime at,
  }) {
    Rbac.check(session, Permission.manageAssets);
    IntAudit.requirePositive(amountMinor, name: 'amountMinor');
    final slug = _categorySlug(category);
    if (memo.trim().isEmpty) {
      throw ArgumentError('بيان السند إلزامي');
    }
    final center = _requireActiveCenter(costCenterId);
    final register = db.cashRegisters[registerId];
    if (register == null || register.isDeleted) {
      throw StateError('الصندوق «$registerId» غير موجود أو معطل');
    }
    // القيد والخفض الذري عبر المسحوب بحساب المصروف (يفرض الرصيد الكافي).
    cash.withdraw(
      session: session,
      registerId: registerId,
      amountMinor: amountMinor,
      memo: 'سند مصروف $slug (${center.name}): $memo',
      at: at,
      account: 'expense-$slug',
    );
    final voucher = ExpenseVoucher(
      id: 'EX-${db.nextSequence('expense').toString().padLeft(6, '0')}',
      category: slug,
      amountMinor: amountMinor,
      registerId: registerId,
      currency: register.currencyCode,
      costCenterId: costCenterId,
      memo: memo.trim(),
      actor: session.userId,
      at: at,
    );
    db.expenseVouchers.add(voucher);
    db.audit.append(
      actor: session.userId,
      action: 'expense-voucher-created',
      docType: 'expense-voucher',
      docRef: voucher.id,
      payload: {
        'category': slug,
        'amountMinor': amountMinor,
        'registerId': registerId,
        'costCenterId': costCenterId,
        'memo': voucher.memo,
      },
      at: at,
    );
    return voucher;
  }

  /// تقرير المصاريف مجمّعاً بمراكز التكلفة — مشتق من السندات (إلحاقي).
  List<CostCenterExpenseRow> expensesByCostCenter() {
    final totals = <String, int>{};
    final counts = <String, int>{};
    for (final v in db.expenseVouchers) {
      totals[v.costCenterId] = (totals[v.costCenterId] ?? 0) + v.amountMinor;
      counts[v.costCenterId] = (counts[v.costCenterId] ?? 0) + 1;
    }
    final rows = <CostCenterExpenseRow>[];
    for (final id in totals.keys.toList()..sort()) {
      final center = db.costCenters[id];
      rows.add(CostCenterExpenseRow(
        costCenterId: id,
        costCenterName: center?.name ?? id,
        totalMinor: totals[id] ?? 0,
        voucherCount: counts[id] ?? 0,
      ));
    }
    return List.unmodifiable(rows);
  }

  CostCenterState _requireActiveCenter(String costCenterId) {
    final center = db.costCenters[costCenterId];
    if (center == null) {
      throw StateError('مركز التكلفة غير موجود ($costCenterId) — أنشئه أولاً');
    }
    if (center.isDeleted) {
      throw DeletedEntityException(
          'cost-center', costCenterId, center.deletion.deletedReason ?? '');
    }
    return center;
  }
}

/// تطبيع فئة المصروف إلى مسح حساب نظيف: أحرف صغيرة وأرقام وشرطات حصراً.
String _categorySlug(String raw) {
  final slug = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
  if (slug.isEmpty || !RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(slug)) {
    throw ArgumentError('فئة المصروف يجب أن تكون معرّفاً لاتينياً '
        '(أحرف صغيرة وأرقام وشرطات) — («$raw» مرفوض)');
  }
  return slug;
}

String _periodKeyOf(DateTime month) =>
    '${month.year}-${month.month.toString().padLeft(2, '0')}';
