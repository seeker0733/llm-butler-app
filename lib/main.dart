import 'package:material_ui/material_ui.dart';

import 'core/api/api_client.dart';
import 'core/network/endpoint_store.dart';
import 'core/network/native_http.dart';
import 'core/network/prober.dart';
import 'core/secure/secure_store.dart';
import 'core/secure/token_vault.dart';
import 'core/status/connection_controller.dart';
import 'features/home/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LlmButlerApp());
}

class LlmButlerApp extends StatefulWidget {
  const LlmButlerApp({super.key});

  @override
  State<LlmButlerApp> createState() => _LlmButlerAppState();
}

class _LlmButlerAppState extends State<LlmButlerApp> {
  late final ConnectionController _controller;

  @override
  void initState() {
    super.initState();
    _controller = ConnectionController(
      store: EndpointStore(vault: TokenVault(FlutterSecureStore())),
      api: ApiClient(transport: AppTransports.api),
      prober: Prober(transport: AppTransports.prober),
    )..init();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'llm-butler',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF2F6F5E),
        useMaterial3: true,
      ),
      home: HomePage(controller: _controller),
    );
  }
}
