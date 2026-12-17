import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';
import '../../screens/softphone_screen.dart';

class SoftphoneModule extends PbxModule {
  @override
  String get id => 'softphone';

  @override
  String get label => 'Softphone';

  @override
  String get subtitle => 'HD Voice, LiveKit Video, Directory & Voicemail';

  @override
  IconData get icon => Icons.dialpad_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.workspace;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    return SoftphoneScreen(
      api: ctx.api,
      sipService: ctx.sipService,
      extensionAuth: ctx.extensionAuth,
      extensions: ctx.extensions,
      onSyncRequested: ctx.onSyncRequested,
      brandConfig: ctx.brand,
      isExtensionUser: ctx.isExtensionUser,
      onExtensionChanged: ctx.onExtensionChanged,
    );
  }
}