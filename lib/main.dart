import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data/local/db_factory_io.dart'
    if (dart.library.html) 'data/local/db_factory_web.dart';
import 'l10n/app_localizations.dart';
import 'providers/app_providers.dart';
import 'ui/screens/issue_list_screen.dart';
import 'ui/screens/servers_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initPlatformDatabaseFactory();
  runApp(const ProviderScope(child: RedmineFieldApp()));
}

class RedmineFieldApp extends ConsumerWidget {
  const RedmineFieldApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serversAsync = ref.watch(serversProvider);
    final settings = ref.watch(appSettingsProvider);

    return MaterialApp(
      onGenerateTitle: (ctx) => AppStrings.of(ctx).appTitle,
      debugShowCheckedModeBanner: false,
      locale: localeForAppLanguage(settings.language),
      supportedLocales: kSupportedAppLocales,
      localizationsDelegates: AppStrings.localizationsDelegates,
      localeListResolutionCallback: resolveAppLocale,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B365D),
          primary: const Color(0xFF1B365D),
          secondary: const Color(0xFF2B6CB0),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1B365D),
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          elevation: 0.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
        ),
      ),
      home: serversAsync.when(
        loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        error: (_, _) => const ServersScreen(),
        data: (servers) =>
            servers.isEmpty ? const ServersScreen() : const IssueListScreen(),
      ),
    );
  }
}
