import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/extensions_did_view.dart';

class ExtensionsDidModule extends PbxModule {
  @override
  String get id => 'extensions_did';

  @override
  String get label => 'Extensions & DIDs';

  @override
  String get subtitle => 'SIP Seats, DIDs & Live Billing Sync';

  @override
  IconData get icon => Icons.dialpad_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return ExtensionsDidView(api: ctx.api);
  }
}