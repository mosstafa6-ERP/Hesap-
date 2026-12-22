/// النسخ الاحتياطي والاستعادة — بطاقة T19 (نسخة JSON كاملة بتحقق سلسلة
/// الهاش قبل أي استبدال).
///
/// البند الإلزامي 11: نسخ احتياطي حقيقي لكل جداول القاعدة الذرّية بصيغة
/// JSON نصية، واستعادة تتحقق أولاً من سلامة سلسلة هاش سجل التدقيق داخل
/// النسخة — أي عبث يرفض قبل لمس أي جدول — ثم تستبدل الجداول كاملة داخل
/// معاملة ذرّية واحدة (فشل الترميز يترك كل شيء كما هو).
/// - الصلاحية: manageUsers (المدير حصراً — نمط voidInvoice) للتصدير
///   والاستعادة معاً — الرفض في طبقة الخدمة (البند 9).
/// - الاستعادة تعيد بناء سجل التدقيق بإلحاق الصفوف الأصلية بنفس المحتوى
///   والطوابع — فتتجدد سلسلة الهاش مطابقة حرفياً (الهاش دالة في المحتوى).
/// - ترميز نصي بحت: التواريخ ISO-8601 والمال int بالوحدة المصغرة (القاعدة 1).
library;

import 'dart:convert';

import 'package:governance/governance.dart';

import 'batches.dart';
import 'cash_register.dart';
import 'customer.dart';
import 'direct_purchase.dart';
import 'fixed_assets.dart';
import 'hr.dart';
import 'in_memory_db.dart';
import 'inventory_movement.dart';
import 'product_advanced.dart';
import 'product_catalog.dart';
import 'purchases.dart';
import 'sale_return.dart';
import 'sales_cash.dart';
import 'warehouse_transfer.dart';

/// خدمة النسخ الاحتياطي والاستعادة — تصدير واستيراد JSON كاملين.
class BackupService {
  final InMemoryDb db;

  BackupService(this.db);

  /// تصدير نسخة JSON كاملة — المدير حصراً. القراءة فقط على الحالة.
  String exportBackup({required UserSession session}) {
    Rbac.check(session, Permission.manageUsers);
    final snap = _snapshotOf(db);
    return jsonEncode(snap);
  }

  /// استعادة نسخة JSON: التحقق من سلسلة الهاش أولاً ثم الاستبدال الذرّي.
  /// أي عبث في أي صف تدقيق أو ترميز تالف يرفض قبل لمس أي جدول.
  String restoreBackup({
    required UserSession session,
    required String json,
  }) {
    Rbac.check(session, Permission.manageUsers);
    final dynamic decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException catch (e) {
      throw StateError('نسخة JSON تالفة: ${e.message} — الاستعادة مرفوضة');
    }
    if (decoded is! Map<String, dynamic>) {
      throw StateError('النسخة ليست كائن JSON صالحاً — الاستعادة مرفوضة');
    }
    if (decoded['version'] != 1) {
      throw StateError('إصدار النسخة ${decoded['version']} غير مدعوم — '
          'المطلوب إصدار 1');
    }
    final auditRows = _decodeAudit(decoded['audit'] as List);
    // بوابة السلامة الحاكمة: سلسلة الهاش كاملة قبل أي كتابة.
    if (!AuditHashChain.verifyRows(auditRows)) {
      throw StateError('سلسلة هاش التدقيق في النسخة مكسورة — عبث موثق، '
          'الاستعادة مرفوضة حصراً');
    }
    db.run('backup-restore', (db) {
      _restoreTables(db, decoded as Map<String, dynamic>, auditRows);
      db.audit.append(
        actor: session.userId,
        action: 'backup-restored',
        docType: 'backup',
        docRef: 'restore-${decoded['exportedAt']}',
        payload: {
          'auditRows': auditRows.length,
          'journalEntries': (decoded['journalEntries'] as List).length,
        },
      );
    });
    return 'تمت الاستعادة: ${auditRows.length} صف تدقيق و'
        '${(decoded['journalEntries'] as List).length} قيد';
  }

  // ── الترميز ──

  Map<String, dynamic> _snapshotOf(InMemoryDb db) => {
        'version': 1,
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'items': db.items.entries
            .map((e) => [
                  e.key, e.value.name, e.value.qty, e.value.costMinor,
                  e.value.currency, _del(e.value.deletion),
                ])
            .toList(),
        'movements': db.movements
            .map((m) => [
                  m.id, m.itemId, m.itemName, m.type.index, m.qty,
                  m.unitCostMinor, m.currency, m.branchId, m.warehouseId,
                  m.docType, m.docRef, m.at.toIso8601String(),
                ])
            .toList(),
        'products': db.products.entries
            .map((e) => [
                  e.key, e.value.name, e.value.fixedSalePriceMinor,
                  e.value.variableCostMinor, e.value.currency,
                  e.value.branchId, e.value.warehouseId, e.value.categoryId,
                  e.value.soldByWeight, e.value.createdAt.toIso8601String(),
                  _del(e.value.deletion),
                ])
            .toList(),
        'journalEntries': db.journalEntries
            .map((e) => [
                  e.id, e.at.toIso8601String(), e.docType, e.docId,
                  e.posShiftId,
                  e.lines
                      .map((l) => [
                            l.account, l.debitMinor, l.creditMinor,
                            l.branchId, l.warehouseId, l.memo,
                          ])
                      .toList(),
                ])
            .toList(),
        'customers': db.customers.entries
            .map((e) => [
                  e.key, e.value.name, e.value.currency,
                  e.value.creditLimitMinor, e.value.phone,
                  e.value.createdAt.toIso8601String(), _del(e.value.deletion),
                ])
            .toList(),
        'saleReturns': db.saleReturns
            .map((r) => [
                  r.id, r.invoiceId, r.at.toIso8601String(), r.branchId,
                  r.warehouseId, r.currency, r.reason, r.actor,
                  r.lines
                      .map((l) => [l.lineIndex, l.qty, l.revenueMinor, l.costMinor])
                      .toList(),
                ])
            .toList(),
        'cashRegisters': db.cashRegisters.entries
            .map((e) => [
                  e.key, e.value.name, e.value.currencyCode,
                  e.value.balanceMinor, e.value.branchId,
                  e.value.warehouseId, e.value.createdAt.toIso8601String(),
                  _del(e.value.deletion),
                ])
            .toList(),
        'salesInvoices': db.salesInvoices.entries
            .map((e) => [
                  e.key, e.value.customerId,
                  e.value.lines
                      .map((l) => [l.itemId, l.qty, l.unitPriceMinor, l.costSnapshotMinor])
                      .toList(),
                  e.value.currencyCode, e.value.exchangeRateMicro,
                  e.value.branchId, e.value.warehouseId, e.value.registerId,
                  e.value.paidMinor, e.value.status.index,
                  e.value.createdBy, e.value.createdAt.toIso8601String(),
                ])
            .toList(),
        'payments': db.payments
            .map((p) => [
                  p.id, p.direction.index, p.registerId, p.amountMinor,
                  p.currencyCode, p.invoiceRef, p.exchangeRateMicro,
                  p.memo, p.actor, p.at.toIso8601String(),
                ])
            .toList(),
        'purchaseOrders': db.purchaseOrders.entries
            .map((e) => [
                  e.key, e.value.supplierId,
                  e.value.lines
                      .map((l) => [l.itemId, l.qty, l.unitCostMinor])
                      .toList(),
                  e.value.currencyCode, e.value.status.index,
                  e.value.branchId, e.value.warehouseId, e.value.createdBy,
                  e.value.createdAt.toIso8601String(), e.value.approvedBy,
                  e.value.approvedAt?.toIso8601String(), _del(e.value.deletion),
                ])
            .toList(),
        'goodsReceipts': db.goodsReceipts.entries
            .map((e) => [
                  e.key, e.value.poId,
                  e.value.lines
                      .map((l) => [l.itemId, l.qty, l.unitCostMinor])
                      .toList(),
                  e.value.currencyCode, e.value.branchId,
                  e.value.warehouseId, e.value.receivedBy,
                  e.value.receivedAt.toIso8601String(),
                ])
            .toList(),
        'supplierInvoices': db.supplierInvoices.entries
            .map((e) => [
                  e.key, e.value.poId, e.value.grnId, e.value.supplierId,
                  e.value.totalMinor, e.value.currencyCode, e.value.paidMinor,
                  e.value.status.index, e.value.createdAt.toIso8601String(),
                  e.value.createdBy,
                ])
            .toList(),
        'directPurchaseInvoices': db.directPurchaseInvoices.entries
            .map((e) => [
                  e.key, e.value.supplierId,
                  e.value.lines
                      .map((l) => [l.itemId, l.qty, l.unitCostMinor])
                      .toList(),
                  e.value.currencyCode, e.value.paymentMode.index,
                  e.value.cashRegisterId, e.value.paidInRegisterMinor,
                  e.value.cashRateToRegisterMicro, e.value.settledRegisterId,
                  e.value.settledInRegisterMinor,
                  e.value.settleRateToRegisterMicro,
                  e.value.branchId, e.value.warehouseId, e.value.createdBy,
                  e.value.createdAt.toIso8601String(), _del(e.value.deletion),
                ])
            .toList(),
        'warehouseTransfers': db.warehouseTransfers
            .map((t) => [
                  t.id, t.itemId, t.qty, t.unitCostMinor, t.currency,
                  t.branchId, t.fromWarehouseId, t.toWarehouseId, t.barcode,
                  t.transferredBy, t.at.toIso8601String(),
                ])
            .toList(),
        'itemBarcodes': db.itemBarcodes,
        'batches': db.batches.entries
            .map((e) => [
                  e.key, e.value.itemId, e.value.qty, e.value.unitCostMinor,
                  e.value.currency, e.value.branchId, e.value.warehouseId,
                  e.value.expiryDate?.toIso8601String(),
                  e.value.receivedAt.toIso8601String(), e.value.sourceType,
                  e.value.docRef,
                ])
            .toList(),
        'categories': db.categories.entries
            .map((e) => [
                  e.key, e.value.name, e.value.marginBps,
                  e.value.createdAt.toIso8601String(), _del(e.value.deletion),
                ])
            .toList(),
        'employees': db.employees.entries
            .map((e) => [
                  e.key, e.value.name, e.value.position,
                  e.value.baseSalaryMinor, e.value.currency, e.value.branchId,
                  e.value.warehouseId, e.value.createdAt.toIso8601String(),
                  _del(e.value.deletion),
                  e.value.phone, e.value.idNumber, e.value.department,
                  e.value.hireDate?.toIso8601String(), e.value.contractType,
                  e.value.housingAllowanceMinor,
                  e.value.transportAllowanceMinor,
                  e.value.phoneAllowanceMinor,
                  e.value.fixedDeductionsMinor, e.value.annualLeaveDays,
                ])
            .toList(),
        'attendance': db.attendance
            .map((r) => [
                  r.id, r.employeeId, r.day.toIso8601String(),
                  r.checkInMinutes, r.checkOutMinutes,
                  r.recordedAt.toIso8601String(),
                ])
            .toList(),
        'absences': db.absences
            .map((a) => [
                  a.id, a.employeeId, a.day.toIso8601String(), a.reason,
                  a.at.toIso8601String(),
                ])
            .toList(),
        'leaves': db.leaves
            .map((l) => [
                  l.id, l.employeeId, l.days, l.unpaid,
                  l.from.toIso8601String(), l.approvedBy,
                  l.at.toIso8601String(),
                  l.type.name, l.toDate?.toIso8601String(), l.note,
                  l.cancelled,
                ])
            .toList(),
        'advances': db.advances
            .map((a) => [
                  a.id, a.employeeId, a.registerId, a.amountMinor, a.memo,
                  a.actor, a.at.toIso8601String(), a.installments,
                  a.settledMinor,
                ])
            .toList(),
        'payrollRuns': db.payrollRuns.map((k, r) => MapEntry(k, [
              r.id, r.employeeId, r.period, r.grossMinor,
              r.unpaidLeaveDeductionMinor, r.netMinor,
              r.advanceDeductionMinor, r.cashPaidMinor, r.registerId,
              r.paidAt.toIso8601String(), r.allowancesMinor,
              r.fixedDeductionsMinor,
            ])),
        'payrollBatches': db.payrollBatches
            .map((b) => [
                  b.id, b.period, b.registerId, b.employeeCount,
                  b.totalNetMinor, b.totalAdvanceMinor, b.totalCashMinor,
                  b.actor, b.at.toIso8601String(),
                  b.lines.map((r) => r.id).toList(),
                ])
            .toList(),
        'fixedAssets': db.fixedAssets.entries
            .map((e) => [
                  e.key, e.value.name, e.value.category, e.value.costMinor,
                  e.value.salvageMinor, e.value.usefulLifeMonths,
                  e.value.startPeriod.toIso8601String(), e.value.currency,
                  e.value.branchId, e.value.warehouseId,
                  e.value.createdAt.toIso8601String(), _del(e.value.deletion),
                ])
            .toList(),
        'depreciationRuns': db.depreciationRuns.map((k, r) => MapEntry(k, [
              r.assetId, r.period, r.amountMinor, r.accumulatedAfterMinor,
              r.at.toIso8601String(),
            ])),
        'costCenters': db.costCenters.entries
            .map((e) => [
                  e.key, e.value.name, e.value.createdAt.toIso8601String(),
                  _del(e.value.deletion),
                ])
            .toList(),
        'expenseVouchers': db.expenseVouchers
            .map((v) => [
                  v.id, v.category, v.amountMinor, v.registerId, v.currency,
                  v.costCenterId, v.memo, v.actor, v.at.toIso8601String(),
                ])
            .toList(),
        'fxRates': db.fxRates,
        'sequences': db.sequences,
        'audit': db.audit.rows
            .map((r) => [
                  r.at.toIso8601String(), r.actor, r.action, r.docType,
                  r.docRef, r.payload, r.rowHash,
                ])
            .toList(),
      };

  dynamic _del(SoftDeleteState d) => d.isDeleted
      ? [
          d.deletedAt!.toIso8601String(),
          d.deletedBy,
          d.deletedReason,
        ]
      : null;

  SoftDeleteState _delFrom(dynamic v) => v == null
      ? const SoftDeleteState()
      : SoftDeleteState.deleted(
          deletedAt: DateTime.parse(v[0] as String),
          deletedBy: v[1] as String,
          deletedReason: v[2] as String,
        );

  List<AuditRow> _decodeAudit(List<dynamic> raw) {
    // rowHash المخزّن في النسخة هو مرجع التحقق — أي عبث في أي حقل يجعل إعادة
    // الحساب تختلف عن المخزّن فترمي verifyRows قبل أي كتابة.
    final rows = <AuditRow>[];
    var prev = AuditHashChain.genesisHash;
    var seq = 1;
    for (final r in raw) {
      final at = DateTime.parse(r[0] as String);
      final payload = (r[5] as Map).cast<String, Object?>();
      rows.add(AuditRow(
        seq: seq,
        at: at,
        actor: r[1] as String,
        action: r[2] as String,
        docType: r[3] as String,
        docRef: r[4] as String,
        payload: payload,
        prevHash: prev,
        rowHash: r[6] as String,
      ));
      prev = r[6] as String;
      seq++;
    }
    return rows;
  }

  // ── فك الترميز والاستبدال الذرّي ──

  void _restoreTables(
    InMemoryDb db,
    Map<String, dynamic> s,
    List<AuditRow> auditRows,
  ) {
    DateTime d(dynamic v) => DateTime.parse(v as String);
    int i(dynamic v) => v as int;
    String st(dynamic v) => v as String;
    // حقول الموارد البشرية الجديدة — النسخ القديمة تُستعاد بقيمها الافتراضية.
    String _optStr(List row, int idx, {String fallback = ''}) =>
        row.length > idx && row[idx] != null ? row[idx] as String : fallback;
    int _optInt(List row, int idx, {int fallback = 0}) =>
        row.length > idx && row[idx] != null ? row[idx] as int : fallback;
    DateTime? _optDate(List row, int idx) =>
        row.length > idx && row[idx] != null ? DateTime.parse(row[idx] as String) : null;
    LeaveType _optLeaveType(List row, int idx) {
      if (row.length <= idx || row[idx] == null) return LeaveType.annual;
      final name = row[idx] as String;
      for (final t in LeaveType.values) {
        if (t.name == name) return t;
      }
      return LeaveType.annual;
    }

    // التدقيق أولاً — إلحاق الصفوف الأصلية يعيد إنتاج السلسلة حرفياً.
    db.audit.truncateTo(0);
    for (final r in auditRows) {
      db.audit.append(
        actor: r.actor,
        action: r.action,
        docType: r.docType,
        docRef: r.docRef,
        payload: r.payload,
        at: r.at,
      );
    }

    db.items
      ..clear()
      ..addEntries((s['items'] as List).map((r) => MapEntry(
          st(r[0]),
          ItemState(
              id: st(r[0]),
              name: st(r[1]),
              qty: i(r[2]),
              costMinor: i(r[3]),
              currency: st(r[4]),
              deletion: _delFrom(r[5])))));
    db.movements
      ..clear()
      ..addAll((s['movements'] as List).map((r) => InventoryMovement(
          id: st(r[0]),
          itemId: st(r[1]),
          itemName: st(r[2]),
          type: InventoryMovementType.values[i(r[3])],
          qty: i(r[4]),
          unitCostMinor: i(r[5]),
          currency: st(r[6]),
          branchId: i(r[7]),
          warehouseId: i(r[8]),
          docType: st(r[9]),
          docRef: st(r[10]),
          at: d(r[11]))));
    db.products
      ..clear()
      ..addEntries((s['products'] as List).map((r) => MapEntry(
          st(r[0]),
          ProductState(
              id: st(r[0]),
              name: st(r[1]),
              fixedSalePriceMinor: i(r[2]),
              variableCostMinor: i(r[3]),
              currency: st(r[4]),
              branchId: i(r[5]),
              warehouseId: i(r[6]),
              categoryId: r[7] as String?,
              soldByWeight: r[8] as bool,
              createdAt: d(r[9]),
              deletion: _delFrom(r[10])))));
    db.journalEntries
      ..clear()
      ..addAll((s['journalEntries'] as List).map((r) => JournalEntry.balanced(
            id: st(r[0]),
            at: d(r[1]),
            docType: st(r[2]),
            docId: st(r[3]),
            posShiftId: r[4] as String?,
            lines: (r[5] as List)
                .map((l) => JournalLine(
                      account: st(l[0]),
                      debitMinor: i(l[1]),
                      creditMinor: i(l[2]),
                      branchId: i(l[3]),
                      warehouseId: i(l[4]),
                      memo: st(l[5]),
                    ))
                .toList(),
          )));
    db.customers
      ..clear()
      ..addEntries((s['customers'] as List).map((r) => MapEntry(
          st(r[0]),
          Customer(
              id: st(r[0]),
              name: st(r[1]),
              currency: st(r[2]),
              creditLimitMinor: i(r[3]),
              phone: r[4] as String?,
              createdAt: d(r[5]),
              deletion: _delFrom(r[6])))));
    db.saleReturns
      ..clear()
      ..addAll((s['saleReturns'] as List).map((r) => SaleReturn(
          id: st(r[0]),
          invoiceId: st(r[1]),
          at: d(r[2]),
          branchId: i(r[3]),
          warehouseId: i(r[4]),
          currency: st(r[5]),
          reason: st(r[6]),
          actor: st(r[7]),
          lines: (r[8] as List)
              .map((l) => SaleReturnLine(
                  lineIndex: i(l[0]),
                  qty: i(l[1]),
                  revenueMinor: i(l[2]),
                  costMinor: i(l[3])))
              .toList())));
    db.cashRegisters
      ..clear()
      ..addEntries((s['cashRegisters'] as List).map((r) => MapEntry(
          st(r[0]),
          CashRegisterState(
              id: st(r[0]),
              name: st(r[1]),
              currencyCode: st(r[2]),
              balanceMinor: i(r[3]),
              branchId: i(r[4]),
              warehouseId: i(r[5]),
              createdAt: d(r[6]),
              deletion: _delFrom(r[7])))));
    db.salesInvoices
      ..clear()
      ..addEntries((s['salesInvoices'] as List).map((r) => MapEntry(
          st(r[0]),
          SalesInvoiceState(
              id: st(r[0]),
              customerId: r[1] as String?,
              lines: (r[2] as List)
                  .map((l) => SaleLine(
                      itemId: st(l[0]),
                      qty: i(l[1]),
                      unitPriceMinor: i(l[2]),
                      costSnapshotMinor: i(l[3])))
                  .toList(),
              currencyCode: st(r[3]),
              exchangeRateMicro: i(r[4]),
              branchId: i(r[5]),
              warehouseId: i(r[6]),
              registerId: r[7] as String?,
              paidMinor: i(r[8]),
              status: SalesInvoiceStatus.values[i(r[9])],
              createdBy: st(r[10]),
              createdAt: d(r[11])))));
    db.payments
      ..clear()
      ..addAll((s['payments'] as List).map((r) => PaymentState(
          id: st(r[0]),
          direction: PaymentDirection.values[i(r[1])],
          registerId: st(r[2]),
          amountMinor: i(r[3]),
          currencyCode: st(r[4]),
          invoiceRef: r[5] as String?,
          exchangeRateMicro: r[6] as int?,
          memo: st(r[7]),
          actor: st(r[8]),
          at: d(r[9]))));
    db.purchaseOrders
      ..clear()
      ..addEntries((s['purchaseOrders'] as List).map((r) => MapEntry(
          st(r[0]),
          PurchaseOrderState(
              id: st(r[0]),
              supplierId: st(r[1]),
              lines: (r[2] as List)
                  .map((l) => PurchaseLine(
                      itemId: st(l[0]),
                      qty: i(l[1]),
                      unitCostMinor: i(l[2])))
                  .toList(),
              currencyCode: st(r[3]),
              status: PurchaseOrderStatus.values[i(r[4])],
              branchId: i(r[5]),
              warehouseId: i(r[6]),
              createdBy: st(r[7]),
              createdAt: d(r[8]),
              approvedBy: r[9] as String?,
              approvedAt: r[10] == null ? null : d(r[10]),
              deletion: _delFrom(r[11])))));
    db.goodsReceipts
      ..clear()
      ..addEntries((s['goodsReceipts'] as List).map((r) => MapEntry(
          st(r[0]),
          GoodsReceiptState(
              id: st(r[0]),
              poId: st(r[1]),
              lines: (r[2] as List)
                  .map((l) => PurchaseLine(
                      itemId: st(l[0]),
                      qty: i(l[1]),
                      unitCostMinor: i(l[2])))
                  .toList(),
              currencyCode: st(r[3]),
              branchId: i(r[4]),
              warehouseId: i(r[5]),
              receivedBy: st(r[6]),
              receivedAt: d(r[7])))));
    db.supplierInvoices
      ..clear()
      ..addEntries((s['supplierInvoices'] as List).map((r) => MapEntry(
          st(r[0]),
          SupplierInvoiceState(
              id: st(r[0]),
              poId: st(r[1]),
              grnId: st(r[2]),
              supplierId: st(r[3]),
              totalMinor: i(r[4]),
              currencyCode: st(r[5]),
              paidMinor: i(r[6]),
              status: SupplierInvoiceStatus.values[i(r[7])],
              createdAt: d(r[8]),
              createdBy: st(r[9])))));
    db.directPurchaseInvoices
      ..clear()
      ..addEntries(((s['directPurchaseInvoices'] as List?) ?? const [])
          .map((r) => MapEntry(
          st(r[0]),
          DirectPurchaseInvoiceState(
              id: st(r[0]),
              supplierId: st(r[1]),
              lines: (r[2] as List)
                  .map((l) => PurchaseLine(
                      itemId: st(l[0]),
                      qty: i(l[1]),
                      unitCostMinor: i(l[2])))
                  .toList(),
              currencyCode: st(r[3]),
              paymentMode: DirectPurchasePaymentMode.values[i(r[4])],
              cashRegisterId: r[5] as String?,
              paidInRegisterMinor: i(r[6]),
              cashRateToRegisterMicro: i(r[7]),
              settledRegisterId: r[8] as String?,
              settledInRegisterMinor: i(r[9]),
              settleRateToRegisterMicro: i(r[10]),
              branchId: i(r[11]),
              warehouseId: i(r[12]),
              createdBy: st(r[13]),
              createdAt: d(r[14]),
              deletion: _delFrom(r[15])))));
    db.warehouseTransfers
      ..clear()
      ..addAll((s['warehouseTransfers'] as List).map((r) =>
          WarehouseTransferState(
              id: st(r[0]),
              itemId: st(r[1]),
              qty: i(r[2]),
              unitCostMinor: i(r[3]),
              currency: st(r[4]),
              branchId: i(r[5]),
              fromWarehouseId: i(r[6]),
              toWarehouseId: i(r[7]),
              barcode: r[8] as String?,
              transferredBy: st(r[9]),
              at: d(r[10]))));
    db.itemBarcodes
      ..clear()
      ..addAll((s['itemBarcodes'] as Map).cast<String, String>());
    db.batches
      ..clear()
      ..addEntries((s['batches'] as List).map((r) => MapEntry(
          st(r[0]),
          BatchState(
              id: st(r[0]),
              itemId: st(r[1]),
              qty: i(r[2]),
              unitCostMinor: i(r[3]),
              currency: st(r[4]),
              branchId: i(r[5]),
              warehouseId: i(r[6]),
              expiryDate: r[7] == null ? null : d(r[7]),
              receivedAt: d(r[8]),
              sourceType: st(r[9]),
              docRef: st(r[10])))));
    db.categories
      ..clear()
      ..addEntries((s['categories'] as List).map((r) => MapEntry(
          st(r[0]),
          ProductCategory(
              id: st(r[0]),
              name: st(r[1]),
              marginBps: i(r[2]),
              createdAt: d(r[3]),
              deletion: _delFrom(r[4])))));
    db.employees
      ..clear()
      ..addEntries((s['employees'] as List).map((r) => MapEntry(
          st(r[0]),
          EmployeeState(
              id: st(r[0]),
              name: st(r[1]),
              position: st(r[2]),
              baseSalaryMinor: i(r[3]),
              currency: st(r[4]),
              branchId: i(r[5]),
              warehouseId: i(r[6]),
              createdAt: d(r[7]),
              deletion: _delFrom(r[8]),
              phone: _optStr(r, 9),
              idNumber: _optStr(r, 10),
              department: _optStr(r, 11),
              hireDate: _optDate(r, 12),
              contractType: _optStr(r, 13, fallback: 'fullTime'),
              housingAllowanceMinor: _optInt(r, 14),
              transportAllowanceMinor: _optInt(r, 15),
              phoneAllowanceMinor: _optInt(r, 16),
              fixedDeductionsMinor: _optInt(r, 17),
              annualLeaveDays: _optInt(r, 18, fallback: 21)))));
    db.attendance
      ..clear()
      ..addAll((s['attendance'] as List).map((r) => AttendanceRecord(
          id: st(r[0]),
          employeeId: st(r[1]),
          day: d(r[2]),
          checkInMinutes: i(r[3]),
          checkOutMinutes: r[4] == null ? null : i(r[4]),
          recordedAt: d(r[5]))));
    db.absences
      ..clear()
      ..addAll((s['absences'] as List? ?? const []).map((r) => AbsenceRecord(
          id: st(r[0]),
          employeeId: st(r[1]),
          day: d(r[2]),
          reason: st(r[3]),
          at: d(r[4]))));
    db.leaves
      ..clear()
      ..addAll((s['leaves'] as List).map((r) => LeaveState(
          id: st(r[0]),
          employeeId: st(r[1]),
          days: i(r[2]),
          unpaid: r[3] as bool,
          from: d(r[4]),
          approvedBy: st(r[5]),
          at: d(r[6]),
          type: _optLeaveType(r, 7),
          toDate: _optDate(r, 8),
          note: _optStr(r, 9),
          cancelled: r.length > 10 && r[10] == true)));
    db.advances
      ..clear()
      ..addAll((s['advances'] as List).map((r) => AdvanceState(
          id: st(r[0]),
          employeeId: st(r[1]),
          registerId: st(r[2]),
          amountMinor: i(r[3]),
          memo: st(r[4]),
          actor: st(r[5]),
          at: d(r[6]),
          installments: _optInt(r, 7, fallback: 1),
          settledMinor: _optInt(r, 8))));
    db.payrollRuns
      ..clear()
      ..addEntries((s['payrollRuns'] as Map<String, dynamic>).entries.map((e) => MapEntry(
          e.key,
          PayrollResult(
              id: st(e.value[0]),
              employeeId: st(e.value[1]),
              period: st(e.value[2]),
              grossMinor: i(e.value[3]),
              unpaidLeaveDeductionMinor: i(e.value[4]),
              netMinor: i(e.value[5]),
              advanceDeductionMinor: i(e.value[6]),
              cashPaidMinor: i(e.value[7]),
              registerId: e.value[8] as String?,
              paidAt: _optDate(e.value, 9) ?? DateTime.utc(2026, 1, 1),
              allowancesMinor: _optInt(e.value, 10),
              fixedDeductionsMinor: _optInt(e.value, 11)))));
    db.payrollBatches
      ..clear()
      ..addAll(((s['payrollBatches'] as List?) ?? const []).map((r) {
        final runIds = (r[9] as List).cast<String>().toSet();
        final lines = db.payrollRuns.values
            .where((pr) => runIds.contains(pr.id))
            .toList()
          ..sort((a, b) => a.id.compareTo(b.id));
        return PayrollBatchState(
            id: st(r[0]),
            period: st(r[1]),
            registerId: st(r[2]),
            employeeCount: i(r[3]),
            totalNetMinor: i(r[4]),
            totalAdvanceMinor: i(r[5]),
            totalCashMinor: i(r[6]),
            lines: lines,
            actor: st(r[7]),
            at: d(r[8]));
      }));
    db.fixedAssets
      ..clear()
      ..addEntries((s['fixedAssets'] as List).map((r) => MapEntry(
          st(r[0]),
          FixedAssetState(
              id: st(r[0]),
              name: st(r[1]),
              category: st(r[2]),
              costMinor: i(r[3]),
              salvageMinor: i(r[4]),
              usefulLifeMonths: i(r[5]),
              startPeriod: d(r[6]),
              currency: st(r[7]),
              branchId: i(r[8]),
              warehouseId: i(r[9]),
              createdAt: d(r[10]),
              deletion: _delFrom(r[11])))));
    db.depreciationRuns
      ..clear()
      ..addEntries((s['depreciationRuns'] as Map<String, dynamic>).entries.map((e) => MapEntry(
          e.key,
          DepreciationRecord(
              assetId: st(e.value[0]),
              period: st(e.value[1]),
              amountMinor: i(e.value[2]),
              accumulatedAfterMinor: i(e.value[3]),
              at: d(e.value[4])))));
    db.costCenters
      ..clear()
      ..addEntries((s['costCenters'] as List).map((r) => MapEntry(
          st(r[0]),
          CostCenterState(
              id: st(r[0]),
              name: st(r[1]),
              createdAt: d(r[2]),
              deletion: _delFrom(r[3])))));
    db.expenseVouchers
      ..clear()
      ..addAll((s['expenseVouchers'] as List).map((r) => ExpenseVoucher(
          id: st(r[0]),
          category: st(r[1]),
          amountMinor: i(r[2]),
          registerId: st(r[3]),
          currency: st(r[4]),
          costCenterId: st(r[5]),
          memo: st(r[6]),
          actor: st(r[7]),
          at: d(r[8]))));
    db.fxRates
      ..clear()
      ..addAll((s['fxRates'] as Map).cast<String, int>());
    db.sequences
      ..clear()
      ..addAll((s['sequences'] as Map).cast<String, int>());
  }
}
