import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/billing_packages_view.dart';

class BillingPackagesModule extends PbxModule {
  @override
  String get id => 'billing_packages';

  @override
  String get label => 'Packages & Rates';

  @override
  String get subtitle => 'Base Plans, RM Rates & Tax Rules';

  @override
  IconData get icon => Icons.inventory_2_outlined;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext moduleContext) {
    return BillingPackagesView(api: moduleContext.api);
  }
}