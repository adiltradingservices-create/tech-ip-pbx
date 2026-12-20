import 'package:flutter/material.dart';
import '../../models/tenant_brand_config.dart';
import '../../services/pbx_api_service.dart';
import '../../services/sip_webrtc_service.dart';

enum PbxModuleSection {
  workspace,
  administration,
}

class PbxModuleContext {
  final PbxApiService api;
  final SipWebRtcService sipService;
  final TenantBrandConfig brand;
  final Map<String, dynamic> profile;
  final String activeDomain;
  final bool isAdminRole;
  final bool isSuperAdminRole;
  final bool isExtensionUser;
  final Map<String, dynamic>? extensionAuth;
  final List<dynamic> extensions;
  final Map<String, dynamic>? pbxStatus;
  final VoidCallback onSyncRequested;
  final void Function(Map<String, dynamic>)? onExtensionChanged;
  final void Function(String phone)? onOpenWhatsAppThread;
  final WidgetBuilder? overviewBuilder;
  final WidgetBuilder? wallboardBuilder;
  final WidgetBuilder? brandStudioBuilder;

  const PbxModuleContext({
    required this.api,
    required this.sipService,
    required this.brand,
    required this.profile,
    required this.activeDomain,
    required this.isAdminRole,
    required this.isSuperAdminRole,
    this.isExtensionUser = false,
    this.extensionAuth,
    this.extensions = const [],
    this.pbxStatus,
    required this.onSyncRequested,
    this.onExtensionChanged,
    this.onOpenWhatsAppThread,
    this.overviewBuilder,
    this.wallboardBuilder,
    this.brandStudioBuilder,
  });
}

abstract class PbxModule {
  String get id;
  String get label;
  String get subtitle;
  IconData get icon;
  PbxModuleSection get section => PbxModuleSection.workspace;

  bool get requiresAdmin => false;
  bool get requiresSuperAdmin => false;

  /// Override to check tenant plan / feature toggles dynamically.
  bool isEnabled(PbxModuleContext ctx) {
    if (requiresSuperAdmin && !ctx.isSuperAdminRole) return false;
    if (requiresAdmin && !ctx.isAdminRole) return false;
    return true;
  }

  Widget buildPage(BuildContext context, PbxModuleContext ctx);
}