/// بوابة الأذونات والكاميرا والإشعارات (6.8.0+73).
///
/// تُثبت العقد السبعة للحزمة الجديدة بلا أي منصة حقيقية ولا جهاز:
/// 1. **بوابة Manifest:** CAMERA وPOST_NOTIFICATIONS وREAD_MEDIA_IMAGES
///    وREAD_EXTERNAL_STORAGE (بحد 32) وuses-feature الكاميرا الاختيارية
///    كلها معلنة فعلاً في AndroidManifest.
/// 2. **الحزمتان المعتمدتان:** mobile_scanner وpermission_handler في
///    pubspecين وtrusted_packages بتعليق «موافقة مالك 2026-12-22».
/// 3. **خدمة الأذونات الموحدة:** الممنوح لا يُلمس، والمرفوض يعرض
///    SnackBar عربية مع «إعادة المحاولة»، والرفض الدائم يفتح الإعدادات
///    — فوق واجهة وهمية كاملة.
/// 4. **نقطة البيع — الكاميرا:** الرفض يعرض الرسالة العربية ويعيد
///    التركيز لحقل الباركود بلا فتح ماسح؛ والمنح يفتح صفحة الماسح
///    الكاملة والباركود الملتقط يدخل السلة عبر مسار الإدخال اليدوي
///    نفسه؛ والرفض الدائم يعرض نافذة «فتح الإعدادات».
/// 5. **الإعدادات — الإشعارات:** زر «تشغيل» يستدعي ensure(notifications).
/// 6. **الحوكمة — الملفات:** التصدير يمر بإذن files ويبقى بديل JSON
///    اليدوي يعمل حتى عند الرفض.
/// 7. **حوار الإشعارات الأول:** يظهر مرة واحدة لطيفاً، و«لاحقاً» يسجل
///    الرفض بلا طلب، ويظهر في نقطة الإقلاع الحقيقية حصراً.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:governance/governance.dart';
import 'package:hesab_app/app_state.dart';
import 'package:hesab_app/core/permissions/notifications_prompt.dart';
import 'package:hesab_app/core/permissions/permission_service.dart';
import 'package:hesab_app/main.dart';
import 'package:hesab_app/screens/governance_screen.dart';
import 'package:hesab_app/screens/pos_screen.dart';
import 'package:hesab_app/screens/settings_screen.dart';
import 'package:hesab_app/widgets/barcode_scanner_screen.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'fixtures/test_harness.dart';

/// جذر المستودع من سياقي التشغيل كليهما (نمط بوابة التسليم نفسه).
final Directory repoRoot = () {
  final cwd = Directory.current;
  final pubspec = File('${cwd.path}/pubspec.yaml');
  if (pubspec.existsSync()) {
    final firstLine = pubspec.readAsStringSync().split('\n').first.trim();
    final name = firstLine.replaceFirst(RegExp(r'^name:\s*'), '');
    if (name == 'hesab') return cwd;
    if (name == 'hesab_app') return cwd.parent.parent;
  }
  return cwd.parent;
}();

/// وكيل أذونات وهمي — يسجل كل نداءات المنصة بلا أي منصة حقيقية.
class _FakeGateway implements PermissionGateway {
  /// الحالة الابتدائية للقراءة وحالة الطلب المرحلة (denied→granted
  /// مثلاً لمحاكاة منح المستخدم عند أول طلب) — الافتراضي نفس الابتدائية.
  _FakeGateway(this.initialStatus, {AppPermissionStatus? requestStatus})
      : requestStatus = requestStatus ?? initialStatus;
  final AppPermissionStatus initialStatus;
  final AppPermissionStatus requestStatus;
  final List<AppPermission> requested = <AppPermission>[];
  int settingsOpens = 0;

  @override
  Future<AppPermissionStatus> statusOf(AppPermission permission) async =>
      initialStatus;

  @override
  Future<AppPermissionStatus> request(AppPermission permission) async {
    requested.add(permission);
    return requestStatus;
  }

  @override
  Future<bool> openAppSettings() async {
    settingsOpens++;
    return true;
  }
}

/// منصة الماسح الوهمية — start تنجح فوراً ودفق الباركودات قابل للبث
/// اليدوي؛ كل التواقيع مطابقة لواجهة المنصة نفسها.
class _FakeScannerPlatform extends MobileScannerPlatform {
  final StreamController<BarcodeCapture?> _barcodes =
      StreamController<BarcodeCapture?>.broadcast();
  final StreamController<TorchState> _torch =
      StreamController<TorchState>.broadcast();
  final StreamController<double> _zoom = StreamController<double>.broadcast();
  int starts = 0;

  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    starts++;
    return MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: const Size(1080, 1920),
      numberOfCameras: 1,
    );
  }

  @override
  Stream<BarcodeCapture?> get barcodesStream => _barcodes.stream;

  @override
  Stream<TorchState> get torchStateStream => _torch.stream;

  @override
  Stream<double> get zoomScaleStateStream => _zoom.stream;

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<BarcodeCapture?> analyzeImage(String path,
      {List<BarcodeFormat> formats = const <BarcodeFormat>[]}) async {
    return null;
  }

  @override
  Future<void> resetZoomScale() async {}

  @override
  Future<void> setZoomScale(double zoomScale) async {}

  @override
  Future<void> setFocusPoint(Offset position) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> toggleTorch() async {}

  @override
  Future<Set<CameraLensType>> getSupportedLenses(
      {CameraFacing? facing}) async {
    return <CameraLensType>{CameraLensType.any};
  }

  @override
  Future<CameraLensType?> getBestCloseRangeScanningLens(
      {CameraFacing facing = CameraFacing.back}) async {
    return CameraLensType.any;
  }

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {}

  /// بث باركود ملتقط — يمثل رصيدة الكاميرا الحقيقية.
  void emitBarcode(String rawValue) {
    _barcodes.add(BarcodeCapture(
      barcodes: <Barcode>[Barcode(rawValue: rawValue)],
      size: const Size(1080, 1920),
    ));
  }
}

void main() {
  final h = TestHarness();

  /// ضخ شاشة على الهاتف المرجعي 360×800 (نمط الطبقة 1 نفسه).
  Future<void> pumpScreen(
      WidgetTester tester, Widget Function(AppState) build) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await h.setUpForWidgets(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AnimatedBuilder(
          animation: h.state,
          builder: (_, __) => build(h.state),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('بوابة Manifest — الأذونات الصريحة المعلنة في المصدر', () {
    final String manifest = File(
            '${repoRoot.path}/apps/hesab_app/android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();

    test('إذن الكاميرا CAMERA معلن', () {
      expect(manifest, contains('android.permission.CAMERA'));
    });

    test('إذن الإشعارات POST_NOTIFICATIONS معلن (أندرويد 13+)', () {
      expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
    });

    test('إذن قراءة الصور READ_MEDIA_IMAGES معلن', () {
      expect(manifest, contains('android.permission.READ_MEDIA_IMAGES'));
    });

    test('READ_EXTERNAL_STORAGE معلن ومقيد بأندرويد 12 فما دون', () {
      expect(manifest, contains('android.permission.READ_EXTERNAL_STORAGE'));
      expect(
        RegExp(
                r'READ_EXTERNAL_STORAGE[\s\S]{0,300}?android:maxSdkVersion="32"')
            .hasMatch(manifest),
        isTrue,
        reason: 'الأندرويد الأقدم من 13 فقط — الحد 32 إلزامي',
      );
    });

    test('uses-feature الكاميرا خاصية اختيارية required=false', () {
      expect(manifest, contains('android.hardware.camera.any'));
      expect(manifest, contains('android:required="false"'));
    });
  });

  group('بوابة الاعتماد — الحزمتان الوحيدتان الجديدتان', () {
    test('mobile_scanner وpermission_handler بالقائمة الموثوقة', () {
      expect(TrustedPackages.isAllowed('mobile_scanner'), isTrue);
      expect(TrustedPackages.isAllowed('permission_handler'), isTrue);
    });

    test('تعليق موافقة المالك موجود في مصدر القائمة حرفياً', () {
      final src = File(
              '${repoRoot.path}/packages/governance/lib/src/trusted_packages.dart')
          .readAsStringSync();
      expect(src, contains('موافقة مالك 2026-12-22'));
    });

    test('الحزمتان معلنتان في pubspecين بالنسخ المثبتة حصراً', () {
      final appPubspec =
          File('${repoRoot.path}/apps/hesab_app/pubspec.yaml')
              .readAsStringSync();
      final rootPubspec = File('${repoRoot.path}/pubspec.yaml')
          .readAsStringSync();
      for (final pubspec in [appPubspec, rootPubspec]) {
        expect(pubspec, contains('mobile_scanner: 7.5.1'));
        expect(pubspec, contains('permission_handler: 13.0.2'));
      }
    });
  });

  group('خدمة الأذونات الموحدة — فوق واجهة وهمية كاملة', () {
    testWidgets('الممنوح سابقاً يعود granted بلا أي طلب للمنصة',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fake = _FakeGateway(AppPermissionStatus.granted);
      final service = AppPermissionService(gateway: fake);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final status = await service.ensure(AppPermission.camera);
      expect(status, AppPermissionStatus.granted);
      expect(fake.requested, isEmpty,
          reason: 'الإذن الممنوح لا يُلمس — قراءة فقط بلا طلب');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الرفض المؤقت: طلب نقدي واحد ثم SnackBar عربية مع زر '
        '«إعادة المحاولة» يعيد الطلب نقدياً', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fake = _FakeGateway(AppPermissionStatus.denied);
      final service = AppPermissionService(gateway: fake);
      BuildContext? captured;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              captured = ctx;
              return const SizedBox();
            },
          ),
        ),
      ));
      final status = await service.ensure(
        AppPermission.notifications,
        context: captured!,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(status, AppPermissionStatus.denied);
      expect(fake.requested, <AppPermission>[AppPermission.notifications],
          reason: 'طلب نقدي واحد على الإذن المطلوب فقط — لا جماعي');
      expect(
          find.text(defaultDeniedMessage(AppPermission.notifications)),
          findsOneWidget,
          reason: 'الرسالة العربية الواضحة ظهرت');
      // اكتمال رسوم ظهور الـ SnackBar (~250ms) قبل النقر على الزر —
      // النقر أثناء حاجز الرسوم لا يصيب الهدف.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.requested.length, 2,
          reason: 'الزر يعيد الطلب نقدياً — لا مسار صامت');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الرفض الدائم: رسالة عربية وفتح إعدادات النظام تلقائياً',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fake = _FakeGateway(AppPermissionStatus.permanentlyDenied);
      final service = AppPermissionService(gateway: fake);
      BuildContext? captured;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) {
              captured = ctx;
              return const SizedBox();
            },
          ),
        ),
      ));
      final status = await service.ensure(
        AppPermission.files,
        context: captured!,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(status, AppPermissionStatus.permanentlyDenied);
      expect(fake.settingsOpens, 1,
          reason: 'الرفض الدائم يفتح إعدادات النظام تلقائياً');
      expect(
          find.text(defaultPermanentlyDeniedMessage(AppPermission.files)),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الرفض الدائم مع openSettingsOnPermanent=false لا يفتح '
        'الإعدادات — الشاشة تدار بنفسها (نقطة البيع)', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.permanentlyDenied);
      final service = AppPermissionService(gateway: fake);
      final status = await service.ensure(
        AppPermission.camera,
        openSettingsOnPermanent: false,
      );
      expect(status, AppPermissionStatus.permanentlyDenied);
      expect(fake.settingsOpens, 0,
          reason: 'الشاشة صاحبة القرار تعرض نافذتها الخاصة');
    });
  });

  group('نقطة البيع — زر الكاميرا عبر خدمة الأذونات', () {
    testWidgets('الرفض المؤقت: لا ماسح — رسالة عربية والتركيز يعود '
        'لحقل الباركود', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.denied);
      await pumpScreen(
        tester,
        (s) => PosScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      await tester.tap(find.byKey(const ValueKey('pos-camera-button')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('إذن الكاميرا مرفوض — استخدم الإدخال اليدوي'),
          findsWidgets,
          reason: 'الرسالة العربية الحرفية ظهرت');
      expect(find.byType(MobileScanner), findsNothing,
          reason: 'الرفض لا يفتح الكاميرا إطلاقاً');
      expect(fake.requested, <AppPermission>[AppPermission.camera]);
      final barcodeField = find.byWidgetPredicate((w) =>
          w is TextField &&
          w.decoration?.labelText != null &&
          w.decoration!.labelText!.contains('باركود الصنف'));
      expect(barcodeField, findsOneWidget);
      final TextField field = tester.widget<TextField>(barcodeField);
      expect(field.focusNode?.hasFocus ?? false, isTrue,
          reason: 'التركيز عاد لحقل الباركود فور الرفض');
      expect(tester.takeException(), isNull);
    });

    testWidgets('المنح: صفحة الماسح الكاملة تُفتح والباركود الملتقط يدخل '
        'السلة عبر مسار الإدخال اليدوي نفسه', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.granted);
      final fakePlatform = _FakeScannerPlatform();
      final originalPlatform = MobileScannerPlatform.instance;
      addTearDown(() => MobileScannerPlatform.instance = originalPlatform);
      MobileScannerPlatform.instance = fakePlatform;
      await pumpScreen(
        tester,
        (s) => PosScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      await tester.tap(find.byKey(const ValueKey('pos-camera-button')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(BarcodeScannerScreen), findsOneWidget,
          reason: 'الإذن الممنوح يفتح صفحة الماسح الكاملة');
      expect(find.byType(MobileScanner), findsOneWidget,
          reason: 'سطح MobileScanner موجود فعلياً في الصفحة');
      expect(fakePlatform.starts, 1,
          reason: 'الكاميرا بدأت فعلاً بعد المنح');
      expect(tester.takeException(), isNull);
      // التقاط باركود مسجل (BC-D1 → صنف تجريبي 1) — يغلق الكاميرا فوراً.
      fakePlatform.emitBarcode('BC-D1');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(BarcodeScannerScreen), findsNothing,
          reason: 'أول التقاط يغلق الكاميرا فوراً');
      expect(find.textContaining('صنف تجريبي 1'), findsWidgets,
          reason: 'الصنف دخل السلة عبر مسار الإدخال اليدوي نفسه');
      expect(find.textContaining('أُضيف «صنف تجريبي 1»'), findsWidgets,
          reason: 'الرسالة العربية تؤكد الإضافة');
      expect(tester.takeException(), isNull);
    });

    testWidgets('الرفض الدائم: نافذة بزِر «فتح الإعدادات» يفتح الإعدادات '
        'فعلياً', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.permanentlyDenied);
      await pumpScreen(
        tester,
        (s) => PosScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      await tester.tap(find.byKey(const ValueKey('pos-camera-button')),
          warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('إذن الكاميرا مرفوض نهائياً'), findsOneWidget,
          reason: 'نافذة الرفض الدائم ظهرت');
      expect(find.byType(MobileScanner), findsNothing);
      expect(fake.settingsOpens, 0,
          reason: 'قبل الضغط على الزر لا فتح تلقائي — الشاشة صاحبة القرار');
      await tester.tap(find.byKey(const ValueKey('pos-camera-open-settings')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.settingsOpens, 1,
          reason: 'زر «فتح الإعدادات» يستدعي إعدادات النظام فعلياً');
      final barcodeField = find.byWidgetPredicate((w) =>
          w is TextField &&
          w.decoration?.labelText != null &&
          w.decoration!.labelText!.contains('باركود الصنف'));
      final TextField field = tester.widget<TextField>(barcodeField);
      expect(field.focusNode?.hasFocus ?? false, isTrue,
          reason: 'التركيز يعود لحقل الباركود بعد نافذة الرفض');
      expect(tester.takeException(), isNull);
    });
  });

  group('الإعدادات — بطاقة تشغيل الإشعارات', () {
    testWidgets('زر «تشغيل» مع الإذن ممنوحاً مسبقاً لا يلمس المنصة — '
        'بلا أي طلب — ويعطي رسالة خضراء عربية', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.granted);
      await pumpScreen(
        tester,
        (s) => SettingsScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      final button = find.byKey(const ValueKey('settings-notifications-enable'));
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(button, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.requested, isEmpty,
          reason: 'الإذن الممنوح مسبقاً لا يُطلب إطلاقاً — قراءة فقط بلا طلب');
      expect(find.text('الإشعارات مفعّلة — ستصلك تنبيهات المخزون والمستحقات'),
          findsWidgets,
          reason: 'المنح يثبت برسالة عربية صريحة');
      expect(find.byKey(const ValueKey('settings-notifications-card')),
          findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('الرفض المؤقت يعرض SnackBar الخدمة مع «إعادة المحاولة» '
        'بلا أي تكرار تلقائي', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.denied);
      await pumpScreen(
        tester,
        (s) => SettingsScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      final button = find.byKey(const ValueKey('settings-notifications-enable'));
      await tester.ensureVisible(button);
      await tester.pump(const Duration(milliseconds: 160));
      await tester.tap(button, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('إعادة المحاولة'), findsOneWidget,
          reason: 'زر إعادة المحاولة موجود في رسالة الرفض');
      expect(find.textContaining('إذن الإشعارات مرفوض'), findsWidgets);
      expect(fake.requested.length, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('الحوكمة — إذن الملفات قبل النسخ الاحتياطي', () {
    testWidgets('التصدير يمر بإذن files والرفض يبقي بديل JSON اليدوي '
        'يعمل كما هو', (tester) async {
      final fake = _FakeGateway(AppPermissionStatus.denied);
      await pumpScreen(
        tester,
        (s) => GovernanceScreen(
            state: s,
            permissionService: AppPermissionService(gateway: fake)),
      );
      final tile = find.byKey(const ValueKey('gov-backup-tile'));
      await tester.ensureVisible(tile);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(tile, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 500));
      // تحقق وسيط: ورقة النسخ فُتحت فعلاً قبل النقر على التصدير.
      expect(find.text('النسخ الاحتياطي والاستعادة'), findsWidgets,
          reason: 'ورقة النسخ الاحتياطي فُتحت من بطاقة الحوكمة');
      final exportTile = find.byKey(const ValueKey('backup-export-tile'));
      await tester.ensureVisible(exportTile);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(exportTile, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.requested, <AppPermission>[AppPermission.files],
          reason: 'إذن الملفات يُطلب نقدياً قبل مسار التصدير');
      expect(find.text('نسخة الاحتياطي (JSON)'), findsOneWidget,
          reason: 'البديل اليدوي (JSON داخل Bottom Sheet) يعمل حتى عند الرفض');
      expect(find.textContaining('إذن الملفات مرفوض'), findsWidgets,
          reason: 'رسالة الرفض العربية واضحة مع البديل');
      expect(tester.takeException(), isNull);
    });
  });

  group('حوار الإشعارات الأول — لطيف ومرة واحدة حصراً', () {
    testWidgets('يظهر في أول تشغيل حقيقي و«لاحقاً» يسجل الرفض بلا أي طلب',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fake = _FakeGateway(AppPermissionStatus.denied);
      NotificationsPromptState.dismissed = false;
      // حالة محلية لهذا الاختبار حصراً — RootShell يخلصها عند نهايته
      // فلا تلوث أرضية مشتركة بحالة مخلَّصة لاختبار تالٍ.
      final shellState = AppState();
      await tester.runAsync(() => shellState.initialize());
      await tester.pumpWidget(MaterialApp(
        home: RootShell(
          appState: shellState,
          permissionService: AppPermissionService(gateway: fake),
          showNotificationsPrompt: true,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('تشغيل الإشعارات؟'), findsOneWidget,
          reason: 'الحوار اللطيف ظهر مرة واحدة');
      expect(find.textContaining('تنبيهات المخزون والمستحقات'), findsWidgets,
          reason: 'الفائدة مشروحة بالعربية قبل أي طلب');
      expect(fake.requested, isEmpty,
          reason: 'قبل قرار المستخدم لا طلب للمنصة إطلاقاً');
      await tester.tap(find.byKey(const ValueKey('notifications-prompt-later')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(NotificationsPromptState.dismissed, isTrue,
          reason: 'الرفض سُجل — الطلب التلقائي يصمت بعده');
      expect(find.text('تشغيل الإشعارات؟'), findsNothing);
      expect(fake.requested, isEmpty,
          reason: 'الرفض بلا أي طلب — لطيف فعلاً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('زر «تمكين الإشعارات» يطلب الإذن عبر الخدمة الموحدة',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // مسار مرحلي: القراءة مرفوضة مؤقتاً والطلب يمنح — يحاكي المستخدم
      // يمنح عند أول طلب فعلي بعد الحوار.
      final fake = _FakeGateway(AppPermissionStatus.denied,
          requestStatus: AppPermissionStatus.granted);
      NotificationsPromptState.dismissed = false;
      final shellState = AppState();
      await tester.runAsync(() => shellState.initialize());
      await tester.pumpWidget(MaterialApp(
        home: RootShell(
          appState: shellState,
          permissionService: AppPermissionService(gateway: fake),
          showNotificationsPrompt: true,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
          find.byKey(const ValueKey('notifications-prompt-enable')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(fake.requested, <AppPermission>[AppPermission.notifications],
          reason: 'POST_NOTIFICATIONS طُلب نقدياً عبر الخدمة عند التمكين');
      expect(find.text('الإشعارات مفعّلة — ستصلك تنبيهات المخزون والمستحقات'),
          findsNothing,
          reason: 'رسالة التثبيت الخضراء من بطاقة الإعدادات حصراً — المسار هنا لا يكررها');
      expect(tester.takeException(), isNull);
    });

    testWidgets('المسارات الأخرى (الاختبارية) لا تُظهر الحوار إطلاقاً',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fake = _FakeGateway(AppPermissionStatus.granted);
      NotificationsPromptState.dismissed = false;
      final shellState = AppState();
      await tester.runAsync(() => shellState.initialize());
      await tester.pumpWidget(MaterialApp(
        home: RootShell(
          appState: shellState,
          permissionService: AppPermissionService(gateway: fake),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('تشغيل الإشعارات؟'), findsNothing,
          reason: 'بلا تفعيل صريح من نقطة الإقلاع الحقيقية لا حوار أبداً');
      expect(fake.requested, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('شاشة الماسح — إتاحة وحدود ومغادرة سليمة', () {
    testWidgets('خلفية سوداء ومنطقة مربعة وزر إغلاق حي ضمن 360×800',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fakePlatform = _FakeScannerPlatform();
      final originalPlatform = MobileScannerPlatform.instance;
      addTearDown(() => MobileScannerPlatform.instance = originalPlatform);
      MobileScannerPlatform.instance = fakePlatform;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push<String>(
                  MaterialPageRoute<String>(
                    builder: (_) => const BarcodeScannerScreen(),
                  ),
                ),
                child: const Text('افتح الماسح'),
              ),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('افتح الماسح'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(MobileScanner), findsOneWidget);
      expect(find.byKey(const ValueKey('scanner-square')), findsOneWidget,
          reason: 'منطقة المسح المربعة ظاهرة');
      final closeFinder = find.byKey(const ValueKey('scanner-close'));
      final IconButton close = tester.widget<IconButton>(closeFinder);
      expect(close.tooltip, 'إغلاق الكاميرا',
          reason: 'زر الإغلاق بتلميح عربي واضح (سيمانتكس غير فارغ)');
      final Rect rect = tester.getRect(closeFinder);
      expect(rect.right, lessThanOrEqualTo(360));
      expect(rect.bottom, lessThanOrEqualTo(800),
          reason: 'لا زر خارج حدود الهاتف المرجعي');
      expect(tester.takeException(), isNull);
      // الإغلاق يعود للشاشة السابقة — لا زر ميت ولا حالة تعلق.
      await tester.tap(closeFinder);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('افتح الماسح'), findsOneWidget,
          reason: 'الإغلاق يعود للشاشة السابقة سليماً');
      expect(tester.takeException(), isNull);
    });

    testWidgets('فشل تشغيل الكاميرا يعرض لوحة عربية بلا أي استثناء '
        'ولا تجميد', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final failingPlatform = _FailingScannerPlatform();
      final originalPlatform = MobileScannerPlatform.instance;
      addTearDown(() => MobileScannerPlatform.instance = originalPlatform);
      MobileScannerPlatform.instance = failingPlatform;
      await tester.pumpWidget(const MaterialApp(
        home: BarcodeScannerScreen(),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('تعذر تشغيل الكاميرا'), findsOneWidget,
          reason: 'الفشل رسالة عربية والبديل الإدخال اليدوي');
      expect(find.byKey(const ValueKey('scanner-close')), findsOneWidget,
          reason: 'الإغلاق يبقى حياً فوق لوحة الفشل');
      expect(tester.takeException(), isNull);
    });
  });
}

/// منصة ماسح تفشل في البدء — لمحاكاة جهاز بلا كاميرا أو خطأ منصة.
class _FailingScannerPlatform extends _FakeScannerPlatform {
  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    throw const MobileScannerException(
      errorCode: MobileScannerErrorCode.genericError,
    );
  }
}
