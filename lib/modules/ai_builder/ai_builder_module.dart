import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/ai_onboarding_screen.dart';

class AiBuilderModule extends PbxModule {
  @override
  String get id => 'ai_builder';

  @override
  String get label => 'AI Builder';

  @override
  String get subtitle => 'Zero-Touch AI IVR & Call-Flow Architect';

  @override
  IconData get icon => Icons.auto_awesome_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  bool get requiresAdmin => true;

  @override
  bool isEnabled(PbxModuleContext ctx) {
    return super.isEnabled(ctx) && ctx.brand.features.enableAiArchitect;
  }

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return AiOnboardingScreen(
      api: ctx.api,
      onProvisioned: ctx.onSyncRequested,
    );
  }
}