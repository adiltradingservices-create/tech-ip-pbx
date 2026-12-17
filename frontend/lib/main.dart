import 'package:flutter/material.dart';
import 'config/api_config.dart';
import 'services/pbx_api_service.dart';
import 'screens/dashboard_shell.dart';
import 'screens/login_screen.dart';
import 'theme/corporate_theme.dart';

void main() {
WidgetsFlutterBinding.ensureInitialized();
runApp(const TechskoopCloudPbxApp());
}

class TechskoopCloudPbxApp extends StatefulWidget {
const TechskoopCloudPbxApp({super.key});

@override
State<TechskoopCloudPbxApp> createState() => _TechskoopCloudPbxAppState();
}

class _TechskoopCloudPbxAppState extends State<TechskoopCloudPbxApp> {
final PbxApiService _api = PbxApiService();
bool _initializing = true;
BootstrapConfig _serverBootstrap = const BootstrapConfig();
Map<String, dynamic> _brand = {
'company_name': 'Techskoop Cloud IP PBX',
'primary_color': '#1D4ED8',
};
Map<String, dynamic>? _bootstrap;

@override
void initState() {
super.initState();
_bootstrapApp();
}

Color _parseHexColor(String? hex) {
try {
  final clean = (hex ?? '#1D4ED8').replaceAll('#', '').trim();
  if (clean.length == 6) {
    return Color(int.parse('FF$clean', radix: 16));
  }
} catch (_) {}
return CorporateTheme.brandBlue;
}

Future<void> _bootstrapApp() async {
if (mounted) {
  setState(() => _initializing = true);
}
try {
  try {
    _serverBootstrap = await _api.fetchBootstrap();
  } catch (_) {}

  try {
    final brandRes = await _api.fetchBranding(Uri.base.host);
    if (brandRes['brand'] is Map<String, dynamic>) {
      _brand = brandRes['brand'] as Map<String, dynamic>;
    }
  } catch (_) {}

  try {
    final token = await _api.getToken();
    if (token != null && token.isNotEmpty) {
      _bootstrap = await _api.fetchWorkspaceBootstrap();
    } else {
      _bootstrap = null;
    }
  } catch (_) {
    await _api.clearToken();
    _bootstrap = null;
  }
} catch (_) {
  _bootstrap = null;
} finally {
  if (mounted) {
    setState(() => _initializing = false);
  }
}
}

Future<void> _logout() async {
await _api.clearToken();
if (mounted) {
  setState(() => _bootstrap = null);
}
}

@override
Widget build(BuildContext context) {
final seedColor = _parseHexColor(_brand['primary_color']?.toString());

return MaterialApp(
  title: _brand['company_name']?.toString() ?? 'Techskoop Cloud IP PBX',
  debugShowCheckedModeBanner: false,
  theme: CorporateTheme.buildTheme(seedColor),
  home: _initializing
      ? const Scaffold(body: Center(child: CircularProgressIndicator()))
      : (_bootstrap != null
          ? DashboardShell(
              api: _api,
              bootstrap: _bootstrap!,
              serverBootstrap: _serverBootstrap,
              onLogout: _logout,
            )
          : LoginScreen(
              api: _api,
              brand: _brand,
              serverBootstrap: _serverBootstrap,
              onAuthenticated: _bootstrapApp,
            )),
);
}
}