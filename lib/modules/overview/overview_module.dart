import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';

class OverviewModule extends PbxModule {
  @override
  String get id => 'overview';

  @override
  String get label => 'Overview';

  @override
  String get subtitle => 'Live Trunk Telemetry, Active Extensions & KPIs';

  @override
  IconData get icon => Icons.space_dashboard_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    if (ctx.overviewBuilder != null) {
      return ctx.overviewBuilder!(context);
    }
    return const Center(child: Text('Workspace Overview'));
  }
}