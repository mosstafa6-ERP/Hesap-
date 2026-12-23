/// حساب+ — واجهة 2026: الهيكل الجذري الاستجابي (RTL).
///
/// قاعدة الهاتف أولاً: على الشاشات الأضيق من 700 بكسل لا يوجد شريط جانبي
/// ثابت إطلاقاً — المحتوى يأخذ كامل العرض، والتنقل عبر Drawer منسدل يفتحه
/// زر القائمة. على الشاشات العريضة: الشريط ثابت + Expanded للمحتوى.
/// كل شاشة تعمل فوق النواة الوظيفية (hisab_core) عبر [AppState]: عمليات
/// ذرّية، RBAC من طبقة الخدمة، سجل تدقيق بسلسلة هاش، ومال int بالوحدة الصغرى.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'boot.dart';
import 'core/permissions/notifications_prompt.dart';
import 'core/permissions/permission_service.dart';
import 'diagnostics.dart'
    show DiagnosticBar, installErrorCapture, showDiagnosticsBarTemporarily;
import 'screens/accounts_screen.dart';
import 'screens/ai_chat_screen.dart';
import 'screens/cash_registers_screen.dart';
import 'screens/customers_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/fixed_assets_screen.dart';
import 'screens/governance_screen.dart';
import 'screens/hr_screen.dart';
import 'screens/invoices_screen.dart';
import 'screens/items_screen.dart';
import 'screens/login_screen.dart';
import 'screens/owner_setup_screen.dart';
import 'screens/pos_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/suppliers_screen.dart';
import 'screens/warehouse_transfer_screen.dart';
import 'version.dart';
import 'widgets/app_sidebar.dart';
import 'widgets/app_ui.dart' show AppSectionTransition, showSnack;

/// نقطة كسر الهاتف/السطح المكتب — تحت العتبة: Drawer؛ فوقها: شريط ثابت.
const double kNarrowBreakpoint = 700;

/// القاعدة الذهبية 6.0.7+55 — نقطة الدخول الفعلية لحزمة التطبيق.
///
/// main() متزامن من سطرين حصراً: ضبط الربط ثم `runApp(HesabBootstrapApp())`
/// فوراً — نفس مسار BOOT TEST الذي أثبت نجاحه على أندرويد 13 حرفياً
/// (النطاق الجذري، بلا runZonedGuarded حول الإطار الأول ولا أي انتظار).
/// كل التهيئة تجري بعد أول إطار داخل [HesabBootstrapApp].
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HesabBootstrapApp());
}

/// ثيم الوضع الفاتح الرسمي — بذرة أزرق 2026 وخط عربي مرفوق. هذا هو
/// الثيم الوحيد التاريخي باقٍ حرفياً كما كان.
ThemeData buildHesabLightTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2563EB)),
    useMaterial3: true,
    fontFamily: 'Roboto',
    // علاج الجمد 6.1.1+57: الرموز العربية تُحلّ من الخط العربي المرفق
    // داخل الـ APK حصراً (NotoSansArabic في FontManifest) — لا عدّ
    // خطوط نظامية إطلاقاً على مسار عرض النص، فلا تعليق تخطيط عربي
    // على أجهزة تفشل في عدّ الخطوط البديلة النظامية.
    fontFamilyFallback: const ['NotoSansArabic'],
  );
}

/// ثيم الوضع الليلي الرسمي (7.2.0+76) — نفس البذرة على إضاءة داكنة:
/// كل الألوان مشتقة من الثيم فتبقى الشارات والمؤشرات (الهامش السالب،
/// نفاد المخزون) واضحة في الحالتين، والخط العربي المرفق نفسه فلا
/// عدّ خطوط نظامية إطلاقاً.
ThemeData buildHesabDarkTheme() {
  return ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF2563EB),
      brightness: Brightness.dark,
    ),
    useMaterial3: true,
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['NotoSansArabic'],
  );
}

/// تحويل نص التفضيل المحفوظ إلى [ThemeMode] — المصدر الوحيد للتحويل.
ThemeMode hesabThemeModeFromPref(String pref) => switch (pref) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system, // الافتراضي: حسب النظام كما طُلب في 7.2.0+76.
    };

/// MaterialApp الموحّد للتطبيق كله — لغته العربية الصريحة واتجاهه RTL
/// وبوابة الخطأ القاتل [FatalErrorGate] داخله، ووضعاه الليلي حسب
/// [themeMode] (الافتراضي: حسب النظام).
MaterialApp buildHesabMaterialApp(
  Widget home, {
  ThemeMode themeMode = ThemeMode.system,
}) {
  return MaterialApp(
    title: 'حـساب+ | واجهة 2026',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: buildHesabLightTheme(),
    darkTheme: buildHesabDarkTheme(),
    themeMode: themeMode,
    // بوابة الخطأ القاتل: أي استثناء غير ملتقط بعد الإقلاع يعرض شاشة
    // حمراء بنص الاستثناء وStackTrace بدل أي شاشة بيضاء/رمادية.
    builder: (context, child) => FatalErrorGate(child: child!),
    home: home,
  );
}

/// التطبيق الموحّد — يملك الحالة عند عدم حقنها، ويصغي إلى تفضيل الوضع
/// الليلي فيعيد بناء MaterialApp بوضعه الجديد حيّاً (7.2.0+76).
class HesabApp extends StatefulWidget {
  /// حالة التطبيق المحقونة — للاختبارات؛ null يعني إنشاء حالة حقيقية.
  final AppState? appState;

  const HesabApp({super.key, this.appState});

  @override
  State<HesabApp> createState() => _HesabAppState();
}

class _HesabAppState extends State<HesabApp> {
  /// الحالة المملوكة داخلياً حين لم تُحقن حالة من الخارج.
  AppState? _ownedState;

  /// آخر تفضيل ثيم مرسوم — لنُعيد البناء حصراً عند تغيّره فعلاً.
  String _lastThemePref = 'system';

  AppState? get _effectiveState => widget.appState ?? _ownedState;

  @override
  void initState() {
    super.initState();
    if (widget.appState == null) {
      _ownedState = AppState();
    }
    _effectiveState?.addListener(_onStateChanged);
    // تحميل التفضيل المحفوظ مرة واحدة عند التركيب — إشعاره يعيد البناء
    // هنا حصراً فيُطبق الثيم المحفوظ من أول إطار مستقر.
    final state = _effectiveState;
    if (state != null) {
      unawaited(state.loadThemeModePref());
    }
  }

  @override
  void didUpdateWidget(covariant HesabApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.appState, widget.appState)) {
      oldWidget.appState?.removeListener(_onStateChanged);
      _effectiveState?.addListener(_onStateChanged);
      _lastThemePref = _effectiveState?.themeModePref ?? 'system';
    }
  }

  void _onStateChanged() {
    if (!mounted) return;
    // إعادة البناء حصراً عند تغيّر تفضيل الثيم — إشعارات الحالة المالية
    // لا تعيد بناء MaterialApp إطلاقاً (الشاشات تُبنى داخل RootShell).
    final pref = _effectiveState?.themeModePref ?? 'system';
    if (pref != _lastThemePref) {
      _lastThemePref = pref;
      setState(() {});
    }
  }

  @override
  void dispose() {
    _effectiveState?.removeListener(_onStateChanged);
    _ownedState?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _effectiveState;
    return buildHesabMaterialApp(
      RootShell(appState: state),
      themeMode: hesabThemeModeFromPref(state?.themeModePref ?? 'system'),
    );
  }
}

class RootShell extends StatefulWidget {
  /// حالة محقونة من الخارج (الاختبارات) — أو حالة جديدة حقيقية.
  final AppState? appState;

  /// خدمة الأذونات المحقونة — للاختبارات وكيلاً وهمياً؛ null يعني
  /// الوكيل الحقيقي فوق المنصة.
  final AppPermissionService? permissionService;

  /// حوار الإشعارات اللطيف (أول تشغيل) — يُفعّل من نقطة الإقلاع
  /// الحقيقية حصراً (HesabBootstrapApp)؛ كل مسارات الاختبار التي
  /// تضخ RootShell/HesabApp مباشرة تبقى صامتة كالسابق.
  final bool showNotificationsPrompt;

  const RootShell({
    super.key,
    this.appState,
    this.permissionService,
    this.showNotificationsPrompt = false,
  });

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  late final AppState state;

  /// مفتاح الـ Scaffold الجذري — للتحقق من حالة الـ Drawer في مسار زر
  /// الرجوع (إغلاقه بدل الخروج من التطبيق).
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  /// لحظة آخر محاولة خروج على لوحة القيادة — لنمط «اضغط رجوع مرة أخرى
  /// للخروج» خلال ثانيتين فلا خروج عرضياً بنقرة واحدة.
  DateTime? _lastExitAttempt;

  /// عُرض حوار الإشعارات في هذا الإقلاع — مرة واحدة حصراً لا أكثر.
  bool _notificationsPromptScheduled = false;

  /// هل أنشأ الهيكل الحالة بنفسه؟ الحالة المحقونة من الخارج (7.2.0+76:
  /// من HesabApp أو الاختبارات) ملكية منشئها حصراً ولا يُخلّصها الهيكل —
  /// فلا تخلص مزدوج أبداً.
  bool _stateOwnedInternally = false;

  @override
  void initState() {
    super.initState();
    // ضمانة إضافية: التقاط الأخطاء مفعّل من أي مسار إقلاع (الجذر أو اختبار).
    // installErrorCapture عملية واحدة بلا تكديس، ولا تلمس ErrorWidget.builder
    // (إطار الاختبار يمنع تغييره داخل الاختبارات — والاستبدال الكامل يجري
    // حصراً في نقاط الإقلاع الحقيقية installDiagnostics خارج نطاقات الاختبار).
    installErrorCapture();
    if (widget.appState != null) {
      state = widget.appState!;
      _stateOwnedInternally = false;
    } else {
      state = AppState();
      _stateOwnedInternally = true;
    }
    state.addListener(_refresh);
    // لا استدعاء initialize هنا إطلاقاً (6.0.7+55): التهيئة الوحيدة تجري في
    // [HesabBootstrapApp] الذي ينتظرها بالكامل قبل تركيب هذا الهيكل —
    // استدعاؤها هنا مرة ثانية كان تكراراً مزدوجاً لنفس المسار. الهيكل
    // يعرض فقط الحالات الثلاث الصريحة: تحميل / خطأ مع إعادة المحاولة /
    // اللوحة، وinitialize نفسها idempotent فلا تُنفّذ مرتين ولو استُدعيت.
  }

  @override
  void dispose() {
    state.removeListener(_refresh);
    // الحالة المملوكة داخلياً حصراً تُخلّص هنا؛ المحقونة ملكية منشئها.
    if (_stateOwnedInternally) {
      state.dispose();
    }
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // ── حوار الإشعارات اللطيف (6.8.0+73) ──

  /// جدولة حوار الإشعارات مرة واحدة في الإقلاع حصراً: أول تشغيل حقيقي
  /// (بذرة أولى) ولم يرفض المستخدمه — بلا أي طلب جماعي ولا تكرار تلقائي.
  void _maybeScheduleNotificationsPrompt() {
    if (!widget.showNotificationsPrompt || _notificationsPromptScheduled) {
      return;
    }
    if (!state.firstRunSeedCreated || NotificationsPromptState.dismissed) {
      return;
    }
    _notificationsPromptScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(runNotificationsPrompt(
          context,
          widget.permissionService ?? const AppPermissionService(),
        ));
      }
    });
  }

  void _select(AppSection section) {
    setState(() => state.selectSection(section));
  }

  @override
  Widget build(BuildContext context) {
    // الحالات الصريحة للإقلاع — تسبق رسم الهيكل كلياً.
    if (state.bootError != null) {
      return _BootErrorScreen(
        error: state.bootError!,
        onRetry: () => state.retryBoot(),
      );
    }
    if (!state.ready) {
      return const _BootLoadingScreen();
    }
    // بوابة المستخدمين الحقيقية (7.0.0+74): بلا مستخدمين → إنشاء المالك؛
    // بلا جلسة صالحة → شاشة الدخول؛ وإلا اللوحة كاملة. المسارات القديمة
    // (بلا بوابة) تعود shell دائماً فلا يتغير سلوكها حرفياً.
    final phase = state.authPhase;
    if (phase == AuthUiPhase.ownerSetup) {
      return OwnerSetupScreen(state: state);
    }
    if (phase == AuthUiPhase.login) {
      return LoginScreen(state: state);
    }
    _maybeScheduleNotificationsPrompt();
    // بوابة زر الرجوع (PopScope بدل WillPopScope المهجور): لا خروج من
    // التطبيق أبداً والمستخدم داخل قسم فرعي أو نافذة — الرجوع يعيد
    // لوحة القيادة أولاً ويغلق الـ Drawer والنوافذ، ولا الخروج إلا
    // بنقرتين متتاليتين على لوحة القيادة نفسها خلال ثانيتين.
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _handleBack,
      child: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= kNarrowBreakpoint;
        if (wide) {
          // سطح المكتب: الشريط الجانبي ثابت بجوار المحتوى.
          return Scaffold(
            body: Row(
              children: [
                AppSidebar(
                  state: state,
                  onSelect: _select,
                  onShowAbout: _showAbout,
                  onLogout: () => unawaited(state.logout()),
                  width: 260,
                ),
                Expanded(
                  child: Column(
                    children: [
                      DiagnosticBar(state: state),
                      // انتقال دخول سلس (Fade+Slide لمرة واحدة) عند
                      // تغيّر القسم — بلا أي مسار مُدفع فزر الرجوع القائم
                      // القاعدة الذهبية لم يُمس إطلاقاً.
                      Expanded(
                        child: AppSectionTransition(
                          sectionKey: ValueKey(state.selectedSection),
                          child: _bodyFor(state.selectedSection),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        // الهاتف: بلا شريط ثابت — شريط تنقل سفلي بأهم الأقسام + Drawer
        // منسدل لباقي الأقسام + شريط علوي بعنوان القسم (الضغط المطول على
        // العنوان يُظهر/يخفي شريط التشخيص). الـ Drawer طبقة عابرة فوق الجسم
        // ولا يدفع المحتوى خارج الشاشة. Builder يضمن سياقاً تحت الـ Scaffold
        // لفتح الـ Drawer من زر «المزيد».
        final section = state.selectedSection;
        return Builder(
          builder: (scaffoldCtx) => Scaffold(
          key: _scaffoldKey,
          appBar: AppBar(
            // زر الرجوع الواضح في كل شاشة فرعية غير لوحة القيادة —
            // الضغط عليه يعيد لوحة القيادة بلا خروج. في لوحة القيادة
            // يبقى زر القائمة (Hamburger) لفتح الـ Drawer تلقائياً.
            leading: section == AppSection.dashboard
                ? null
                : IconButton(
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'عودة إلى لوحة القيادة',
                    onPressed: () => _handleBack(false, null),
                  ),
            // الضغط المطول على العنوان = عرض مؤقت لشريط التشخيص (ثماني
            // ثوانٍ ثم يختفي وحده) — مخفي افتراضياً ولا يشغل مساحة دائمة
            // أعلى الشاشة، والتفعيل الدائم من مفتاح الإعدادات حصراً.
            title: GestureDetector(
              onLongPress: showDiagnosticsBarTemporarily,
              child: Text(
                section.titleAr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.info_outline),
                tooltip: 'حول التطبيق',
                onPressed: _showAbout,
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: AppSidebar(
                state: state,
                onSelect: _select,
                onShowAbout: _showAbout,
                onLogout: () => unawaited(state.logout()),
                // اختيار قسم من الـ Drawer يغلقه فوراً.
                onNavigated: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          // شريط التشخيص مخفي افتراضياً ([DiagnosticBar] يقرأ المفتاح
          // نفسه) — لا شاشة يطبع فيها استثناء فراغاً صامتاً حين يُظهره
          // المفتاح، وعدادات البيانات متاحة عند الطلب لا دائمة.
          body: Column(
            children: [
              DiagnosticBar(state: state),
              // انتقال الدخول الموحد نفسه على الهاتف — مفتاح القسم
              // يعيد الحركة مرة واحدة عند التنقل حصراً.
              Expanded(
                child: AppSectionTransition(
                  sectionKey: ValueKey(section),
                  child: _bodyFor(section),
                ),
              ),
            ],
          ),
          // شريط التنقل السفلي Material 3 — أهم أقسام العمل اليومي
          // (الرئيسية/البيع/المخزون/الفواتير) مرشّحة RBAC، و«المزيد»
          // يفتح الـ Drawer لباقي الأقسام كاملة.
          bottomNavigationBar: PhoneNavBar(
            state: state,
            current: section,
            onSelect: _select,
            onOpenDrawer: () => Scaffold.of(scaffoldCtx).openDrawer(),
          ),
        ),
        );
      },
      ),
    );
  }

  /// مسار زر الرجوع الموحد — الترتيب الصارم:
  /// 1. الـ Drawer مفتوح → يُغلق حصراً ولا يتغير القسم ولا الخروج.
  /// 2. القسم الحالي ليس لوحة القيادة → الرجوع يعيد لوحة القيادة حصراً.
  /// 3. النوافذ (Sheets/Dialogs) تُغلق قبل وصول المسار إلى هنا أصلاً
  ///    (طرق Navigator مستقلة فوق الجذر — زر الرجوع يغلق النافذة فقط).
  /// 4. لوحة القيادة نفسها: نقرة واحدة تُظهر التلميح، ونقرتان خلال
  ///    ثانيتين تسمحان بالخروج عبر SystemNavigator حصراً.
  void _handleBack(bool didPop, Object? result) {
    if (didPop) return;
    final scaffold = _scaffoldKey.currentState;
    if (scaffold != null && scaffold.isDrawerOpen) {
      scaffold.closeDrawer();
      return;
    }
    if (state.selectedSection != AppSection.dashboard) {
      setState(() => state.selectSection(AppSection.dashboard));
      return;
    }
    final now = DateTime.now();
    final last = _lastExitAttempt;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      _lastExitAttempt = null;
      SystemNavigator.pop();
      return;
    }
    _lastExitAttempt = now;
    final ctx = _scaffoldKey.currentContext;
    if (ctx != null) {
      showSnack(ctx, 'اضغط رجوع مرة أخرى للخروج');
    }
  }

  /// نافذة «حول التطبيق» — رقم الإصدار وبناءه ظاهران بوضوح.
  void _showAbout() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          icon: const Icon(Icons.account_balance_wallet, size: 40),
          title: const Text('$kAppName — حول التطبيق'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الإصدار: $kAppVersion (بناء $kAppBuild)',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('واجهة 2026 الاستجابية — Drawer على الهاتف، '
                  'شريط ثابت على الشاشات العريضة.'),
              const SizedBox(height: 8),
              const Text('مال int بالوحدة الصغرى حصراً، RBAC وتدقيق '
                  'بسلسلة هاش، ومحرك عملات ليرة سورية ودولار.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bodyFor(AppSection section) {
    switch (section) {
      case AppSection.dashboard:
        return DashboardScreen(
          state: state,
          onOpenPos: () => _select(AppSection.pos),
          // بطاقات الشبكة تفتح أقسامها مباشرة.
          onOpenSection: _select,
        );
      case AppSection.pos:
        return PosScreen(state: state);
      case AppSection.cashRegisters:
        return CashRegistersScreen(state: state);
      case AppSection.purchases:
        return PurchasesScreen(state: state);
      case AppSection.transfers:
        return WarehouseTransferScreen(state: state);
      case AppSection.aiAgent:
        return AiChatScreen(state: state);
      case AppSection.items:
        return ItemsScreen(state: state);
      case AppSection.customers:
        return CustomersScreen(state: state);
      case AppSection.suppliers:
        return SuppliersScreen(state: state);
      case AppSection.accounts:
        return AccountsScreen(state: state);
      case AppSection.reports:
        return ReportsScreen(state: state);
      case AppSection.hr:
        return HrScreen(state: state);
      case AppSection.fixedAssets:
        return FixedAssetsScreen(state: state);
      case AppSection.invoices:
        return InvoicesScreen(state: state);
      case AppSection.settings:
        return SettingsScreen(state: state);
      case AppSection.governance:
        return GovernanceScreen(state: state);
    }
  }
}

/// شريط التنقل السفلي للهاتف — Material 3 NavigationBar بأهم أقسام
/// العمل اليومي. المقاعد: الرئيسية، البيع، المخزون، الفواتير، والمزيد
/// (يفتح الـ Drawer لباقي الأقسام). المقاعد مرشّحة RBAC نفسها فلا
/// يظهر للكاشير مقعد قسم محجوب عنه، والقسم الحالي خارج الأربعة
/// يبرز «المزيد» إشارةً أن القسم يُفتح من القائمة الكاملة.
class PhoneNavBar extends StatelessWidget {
  final AppState state;
  final AppSection current;
  final void Function(AppSection) onSelect;
  final VoidCallback onOpenDrawer;

  const PhoneNavBar({
    super.key,
    required this.state,
    required this.current,
    required this.onSelect,
    required this.onOpenDrawer,
  });

  /// الأقسام الأربعة الثابتة للعمل اليومي — بالترتيب من اليمين.
  static const List<AppSection> _primary = [
    AppSection.dashboard,
    AppSection.pos,
    AppSection.items,
    AppSection.invoices,
  ];

  @override
  Widget build(BuildContext context) {
    final visible = _primary.where(state.canSee).toList();
    var selectedIndex = visible.indexOf(current);
    if (selectedIndex < 0) selectedIndex = visible.length; // «المزيد»
    return NavigationBar(
      height: 64,
      selectedIndex: selectedIndex,
      destinations: [
        for (final s in visible)
          NavigationDestination(
            icon: Icon(_iconFor(s), size: 22),
            label: _labelFor(s),
          ),
        const NavigationDestination(
          icon: Icon(Icons.grid_view, size: 22),
          label: 'المزيد',
        ),
      ],
      onDestinationSelected: (i) {
        if (i < visible.length) {
          onSelect(visible[i]);
        } else {
          onOpenDrawer();
        }
      },
    );
  }

  static String _labelFor(AppSection s) => switch (s) {
        AppSection.dashboard => 'الرئيسية',
        AppSection.pos => 'البيع',
        AppSection.items => 'المخزون',
        AppSection.invoices => 'الفواتير',
        _ => s.titleAr,
      };

  static IconData _iconFor(AppSection s) => switch (s) {
        AppSection.dashboard => Icons.home_outlined,
        AppSection.pos => Icons.point_of_sale,
        AppSection.items => Icons.inventory_2_outlined,
        AppSection.invoices => Icons.receipt_outlined,
        _ => Icons.widgets_outlined,
      };
}

/// حالة التحميل الصريحة — مؤشر دوّار + نص عربي، لا شاشة فارغة أبداً.
class _BootLoadingScreen extends StatelessWidget {
  const _BootLoadingScreen();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('جارٍ تهيئة النظام وتهيئة البيانات الأولية…'),
            ],
          ),
        ),
      ),
    );
  }
}

/// حالة الخطأ الصريحة — رسالة عربية مفهومة + زر إعادة المحاولة.
class _BootErrorScreen extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const _BootErrorScreen({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.error_outline, size: 56, color: Colors.red),
                const SizedBox(height: 16),
                const Text(
                  'تعذّر تهيئة النظام',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'حدث خطأ أثناء تجهيز البيانات الأولية: $error',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
