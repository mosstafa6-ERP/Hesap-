/// واجهة معاملة قاعدة البيانات (Transaction) — تجريد يفصل طبقة الحوكمة
/// عن sqflite/SQLCipher الموجود في التطبيق.
///
/// ميثاق الحوكمة يُلزم بأن يُكتب سجل التدقيق **داخل نفس الـ Transaction**
/// الذي عدّل البيانات، ليضمن: إن فشلت العملية → لا يُسجَّل تدقيق وهمي،
/// وإن نجحت → لا يمكن فصل التدقيق عن التغيير. التطبيق يوفّر تنفيذاً
/// ملموساً لهذه الواجهة فوق `sqflite` (انظر hp_db_encrypt.dart).
abstract class Transaction {
  /// ينفّذ عبارة SQL معاملاتية واحدة ضمن هذه المعاملة.
  ///
  /// [sql]: عبارة SQL مع `?` كعناصر نائبة. [args]: القيم مرتبة.
  /// يُرجع عدد الصفوف المتأثرة (أو معرّف الصف المُدرج إن أمكن).
  Future<int> execute(String sql, [List<Object?> args]);

  /// ينفّذ استعلام قراءة ضمن المعاملة ويُرجع الصفوف.
  Future<List<Map<String, Object?>>> query(String sql, [List<Object?> args]);

  /// يفحص أن المعاملة لا تزال مفتوحة ولم تُلتزم/تُلغَ.
  bool get isOpen;
}

/// مزوّد معاملات — يفتح معاملة جديدة ويسلّمها للدالة، ثم يلتزم بها
/// عند نجاحها (أو يُلغيها عند الإلقاء). التطبيق يوفّر التنفيذ.
abstract class TransactionProvider {
  Future<T> transaction<T>(Future<T> Function(Transaction txn) action);
}
