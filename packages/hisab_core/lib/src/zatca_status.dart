/// حالة ZATCA — عرض فقط (البند 11): بلا شبكة وبلا مفاتيح وبلا اتصال.
///
/// الفوترة الإلكترونية غير مفعّلة في هذه المرحلة — الخدمة تعرض حالة
/// توثيقية فقط: عدّادات الفواتير والإشعارات الدائنة ورسالة الحالة، مع
/// غياب أي مسار اتصال خارجي عمداً (قرار نشر مؤجل موثق).
library;

import 'in_memory_db.dart';

/// مرحلة الفوترة الإلكترونية — عرض توثيقي حصراً.
enum ZatcaPhase { notEnabled, sandbox }

extension ZatcaPhaseLabel on ZatcaPhase {
  String get ar => switch (this) {
        ZatcaPhase.notEnabled => 'غير مفعّلة',
        ZatcaPhase.sandbox => 'تركيبية (بيئة اختبار)',
      };
}

/// حالة ZATCA الظاهرة على الشاشة — قيم مشتقة من الجداول حصراً.
class ZatcaStatus {
  final ZatcaPhase phase;
  final int salesInvoicesCount;
  final int creditNotesCount;
  final String message;

  const ZatcaStatus({
    required this.phase,
    required this.salesInvoicesCount,
    required this.creditNotesCount,
    required this.message,
  });
}

/// خدمة حالة ZATCA — قراءة حصراً، بلا أي كتابة أو اتصال.
class ZatcaStatusService {
  final InMemoryDb db;

  ZatcaStatusService(this.db);

  ZatcaStatus status() => ZatcaStatus(
        phase: ZatcaPhase.notEnabled,
        salesInvoicesCount: db.salesInvoices.length,
        creditNotesCount: db.saleReturns.length,
        message: 'الفوترة الإلكترونية غير مفعّلة — هذه الشاشة عرض حالة فقط '
            'بلا أي اتصال خارجي، وقرار النشر مؤجل موثقاً لبطاقة لاحقة',
      );
}
