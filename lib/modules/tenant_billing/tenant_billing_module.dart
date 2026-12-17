import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/super_admin_ops_view.dart';
import '../../screens/tenant_billing_portal_view.dart';

class TenantBillingModule extends PbxModule {
  @override
  String get id => 'super_ops';

  @override
  String get label => 'Billing & Wallet';

  @override
  String get subtitle => 'Plans, Call Credits & LHDN MyInvois';

  @override
  IconData get icon => Icons.account_balance_wallet_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    if (ctx.isSuperAdminRole) {
      return SuperAdminOpsView(
        api: ctx.api,
        onTenantsUpdated: ctx.onSyncRequested,
      );
    }
    return TenantBillingPortalView(
      api: ctx.api,
      profile: ctx.profile,
      activeDomain: ctx.activeDomain,
      brand: ctx.brand,
      activeExtensionCount: ctx.extensions.length,
      onBillingUpdated: ctx.onSyncRequested,
    );
  }
}