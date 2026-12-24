import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../features/about/about_screen.dart';
import '../features/encyclopedia/encyclopedia_screen.dart';
import '../features/encyclopedia/species_detail_screen.dart';
import '../features/identify/explain_screen.dart';
import '../features/identify/identify_screen.dart';
import 'locale.dart';

/// Three tabs (identify, species, about), each with its own navigation stack:
///   /identify (/why = explanation screen), /species (/:classIdx = detail), /about
final router = GoRouter(
  initialLocation: '/identify',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _Shell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/identify',
              builder: (_, _) => const IdentifyScreen(),
              routes: [GoRoute(path: 'why', builder: (_, _) => const ExplainScreen())],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/species',
              builder: (_, _) => const EncyclopediaScreen(),
              routes: [
                GoRoute(
                  path: ':classIdx',
                  builder: (_, state) =>
                      SpeciesDetailScreen(classIdx: int.parse(state.pathParameters['classIdx']!)),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [GoRoute(path: '/about', builder: (_, _) => const AboutScreen())],
        ),
      ],
    ),
  ],
);

class _Shell extends StatelessWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.photo_camera_outlined),
          label: context.l10n.navIdentify,
        ),
        NavigationDestination(
          icon: const Icon(Icons.menu_book_outlined),
          label: context.l10n.navSpecies,
        ),
        NavigationDestination(icon: const Icon(Icons.info_outline), label: context.l10n.navAbout),
      ],
    ),
  );
}
