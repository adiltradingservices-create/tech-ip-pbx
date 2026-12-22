import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/sip_trunks_view.dart';

class SipTrunksModule extends PbxModule {
  @override
  String get id => 'sip_trunks';

  @override
  String get label => 'SIP Trunks & Routing';

  @override
  String get subtitle => 'Carrier Gateways, Outbound Routes & Sofia ESL';

  @override
  IconData get icon => Icons.settings_input_antenna_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  bool get requiresSuperAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return SipTrunksView(api: ctx.api);
  }
}