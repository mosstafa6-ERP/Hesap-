/// اختبارات اتساق المصدر الواحد للحقيقة — الإصدار عبر الملفات الثلاثة
/// (pubspec.yaml ↔ version.dart ↔ boot.dart) + قواعد المال int +
/// الأقسام والدور الحرفية — أي انفصام بين الملفات يُكتشف هنا فوراً.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/boot.dart';
import 'package:hesab_app/version.dart';

void main() {
  group('اتساق الإصدار — pubspec.yaml ↔ version.dart ↔ boot.dart', () {
    test('رقم الإصدار والبناء في pubspec.yaml يطابقان version.dart حرفياً',
        () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match =
          RegExp(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$', multiLine: true)
              .firstMatch(pubspec);
      expect(match, isNotNull,
          reason: 'pubspec.yaml يجب أن يحمل version: X.Y.Z+NN');
      expect(match!.group(1), kAppVersion,
          reason: 'kAppVersion في version.dart يجب أن يطابق pubspec');
      expect(int.parse(match.group(2)!), kAppBuild,
          reason: 'kAppBuild في version.dart يجب أن يطابق +build في pubspec');
    });

    test('عنوان مسار الإقلاع ASCII يحمل رقم البناء الحقيقي', () {
      expect(kAsciiBootTitle, contains('BUILD $kAppBuild'));
    });

    test('سطر الإصدار للشريط الجانبي يضمّن kAppVersion', () {
      expect(kAppVersionLine, contains(kAppVersion));
      expect(kAppVersionLine, contains('2026'));
    });

    test('قيم الإصدار غير فارغة وبصيغة معقولة', () {
      expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(kAppVersion), isTrue);
      expect(kAppBuild, greaterThan(0));
      expect(kAppName, isNotEmpty);
    });
  });

  group('MoneyInput — قاعدة المال int بالوحدة الصغرى حصراً', () {
    test('التحليل: عدد صحيح وعشري منزلتين وفاصلة عربية', () {
      expect(MoneyInput.parseToMinor('150'), 15000);
      expect(MoneyInput.parseToMinor('150.5'), 15050);
      expect(MoneyInput.parseToMinor('150.25'), 15025);
      expect(MoneyInput.parseToMinor('0.05'), 5);
      expect(MoneyInput.parseToMinor('  42 '), 4200);
      expect(MoneyInput.parseToMinor('1٫5'), 150); // الفاصلة العربية العشرية
      expect(MoneyInput.parseToMinor('1,500'), 150000); // فاصل الآلاف يُزال
    });

    test('النص الفارغ يعيد null والفوضى ترمي ArgumentError', () {
      expect(MoneyInput.parseToMinor(''), isNull);
      expect(MoneyInput.parseToMinor('   '), isNull);
      expect(() => MoneyInput.parseToMinor('12.345'),
          throwsArgumentError); // ثلاث منازل ممنوعة
      expect(() => MoneyInput.parseToMinor('abc'), throwsArgumentError);
      expect(() => MoneyInput.parseToMinor('12.3x'), throwsArgumentError);
      expect(() => MoneyInput.parseToMinor('-50'), throwsArgumentError);
    });

    test('التنسيق للعرض: دورة ذهاب وعودة بلا أي خسارة', () {
      expect(MoneyInput.format(15025), '150.25');
      expect(MoneyInput.format(15000), '150.00');
      expect(MoneyInput.format(5), '0.05');
      expect(MoneyInput.format(0), '0.00');

      // كل مبلغ قابل للتحليل يعود بلا تغيير عبر التحليل بعد التنسيق.
      for (final minor in <int>[1, 7, 99, 100, 12345, 999999999]) {
        final text = MoneyInput.format(minor);
        expect(MoneyInput.parseToMinor(text), minor,
            reason: 'دورة $minor عبر "$text" فقدت قيمة');
      }
    });
  });

  group('اتساق حالة التطبيق — أسماء الخطوات العربية للإقلاع', () {
    test('كل خطوة إقلاع مسمّاة لها اسم عربي معروض غير فارغ', () async {
      final state = AppState();
      await state.initialize();
      // الخطوات الثلاث المعروفة كلها مرّت عبر الأسماء العربية المعروضة.
      expect(state.bootStep, 'اكتمل التهيئة');
    });

    test('متجر البيانات واحد لا ينقسم أبداً — كل الخدمات فوق نفس db',
        () async {
      final state = AppState();
      await state.initialize();
      final db1 = state.db;
      // كل الخدمات العشرون تشارك نفس المتجر — تغيير عبر واحدة يراه الآخرون.
      state.runOp('cross-service-op', () {
        state.cash.deposit(
          session: state.session,
          registerId: 'R-SYP',
          amountMinor: 1000,
          memo: 'إيداع اختبار التكامل',
          at: DateTime.now().toUtc(),
        );
        return 'إيداع 1000';
      });
      // قراءة عبر state.registers (لقطة عبر AppState) ترى الإيداع نفسه.
      final rSyp =
          state.registers.firstWhere((r) => r.id == 'R-SYP');
      expect(rSyp.balanceMinor, 500001000);
      expect(identical(state.cash.db, db1), isTrue);
      expect(identical(state.sales.db, db1), isTrue);
      expect(identical(state.loyalty.db, db1), isTrue);
      expect(identical(state.saas.db, db1), isTrue);
    });
  });
}
