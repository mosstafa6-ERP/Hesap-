/// القائمة الجانبية الديناميكية — أقسام النظام بالكامل مع مبدّل الأدوار.
///
/// تُستخدم في موضعين: ثابتة بجوار المحتوى على الشاشات العريضة، وداخل
/// Drawer المنسدل على الهاتف. تتوسع تلقائياً مع كل قسم جديد في [AppSection]،
/// وتُبرز القسم الحالي، وتضم تبديل الدور لعرض سلوك RBAC على كل شاشة
/// (الرفض من طبقة الخدمة)، وزر «حول التطبيق» الذي يعرض رقم الإصدار.
library;

import 'package:flutter/material.dart';
import 'package:governance/governance.dart';

import '../app_state.dart';
import '../version.dart';

class AppSidebar extends StatelessWidget {
  final AppState state;
  final void Function(AppSection) onSelect;
  final VoidCallback? onShowAbout;

  /// يُستدعى بعد اختيار قسم — على الهاتف يغلق الـ Drawer.
  final VoidCallback? onNavigated;

  /// العرض الثابت للشريط على الشاشات العريضة؛ داخل الـ Drawer يُترك
  /// null ليمتد بعرض الـ Drawer كاملاً.
  final double? width;

  const AppSidebar({
    super.key,
    required this.state,
    required this.onSelect,
    this.onShowAbout,
    this.onNavigated,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      color: const Color(0xFF1E293B),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    kAppName,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    kAppVersionLine,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.6),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white24, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  // حجب RBAC في الواجهة أيضاً — الأقسام المغلقة للدور
                  // لا تُعرض أصلاً (والرفض النهائي يبقى في طبقة الخدمة).
                  for (final section in AppSection.values)
                    if (state.canSee(section))
                      _SidebarTile(
                        section: section,
                        selected: state.selectedSection == section,
                        onTap: () {
                          onSelect(section);
                          onNavigated?.call();
                        },
                      ),
                ],
              ),
            ),
            const Divider(color: Colors.white24, height: 1),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'الدور الحالي: ${state.session.role.ar}',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  DropdownButton<Role>(
                    value: state.session.role,
                    isExpanded: true,
                    dropdownColor: const Color(0xFF334155),
                    style: const TextStyle(color: Colors.white),
                    hint: const Text('تبديل الدور', style: TextStyle(color: Colors.white70)),
                    items: [
                      for (final role in Role.values)
                        DropdownMenuItem(
                          value: role,
                          child: Text('مستخدم بدور ${role.ar}'),
                        ),
                    ],
                    onChanged: (role) {
                      if (role != null) state.switchRole(role);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: onShowAbout,
                    icon: const Icon(Icons.info_outline,
                        color: Colors.white70, size: 18),
                    label: const Text(
                      'حول التطبيق',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarTile extends StatelessWidget {
  final AppSection section;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarTile({
    required this.section,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : Colors.white70;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: selected ? const Color(0xFF2563EB) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    section.iconChar,
                    style: TextStyle(color: color, fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    section.titleAr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
