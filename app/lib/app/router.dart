import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/about/about_screen.dart';
import '../features/encyclopedia/encyclopedia_screen.dart';
import '../features/encyclopedia/species_detail_screen.dart';
import '../features/identify/identify_screen.dart';

final router = GoRouter(
  initialLocation: '/identify',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => _Shell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [GoRoute(path: '/identify', builder: (_, _) => const IdentifyScreen())],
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
      destinations: const [
        NavigationDestination(icon: Icon(Icons.photo_camera_outlined), label: 'Identify'),
        NavigationDestination(icon: Icon(Icons.menu_book_outlined), label: 'Species'),
        NavigationDestination(icon: Icon(Icons.info_outline), label: 'About'),
      ],
    ),
  );
}
