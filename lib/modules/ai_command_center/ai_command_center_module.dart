import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/ai_command_center_view.dart';

class AiCommandCenterModule extends PbxModule {
  @override
  String get id => 'ai_command_center';

  @override
  String get label => 'AI Command Center';

  @override
  String get subtitle => 'Copilot, Marketing, Sales & Operations';

  @override
  IconData get icon => Icons.auto_awesome_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return AiCommandCenterView(api: ctx.api);
  }
}