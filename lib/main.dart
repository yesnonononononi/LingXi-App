import 'package:material_ui/material_ui.dart';
import 'pages/pair_page.dart';
import 'pages/sessions_page.dart';
import 'services/lingxi_services.dart';
import 'theme/lx_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await LingXiServices.initialize();
  runApp(LingXiApp(services: services));
}

/// LingXi 移动端根组件：管理全局主题并按配对状态决定首屏。
class LingXiApp extends StatelessWidget {
  const LingXiApp({super.key, required this.services});

  final LingXiServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: services.configStore,
      builder: (context, _) {
        final hasConfig = services.configStore.config != null;
        return MaterialApp(
          title: 'LingXi',
          debugShowCheckedModeBanner: false,
          theme: buildLxTheme(Brightness.light),
          darkTheme: buildLxTheme(Brightness.dark),
          themeMode: services.configStore.themeMode,
          home: hasConfig
              ? SessionsPage(services: services)
              : PairPage(services: services),
        );
      },
    );
  }
}
