import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/locale.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'features/identify/picker_files.dart';
import 'l10n/app_localizations.dart';

/// Entry point. Screens live in features/, the on-device model in ml/, data in data/.
void main() {
  WidgetsFlutterBinding.ensureInitialized(); // plugins (path_provider) are used before runApp
  cleanupPickerCache(); // not awaited: startup shouldn't wait for file deletion
  runApp(const ProviderScope(child: MantarGozlemApp()));
}

/// Root widget: theme, router and the chosen language.
class MantarGozlemApp extends ConsumerWidget {
  const MantarGozlemApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp.router(
    title: 'MantarGozlem',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    routerConfig: router,
    // English / Turkish UI; the language also picks Turkish species names and summaries.
    locale: ref.watch(localeProvider),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
  );
}
