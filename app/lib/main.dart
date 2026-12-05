import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/router.dart';
import 'app/theme.dart';

void main() => runApp(const ProviderScope(child: MantarGozlemApp()));

class MantarGozlemApp extends StatelessWidget {
  const MantarGozlemApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'MantarGozlem',
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    routerConfig: router,
    // UI text is English for now; the locale picks Turkish species names where available.
    supportedLocales: const [Locale('en'), Locale('tr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
  );
}
