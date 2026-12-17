import 'package:flutter/material.dart';
import '../modules/pbx_module.dart';
import '../modules/pbx_module_registry.dart';
import '../theme/hd_theme_tokens.dart';

class AdaptiveModuleShell extends StatefulWidget {
  final PbxModuleContext moduleContext;
  final VoidCallback onToggleBrightness;
  final VoidCallback onLogout;
  final List<Widget> topBarTrailing;

  const AdaptiveModuleShell({
    super.key,
    required this.moduleContext,
    required this.onToggleBrightness,
    required this.onLogout,
    this.topBarTrailing = const [],
  });

  @override
  State<AdaptiveModuleShell> createState() => _AdaptiveModuleShellState();
}

class _AdaptiveModuleShellState extends State<AdaptiveModuleShell> {
  String _activeId = 'softphone';
  bool _sidebarExpanded = true;

  @override
  Widget build(BuildContext context) {
    final modules =
        PbxModuleRegistry.instance.visibleModules(widget.moduleContext);
    if (modules.isEmpty) {
      return const Scaffold(
        body: Center(child: Text('No modules enabled for this workspace.')),
      );
    }

    if (!modules.any((m) => m.id == _activeId)) {
      _activeId = modules.first.id;
    }

    final activeModule =
        modules.firstWhere((m) => m.id == _activeId, orElse: () => modules.first);
    final accent = widget.moduleContext.brand.primaryColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 960;

        return Scaffold(
          backgroundColor: HdThemeTokens.canvasBg(context),
          body: SafeArea(
            child: Row(
              children: [
                if (isDesktop) _buildDesktopSidebar(context, modules, accent),
                Expanded(
                  child: Column(
                    children: [
                      _buildTopBar(context, activeModule, accent, isDesktop),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey(activeModule.id),
                            child: activeModule.buildPage(
                                context, widget.moduleContext),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar:
              isDesktop ? null : _buildMobileBottomNav(context, modules, accent),
        );
      },
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    PbxModule activeModule,
    Color accent,
    bool isDesktop,
  ) {
    final brand = widget.moduleContext.brand;
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: HdThemeTokens.obsidianNav,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          if (!isDesktop) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.all(4),
              child: Image.asset(
                'assets/images/techskoop_icon.png',
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.hub_rounded, color: accent, size: 20),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isDesktop ? activeModule.label : brand.appName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  isDesktop
                      ? activeModule.subtitle
                      : '${activeModule.label} • ${widget.moduleContext.activeDomain}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          ...widget.topBarTrailing,
          IconButton(
            tooltip: 'Switch Light / Dark HD Theme',
            onPressed: widget.onToggleBrightness,
            icon: Icon(
              HdThemeTokens.isDark(context)
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: 'Sync Workspace',
            onPressed: widget.moduleContext.onSyncRequested,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
          ),
          IconButton(
            tooltip: 'Sign Out',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout_rounded, color: Colors.white, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar(
    BuildContext context,
    List<PbxModule> modules,
    Color accent,
  ) {
    final width = _sidebarExpanded ? 248.0 : 76.0;
    final workspace = modules
        .where((m) => m.section == PbxModuleSection.workspace)
        .toList();
    final admin = modules
        .where((m) => m.section == PbxModuleSection.administration)
        .toList();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: width,
      decoration: BoxDecoration(
        color: HdThemeTokens.obsidianNav,
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Column(
        children: [
          Container(
            height: 60,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.all(4),
                  child: Image.asset(
                    'assets/images/techskoop_icon.png',
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.hub_rounded, color: accent, size: 22),
                  ),
                ),
                if (_sidebarExpanded) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.moduleContext.brand.appName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  tooltip: _sidebarExpanded ? 'Collapse' : 'Expand',
                  onPressed: () =>
                      setState(() => _sidebarExpanded = !_sidebarExpanded),
                  icon: Icon(
                    _sidebarExpanded
                        ? Icons.menu_open_rounded
                        : Icons.menu_rounded,
                    color: Colors.white70,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10, height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              children: [
                if (_sidebarExpanded && workspace.isNotEmpty)
                  _sectionHeader('WORKSPACE'),
                for (final m in workspace) _sidebarTile(m, accent),
                if (admin.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  if (_sidebarExpanded) _sectionHeader('ADMINISTRATION'),
                  for (final m in admin) _sidebarTile(m, accent),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Text(
        title,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.45),
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _sidebarTile(PbxModule module, Color accent) {
    final selected = _activeId == module.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: () => setState(() => _activeId = module.id),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.24)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.65)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              Icon(
                module.icon,
                color: selected ? Colors.white : Colors.white70,
                size: 20,
              ),
              if (_sidebarExpanded) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    module.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? Colors.white : Colors.white70,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 13.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileBottomNav(
    BuildContext context,
    List<PbxModule> modules,
    Color accent,
  ) {
    final primary = modules.length > 4 ? modules.sublist(0, 3) : modules;
    final overflow = modules.length > 4 ? modules.sublist(3) : <PbxModule>[];
    final inOverflow = overflow.any((m) => m.id == _activeId);

    return Container(
      decoration: BoxDecoration(
        color: HdThemeTokens.obsidianNav,
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              for (final m in primary)
                Expanded(
                  child: _mobileTab(
                    icon: m.icon,
                    label: m.label,
                    selected: _activeId == m.id,
                    accent: accent,
                    onTap: () => setState(() => _activeId = m.id),
                  ),
                ),
              if (overflow.isNotEmpty)
                Expanded(
                  child: _mobileTab(
                    icon: Icons.grid_view_rounded,
                    label: 'More',
                    selected: inOverflow,
                    accent: accent,
                    onTap: () => _openMoreSheet(context, overflow, accent),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobileTab({
    required IconData icon,
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? accent : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openMoreSheet(
    BuildContext context,
    List<PbxModule> overflow,
    Color accent,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: HdThemeTokens.slateSurfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 10),
                child: Text(
                  'Modules & Administration',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              for (final m in overflow)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    tileColor: _activeId == m.id
                        ? accent.withValues(alpha: 0.28)
                        : Colors.white.withValues(alpha: 0.05),
                    leading: Icon(m.icon, color: const Color(0xFF60A5FA)),
                    title: Text(
                      m.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      m.subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      setState(() => _activeId = m.id);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}