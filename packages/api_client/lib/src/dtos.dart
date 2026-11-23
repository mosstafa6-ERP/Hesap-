/// DTOs موحدة — عقد الجسر v1 يبقى بأسماء الحلّة (`*Halala`) حرفياً،
/// بينما واجهة Dart داخل التطبيق تستخدم `*MinorUnit` (v3). أي تغيير هنا
/// يعني تغيير الخادم — ممنوع في v3 (AGENT.md).
library;

/// ظرف الاستجابة الموحد من بوابة GAS: {ok, data, error}.
class Envelope<T> {
  const Envelope({required this.ok, this.data, this.error});

  final bool ok;
  final T? data;
  final String? error;

  factory Envelope.fromJson(
    Map<String, dynamic> j,
    T Function(dynamic raw) decode,
  ) {
    final okFlag = j['ok'] == true;
    return Envelope<T>(
      ok: okFlag,
      data: okFlag ? decode(j['data']) : null,
      error: okFlag ? null : (j['error']?.toString() ?? 'خطأ غير معروف'),
    );
  }
}

/// عميل — مرآة جدول Customers.
class PartnerDto {
  const PartnerDto({
    required this.id,
    required this.name,
    this.phone = '',
    this.balanceHalala = 0,
    this.updatedAtMs = 0,
  });

  final String id;
  final String name;
  final String phone;
  final int balanceHalala;
  final int updatedAtMs;

  factory PartnerDto.fromJson(Map<String, dynamic> j) => PartnerDto(
        id: j['id']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        phone: j['phone']?.toString() ?? '',
        balanceHalala: (j['balanceHalala'] as num?)?.toInt() ?? 0,
        updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'phone': phone,
        'balanceHalala': balanceHalala,
        'updatedAtMs': updatedAtMs,
      };
}

/// صنف — مرآة Products.
class ItemDto {
  const ItemDto({
    required this.id,
    required this.name,
    this.sku = '',
    this.priceHalala = 0,
    this.costHalala = 0,
    this.vatRatePct = 15,
    this.stockMilli = 0,
    this.updatedAtMs = 0,
  });

  final String id;
  final String name;
  final String sku;
  final int priceHalala;
  final int costHalala;
  final int vatRatePct;
  final int stockMilli;
  final int updatedAtMs;

  factory ItemDto.fromJson(Map<String, dynamic> j) => ItemDto(
        id: j['id']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        sku: j['sku']?.toString() ?? '',
        priceHalala: (j['priceHalala'] as num?)?.toInt() ?? 0,
        costHalala: (j['costHalala'] as num?)?.toInt() ?? 0,
        vatRatePct: (j['vatRatePct'] as num?)?.toInt() ?? 15,
        stockMilli: (j['stockMilli'] as num?)?.toInt() ?? 0,
        updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sku': sku,
        'priceHalala': priceHalala,
        'costHalala': costHalala,
        'vatRatePct': vatRatePct,
        'stockMilli': stockMilli,
        'updatedAtMs': updatedAtMs,
      };
}

/// فاتورة — sales | purchase | credit.
class InvoiceDto {
  const InvoiceDto({
    required this.id,
    required this.number,
    this.kind = 'sales',
    this.dateIso = '',
    this.partnerId = '',
    this.partnerName = '',
    this.subtotalHalala = 0,
    this.vatHalala = 0,
    this.totalHalala = 0,
    this.paidHalala = 0,
    this.status = 'unpaid',
    this.currencyCode = 'SAR',
    this.updatedAtMs = 0,
  });

  final String id;
  final String number;
  final String kind;
  final String dateIso;
  final String partnerId;
  final String partnerName;
  final int subtotalHalala;
  final int vatHalala;
  final int totalHalala;
  final int paidHalala;
  final String status;
  final String currencyCode;
  final int updatedAtMs;

  factory InvoiceDto.fromJson(Map<String, dynamic> j) => InvoiceDto(
        id: j['id']?.toString() ?? '',
        number: j['number']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'sales',
        dateIso: j['dateIso']?.toString() ?? '',
        partnerId: j['partnerId']?.toString() ?? '',
        partnerName: j['partnerName']?.toString() ?? '',
        subtotalHalala: (j['subtotalHalala'] as num?)?.toInt() ?? 0,
        vatHalala: (j['vatHalala'] as num?)?.toInt() ?? 0,
        totalHalala: (j['totalHalala'] as num?)?.toInt() ?? 0,
        paidHalala: (j['paidHalala'] as num?)?.toInt() ?? 0,
        status: j['status']?.toString() ?? 'unpaid',
        currencyCode: j['currencyCode']?.toString() ?? 'SAR',
        updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'kind': kind,
        'dateIso': dateIso,
        'partnerId': partnerId,
        'partnerName': partnerName,
        'subtotalHalala': subtotalHalala,
        'vatHalala': vatHalala,
        'totalHalala': totalHalala,
        'paidHalala': paidHalala,
        'status': status,
        'currencyCode': currencyCode,
        'updatedAtMs': updatedAtMs,
      };
}

/// دفعة — تحصيل من عميل أو سداد لمورد.
class PaymentDto {
  const PaymentDto({
    required this.id,
    this.invoiceId = '',
    this.partnerId = '',
    this.direction = 'in',
    this.amountHalala = 0,
    this.method = 'cash',
    this.dateIso = '',
    this.currencyCode = 'SAR',
    this.updatedAtMs = 0,
  });

  final String id;
  final String invoiceId;
  final String partnerId;
  final String direction;
  final int amountHalala;
  final String method;
  final String dateIso;
  final String currencyCode;
  final int updatedAtMs;

  factory PaymentDto.fromJson(Map<String, dynamic> j) => PaymentDto(
        id: j['id']?.toString() ?? '',
        invoiceId: j['invoiceId']?.toString() ?? '',
        partnerId: j['partnerId']?.toString() ?? '',
        direction: j['direction']?.toString() ?? 'in',
        amountHalala: (j['amountHalala'] as num?)?.toInt() ?? 0,
        method: j['method']?.toString() ?? 'cash',
        dateIso: j['dateIso']?.toString() ?? '',
        currencyCode: j['currencyCode']?.toString() ?? 'SAR',
        updatedAtMs: (j['updatedAtMs'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'invoiceId': invoiceId,
        'partnerId': partnerId,
        'direction': direction,
        'amountHalala': amountHalala,
        'method': method,
        'dateIso': dateIso,
        'currencyCode': currencyCode,
        'updatedAtMs': updatedAtMs,
      };
}
