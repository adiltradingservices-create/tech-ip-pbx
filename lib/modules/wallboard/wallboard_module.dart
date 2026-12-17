import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';

class WallboardModule extends PbxModule {
  @override
  String get id => 'wallboard';

  @override
  String get label => 'Wallboard';

  @override
  String get subtitle => 'Real-Time Queue SLA & Agent Presence';

  @override
  IconData get icon => Icons.analytics_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  bool isEnabled(PbxModuleContext ctx) {
    return super.isEnabled(ctx) && ctx.brand.features.enableWallboard;
  }

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    if (ctx.wallboardBuilder != null) {
      return ctx.wallboardBuilder!(context);
    }
    return const Center(child: Text('Supervisor Wallboard'));
  }
}