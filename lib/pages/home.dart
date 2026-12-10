import 'package:bett_box/common/common.dart';
import 'package:bett_box/enum/enum.dart';
import 'package:bett_box/models/models.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/state.dart';
import 'package:bett_box/widgets/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef OnSelected = void Function(int index);

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Map<int, FocusNode> _navFocusNodes = {};
  int _currentNavIndex = 0;

  FocusNode _getNavFocusNode(int index) {
    return _navFocusNodes.putIfAbsent(index, () => FocusNode());
  }

  void _requestNavFocus(int index) {
    if (!globalState.isAndroidTV) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _getNavFocusNode(index).requestFocus();
      }
    });
  }

  bool get isNavFocused => _navFocusNodes.values.any((node) => node.hasFocus);

  void focusNav() {
    if (!globalState.isAndroidTV || !mounted) return;
    _getNavFocusNode(_currentNavIndex).requestFocus();
  }

  @override
  void initState() {
    super.initState();
    if (globalState.isAndroidTV) {
      _requestNavFocus(0);
    }
  }

  @override
  void dispose() {
    for (final node in _navFocusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HomeBackScope(
      onTvBack: () {
        final currentPage = globalState.appState.pageLabel;
        final isNav = isNavFocused;

        if (isNav) {
          if (currentPage == PageLabel.dashboard) {
            return false;
          }
          globalState.appController.toPage(PageLabel.dashboard);
          return true;
        }

        focusNav();
        return true;
      },
      child: Consumer(
        builder: (context, ref, child) {
          final (isMobile, navigationItems, currentIndex) = ref.watch(
            navigationStateProvider.select(
              (state) => (
                state.viewMode == ViewMode.mobile,
                state.navigationItems,
                state.currentIndex,
              ),
            ),
          );
          final bottomNavigationBar = globalState.isAndroidTV
              ? _buildTVBottomNavBar(
                  context,
                  navigationItems: navigationItems,
                  currentIndex: currentIndex,
                )
              : GoogleBottomNavBar(
                  navigationItems: navigationItems,
                  selectedIndex: currentIndex,
                  onTabChange: (index) {
                    globalState.appController.toPage(
                      navigationItems[index].label,
                    );
                  },
                  onTabReselect: (index) {
                    globalState.appController.reselectPage(
                      navigationItems[index].label,
                    );
                  },
                );
          final tab =
              wallpaperTabs[navigationItems
                  .elementAtOrNull(currentIndex)
                  ?.label];
          final isTabShown = ref.watch(
            themeSettingProvider.select(
              (state) =>
                  tab == null || !state.wallpaper.hiddenPages.contains(tab),
            ),
          );
          if (child == null) {
            return const SizedBox();
          }
          Widget bodyWidget = child;
          if (isMobile && globalState.isAndroidTV) {
            bodyWidget = Column(
              children: [
                Expanded(
                  child: RepaintBoundary(
                    child: MediaQuery.removePadding(
                      removeBottom: true,
                      removeLeft: true,
                      removeRight: true,
                      context: context,
                      child: child,
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: MediaQuery.removePadding(
                    removeTop: true,
                    removeLeft: true,
                    removeRight: true,
                    context: context,
                    child: bottomNavigationBar,
                  ),
                ),
              ],
            );
          } else if (isMobile) {
            final pageContent = MediaQuery.removePadding(
              removeTop: false,
              removeBottom: false,
              removeLeft: true,
              removeRight: true,
              context: context,
              child: FloatingBottomBarScope(child: child),
            );
            final navBar = MediaQuery.removePadding(
              removeTop: true,
              removeBottom: false,
              removeLeft: true,
              removeRight: true,
              context: context,
              child: bottomNavigationBar,
            );
            bodyWidget = WallpaperBackdrop(
              child: Stack(
                children: [
                  // 卡片自绘模糊需每帧按卡片当前位置重算：此处不能再包 RepaintBoundary，
                  // 否则滚动/切换时卡片图层被缓存平移，模糊贴图会“冻结”不跟随背景。
                  Positioned.fill(child: pageContent),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: RepaintBoundary(
                      child: WallpaperGate(
                        isEnabled: isTabShown,
                        child: navBar,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }
          return Material(
            color: isMobile
                ? context.colorScheme.pageColor
                : Colors.transparent,
            child: bodyWidget,
          );
        },
        child: Consumer(
          builder: (_, ref, _) {
            final navigationItems = ref
                .watch(currentNavigationItemsStateProvider)
                .value;
            final isMobile = ref.watch(isMobileViewProvider);
            final keepAll =
                isMobile &&
                ref.watch(
                  appSettingProvider.select(
                    (state) => state.enableNavBarHapticFeedback,
                  ),
                );
            return _HomePageView(
              navigationItems: navigationItems,
              pageBuilder: (_, index) {
                final navigationItem = navigationItems[index];
                return _NavigationPage(
                  key: ValueKey(navigationItem.label),
                  item: navigationItem,
                  isMobile: isMobile,
                  keep: navigationItem.keep || keepAll,
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildTVBottomNavBar(
    BuildContext context, {
    required List<NavigationItem> navigationItems,
    required int currentIndex,
  }) {
    if (_currentNavIndex != currentIndex) {
      _currentNavIndex = currentIndex;
      _requestNavFocus(currentIndex);
    }

    return Container(
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainer,
        boxShadow: [
          BoxShadow(
            blurRadius: 20,
            color: Colors.black.withValues(alpha: 0.15),
          ),
        ],
      ),
      child: SafeArea(
        child: Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              final focusedIndex = navigationItems.indexWhere(
                (item) =>
                    _navFocusNodes[navigationItems.indexOf(item)]?.hasFocus ==
                    true,
              );
              if (focusedIndex > 0) {
                _getNavFocusNode(focusedIndex - 1).requestFocus();
                return KeyEventResult.handled;
              } else if (focusedIndex == 0) {
                return KeyEventResult.handled;
              }
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              final focusedIndex = navigationItems.indexWhere(
                (item) =>
                    _navFocusNodes[navigationItems.indexOf(item)]?.hasFocus ==
                    true,
              );
              if (focusedIndex >= 0 &&
                  focusedIndex < navigationItems.length - 1) {
                _getNavFocusNode(focusedIndex + 1).requestFocus();
                return KeyEventResult.handled;
              } else if (focusedIndex == navigationItems.length - 1) {
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: navigationItems.asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              final isSelected = index == currentIndex;
              final focusNode = _getNavFocusNode(index);
              return FocusTraversalOrder(
                order: NumericFocusOrder(index.toDouble()),
                child: AnimatedBuilder(
                  animation: focusNode,
                  builder: (context, child) {
                    final isFocused = focusNode.hasFocus;
                    return InkWell(
                      focusNode: focusNode,
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        if (isSelected) {
                          globalState.appController.reselectPage(item.label);
                          return;
                        }
                        globalState.appController.toPage(item.label);
                      },
                      child: Container(
                        constraints: const BoxConstraints(minWidth: 120),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 36,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? context.colorScheme.primary.withValues(
                                  alpha:
                                      context.colorScheme.brightness ==
                                          Brightness.light
                                      ? 0.20
                                      : 0.26,
                                )
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                          border: isFocused
                              ? Border.all(
                                  color: context.colorScheme.primary,
                                  width: 2,
                                )
                              : Border.all(color: Colors.transparent, width: 2),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconTheme(
                              data: IconThemeData(
                                color: isSelected
                                    ? context.colorScheme.primary
                                    : context.colorScheme.onSurfaceVariant,
                                size: 24,
                              ),
                              child:
                                  context.resolveIconWidget(item.icon) ??
                                  item.icon,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.label.localizedName,
                              style: TextStyle(
                                color: isSelected
                                    ? context.colorScheme.onSecondaryContainer
                                    : context.colorScheme.onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _NavigationPage extends ConsumerStatefulWidget {
  final NavigationItem item;
  final bool isMobile;
  final bool keep;

  const _NavigationPage({
    super.key,
    required this.item,
    required this.isMobile,
    required this.keep,
  });

  @override
  ConsumerState<_NavigationPage> createState() => _NavigationPageState();
}

class _NavigationPageState extends ConsumerState<_NavigationPage>
    with WidgetsBindingObserver {
  Widget? _view;
  bool _released = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _buildView(BuildContext context) {
    final view = widget.item.builder(context);
    if (!isWallpaperSupported) return view;
    return WallpaperPanel(page: wallpaperTabs[widget.item.label], child: view);
  }

  @override
  void didHaveMemoryPressure() {
    final isActive =
        ref.read(navigationStateProvider).pageLabel == widget.item.label;
    if (isActive || _released) return;
    setState(() => _released = true);
  }

  @override
  Widget build(BuildContext context) {
    final view = _view ??= _buildView(context);
    final isActive = ref.watch(
      navigationStateProvider.select(
        (state) => state.pageLabel == widget.item.label,
      ),
    );
    if (isActive) _released = false;
    return PageActivityScope(
      isActive: isActive,
      child: TickerMode(
        enabled: isActive,
        child: ExcludeFocus(
          excluding: !isActive,
          child: KeepScope(
            key: ValueKey(widget.item.label),
            keep: widget.keep && !_released,
            child: widget.isMobile
                ? view
                : Navigator(
                    key: ValueKey('${widget.item.label.name}_navigator'),
                    pages: [MaterialPage(child: view)],
                    onDidRemovePage: (_) {},
                  ),
          ),
        ),
      ),
    );
  }
}

class _HomePageView extends ConsumerStatefulWidget {
  final IndexedWidgetBuilder pageBuilder;
  final List<NavigationItem> navigationItems;

  const _HomePageView({
    required this.pageBuilder,
    required this.navigationItems,
  });

  @override
  ConsumerState createState() => _HomePageViewState();
}

class _HomePageViewState extends ConsumerState<_HomePageView> {
  late PageController _pageController;
  late final ProviderSubscription<PageLabel> _pageLabelSubscription;

  /// 是否使用 `IndexedStack` 常驻挂载全部 tab 页（见 [build]）。
  ///
  /// 仅手机端生效；桌面端与 Android TV 继续走原 `PageView` 分支（TV 的焦点/
  /// 内存/首帧行为保持不变，遥控器导航与返回栈逻辑不受影响）。
  bool get _useIndexedStack =>
      ref.read(isMobileViewProvider) && !globalState.isAndroidTV;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: _pageIndex, keepPage: false);
    _pageLabelSubscription = ref.listenManual(currentPageLabelProvider, (
      prev,
      next,
    ) {
      if (prev == next) return;
      final transition = _toPage(next);
      if (next != PageLabel.dashboard || system.isDesktop) return;
      transition.whenComplete(() {
        if (!mounted ||
            ref.read(currentPageLabelProvider) != PageLabel.dashboard) {
          return;
        }
        dashboardRefreshManager.triggerImmediateTick();
        globalState.appController.updateTraffic();
      });
    });
  }

  @override
  void didUpdateWidget(covariant _HomePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(
      [for (final item in oldWidget.navigationItems) item.label],
      [for (final item in widget.navigationItems) item.label],
    )) {
      _toPage(ref.read(currentPageLabelProvider));
    }
  }

  int get _pageIndex => _indexOf(globalState.appState.pageLabel);

  int _indexOf(PageLabel pageLabel) {
    final label = shownPageLabelOf(pageLabel, widget.navigationItems);
    return widget.navigationItems.indexWhere((item) => item.label == label);
  }

  Future<void> _toPage(PageLabel pageLabel) async {
    FrameProbe.mark('tab:${pageLabel.name}');
    final index = _indexOf(pageLabel);
    if (index == -1) return;
    if (!globalState.isAndroidTV) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (_useIndexedStack) {
      // 手机端走 IndexedStack：页面索引完全由 currentPageLabelProvider 驱动，
      // 切页是「瞬时切 index」（[build] 里 watch 到即重建），不需要也没有
      // PageController 过渡动画，因此这里只做埋点与焦点收尾。
      return;
    }
    // 桌面端 / Android TV：PageView 不能靠状态驱动滚动，仍需把控制器挪到目标页。
    if (!_pageController.hasClients) return;
    _pageController.jumpToPage(index);
  }

  @override
  void dispose() {
    _pageLabelSubscription.close();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pageIndex = _indexOf(ref.watch(currentPageLabelProvider));
    final index = pageIndex < 0 ? 0 : pageIndex;
    if (_useIndexedStack) {
      // 手机端：一次性构建全部 tab 页并常驻挂载（IndexedStack 只绘制当前页）。
      //
      // 之前用 PageView.builder 懒加载，切到某个 tab 时才 build/layout/paint 该页：
      // 页内 CommonCard 的 BackdropFilter.grouped 图层在「切页那一帧」才第一次
      // 进入场景，此时该页的模糊层/几何/背景捕获都还是首帧状态 → 先清晰（或空白）
      // 一帧才出现模糊。改为 IndexedStack 后所有页面在启动时就完成 build+layout
      // 并保持挂载，任何页面被切到的那一帧都不是它的「首帧」，模糊首帧即生效。
      //
      // 非活动页由 IndexedStack 自身跳过绘制/命中/语义；这里保留每页的
      // PageActivityScope / TickerMode / ExcludeFocus / KeepScope 语义不变。
      return IndexedStack(
        index: index,
        sizing: StackFit.expand,
        children: [
          for (var i = 0; i < widget.navigationItems.length; i++)
            widget.pageBuilder(context, i),
        ],
      );
    }
    // 桌面端 / Android TV 保持原有 PageView 行为。
    if (!_pageController.hasClients && _pageController.initialPage != index) {
      _pageController.dispose();
      _pageController = PageController(initialPage: index, keepPage: false);
    }
    return PageView.builder(
      controller: _pageController,
      physics: const NeverScrollableScrollPhysics(),
      scrollBehavior: ScrollConfiguration.of(context)
          .copyWith(scrollbars: false),
      itemCount: widget.navigationItems.length,
      itemBuilder: (context, index) {
        final page = widget.pageBuilder(context, index);
        return SlideSnapshot(
          key: page.key,
          controller: _pageController,
          position: index,
          child: page,
        );
      },
    );
  }
}

class HomeBackScope extends ConsumerWidget {
  final Widget child;
  final bool Function()? onTvBack;

  const HomeBackScope({super.key, required this.child, this.onTvBack});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (system.isAndroid) {
      final backBlock = ref.watch(backBlockProvider);
      final currentPage = ref.watch(currentPageLabelProvider);
      final rootPageLabels = ref.watch(
        currentNavigationItemsStateProvider.select(
          (state) => state.value.map((item) => item.label).toSet(),
        ),
      );
      final morePageLabels = ref.watch(
        moreToolsSelectorStateProvider.select(
          (state) => state.navigationItems.map((item) => item.label).toSet(),
        ),
      );
      final isCurrentRootPage = rootPageLabels.contains(currentPage);

      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || backBlock) return;
          if (!routeIdleObserver.isSettled) {
            commonPrint.debug('Back ignored during transition');
            return;
          }
          final navigatorState = globalState.navigatorKey.currentState;

          if (globalState.isAndroidTV) {
            final tvBack = onTvBack;
            if (tvBack != null && tvBack()) return;
          }

          if (!isCurrentRootPage) {
            globalState.appController.toPage(
              morePageLabels.contains(currentPage)
                  ? PageLabel.tools
                  : PageLabel.dashboard,
            );
            return;
          }
          if (navigatorState != null && navigatorState.canPop()) {
            navigatorState.pop();
            return;
          }
          await globalState.appController.handleBackOrExit();
        },
        child: child,
      );
    }
    return child;
  }
}
