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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String _activeId = 'softphone';
  bool _sidebarExpanded = true;

  void _openWhatsAppForPhone(String phone) {
    final cleaned = phone.replaceAll(RegExp(r'[^\d]'), '').trim();
    if (cleaned.isEmpty) return;
    widget.moduleContext.onOpenWhatsAppThread?.call(cleaned);
    setState(() {
      _activeId = 'whatsapp_omnichannel';
    });
  }

  PbxModuleContext _effectiveContext() {
    final base = widget.moduleContext;
    return PbxModuleContext(
      api: base.api,
      sipService: base.sipService,
      brand: base.brand,
      profile: base.profile,
      activeDomain: base.activeDomain,
      isAdminRole: base.isAdminRole,
      isSuperAdminRole: base.isSuperAdminRole,
      isExtensionUser: base.isExtensionUser,
      extensionAuth: base.extensionAuth,
      extensions: base.extensions,
      pbxStatus: base.pbxStatus,
      onSyncRequested: base.onSyncRequested,
      onExtensionChanged: base.onExtensionChanged,
      onOpenWhatsAppThread: _openWhatsAppForPhone,
      overviewBuilder: base.overviewBuilder,
      wallboardBuilder: base.wallboardBuilder,
      brandStudioBuilder: base.brandStudioBuilder,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctx = _effectiveContext();
    final modules =
        PbxModuleRegistry.instance.visibleModules(ctx);
    if (modules.isEmpty) {
      return const Scaffold(
        body: Center(child: Text('No modules enabled for this workspace.')),
      );
    }

    if (!modules.any((m) => m.id == _activeId)) {
      _activeId = modules.first.id;
    }

    final activeModule = modules.firstWhere(
      (m) => m.id == _activeId,
      orElse: () => modules.first,
    );
    final accent = widget.moduleContext.brand.primaryColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 960;

        return Scaffold(
          key: _scaffoldKey,
          endDrawer: _buildSidebarDrawer(
            context,
            _visibleModulesForRole(modules),
            accent,
          ),
          backgroundColor: HdThemeTokens.canvasBg(context),
          body: SafeArea(
            bottom: false,
            child: Row(
              children: [
                if (isDesktop) _buildDesktopSidebar(context, modules, accent),
                Expanded(
                  child: Column(
                    children: [
                      isDesktop
                          ? _buildDesktopTopBar(context, activeModule, accent)
                          : _buildWhatsAppMobileBar(context, activeModule, accent),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey(activeModule.id),
                            child: activeModule.buildPage(context, ctx),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // WhatsApp-style Floating Action Button to jump straight to Dialer/Softphone
          floatingActionButton: !isDesktop && _activeId != 'softphone'
              ? FloatingActionButton(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  elevation: 3,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  onPressed: () => setState(() => _activeId = 'softphone'),
                  child: const Icon(Icons.dialpad_rounded, size: 24),
                )
              : null,
          bottomNavigationBar: isDesktop
              ? null
              : _buildWhatsAppBottomNav(context, modules, accent),
        );
      },
    );
  }

  List<PbxModule> _visibleModulesForRole(List<PbxModule> all) {
    if (widget.moduleContext.isSuperAdminRole) {
      return all; // Super Admin sees full modules menu
    }
    if (widget.moduleContext.isAdminRole) {
      // Tenant Admin sees tenant-related modules, excluding global super-admin tools
      const superOnlyIds = {
        'system_tenants',
        'global_whatsapp_api',
        'server_clusters',
        'super_billing',
      };
      return all.where((m) => !superOnlyIds.contains(m.id)).toList();
    }
    // Standard Agent / User
    const agentAllowedIds = {
      'softphone',
      'overview',
      'whatsapp_omnichannel',
      'recents',
      'directory',
      'voicemail',
    };
    final filtered = all.where((m) => agentAllowedIds.contains(m.id)).toList();
    return filtered.isEmpty ? all : filtered;
  }

  Widget _buildSidebarDrawer(
    BuildContext context,
    List<PbxModule> visibleModules,
    Color accent,
  ) {
    final dark = HdThemeTokens.isDark(context);
    final isSuper = widget.moduleContext.isSuperAdminRole;
    final isAdmin = isSuper || widget.moduleContext.isAdminRole;
    final roleLabel = isSuper
        ? 'SUPER ADMIN'
        : isAdmin
            ? 'TENANT ADMIN'
            : 'EXTENSION USER';

    return Drawer(
      backgroundColor: dark ? HdThemeTokens.obsidianNav : Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            // Sidebar Header
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
              decoration: BoxDecoration(
                gradient: HdThemeTokens.heroHeaderGradient(accent),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        radius: 22,
                        backgroundColor: Colors.white24,
                        child: Icon(Icons.person_rounded, color: Colors.white),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Techskoop Cloud PBX',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                roleLabel,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Role-Filtered Modules List
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                    child: Text(
                      isSuper ? 'ALL MODULES' : 'WORKSPACE MODULES',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: HdThemeTokens.textSecondary(context),
                      ),
                    ),
                  ),
                  for (final m in visibleModules)
                    ListTile(
                      dense: true,
                      selected: _activeId == m.id,
                      selectedTileColor: accent.withValues(alpha: 0.12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(
                        m.icon,
                        size: 20,
                        color: _activeId == m.id
                            ? accent
                            : HdThemeTokens.textSecondary(context),
                      ),
                      title: Text(
                        m.label,
                        style: TextStyle(
                          fontWeight: _activeId == m.id
                              ? FontWeight.w700
                              : FontWeight.w500,
                          fontSize: 14,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        setState(() => _activeId = m.id);
                      },
                    ),

                  if (isAdmin) ...[
                    const Divider(height: 24),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                      child: Text(
                        isSuper ? 'GLOBAL CONFIGURATION' : 'TENANT CONFIGURATION',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: HdThemeTokens.textSecondary(context),
                        ),
                      ),
                    ),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: Icon(Icons.settings_phone_rounded,
                          size: 20, color: accent),
                      title: Text(
                        isSuper
                            ? 'All Extensions Config'
                            : 'Extension Configuration',
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        final match = visibleModules
                            .where((m) => m.id.contains('device') || m.id.contains('ext'));
                        if (match.isNotEmpty) {
                          setState(() => _activeId = match.first.id);
                        }
                      },
                    ),
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: const Icon(Icons.chat_rounded,
                          size: 20, color: HdThemeTokens.emeraldLive),
                      title: Text(
                        isSuper
                            ? 'Global WhatsApp API (Super Admin)'
                            : 'Tenant WhatsApp API',
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        final match = visibleModules
                            .where((m) => m.id.contains('whatsapp'));
                        if (match.isNotEmpty) {
                          setState(() => _activeId = match.first.id);
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWhatsAppMobileBar(
    BuildContext context,
    PbxModule activeModule,
    Color accent,
  ) {
    final title = activeModule.id == 'softphone'
        ? 'Techskoop PBX'
        : activeModule.label;

    return Container(
      height: 60,
      padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
      decoration: BoxDecoration(
        color: HdThemeTokens.obsidianNav,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Image.asset(
              'assets/images/techskoop_icon.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.hub_rounded, color: accent, size: 18),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                Text(
                  activeModule.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          ...widget.topBarTrailing,
          IconButton(
            tooltip: 'Sync Workspace',
            onPressed: widget.moduleContext.onSyncRequested,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
          ),
          IconButton(
            tooltip: 'Menu',
            onPressed: () => _openAccountSheet(context, accent),
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsAppBottomNav(
    BuildContext context,
    List<PbxModule> modules,
    Color accent,
  ) {
    final priorityIds = ['softphone', 'whatsapp_omnichannel', 'overview'];
    final primary = <PbxModule>[];
    for (final id in priorityIds) {
      final match = modules.where((m) => m.id == id);
      if (match.isNotEmpty) primary.add(match.first);
    }
    if (primary.length < 3) {
      for (final m in modules) {
        if (!primary.any((p) => p.id == m.id)) {
          primary.add(m);
          if (primary.length == 3) break;
        }
      }
    }
    final overflow =
        modules.where((m) => !primary.any((p) => p.id == m.id)).toList();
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
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              for (final m in primary)
                Expanded(
                  child: _waTabItem(
                    context: context,
                    icon: m.icon,
                    label: m.label,
                    selected: _activeId == m.id,
                    accent: accent,
                    onTap: () => setState(() => _activeId = m.id),
                  ),
                ),
              if (overflow.isNotEmpty)
                Expanded(
                  child: _waTabItem(
                    context: context,
                    icon: Icons.menu_rounded,
                    label: 'Modules',
                    selected: inOverflow,
                    accent: accent,
                    onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _waTabItem({
    required BuildContext context,
    required IconData icon,
    required String label,
    required bool selected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    final fg = selected ? Colors.white : Colors.white70;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.symmetric(horizontal: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: fg, size: 20),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openAccountSheet(BuildContext context, Color accent) {
    final dark = HdThemeTokens.isDark(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: HdThemeTokens.cardBg(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: HdThemeTokens.textSecondary(context)
                      .withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(
                  dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  color: accent,
                ),
                title: Text(
                  dark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  widget.onToggleBrightness();
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: Icon(Icons.sync_rounded, color: accent),
                title: const Text(
                  'Sync Workspace & Presence',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(widget.moduleContext.activeDomain),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  widget.moduleContext.onSyncRequested();
                },
              ),
              const Divider(height: 18),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(
                  Icons.logout_rounded,
                  color: HdThemeTokens.crimsonAlert,
                ),
                title: const Text(
                  'Sign Out',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: HdThemeTokens.crimsonAlert,
                  ),
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  widget.onLogout();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopTopBar(
    BuildContext context,
    PbxModule activeModule,
    Color accent,
  ) {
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
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activeModule.label,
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
                  activeModule.subtitle,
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
            icon: const Icon(
              Icons.refresh_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
          IconButton(
            tooltip: 'Sign Out',
            onPressed: widget.onLogout,
            icon: const Icon(
              Icons.logout_rounded,
              color: Colors.white,
              size: 20,
            ),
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
}