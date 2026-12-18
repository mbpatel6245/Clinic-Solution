import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import '../../core/design/clinic_brand.dart';
import '../../core/design/uvilo_theme.dart';

final class WorkspaceDestination {
  const WorkspaceDestination({
    required this.id,
    required this.label,
    required this.icon,
  });
  final String id, label;
  final IconData icon;
}

class UviloIdentity extends StatelessWidget {
  const UviloIdentity({super.key, this.showCompany = true});

  /// Shows "by Orbyteza Tech LLP" under the product name. Needs a
  /// bounded width, so it can wrap on narrow screens.
  final bool showCompany;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 32,
        height: 32,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 3.5556,
            vertical: 3.1111,
          ),
          child: SvgPicture.asset(
            'assets/brand/uvilo-mark.svg',
            semanticsLabel: 'Uvilo logo',
          ),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Uvilo',
              style: TextStyle(
                fontSize: 24,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: UviloTheme.ink,
              ),
            ),
            if (showCompany) const OrbytezaByline(fontSize: 10.5),
          ],
        ),
      ),
    ],
  );
}

/// An action for the phone header's overflow menu: icon, label and what to
/// do. On phones the header keeps only [AdaptiveWorkspace.compactActions]
/// as icons and lists these under one "More options" button, the Material 3
/// top app bar pattern, instead of a second row of unlabeled icons.
final class WorkspaceMenuAction {
  const WorkspaceMenuAction({
    required this.icon,
    required this.label,
    required this.onSelected,
  });
  final IconData icon;
  final String label;
  final void Function(BuildContext context) onSelected;
}

/// The caller supplies only permitted destinations; server access is independent.
///
/// Material 3 window sizes: phones (< 600 dp) get a 56 dp top bar, a bottom
/// navigation bar and a drawer for the rest; tablets (600 to 1000 dp, or
/// short landscape windows) get a labelled navigation rail; wider windows
/// keep the Figma sidebar.
class AdaptiveWorkspace extends StatelessWidget {
  const AdaptiveWorkspace({
    super.key,
    required this.destinations,
    required this.selectedId,
    required this.onSelect,
    required this.title,
    required this.child,
    this.clinicLabel = '',
    this.actions = const [],
    this.compactActions = const [],
    this.compactMenu = const [],
    this.figmaNavigation = false,
    this.navigationIconBuilder,
    this.workspaceLabel = '',
    this.footer,
  });
  final List<WorkspaceDestination> destinations;
  final String selectedId, title, clinicLabel;
  final ValueChanged<String> onSelect;
  final Widget child;

  /// Header actions on tablets and desktops.
  final List<Widget> actions;

  /// Header icons kept on phones (keep to one or two).
  final List<Widget> compactActions;

  /// Everything else on phones, in the header's overflow menu. When both
  /// phone lists are empty, phones show [actions] in a row under the header.
  final List<WorkspaceMenuAction> compactMenu;
  final bool figmaNavigation;
  final Widget Function(String id)? navigationIconBuilder;
  final String workspaceLabel;
  final Widget? footer;

  static const double sidebarBreakpoint = 1000;

  @override
  Widget build(BuildContext context) {
    if (destinations.isEmpty || !destinations.any((d) => d.id == selectedId)) {
      return const Scaffold(
        body: Center(child: Text('No authorized workspace.')),
      );
    }
    return LayoutBuilder(
      builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final expanded = size.maxWidth >= sidebarBreakpoint && scale < 1.6;
        final rail =
            destinations.length > 1 &&
            size.maxWidth >= 600 &&
            !expanded &&
            size.maxHeight >= 480 &&
            scale < 1.6;
        final compact = !expanded && !rail;
        final phoneHeader = compactActions.isNotEmpty || compactMenu.isNotEmpty;
        final selected = destinations.indexWhere((d) => d.id == selectedId);
        Widget menu(bool close) => SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: UviloIdentity(showCompany: false),
              ),
              if (clinicLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: figmaNavigation
                        ? BoxDecoration(
                            color: UviloTheme.canvas,
                            border: Border.all(color: UviloTheme.border),
                            borderRadius: BorderRadius.circular(8),
                          )
                        : null,
                    child: Text(
                      clinicLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: figmaNavigation
                          ? const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            )
                          : null,
                    ),
                  ),
                ),
              if (workspaceLabel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: Text(
                    workspaceLabel.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      color: UviloTheme.muted,
                    ),
                  ),
                ),
              Expanded(
                child: ListView(
                  children: [
                    for (final destination in destinations)
                      Padding(
                        padding: figmaNavigation || close
                            ? const EdgeInsets.fromLTRB(16, 0, 16, 6)
                            : EdgeInsets.zero,
                        // Own Material so tile colours paint inside the
                        // scrolling list instead of over the header/footer.
                        child: Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            minTileHeight: figmaNavigation ? 44 : null,
                            minLeadingWidth: figmaNavigation ? 18 : null,
                            titleTextStyle: figmaNavigation
                                ? TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: close ? 14 : 12,
                                    fontWeight: FontWeight.w500,
                                    color: destination.id == selectedId
                                        ? Colors.white
                                        : UviloTheme.ink,
                                  )
                                : null,
                            tileColor: figmaNavigation ? Colors.white : null,
                            shape: figmaNavigation || close
                                ? RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    side: figmaNavigation
                                        ? BorderSide(
                                            color: destination.id == selectedId
                                                ? UviloTheme.primary
                                                : UviloTheme.border,
                                          )
                                        : BorderSide.none,
                                  )
                                : null,
                            selected: destination.id == selectedId,
                            selectedTileColor: figmaNavigation
                                ? UviloTheme.primary
                                : UviloTheme.soft,
                            selectedColor: figmaNavigation
                                ? Colors.white
                                : UviloTheme.primary,
                            leading:
                                navigationIconBuilder?.call(destination.id) ??
                                Icon(destination.icon),
                            title: Text(destination.label),
                            onTap: () {
                              if (close) Navigator.of(context).pop();
                              onSelect(destination.id);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              const _AboutMenuEntry(),
              if (footer != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: footer,
                ),
            ],
          ),
        );
        final navigationColor = figmaNavigation
            ? const Color(0xFFEAF7F8)
            : Colors.white;
        return Scaffold(
          drawer: compact
              ? Drawer(
                  width: 304,
                  backgroundColor: navigationColor,
                  shape: const RoundedRectangleBorder(),
                  child: Builder(builder: (drawerContext) => menu(true)),
                )
              : null,
          body: SafeArea(
            child: Row(
              children: [
                if (expanded)
                  SizedBox(
                    width: 216,
                    child: Material(color: navigationColor, child: menu(false)),
                  ),
                if (rail) ...[
                  _WorkspaceRail(
                    destinations: destinations,
                    selected: selected,
                    onSelect: onSelect,
                    background: navigationColor,
                  ),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            bottom: BorderSide(color: UviloTheme.border),
                          ),
                        ),
                        constraints: BoxConstraints(
                          minHeight: compact ? 52 : 48,
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 4 : 20,
                          vertical: 2,
                        ),
                        child: Row(
                          children: [
                            if (compact)
                              Builder(
                                builder: (c) => IconButton(
                                  tooltip: MaterialLocalizations.of(
                                    c,
                                  ).openAppDrawerTooltip,
                                  onPressed: () => Scaffold.of(c).openDrawer(),
                                  icon: const Icon(Icons.menu),
                                ),
                              ),
                            if (compact) const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (!compact) ...actions,
                            if (compact && phoneHeader) ...[
                              ...compactActions,
                              if (compactMenu.isNotEmpty)
                                PopupMenuButton<WorkspaceMenuAction>(
                                  tooltip: MaterialLocalizations.of(
                                    context,
                                  ).moreButtonTooltip,
                                  icon: const Icon(Icons.more_vert),
                                  onSelected: (action) =>
                                      action.onSelected(context),
                                  itemBuilder: (_) => [
                                    for (final action in compactMenu)
                                      PopupMenuItem(
                                        value: action,
                                        child: Row(
                                          children: [
                                            Icon(
                                              action.icon,
                                              size: 20,
                                              color: UviloTheme.muted,
                                            ),
                                            const SizedBox(width: 12),
                                            Flexible(child: Text(action.label)),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ],
                        ),
                      ),
                      if (compact && !phoneHeader && actions.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: actions,
                          ),
                        ),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar:
              compact &&
                  destinations.length > 1 &&
                  scale < 1.6 &&
                  MediaQuery.viewInsetsOf(context).bottom == 0
              ? Builder(
                  builder: (c) {
                    final visible = destinations.take(4).toList();
                    final extra = destinations.length > 4;
                    final index = visible.indexWhere((d) => d.id == selectedId);
                    return DecoratedBox(
                      decoration: const BoxDecoration(
                        border: Border(
                          top: BorderSide(color: UviloTheme.border),
                        ),
                      ),
                      child: NavigationBar(
                        height: 64,
                        backgroundColor: Colors.white,
                        indicatorColor: UviloTheme.soft,
                        labelBehavior:
                            NavigationDestinationLabelBehavior.alwaysShow,
                        labelTextStyle: WidgetStateProperty.resolveWith(
                          (states) => TextStyle(
                            fontSize: 11,
                            overflow: TextOverflow.ellipsis,
                            fontWeight: states.contains(WidgetState.selected)
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: states.contains(WidgetState.selected)
                                ? UviloTheme.primary
                                : UviloTheme.muted,
                          ),
                        ),
                        selectedIndex: index < 0 ? visible.length : index,
                        onDestinationSelected: (i) {
                          if (i == visible.length) {
                            Scaffold.of(c).openDrawer();
                          } else {
                            onSelect(visible[i].id);
                          }
                        },
                        destinations: [
                          for (final d in visible)
                            NavigationDestination(
                              icon: Icon(d.icon, color: UviloTheme.muted),
                              selectedIcon: Icon(
                                d.icon,
                                color: UviloTheme.primary,
                              ),
                              label: d.label,
                              tooltip: d.label,
                            ),
                          if (extra)
                            NavigationDestination(
                              icon: const Icon(
                                Icons.more_horiz,
                                color: UviloTheme.muted,
                              ),
                              selectedIcon: const Icon(
                                Icons.more_horiz,
                                color: UviloTheme.primary,
                              ),
                              label: MaterialLocalizations.of(
                                c,
                              ).moreButtonTooltip,
                            ),
                        ],
                      ),
                    );
                  },
                )
              : null,
        );
      },
    );
  }
}

/// Tablet navigation: labelled rail with the Uvilo mark, scrolling when a
/// role has more destinations than fit the height.
class _WorkspaceRail extends StatelessWidget {
  const _WorkspaceRail({
    required this.destinations,
    required this.selected,
    required this.onSelect,
    required this.background,
  });
  final List<WorkspaceDestination> destinations;
  final int selected;
  final ValueChanged<String> onSelect;
  final Color background;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: IntrinsicHeight(
          child: NavigationRail(
            backgroundColor: background,
            minWidth: 92,
            selectedIndex: selected,
            onDestinationSelected: (index) => onSelect(destinations[index].id),
            labelType: NavigationRailLabelType.all,
            indicatorColor: UviloTheme.primary,
            selectedIconTheme: const IconThemeData(color: Colors.white),
            unselectedIconTheme: const IconThemeData(color: UviloTheme.muted),
            // From the theme so the rail keeps the locale's font family.
            selectedLabelTextStyle: Theme.of(context).textTheme.labelSmall
                ?.copyWith(
                  fontSize: 11,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: UviloTheme.primary,
                ),
            unselectedLabelTextStyle: Theme.of(context).textTheme.labelSmall
                ?.copyWith(
                  fontSize: 11,
                  height: 1.3,
                  fontWeight: FontWeight.w500,
                  color: UviloTheme.ink,
                ),
            leading: Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
              child: SvgPicture.asset(
                'assets/brand/uvilo-mark.svg',
                width: 28,
                height: 28,
                semanticsLabel: 'Uvilo logo',
              ),
            ),
            destinations: [
              for (final d in destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon),
                  label: SizedBox(
                    width: 84,
                    child: Text(
                      d.label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AdaptiveContent extends StatelessWidget {
  const AdaptiveContent({super.key, required this.primary, this.aside});
  final Widget primary;
  final Widget? aside;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final wide =
          size.maxWidth >= 1000 &&
          MediaQuery.textScalerOf(context).scale(14) < 23;
      return SingleChildScrollView(
        padding: EdgeInsets.all(size.maxWidth < 600 ? 16 : 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: wide && aside != null
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: primary),
                      const SizedBox(width: 24),
                      Expanded(child: aside!),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      primary,
                      if (aside != null) ...[
                        const SizedBox(height: 24),
                        aside!,
                      ],
                    ],
                  ),
          ),
        ),
      );
    },
  );
}

/// "About & support" with the Orbyteza byline, at the foot of the side
/// menu, so the company stays one tap away without a footer on every page.
class _AboutMenuEntry extends StatelessWidget {
  const _AboutMenuEntry();

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: () {
        final router = GoRouter.maybeOf(context);
        if (router == null) return;
        Scaffold.maybeOf(context)?.closeDrawer();
        router.push('/about');
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Row(
          children: [
            const Icon(
              Icons.support_agent_outlined,
              size: 18,
              color: UviloTheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    brandText(context, 'aboutSupport'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: UviloTheme.primary,
                    ),
                  ),
                  const OrbytezaByline(fontSize: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
