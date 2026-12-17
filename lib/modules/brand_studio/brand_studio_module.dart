import 'package:flutter/material.dart';
import '../../core/modules/pbx_module.dart';

class BrandStudioModule extends PbxModule {
  @override
  String get id => 'brand_studio';

  @override
  String get label => 'Brand & Modules';

  @override
  String get subtitle => 'White-Label Theme & Tenant Feature Toggles';

  @override
  IconData get icon => Icons.palette_rounded;

  @override
  PbxModuleSection get section => PbxModuleSection.administration;

  @override
  bool get requiresAdmin => true;

  @override
  Widget buildPage(BuildContext context, PbxModuleContext ctx) {
    if (ctx.brandStudioBuilder != null) {
      return ctx.brandStudioBuilder!(context);
    }
    return const Center(child: Text('Brand & Module Studio'));
  }
}