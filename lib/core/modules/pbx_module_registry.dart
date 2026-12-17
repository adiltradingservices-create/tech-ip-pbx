import 'pbx_module.dart';

class PbxModuleRegistry {
  PbxModuleRegistry._();
  static final PbxModuleRegistry instance = PbxModuleRegistry._();

  final List<PbxModule> _modules = [];

  void registerAll(Iterable<PbxModule> modules) {
    for (final m in modules) {
      register(m);
    }
  }

  void register(PbxModule module) {
    final idx = _modules.indexWhere((existing) => existing.id == module.id);
    if (idx >= 0) {
      _modules[idx] = module;
    } else {
      _modules.add(module);
    }
  }

  List<PbxModule> visibleModules(PbxModuleContext ctx) {
    return _modules.where((m) => m.isEnabled(ctx)).toList(growable: false);
  }
}