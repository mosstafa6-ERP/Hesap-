/// ملصق الباركود القابل للطباعة — Code 39 حقيقي (ISO/IEC 16388).
///
/// «طباعة باركود» كانت تُظهر نص الباركود فقط؛ صارت ترسم أشرطة Code 39
/// قابلة للمسح فعلاً بقارئ أي هاتف أو قارئ مخصص:
/// - جدول الترميز موثق حرفياً من تنفيذ Inkscape المُستخدم إنتاجياً،
///   وتم التحقق من كل الأحرف الـ 43 بقواعد المواصفة: كل حرف 9 عناصر
///   (5 أشرطة و4 فراغات) بالتناوب بدءاً وختاماً بشريط، وثلاثة عناصر
///   عريضة: 2 شريط عريض + 1 فراغ عريض للحروف والأرقام و«-» و«.» و« »،
///   وبلا أشرطة عريضة + 3 فراغات عريضة لعلامات «$ / + %»، ورمز
///   البداية/النهاية «*» بقيمة 10 ومجموعة +30 — مع مسافة ضيقة واحدة
///   بين الأحرف (شرط قاطع للقراءة).
/// - الرسم بالوحدة النسبية: الضيق x والعريض 3x تقريباً (نسبة 1:3
///   مسموحة 1:2 إلى 1:3 في المواصفة) والفراغ بين الأحرف ضيق واحد.
/// - الملصق يجمع: الأشرطة + النص المقروء + اسم الصنف، ومنه تُطبع أو
///   تُلصق في نظام الطباعة مباشرة.
library;

import 'package:flutter/material.dart';

/// جدول Code 39: الحرف ← نمط 9 عناصر (1=عريض، 0=ضيق) بالتناوب
/// شريط/فراغ بدءاً بالشريط. تحقق كامل للـ 43 حرفاً بالمواصفة.
const Map<String, String> kCode39Patterns = {
  '0': '000110100',
  '1': '100100001',
  '2': '001100001',
  '3': '101100000',
  '4': '000110001',
  '5': '100110000',
  '6': '001110000',
  '7': '000100101',
  '8': '100100100',
  '9': '001100100',
  'A': '100001001',
  'B': '001001001',
  'C': '101001000',
  'D': '000011001',
  'E': '100011000',
  'F': '001011000',
  'G': '000001101',
  'H': '100001100',
  'I': '001001100',
  'J': '000011100',
  'K': '100000011',
  'L': '001000011',
  'M': '101000010',
  'N': '000010011',
  'O': '100010010',
  'P': '001010010',
  'Q': '000000111',
  'R': '100000110',
  'S': '001000110',
  'T': '000010110',
  'U': '110000001',
  'V': '011000001',
  'W': '111000000',
  'X': '010010001',
  'Y': '110010000',
  'Z': '011010000',
  '-': '010000101',
  '.': '110000100',
  ' ': '011000100',
  '\$': '010101000',
  '/': '010100010',
  '+': '010001010',
  '%': '000101010',
  '*': '010010100',
};

/// ترميز نص كامل إلى قائمة عروض العناصر بالوحدة النسبية.
///
/// يعيد null للنص الفارغ أو المحتوي على حرف خارج الأبجدية الـ 43.
/// البنية: «*» + الأحرف الكبيرة + «*»، وبين كل حرفين فراغ ضيق واحد.
List<int>? code39Encode(String text) {
  final t = text.trim().toUpperCase();
  if (t.isEmpty) return null;
  final widths = <int>[];
  final chars = '*$t*';
  for (var i = 0; i < chars.length; i++) {
    final pat = kCode39Patterns[chars[i]];
    if (pat == null) return null;
    // 9 عناصر بالتناوب: شريط فراغ شريط… — 1=عريض(3x) و0=ضيق(1x).
    for (var e = 0; e < pat.length; e++) {
      widths.add(pat[e] == '1' ? 3 : 1);
      if (e < pat.length - 1 || i == chars.length - 1) continue;
      // الفاصل بين الأحرف: فراغ ضيق واحد بعد آخر عنصر من كل حرف.
      widths.add(1);
    }
  }
  return widths;
}

/// رسّام الأشرطة — يرسم عناصر متناوبة (شريط أسود/فراغ أبيض) بعروض
/// الوحدة النسبية موزعة على العرض الكامل.
class Code39Painter extends CustomPainter {
  /// النص المرمَّز (يُضاف إليه «*» بداية ونهاية تلقائياً).
  final String code;

  const Code39Painter({required this.code});

  @override
  void paint(Canvas canvas, Size size) {
    final widths = code39Encode(code);
    if (widths == null || widths.isEmpty) return;
    final totalUnits = widths.fold(0, (a, w) => a + w);
    final unit = size.width / totalUnits;
    final black = Paint()..color = const Color(0xFF000000);
    var x = 0.0;
    var isBar = true;
    for (final w in widths) {
      final pw = w * unit;
      if (isBar) {
        canvas.drawRect(Rect.fromLTWH(x, 0, pw, size.height), black);
      }
      x += pw;
      isBar = !isBar;
    }
  }

  @override
  bool shouldRepaint(Code39Painter oldDelegate) => oldDelegate.code != code;
}

/// ملصق الطباعة الكامل: الأشرطة + النص المقروء + عنوان الصنف.
///
/// مفتاح الاختبار «barcode-label» ثابت لكل ملصق؛ والعناصر الداخلية
/// بأمتيازات واضحة للباحثين.
class BarcodeLabel extends StatelessWidget {
  final String code;

  /// اسم الصنف يظهر فوق الأشرطة (اختياري للسياق).
  final String? caption;

  const BarcodeLabel({super.key, required this.code, this.caption});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('barcode-label'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFF0F172A)),
        borderRadius: BorderRadius.circular(8),
        color: Colors.white,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (caption != null)
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Color(0xFF334155)),
            ),
          const SizedBox(height: 6),
          SizedBox(
            key: const ValueKey('barcode-bars'),
            height: 56,
            child: CustomPaint(painter: Code39Painter(code: code)),
          ),
          const SizedBox(height: 6),
          Text(
            '*$code*',
            key: const ValueKey('barcode-text'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 2,
              color: Color(0xFF0F172A),
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }
}
