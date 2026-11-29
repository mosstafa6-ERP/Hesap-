import 'data_class.dart';

/// **حقل بيانات مُصنَّف** — يربط اسماً بفئة حساسية.
///
/// كل حقل في سجل قابِل للتصدير يُوسَم بفئة (مثلاً: `invoice.totalMinor`
/// = sensitive، `customer.name` = sensitive، `customer.pinHash` = restricted).
/// [CloudSyncGuard] يفحص هذه الفئات قبل السماح بالمزامنة.
class DataField {
  const DataField({
    required this.name,
    required this.dataClass,
    this.description = '',
  });

  /// اسم الحقل (مثلاً 'totalMinor'، 'customerName').
  final String name;

  /// فئة حساسية الحقل.
  final DataClass dataClass;

  /// وصف موجز عربي للمراجعة.
  final String description;
}

/// **مخطط سجل قابل للتصدير** — يُعرّف حقوله وفئاتها.
///
/// يُسجَّل مرةً في بدء التشغيل لكل نوع سجل قد يُزامَن (فاتورة، عميل،
/// قيد...). [CloudSyncGuard] يستخدمه لفحص أي سجل قبل المزامنة.
class RecordSchema {
  const RecordSchema({
    required this.typeName,
    required this.fields,
  });

  /// اسم نوع السجل (مثلاً 'Invoice'، 'Customer'، 'JournalEntry').
  final String typeName;

  /// الحقول المُصنَّفة.
  final List<DataField> fields;

  /// يُرجع الفئة الأعلى حساسيةً في السجل (للفحص السريع).
  DataClass get maxClass {
    if (fields.any((f) => f.dataClass == DataClass.restricted)) {
      return DataClass.restricted;
    }
    if (fields.any((f) => f.dataClass == DataClass.sensitive)) {
      return DataClass.sensitive;
    }
    if (fields.any((f) => f.dataClass == DataClass.internal)) {
      return DataClass.internal;
    }
    return DataClass.public;
  }

  /// يُرجع أسماء الحقول في فئة معيّنة.
  List<String> fieldsInClass(DataClass cls) =>
      fields.where((f) => f.dataClass == cls).map((f) => f.name).toList();
}
