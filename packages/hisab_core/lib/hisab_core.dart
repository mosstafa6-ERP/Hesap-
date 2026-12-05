/// طبقة الخدمات المالية لحساب+ — v3.2.0
///
/// كل دالة حساسة هنا تبدأ بـ [RbacGuard.require] وتُسجّل في audit_log
/// داخل نفس الـ Transaction عبر [AuditLog.record]. المال أعداد صحيحة
/// بوحدات صغرى عبر [IntAudit] — ممنوع double نهائياً.
library;

// النماذج
export 'src/models/inventory_movement.dart';
export 'src/models/invoice.dart';
export 'src/models/payment.dart';
export 'src/models/product.dart';
export 'src/models/stocktake.dart';

// سياسة التكلفة (قرار T5: المتوسط المرجح المتحرك)
export 'src/costing/cost_policy.dart';

// قاعدة البيانات
export 'src/db/app_transaction.dart';
export 'src/db/in_memory_db.dart';

// الخدمات
export 'src/services/finance_service.dart';
export 'src/services/inventory_service.dart';
export 'src/services/payments_service.dart';
export 'src/services/purchases_service.dart';
export 'src/services/sales_service.dart';
export 'src/services/service_exceptions.dart';
export 'src/services/settings_service.dart';
