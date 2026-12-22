import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'config/api_config.dart';
import 'services/pbx_api_service.dart';
import 'package:techskoop_cloud_pbx/screens/dashboard_shell.dart';
import 'screens/login_screen.dart';
import 'core/theme/hd_theme_tokens.dart';
import 'theme/corporate_theme.dart';

void main() {
  runZonedGuarded<void>(
    () {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        debugPrint('[TechskoopPBX][FlutterError] ${details.exceptionAsString()}');
      };

      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        debugPrint('[TechskoopPBX][PlatformError] $error\n$stack');
        return true;
      };

      runApp(const TechskoopCloudPbxApp());
    },
    (Object error, StackTrace stack) {
      debugPrint('[TechskoopPBX][ZoneError] $error\n$stack');
    },
  );
}

class TechskoopCloudPbxApp extends StatefulWidget {
  const TechskoopCloudPbxApp({super.key});

  @override
  State<TechskoopCloudPbxApp> createState() => _TechskoopCloudPbxAppState();
}

class _TechskoopCloudPbxAppState extends State<TechskoopCloudPbxApp>
    with WidgetsBindingObserver {
  final PbxApiService _api = PbxApiService();
  bool _initializing = true;
  BootstrapConfig _serverBootstrap = const BootstrapConfig();
  Map<String, dynamic> _brand = {
    'company_name': 'Techskoop Cloud IP PBX',
    'primary_color': '#1D4ED8',
  };
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  Map<String, dynamic>? _bootstrap;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PbxApiService.onUnauthorized = () {
      if (!mounted || _bootstrap == null) return;
      setState(() => _bootstrap = null);
      _scaffoldMessengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Session expired. Please sign in again.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    };
    _bootstrapApp();
  }

  @override
  void dispose() {
    PbxApiService.onUnauthorized = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_initializing && _bootstrap != null) {
      // Silently refresh workspace session/token validity on foreground resume
      _api.fetchWorkspaceBootstrap().then((fresh) {
        if (mounted && fresh.isNotEmpty) {
          setState(() => _bootstrap = fresh);
        }
      }).catchError((_) {});
    }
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
        _serverBootstrap = await _api
            .fetchBootstrap()
            .timeout(const Duration(seconds: 12));
      } catch (_) {}

      try {
        final brandRes = await _api
            .fetchBranding(Uri.base.host)
            .timeout(const Duration(seconds: 10));
        if (brandRes['brand'] is Map<String, dynamic>) {
          _brand = brandRes['brand'] as Map<String, dynamic>;
        }
      } catch (_) {}

      try {
        final token = await _api.getToken();
        if (token != null && token.isNotEmpty) {
          _bootstrap = await _api
              .fetchWorkspaceBootstrap()
              .timeout(const Duration(seconds: 15));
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
      scaffoldMessengerKey: _scaffoldMessengerKey,
      title: _brand['company_name']?.toString() ?? 'Techskoop Cloud IP PBX',
      debugShowCheckedModeBanner: false,
      theme: HdThemeTokens.buildHdTheme(
          seedColor: seedColor, brightness: Brightness.light),
      darkTheme: HdThemeTokens.buildHdTheme(
          seedColor: seedColor, brightness: Brightness.dark),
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