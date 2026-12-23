import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_constants.dart';
import 'app_logo.dart';

/// Canonical responsive viewport tiers for KabadiSetu.
///
/// - [mobile]: width <= 600px (compact cards, bottom nav, single-column flow)
/// - [tablet]: 600px < width <= 1024px (navigation rail, 2-column grids)
/// - [desktop]: width > 1024px (collapsible left sidebar, multi-column grids,
///   desktop DataTables, and split-panel master/detail views)
enum ScreenSize {
  mobile,
  tablet,
  desktop;

  static const double mobileMax = 600.0;
  static const double tabletMax = 1024.0;

  static ScreenSize fromWidth(double width) {
    if (width <= mobileMax) return ScreenSize.mobile;
    if (width <= tabletMax) return ScreenSize.tablet;
    return ScreenSize.desktop;
  }

  static ScreenSize of(BuildContext context) {
    return fromWidth(MediaQuery.sizeOf(context).width);
  }
}

/// Centers content inside an adaptive maximum width and horizontal gutter.
class ResponsivePageContainer extends StatelessWidget {
  final Widget child;
  final double tabletMaxWidth;
  final double desktopMaxWidth;
  final EdgeInsetsGeometry? padding;

  const ResponsivePageContainer({
    super.key,
    required this.child,
    this.tabletMaxWidth = 960,
    this.desktopMaxWidth = 1400,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final size = ScreenSize.fromWidth(width);
        final double maxWidth;
        final EdgeInsetsGeometry resolvedPadding;
        switch (size) {
          case ScreenSize.mobile:
            maxWidth = double.infinity;
            resolvedPadding =
                padding ?? const EdgeInsets.symmetric(horizontal: 16);
          case ScreenSize.tablet:
            maxWidth = tabletMaxWidth;
            resolvedPadding =
                padding ?? const EdgeInsets.symmetric(horizontal: 24);
          case ScreenSize.desktop:
            maxWidth = desktopMaxWidth;
            resolvedPadding =
                padding ?? const EdgeInsets.symmetric(horizontal: 24);
        }

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: resolvedPadding,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Responsive multi-column card/tile grid using intrinsic child heights.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final int mobileColumns;
  final int tabletColumns;
  final int desktopColumns;
  final double spacing;
  final double runSpacing;

  const ResponsiveGrid({
    super.key,
    required this.children,
    this.mobileColumns = 1,
    this.tabletColumns = 2,
    this.desktopColumns = 3,
    this.spacing = 12,
    this.runSpacing = 12,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final screen = ScreenSize.fromWidth(width);
        final cols = switch (screen) {
          ScreenSize.mobile => mobileColumns,
          ScreenSize.tablet => tabletColumns,
          ScreenSize.desktop => desktopColumns,
        }
            .clamp(1, 6);

        if (cols <= 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i < children.length - 1) SizedBox(height: runSpacing),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          final rowChildren = <Widget>[];
          for (var c = 0; c < cols; c++) {
            final idx = i + c;
            rowChildren.add(
              Expanded(
                child: idx < children.length
                    ? children[idx]
                    : const SizedBox.shrink(),
              ),
            );
            if (c < cols - 1) {
              rowChildren.add(SizedBox(width: spacing));
            }
          }
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rowChildren,
              ),
            ),
          );
          if (i + cols < children.length) {
            rows.add(SizedBox(height: runSpacing));
          }
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }
}

/// Split 2-column workspace on wide screens (tablet/desktop) that gracefully
/// stacks vertically on compact viewports without overflowing.
class ResponsiveSplitView extends StatelessWidget {
  final Widget primary;
  final Widget secondary;
  final int primaryFlex;
  final int secondaryFlex;
  final double gap;
  final double splitMinWidth;

  const ResponsiveSplitView({
    super.key,
    required this.primary,
    required this.secondary,
    this.primaryFlex = 1,
    this.secondaryFlex = 1,
    this.gap = 20,
    this.splitMinWidth = 900,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        if (width < splitMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              primary,
              SizedBox(height: gap),
              secondary,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: primaryFlex, child: primary),
            SizedBox(width: gap),
            Expanded(flex: secondaryFlex, child: secondary),
          ],
        );
      },
    );
  }
}

/// Clean scrollable desktop DataTable wrapper with uniform white card surface.
class DesktopDataTableCard extends StatelessWidget {
  final List<DataColumn> columns;
  final List<DataRow> rows;
  final double minTableWidth;

  const DesktopDataTableCard({
    super.key,
    required this.columns,
    required this.rows,
    this.minTableWidth = 760,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppConstants.radiusMd),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : minTableWidth;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: width > minTableWidth ? width : minTableWidth,
              ),
              child: DataTable(
                headingRowColor: WidgetStatePropertyAll(
                  AppColors.surfaceVariant.withValues(alpha: 0.65),
                ),
                headingRowHeight: 48,
                dataRowMinHeight: 54,
                dataRowMaxHeight: 74,
                horizontalMargin: 16,
                columnSpacing: 20,
                columns: columns,
                rows: rows,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Reusable inline button styles that override AppTheme's `double.infinity`
/// minimum width so buttons sit safely inside Rows, Wraps, Toolbars, and AppBars.
class AdaptiveButtonStyles {
  AdaptiveButtonStyles._();

  static const ButtonStyle inlinePrimary = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 42)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    ),
  );

  static const ButtonStyle inlineOutlined = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 42)),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    ),
  );
}

/// Primary navigation destination descriptor shared across Mobile Bottom Nav,
/// Tablet NavigationRail, and Desktop Collapsible Sidebar.
class AdaptiveNavDestination {
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const AdaptiveNavDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

/// Secondary quick-navigation workspace shortcut shown in the Desktop Sidebar
/// drawer/rail when relevant to the authenticated user's role.
class AdaptiveWorkspaceShortcut {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const AdaptiveWorkspaceShortcut({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });
}

/// Adaptive top-level application shell:
/// - Mobile (`<= 600px`): Bottom `NavigationBar`
/// - Tablet (`600..1024px`): Left `NavigationRail`
/// - Desktop (`> 1024px`): Collapsible branded left sidebar + consistent top header bar
class AdaptiveAppShell extends StatefulWidget {
  final List<AdaptiveNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget body;
  final String currentTitle;
  final String? userRoleLabel;
  final String? userName;
  final List<AdaptiveWorkspaceShortcut> shortcuts;
  final Widget? floatingOverlay;

  const AdaptiveAppShell({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.body,
    required this.currentTitle,
    this.userRoleLabel,
    this.userName,
    this.shortcuts = const [],
    this.floatingOverlay,
  });

  @override
  State<AdaptiveAppShell> createState() => _AdaptiveAppShellState();
}

class _AdaptiveAppShellState extends State<AdaptiveAppShell> {
  bool _sidebarCollapsed = false;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final screen = ScreenSize.fromWidth(width);

    final Widget bodyWithOverlay = widget.floatingOverlay == null
        ? widget.body
        : Stack(
            children: [
              Positioned.fill(child: widget.body),
              widget.floatingOverlay!,
            ],
          );

    if (screen == ScreenSize.mobile) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: bodyWithOverlay,
        bottomNavigationBar: NavigationBar(
          selectedIndex: widget.selectedIndex,
          onDestinationSelected: widget.onDestinationSelected,
          backgroundColor: Colors.white,
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.1),
          indicatorColor: AppColors.secondaryLight,
          destinations: widget.destinations
              .map(
                (d) => NavigationDestination(
                  icon: Icon(d.icon),
                  selectedIcon: Icon(d.selectedIcon, color: AppColors.primary),
                  label: d.label,
                ),
              )
              .toList(),
        ),
      );
    }

    if (screen == ScreenSize.tablet) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: widget.selectedIndex,
                onDestinationSelected: widget.onDestinationSelected,
                backgroundColor: Colors.white,
                indicatorColor: AppColors.secondaryLight,
                labelType: NavigationRailLabelType.all,
                leading: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: AppLogo(size: 36, showText: false),
                ),
                destinations: widget.destinations
                    .map(
                      (d) => NavigationRailDestination(
                        icon: Icon(d.icon),
                        selectedIcon:
                            Icon(d.selectedIcon, color: AppColors.primary),
                        label: Text(d.label),
                      ),
                    )
                    .toList(),
              ),
              const VerticalDivider(width: 1, color: AppColors.borderLight),
              Expanded(child: bodyWithOverlay),
            ],
          ),
        ),
      );
    }

    // Desktop (> 1024px): Fixed collapsible sidebar + consistent top application bar
    final sidebarWidth = _sidebarCollapsed ? 80.0 : 252.0;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              width: sidebarWidth,
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  right: BorderSide(color: AppColors.borderLight),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: _sidebarCollapsed ? 12 : 18,
                      vertical: 16,
                    ),
                    child: Row(
                      children: [
                        const AppLogo(size: 34, showText: false),
                        if (!_sidebarCollapsed) ...[
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'KabadiSetu',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.primaryDark,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.borderLight),
                  const SizedBox(height: 10),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      children: [
                        for (var i = 0; i < widget.destinations.length; i++)
                          _SidebarItemTile(
                            label: widget.destinations[i].label,
                            icon: widget.selectedIndex == i
                                ? widget.destinations[i].selectedIcon
                                : widget.destinations[i].icon,
                            selected: widget.selectedIndex == i,
                            collapsed: _sidebarCollapsed,
                            onTap: () => widget.onDestinationSelected(i),
                          ),
                        if (widget.shortcuts.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: 12,
                              horizontal: 8,
                            ),
                            child: Divider(
                              height: 1,
                              color: AppColors.borderLight,
                            ),
                          ),
                          if (!_sidebarCollapsed)
                            const Padding(
                              padding: EdgeInsets.fromLTRB(10, 0, 10, 8),
                              child: Text(
                                'WORKSPACES',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          for (final shortcut in widget.shortcuts)
                            _SidebarShortcutTile(
                              shortcut: shortcut,
                              collapsed: _sidebarCollapsed,
                            ),
                        ],
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.borderLight),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: IconButton(
                      tooltip: _sidebarCollapsed
                          ? 'Expand sidebar'
                          : 'Collapse sidebar',
                      onPressed: () {
                        setState(
                          () => _sidebarCollapsed = !_sidebarCollapsed,
                        );
                      },
                      icon: Icon(
                        _sidebarCollapsed
                            ? Icons.keyboard_double_arrow_right
                            : Icons.keyboard_double_arrow_left,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  _DesktopTopBar(
                    title: widget.currentTitle,
                    userName: widget.userName,
                    userRoleLabel: widget.userRoleLabel,
                  ),
                  Expanded(child: bodyWithOverlay),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarItemTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  const _SidebarItemTile({
    required this.label,
    required this.icon,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppColors.secondaryLight : Colors.transparent;
    final fg = selected ? AppColors.primaryDark : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: collapsed ? label : '',
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 0 : 12,
                vertical: 11,
              ),
              child: collapsed
                  ? Center(child: Icon(icon, color: fg, size: 22))
                  : Row(
                      children: [
                        Icon(icon, color: fg, size: 21),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color: fg,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SidebarShortcutTile extends StatelessWidget {
  final AdaptiveWorkspaceShortcut shortcut;
  final bool collapsed;

  const _SidebarShortcutTile({
    required this.shortcut,
    required this.collapsed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: collapsed ? shortcut.label : '',
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: shortcut.onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 0 : 12,
                vertical: 9,
              ),
              child: collapsed
                  ? Center(
                      child: Icon(shortcut.icon, color: shortcut.color, size: 20),
                    )
                  : Row(
                      children: [
                        Icon(shortcut.icon, color: shortcut.color, size: 19),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            shortcut.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopTopBar extends StatelessWidget {
  final String title;
  final String? userName;
  final String? userRoleLabel;

  const _DesktopTopBar({
    required this.title,
    this.userName,
    this.userRoleLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: AppColors.borderLight),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          if (userRoleLabel != null && userRoleLabel!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.secondaryLight,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                userRoleLabel!,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
          if (userName != null && userName!.isNotEmpty) ...[
            const SizedBox(width: 12),
            Text(
              userName!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
