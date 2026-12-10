import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bett_box/common/common.dart';
import 'package:bett_box/common/theme.dart';
import 'package:bett_box/enum/enum.dart';
import 'package:bett_box/providers/providers.dart';
import 'package:bett_box/state.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class WallpaperScope extends ConsumerWidget {
  final bool isEnabled;
  final Widget child;

  const WallpaperScope({super.key, this.isEnabled = true, required this.child});

  static double? opacityOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperOpacity>()?.opacity;

  static double? translucencyOf(BuildContext context) {
    final opacity = opacityOf(context);
    return opacity == 1 ? null : opacity;
  }

  static double cardBlurOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_WallpaperOpacity>()
          ?.cardBlur ??
      0;

  // 卡片/底栏实际使用的模糊 sigma（仅在有壁纸、且卡片非全不透明时生效）。
  static double barBlurOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_WallpaperOpacity>()
          ?.barBlur ??
      0;

  static double cardBlurSigmaOf(BuildContext context) {
    if (translucencyOf(context) == null) return 0;
    return (cardBlurOf(context) * maxCardBlur).clamp(0, maxCardBlur);
  }

  static double barBlurSigmaOf(BuildContext context) {
    if (translucencyOf(context) == null) return 0;
    return (barBlurOf(context) * maxBarBlur).clamp(0, maxBarBlur);
  }

  static BorderSide borderSideOf(ColorScheme colorScheme) => BorderSide(
    color: colorScheme.brightness == Brightness.light
        ? colorScheme.surfaceContainerLowest.withValues(alpha: 0.55)
        : colorScheme.onSurface.withValues(alpha: 0.10),
    width: 0.8,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opacity = ref.watch(
      wallpaperProvider.select((state) => isEnabled ? state?.opacity : null),
    );
    final cardBlur = ref.watch(
      themeSettingProvider.select(
        (state) => isEnabled ? state.wallpaper.cardBlurValue : 0.0,
      ),
    );
    final barBlur = ref.watch(
      themeSettingProvider.select(
        (state) => isEnabled ? state.wallpaper.barBlurValue : 0.0,
      ),
    );
    final colorScheme = context.colorScheme;
    final fabTheme = Theme.of(context).floatingActionButtonTheme;
    return _WallpaperOpacity(
      opacity: opacity,
      cardBlur: cardBlur,
      barBlur: barBlur,
      child: FloatingActionButtonTheme(
        data: opacity == null || opacity == 1
            ? fabTheme
            : fabTheme.copyWith(
                backgroundColor: colorScheme.cardColor.withValues(
                  alpha: opacity,
                ),
                foregroundColor: colorScheme.primary,
                elevation: 0,
                focusElevation: 0,
                hoverElevation: 0,
                highlightElevation: 0,
                disabledElevation: 0,
                shape: tvFabShape(
                  RoundedSuperellipseBorder(
                    borderRadius: BorderRadius.circular(wallpaperFabRadius),
                    side: borderSideOf(colorScheme),
                  ),
                  colorScheme,
                ),
              ),
        child: child,
      ),
    );
  }
}

class _WallpaperOpacity extends InheritedWidget {
  final double? opacity;
  final double cardBlur;
  final double barBlur;

  const _WallpaperOpacity({
    required this.opacity,
    required this.cardBlur,
    required this.barBlur,
    required super.child,
  });

  @override
  bool updateShouldNotify(_WallpaperOpacity oldWidget) =>
      oldWidget.opacity != opacity ||
      oldWidget.cardBlur != cardBlur ||
      oldWidget.barBlur != barBlur;
}

class _WallpaperSurface extends InheritedWidget {
  final WallpaperFrame? frame;
  final ValueGetter<RenderBox?> box;

  const _WallpaperSurface({
    required this.frame,
    required this.box,
    required super.child,
  });

  static _WallpaperSurface? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperSurface>();

  @override
  bool updateShouldNotify(_WallpaperSurface oldWidget) =>
      oldWidget.frame != frame;
}

class WallpaperBackdrop extends ConsumerStatefulWidget {
  final bool isEnabled;
  final Widget child;

  const WallpaperBackdrop({
    super.key,
    this.isEnabled = true,
    required this.child,
  });

  static double? navBarOpacityOf(BuildContext context) =>
      _WallpaperSurface.of(context)?.frame?.navBar;

  @override
  ConsumerState<WallpaperBackdrop> createState() => _WallpaperBackdropState();
}

class _WallpaperBackdropState extends ConsumerState<WallpaperBackdrop> {
  WallpaperFrame? _frame;

  /// 本组 BackdropGroup 的稳定 key：**必须**在 State 生命周期内保持不变。
  ///
  /// `BackdropGroup` 构造器在未传 backdropKey 时会 `backdropKey ?? BackdropKey()`
  /// 新建一个 —— 若这里不显式传入，每次本 State rebuild（壁纸帧/透明度/窗口尺寸等
  /// 变化都会触发）就会换 key，`updateShouldNotify` 变为 true，整页所有
  /// `BackdropFilter.grouped` 的 backdrop 捕获全部失效一帧 → 全页模糊闪一下。
  final BackdropKey _backdropKey = BackdropKey();

  @override
  void initState() {
    super.initState();
    _apply(ref.read(wallpaperProvider));
    ref.listenManual(wallpaperProvider, (_, next) {
      setState(() => _apply(next));
    });
  }

  @override
  void didUpdateWidget(WallpaperBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isEnabled == widget.isEnabled) return;
    _apply(ref.read(wallpaperProvider));
  }

  void _apply(WallpaperFrame? next) {
    final image = _frame?.image;
    if (next == null || !widget.isEnabled) {
      image?.dispose();
      _frame = null;
      return;
    }
    final isSame = image != null && image.isCloneOf(next.image);
    if (!isSame) image?.dispose();
    _frame = (
      image: isSame ? image : next.image.clone(),
      focus: next.focus,
      page: next.page,
      stops: next.stops,
      title: next.title,
      opacity: next.opacity,
      sidebar: next.sidebar,
      navBar: next.navBar,
      veil: next.veil,
      floors: next.floors,
    );
  }

  RenderBox? _findBox() {
    final box = mounted ? context.findRenderObject() : null;
    return box is RenderBox ? box : null;
  }

  @override
  void dispose() {
    _frame?.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final parent = widget.isEnabled ? null : _WallpaperSurface.of(context);
    return _WallpaperSurface(
      frame: frame ?? parent?.frame,
      box: parent?.box ?? _findBox,
      // 壁纸 + 内容共享同一 BackdropGroup：壁纸在本组子树内、先于卡片/按钮绘制，
      // 卡片/按钮/底栏的 BackdropFilter.grouped 便以真实壁纸为 backdrop 实时模糊
      // （Flutter 官方对 Haze 的等价方案）。
      // backdropKey 用 State 内恒定值，避免每次 rebuild 换 key 导致全页模糊闪一帧。
      child: BackdropGroup(
        backdropKey: _backdropKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (frame == null)
              const SizedBox.shrink()
            else
              CustomPaint(painter: WallpaperPainter(frame)),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class WallpaperGate extends StatelessWidget {
  final bool isEnabled;
  final Widget child;

  const WallpaperGate({
    super.key,
    required this.isEnabled,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final surface = _WallpaperSurface.of(context);
    return _WallpaperSurface(
      frame: isEnabled ? surface?.frame : null,
      box: surface?.box ?? () => null,
      child: child,
    );
  }
}

class WallpaperFab extends ConsumerWidget {
  static const _radius = 28.0;

  final Widget child;

  const WallpaperFab({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPlain = ref.watch(
      themeSettingProvider.select(
        (state) =>
            state.actionStyle == ActionStyle.plain ||
            state.actionStyle == ActionStyle.group,
      ),
    );
    final theme = FloatingActionButtonTheme.of(context);
    final side = switch (theme.shape) {
      final OutlinedBorder shape => shape.side,
      _ => BorderSide.none,
    };
    final radius = isPlain ? wallpaperFabRadius : _radius;
    final sigma = WallpaperScope.barBlurSigmaOf(context);
    Widget content = isPlain
        ? child
        : FloatingActionButtonTheme(
            data: theme.copyWith(
              shape: tvFabShape(
                RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(_radius),
                  side: side,
                ),
                context.colorScheme,
              ),
            ),
            child: child,
          );
    if (sigma > 0) {
      // sigma>0 时只用 grouped 真模糊，不再额外叠一层清晰 WallpaperPatch 底图，
      // 避免清晰底与模糊层边界不一致导致的“清晰环/模糊光圈”。
      return ClipRSuperellipse(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter.grouped(
          filter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.mirror,
          ),
          child: content,
        ),
      );
    }
    return WallpaperGate(
      isEnabled: WallpaperScope.translucencyOf(context) != null,
      child: WallpaperPatch(radius: radius, child: content),
    );
  }
}

class WallpaperPainter extends CustomPainter {
  final WallpaperFrame frame;

  const WallpaperPainter(this.frame);

  @override
  void paint(Canvas canvas, Size size) =>
      paintWallpaper(canvas, Offset.zero & size, frame);

  @override
  bool shouldRepaint(WallpaperPainter oldDelegate) =>
      oldDelegate.frame != frame;
}

class WallpaperMistPainter extends CustomPainter {
  static const _columns = 24;
  static const _rows = 36;
  static const _solidShare = 0.12;
  static const _menuExtent = 300.0;
  static const _footerExtent = 60.0;
  static const _transition = 180.0;
  static const _restShare = 0.55;

  final List<Color> colors;

  const WallpaperMistPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || colors.length < 2) return;
    const stride = _columns + 1;
    final vertices = ui.Vertices(
      ui.VertexMode.triangles,
      [
        for (var row = 0; row <= _rows; row++)
          for (var column = 0; column <= _columns; column++)
            Offset(size.width * column / _columns, size.height * row / _rows),
      ],
      colors: [
        for (var row = 0; row <= _rows; row++)
          ..._rowOf(row / _rows, size.height),
      ],
      indices: [
        for (var row = 0; row < _rows; row++)
          for (
            var index = row * stride;
            index < row * stride + _columns;
            index++
          ) ...[
            ...[index, index + 1, index + stride],
            ...[index + 1, index + stride + 1, index + stride],
          ],
      ],
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }

  List<Color> _rowOf(double position, double height) {
    final index = position * (colors.length - 1);
    final from = colors[index.floor()];
    final color = Color.lerp(from, colors[index.ceil()], index % 1) ?? from;
    final y = position * height;
    final menu = 1 - _ease((y - _menuExtent) / _transition);
    final footer = 1 - _ease((height - _footerExtent - y) / _transition);
    final share = _restShare + (1 - _restShare) * math.max(menu, footer);
    return [
      for (var column = 0; column <= _columns; column++)
        color.withValues(
          alpha:
              color.a *
              share *
              (1 -
                  _ease((column / _columns - _solidShare) / (1 - _solidShare))),
        ),
    ];
  }

  double _ease(double value) {
    final t = value.clamp(0.0, 1.0);
    return t * t * t * (t * (t * 6 - 15) + 10);
  }

  @override
  bool shouldRepaint(WallpaperMistPainter oldDelegate) =>
      oldDelegate.colors != colors;
}

class WallpaperPatch extends SingleChildRenderObjectWidget {
  final double radius;

  const WallpaperPatch({super.key, required this.radius, super.child});

  void _configure(BuildContext context, RenderWallpaperPatch renderObject) {
    final surface = _WallpaperSurface.of(context);
    renderObject
      ..frame = surface?.frame
      ..box = surface?.box
      ..radius = radius;
  }

  @override
  RenderObject createRenderObject(BuildContext context) {
    final renderObject = RenderWallpaperPatch();
    _configure(context, renderObject);
    return renderObject;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderWallpaperPatch renderObject,
  ) => _configure(context, renderObject);
}

/// 在圆角区域内铺一块与背景严格对齐的「清晰」壁纸切片（供底栏/FAB/按钮兜底底图）。
/// 实时模糊由外层 [BackdropFilter.grouped] 完成，这里不再做任何模糊。
class RenderWallpaperPatch extends RenderProxyBox {
  WallpaperFrame? _frame;
  ValueGetter<RenderBox?>? _box;
  double _radius = 0;

  set frame(WallpaperFrame? value) {
    if (_frame == value) return;
    _frame = value;
    markNeedsPaint();
  }

  set box(ValueGetter<RenderBox?>? value) {
    if (_box == value) return;
    _box = value;
    markNeedsPaint();
  }

  set radius(double value) {
    if (_radius == value) return;
    _radius = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final frame = _frame;
    final backdrop = _box?.call();
    if (frame != null && backdrop != null && backdrop.hasSize) {
      final canvas = context.canvas;
      final origin = localToGlobal(Offset.zero, ancestor: backdrop);
      final backdropRect = (offset - origin) & backdrop.size;
      final image = frame.image;
      final imageSize = Size(image.width.toDouble(), image.height.toDouble());
      canvas
        ..save()
        ..clipRSuperellipse(
          RSuperellipse.fromRectAndRadius(
            offset & size,
            Radius.circular(_radius),
          ),
        );
      final source = wallpaperSourceRect(
        imageSize,
        backdropRect.size,
        frame.focus,
      );
      canvas.drawImageRect(
        image,
        source,
        backdropRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
      final stops = frame.stops;
      if (stops.isNotEmpty) {
        _paintStops(canvas, backdropRect, frame);
      }
      canvas.restore();
    }
    super.paint(context, offset);
  }

  void _paintStops(Canvas canvas, Rect rect, WallpaperFrame frame) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomLeft,
          [
            for (final stop in frame.stops)
              frame.page.withValues(alpha: stop.alpha),
          ],
          [for (final stop in frame.stops) stop.at],
        ),
    );
  }
}

abstract interface class WallpaperTarget {
  WallpaperPage get wallpaperPage;
}

mixin WallpaperToolsTarget implements WallpaperTarget {
  @override
  WallpaperPage get wallpaperPage => WallpaperPage.tools;
}

mixin WallpaperProxiesTarget implements WallpaperTarget {
  @override
  WallpaperPage get wallpaperPage => WallpaperPage.proxies;
}

mixin WallpaperProfilesTarget implements WallpaperTarget {
  @override
  WallpaperPage get wallpaperPage => WallpaperPage.profiles;
}

mixin WallpaperEditorTarget implements WallpaperTarget {
  @override
  WallpaperPage get wallpaperPage => WallpaperPage.editor;
}

mixin WallpaperConnectionsTarget implements WallpaperTarget {
  @override
  WallpaperPage get wallpaperPage => WallpaperPage.connections;
}

class WallpaperPanel extends ConsumerWidget {
  final WallpaperPage? page;
  final Widget child;

  const WallpaperPanel({super.key, this.page, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page =
        this.page ??
        switch (child) {
          WallpaperTarget(:final wallpaperPage) => wallpaperPage,
          _ => WallpaperPage.settings,
        };
    final isTab = WallpaperPage.tabs.contains(page);
    final isMobileView = ref.watch(isMobileViewProvider);
    final isShown = ref.watch(
      themeSettingProvider.select(
        (state) => !state.wallpaper.hiddenPages.contains(page),
      ),
    );
    final veil = ref.watch(wallpaperProvider.select((state) => state?.veil));
    final alpha = switch (isShown) {
      true => isTab || page == WallpaperPage.toolbox ? 0.0 : veil ?? 0,
      false => isMobileView ? 0.0 : 1.0,
    };
    final body = WallpaperScope(
      isEnabled: isShown,
      child: WallpaperVeil(
        alpha: veil == null ? 0 : alpha,
        isRounded: system.isDesktop && !isMobileView,
        child: child,
      ),
    );
    if (isTab) return body;
    return WallpaperBackdrop(isEnabled: isShown && isMobileView, child: body);
  }
}

class WallpaperVeil extends StatelessWidget {
  final double alpha;
  final bool isRounded;
  final Widget child;

  const WallpaperVeil({
    super.key,
    required this.alpha,
    required this.isRounded,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: alpha == 0
          ? const BoxDecoration()
          : BoxDecoration(
              color: context.colorScheme.pageColor.withValues(alpha: alpha),
              borderRadius: isRounded
                  ? const BorderRadius.only(
                      topLeft: Radius.circular(wallpaperPanelRadius),
                    )
                  : null,
            ),
      child: child,
    );
  }
}

class WallpaperHost extends ConsumerStatefulWidget {
  final Widget child;

  const WallpaperHost({super.key, required this.child});

  @override
  ConsumerState<WallpaperHost> createState() => _WallpaperHostState();
}

class _WallpaperHostState extends ConsumerState<WallpaperHost>
    with WidgetsBindingObserver {
  static const _firstFrameLimit = Duration(milliseconds: 400);
  static const _blendHeight = 24.0;
  Timer? _firstFrameTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    globalState.backgroundMode.addListener(_restore);
    if (isWallpaperSupported &&
        ref.read(themeSettingProvider).wallpaper.file != null &&
        ref.read(wallpaperProvider) == null) {
      WidgetsBinding.instance.deferFirstFrame();
      _firstFrameTimer = Timer(_firstFrameLimit, _releaseFirstFrame);
    }
    ref.listenManual(
      themeSettingProvider.select((state) => state.wallpaper),
      (_, _) => _update(),
    );
  }

  @override
  void didHaveMemoryPressure() {
    if (!system.isAndroid || !globalState.backgroundMode.value) return;
    unawaited(ref.read(wallpaperProvider.notifier).setReduced(true));
  }

  void _restore() {
    if (globalState.backgroundMode.value) return;
    unawaited(ref.read(wallpaperProvider.notifier).setReduced(false));
  }

  void _releaseFirstFrame() {
    final timer = _firstFrameTimer;
    if (timer == null) return;
    timer.cancel();
    _firstFrameTimer = null;
    WidgetsBinding.instance.allowFirstFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  WallpaperRequest? _request() {
    if (!isWallpaperSupported) return null;
    final props = ref.read(themeSettingProvider).wallpaper;
    final window = MediaQuery.sizeOf(context);
    final size = wallpaperAreaOf(window);
    if (props.file == null) return null;
    return (
      props: props,
      scheme: ref.read(genColorSchemeProvider(Theme.of(context).brightness)),
      size: size,
      ratio: MediaQuery.devicePixelRatioOf(context),
      head: wallpaperHeadOf(window, MediaQuery.viewPaddingOf(context).top),
      blend: window.height > size.height ? _blendHeight / size.height : 0,
    );
  }

  Future<void> _update() async {
    if (MediaQuery.sizeOf(context).isEmpty) return;
    final request = _request();
    await Future<void>.value();
    if (!mounted) return;
    await ref.read(wallpaperProvider.notifier).update(request);
    _releaseFirstFrame();
  }

  @override
  void dispose() {
    _releaseFirstFrame();
    globalState.backgroundMode.removeListener(_restore);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class WallpaperLabel extends StatelessWidget {
  final Widget child;

  const WallpaperLabel({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final opacity = WallpaperScope.opacityOf(context);
    if (opacity == null) return child;
    return CustomPaint(
      painter: _WallpaperLabelPainter(
        context.colorScheme.cardColor.withValues(alpha: opacity),
        WallpaperScope.borderSideOf(context.colorScheme),
      ),
      child: child,
    );
  }
}

class _WallpaperLabelPainter extends CustomPainter {
  static const _maxRadius = 14.0;

  final Color color;
  final BorderSide side;

  const _WallpaperLabelPainter(this.color, this.side);

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Rect.fromLTWH(-8, -3, size.width + 16, size.height + 6);
    final shape = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(math.min(bounds.height / 2, _maxRadius)),
    );
    canvas
      ..drawRRect(shape, Paint()..color = color)
      ..drawRRect(shape.deflate(side.width / 2), side.toPaint());
  }

  @override
  bool shouldRepaint(_WallpaperLabelPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.side != side;
}
