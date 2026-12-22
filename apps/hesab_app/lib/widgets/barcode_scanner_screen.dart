/// شاشة مسح الباركود بالكاميرا — صفحة كاملة بخلفية سوداء ومنطقة مسح
/// مربعة وزر إغلاق واضح (6.8.0+73 — موافقة مالك 2026-12-22 لmobile_scanner).
///
/// العقد الصريح:
/// 1. تُفتح حصراً بعد منح إذن الكاميرا عبر خدمة الأذونات الموحدة —
///    الشاشة نفسها لا تطلب أي إذن ولا تعرف شيئاً عن الأذونات.
/// 2. أول باركود يُلتقط يغلق الكاميرا فوراً ويعود للشاشة السابقة
///    عبر [Navigator.pop] بالنص الخام — الإضافة للسلة تجري في نقطة
///    البيع عبر مسار الإدخال اليدوي نفسه بلا أي منطق مكرر.
/// 3. فشل تشغيل الكاميرا (جهاز بلا كاميرا/خطأ منصة) لا يجمّد الواجهة
///    ولا يرمي استثناءً معروضاً — لوحة عربية تشرح البديل اليدوي.
/// 4. زر الإغلاق دائماً حي ومتاح — لا حالة تعلق.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// شاشة المسح الكاملة — أعِد نص الباركود الملتقط للشاشة السابقة.
class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  /// وحدة التحكم ببدء يدوي — البدء الفعلي بعد بناء الشاشة داخل
  /// [_startCamera] المغلفة بلا أي استثناء هارب.
  late final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    autoStart: false,
  );

  /// أُغلق المسح (التقاط/إغلاق يدوي) — حارس ضد الالتقاط المزدوج.
  bool _closing = false;

  /// رسالة فشل التشغيل العربية — لوحة بديلة فوق سطح الماسح.
  String? _failure;

  @override
  void initState() {
    super.initState();
    unawaited(_startCamera());
  }

  /// بدء الكاميرا — أي فشل يتحول رسالة عربية بدل أي تجميد أو استثناء.
  /// الحزمة تلتقط [MobileScannerException] داخلياً وتضعها في حالة
  /// المتحكم دون إعادة رميها — لذا يُفحص `value.error` بعد البدء،
  /// وأي استثناء آخر (منصة غائبة مثلاً) يُلتقط هنا أيضاً.
  Future<void> _startCamera() async {
    try {
      await _controller.start();
      if (mounted && _controller.value.error != null) {
        setState(() {
          _failure = 'تعذر تشغيل الكاميرا على هذا الجهاز — أغلق النافذة '
              'واستخدم الإدخال اليدوي في نقطة البيع';
        });
      }
    } on Object {
      if (mounted) {
        setState(() {
          _failure = 'تعذر تشغيل الكاميرا على هذا الجهاز — أغلق النافذة '
              'واستخدم الإدخال اليدوي في نقطة البيع';
        });
      }
    }
  }

  /// أول باركود غير فارغ يُغلق المسح فوراً ويعود نصه للمتصل.
  void _onDetect(BarcodeCapture capture) {
    if (_closing) return;
    final String? code = capture.barcodes
        .map((b) => b.rawValue?.trim())
        .firstWhere((c) => c != null && c.isNotEmpty, orElse: () => null);
    if (code == null) return;
    _closing = true;
    unawaited(_stopCamera());
    Navigator.of(context).pop(code);
  }

  /// إيقاف الكاميرا قبل الإغلاق — بلا أي استثناء هارب وقت التفكيك.
  Future<void> _stopCamera() async {
    try {
      await _controller.stop();
    } on Object {
      // الإغلاق يكمل بكل الأحوال — الكاميرا تُحرَّر في dispose.
    }
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // سطح الكاميرا — يملأ الشاشة؛ والفشل يعرض لوحة عربية فوقه
            // بلا أي استثناء معروض للمستخدم.
            Positioned.fill(
              child: MobileScanner(
                controller: _controller,
                onDetect: _onDetect,
                errorBuilder: (ctx, error, child) => const SizedBox.expand(),
              ),
            ),
            // منطقة المسح المربعة — إطار أبيض وسط الشاشة.
            Center(
              child: Container(
                key: const ValueKey('scanner-square'),
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white70, width: 3),
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            // لوحة الفشل العربية — فوق الإطار والكاميرا معاً.
            if (_failure != null)
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.no_photography_outlined,
                          color: Colors.white70, size: 40),
                      const SizedBox(height: 12),
                      Text(
                        _failure!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 14, height: 1.6),
                      ),
                    ],
                  ),
                ),
              ),
            // زر الإغلاق — أعلى الشاشة دائماً حي.
            Align(
              alignment: AlignmentDirectional.topStart,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filledTonal(
                  key: const ValueKey('scanner-close'),
                  tooltip: 'إغلاق الكاميرا',
                  icon: const Icon(Icons.close),
                  onPressed: _closing
                      ? null
                      : () {
                          _closing = true;
                          unawaited(_stopCamera());
                          Navigator.of(context).pop();
                        },
                ),
              ),
            ),
            // السطر الإرشادي أسفل الشاشة.
            Align(
              alignment: AlignmentDirectional.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 24, left: 24, right: 24),
                child: Text(
                  'وجّه الكاميرا نحو باركود الصنف — يُضاف إلى السلة تلقائياً',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withAlpha(217),
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
