import 'package:flutter/material.dart';

class LabColors {
  static const navy = Color(0xFF111A35);
  static const primary = Color(0xFF4F46E5);
  static const background = Color(0xFFF5F7FC);
  static const border = Color(0xFFE1E5EF);
  static const ink = Color(0xFF172033);
  static const muted = Color(0xFF64748B);
  static const green = Color(0xFF16835D);
}

ThemeData labFlowTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: LabColors.primary).copyWith(
    primary: LabColors.primary, surface: Colors.white, onSurface: LabColors.ink,
    outline: LabColors.border, onPrimary: Colors.white,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final outline = OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: LabColors.border));
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(9));
  return base.copyWith(
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: LabPageTransition(), TargetPlatform.iOS: LabPageTransition(),
      TargetPlatform.windows: LabPageTransition(), TargetPlatform.macOS: LabPageTransition(),
      TargetPlatform.linux: LabPageTransition(), TargetPlatform.fuchsia: LabPageTransition(),
    }),
    visualDensity: VisualDensity.compact,
    listTileTheme: const ListTileThemeData(dense: true, iconColor: LabColors.muted, selectedColor: LabColors.primary, selectedTileColor: Color(0xFFEEF0FF)),
    chipTheme: base.chipTheme.copyWith(side: const BorderSide(color: LabColors.border), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)), labelStyle: const TextStyle(fontSize: 12)),
    scaffoldBackgroundColor: LabColors.background,
    textTheme: base.textTheme.apply(bodyColor: LabColors.ink, displayColor: LabColors.ink).copyWith(
      headlineSmall: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700, letterSpacing: -.6, color: LabColors.ink),
      titleLarge: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: LabColors.ink),
      titleMedium: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: LabColors.ink),
      bodyMedium: const TextStyle(fontSize: 14, color: LabColors.ink),
    ),
    appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: LabColors.ink, elevation: 0, scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent, centerTitle: false, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: LabColors.ink)),
    cardTheme: CardThemeData(color: Colors.white, surfaceTintColor: Colors.transparent, elevation: 0, margin: const EdgeInsets.symmetric(vertical: 3), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: const BorderSide(color: LabColors.border))),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: Colors.white, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15), border: outline, enabledBorder: outline, focusedBorder: outline.copyWith(borderSide: const BorderSide(color: LabColors.primary, width: 1.5)), hintStyle: const TextStyle(color: LabColors.muted, fontSize: 13)),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: LabColors.primary, foregroundColor: Colors.white, shape: buttonShape, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13), textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: buttonShape, side: const BorderSide(color: LabColors.border), foregroundColor: LabColors.ink, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: buttonShape, foregroundColor: LabColors.primary)),
    dialogTheme: DialogThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
    dividerTheme: const DividerThemeData(color: LabColors.border, thickness: 1, space: 1),
    dataTableTheme: const DataTableThemeData(headingRowColor: WidgetStatePropertyAll(Color(0xFFF1F4FA)), headingTextStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: LabColors.muted), dataRowMinHeight: 48, dataRowMaxHeight: 60, horizontalMargin: 16, columnSpacing: 24),
  );
}

class LabBrand extends StatelessWidget {
  const LabBrand({super.key, this.dark = false});
  final bool dark;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 42, height: 42, decoration: BoxDecoration(color: LabColors.primary, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.science_outlined, color: Colors.white, size: 25)),
    const SizedBox(width: 11),
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('LabFlow', style: TextStyle(color: dark ? Colors.white : LabColors.ink, fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.8)),
      Text('Lab Management System', style: TextStyle(color: dark ? const Color(0xFFAEB9D4) : LabColors.muted, fontSize: 10)),
    ]),
  ]);
}

class LabNavItem {
  const LabNavItem(this.label, this.icon, this.onTap, {this.selected = false});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
}

class LabSidebar extends StatelessWidget {
  const LabSidebar({super.key, required this.items, required this.name, required this.role, required this.onLogout});
  final List<LabNavItem> items;
  final String name, role;
  final VoidCallback onLogout;
  @override
  Widget build(BuildContext context) => Container(
    width: 232, color: LabColors.navy,
    child: SafeArea(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Padding(padding: EdgeInsets.fromLTRB(18, 24, 10, 28), child: LabBrand(dark: true)),
      const Padding(padding: EdgeInsets.fromLTRB(20, 0, 12, 10), child: Text('WORKSPACE', style: TextStyle(color: Color(0xFF8492B5), fontWeight: FontWeight.w700, letterSpacing: 1.5, fontSize: 10))),
      Expanded(child: ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (final item in items) Padding(padding: const EdgeInsets.only(bottom: 5), child: AnimatedContainer(
          duration: const Duration(milliseconds: 160), decoration: BoxDecoration(color: item.selected ? LabColors.primary : Colors.transparent, borderRadius: BorderRadius.circular(9)),
          child: Material(color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(9), onTap: item.onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12), child: Row(children: [
            Icon(item.icon, size: 19, color: item.selected ? Colors.white : const Color(0xFFB8C4E0)), const SizedBox(width: 11),
            Expanded(child: Text(item.label, style: TextStyle(fontSize: 13, fontWeight: item.selected ? FontWeight.w700 : FontWeight.w500, color: item.selected ? Colors.white : const Color(0xFFD6DDF0)))),
          ])))),
        )),
      ])),
      const Divider(color: Color(0xFF303A56)),
      Padding(padding: const EdgeInsets.all(14), child: Row(children: [
        const CircleAvatar(radius: 18, backgroundColor: Color(0xFF303C64), child: Icon(Icons.person_outline, color: Colors.white, size: 20)), const SizedBox(width: 9),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)), Text(role, style: const TextStyle(color: Color(0xFFADB9D4), fontSize: 11))])),
        IconButton(tooltip: 'Sign out', onPressed: onLogout, icon: const Icon(Icons.logout, color: Color(0xFFADB9D4), size: 19)),
      ])),
    ])),
  );
}

class LabStat extends StatelessWidget {
  const LabStat({super.key, required this.label, required this.value, required this.icon, this.color = LabColors.primary});
  final String label, value;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Card(child: Padding(padding: const EdgeInsets.all(17), child: Row(children: [
    Container(width: 44, height: 44, decoration: BoxDecoration(color: color.withOpacity(.09), borderRadius: BorderRadius.circular(11)), child: Icon(icon, color: color, size: 23)),
    const SizedBox(width: 13), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 12, color: LabColors.muted), maxLines: 2), const SizedBox(height: 4), Text(value, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800, letterSpacing: -.7), overflow: TextOverflow.ellipsis)])),
  ])));
}

class LabStatGrid extends StatelessWidget {
  const LabStatGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    final columns = c.maxWidth >= 850 ? 4 : c.maxWidth >= 420 ? 2 : 1;
    final width = (c.maxWidth - (columns - 1) * 12) / columns;
    return Wrap(spacing: 12, runSpacing: 12, children: [for (final child in children) SizedBox(width: width, child: child)]);
  });
}

class LabPageTransition extends PageTransitionsBuilder {
  const LabPageTransition();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context,
    Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return FadeTransition(opacity: animation.drive(CurveTween(curve: Curves.easeOut)), child: child);
  }
}


// Shared desktop module surfaces. All actions remain owned by the screen.
class LabModuleTile extends StatelessWidget {
  const LabModuleTile({super.key, required this.title, required this.subtitle,
    required this.icon, this.eyebrow = '', this.onTap, this.actions = const []});
  final String title, subtitle, eyebrow;
  final IconData icon;
  final VoidCallback? onTap;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Container(width: 44, height: 44,
          decoration: BoxDecoration(color: const Color(0xFFEEECFF), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: LabColors.primary, size: 23)),
          const Spacer(), if (eyebrow.isNotEmpty) Text(eyebrow, style: const TextStyle(color: LabColors.muted, fontSize: 12, fontWeight: FontWeight.w600))]),
        const SizedBox(height: 14),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 5),
        Expanded(child: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: LabColors.muted, fontSize: 13))),
        const Divider(),
        Row(children: [if (onTap != null) TextButton.icon(onPressed: onTap, icon: const Icon(Icons.arrow_forward, size: 16), label: const Text('Open')), const Spacer(), ...actions]),
      ]),
    )),
  );
}

class LabSectionHeading extends StatelessWidget {
  const LabSectionHeading({super.key, required this.title, required this.subtitle, this.trailing});
  final String title, subtitle;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.6)),
      const SizedBox(height: 4), Text(subtitle, style: const TextStyle(color: LabColors.muted, fontSize: 13)),
    ])), if (trailing != null) ...[const SizedBox(width: 12), trailing!],
  ]);
}

class LabStatusChoice extends StatelessWidget {
  const LabStatusChoice({super.key, required this.present, required this.onChanged});
  final bool present;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: const Color(0xFFF1F4F9), borderRadius: BorderRadius.circular(9)),
    padding: const EdgeInsets.all(3), child: Row(mainAxisSize: MainAxisSize.min, children: [
      _choice(true, 'Present', const Color(0xFF16835D)),
      _choice(false, 'Absent', const Color(0xFFB42318)),
    ]),
  );
  Widget _choice(bool value, String label, Color color) => Semantics(selected: present == value, button: true, child: Material(
    color: Colors.transparent, child: InkWell(borderRadius: BorderRadius.circular(7),
      onTap: onChanged == null ? null : () => onChanged!(value), child: AnimatedContainer(
        duration: const Duration(milliseconds: 150), padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(color: present == value ? color.withOpacity(.13) : Colors.transparent, borderRadius: BorderRadius.circular(7)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (present == value) ...[Icon(value ? Icons.check_circle_outline : Icons.cancel_outlined, size: 15, color: color), const SizedBox(width: 4)],
          Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12, color: present == value ? color : LabColors.muted)),
        ]),
      ),
    ),
  ));
}
