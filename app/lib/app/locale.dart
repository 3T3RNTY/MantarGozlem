import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';

const _key = 'locale';

/// The UI language chosen in About; null follows the phone's language.
class LocaleController extends Notifier<Locale?> {
  @override
  Locale? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final code = (await SharedPreferences.getInstance()).getString(_key);
    if (code != null) state = Locale(code);
  }

  Future<void> set(Locale? locale) async {
    state = locale;
    final prefs = await SharedPreferences.getInstance();
    if (locale == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, locale.languageCode);
    }
  }
}

/// The chosen UI language (null = the phone's), saved across launches.
final localeProvider = NotifierProvider<LocaleController, Locale?>(LocaleController.new);

/// Shorthand for the generated strings of the current UI language.
extension L10nContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
