import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/automations_view.dart';

class AutomationsModule extends PbxModule {
  @override
  String get id => 'automations';

  @override
  String get label => 'Automations & AI';

  @override
  String get subtitle => 'Missed-Call WA, Auto-Invoice & AI Summaries';

  @override
  IconData get icon => Icons.auto_awesome_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return AutomationsView(api: ctx.api);
  }
}