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
  final WallpaperBlur? blur;

  const _WallpaperSurface({
    required this.frame,
    required this.box,
    this.blur,
    required super.child,
  });

  static _WallpaperSurface? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WallpaperSurface>();

  @override
  bool updateShouldNotify(_WallpaperSurface oldWidget) =>
      oldWidget.frame != frame || oldWidget.blur != blur;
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
  WallpaperBlur? _blur;
  int _blurToken = 0;
  ({ui.Image img, Offset focus, double sigma, Size size})? _blurKey;

  @override
  void initState() {
    super.initState();
    _apply(ref.read(wallpaperProvider));
    ref.listenManual(wallpaperProvider, (_, next) {
      setState(() => _apply(next));
    });
    ref.listenManual(
      themeSettingProvider.select((state) => state.wallpaper),
      (_, _) => _scheduleBlur(),
    );
  }

  @override
  void didUpdateWidget(WallpaperBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isEnabled == widget.isEnabled) return;
    _apply(ref.read(wallpaperProvider));
  }

  void _apply(WallpaperFrame? next) {
    final prev = _frame;
    final image = prev?.image;
    if (next == null || !widget.isEnabled) {
      image?.dispose();
      _frame = null;
      _clearBlur();
      _scheduleBlur();
      return;
    }
    final isSame = image != null && image.isCloneOf(next.image);
    if (!isSame) image?.dispose();
    final focusChanged = prev == null || prev.focus != next.focus;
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
    // 壁纸或焦点变化：先丢弃旧纹理，过渡期让 patch 走实时模糊回退，
    // 避免新背景 + 旧模糊纹理错配造成的 1~2 帧闪跳。
    if (!isSame || focusChanged) _clearBlur();
    _scheduleBlur();
  }

  void _clearBlur() {
    final old = _blur;
    _blurKey = null;
    _blur = null;
    _disposeBlurLater(old);
  }

  // 卡片/底栏实际使用的模糊 sigma（与 WallpaperScope.cardBlurSigmaOf 同门控）：
  // 无壁纸或卡片全不透明时不模糊，否则为 0-100% 映射到 maxCardBlur。
  double _blurSigma() {
    final opacity = ref.read(wallpaperProvider)?.opacity;
    if (opacity == null || opacity == 1) return 0;
    return ref.read(themeSettingProvider).wallpaper.cardBlurValue * maxCardBlur;
  }

  void _scheduleBlur() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncBlur();
    });
  }

  // 生成/复用唯一的预模糊纹理：key 不变则跳过；异步结果用 token 丢弃过期；
  // 旧图等下一帧重建应用新纹理后再释放，避免绘制已 dispose 的图。
  Future<void> _syncBlur() async {
    final frame = _frame;
    final size = _findBox()?.size ?? Size.zero;
    final sigma = _blurSigma();
    if (frame == null || sigma <= 0 || size.isEmpty) {
      final old = _blur;
      _blurKey = null;
      if (old != null) setState(() => _blur = null);
      _disposeBlurLater(old);
      return;
    }
    final key = (
      img: frame.image,
      focus: frame.focus,
      sigma: sigma,
      size: size,
    );
    final previous = _blurKey;
    if (previous != null &&
        identical(previous.img, key.img) &&
        previous.focus == key.focus &&
        previous.sigma == key.sigma &&
        previous.size == key.size) {
      return;
    }
    final token = ++_blurToken;
    _blurKey = key;
    final ui.Image image;
    try {
      image = await renderBlurredWallpaper(
        source: frame.image,
        backdropSize: size,
        focus: frame.focus,
        sigma: sigma,
        downscale: 0.5,
      );
    } catch (_) {
      // 源图可能被并发的壁纸切换释放；忽略本次，下一次变更会重新调度。
      return;
    }
    if (token != _blurToken || !mounted) {
      image.dispose();
      return;
    }
    final old = _blur;
    setState(() {
      _blur = WallpaperBlur(image: image, scale: 0.5, sigma: sigma);
    });
    _disposeBlurLater(old);
  }

  void _disposeBlurLater(WallpaperBlur? blur) {
    if (blur == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => blur.image.dispose());
  }

  RenderBox? _findBox() {
    final box = mounted ? context.findRenderObject() : null;
    return box is RenderBox ? box : null;
  }

  @override
  void dispose() {
    _frame?.image.dispose();
    _blur?.image.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleBlur();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final parent = widget.isEnabled ? null : _WallpaperSurface.of(context);
    return _WallpaperSurface(
      frame: frame ?? parent?.frame,
      box: parent?.box ?? _findBox,
      blur: _blur ?? parent?.blur,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (frame == null)
            const SizedBox.shrink()
          else
            RepaintBoundary(
              child: CustomPaint(painter: WallpaperPainter(frame)),
            ),
          widget.child,
        ],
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
      blur: isEnabled ? surface?.blur : null,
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
    return WallpaperGate(
      isEnabled: WallpaperScope.translucencyOf(context) != null,
      child: WallpaperPatch(
        radius: isPlain ? wallpaperFabRadius : _radius,
        // 悬浮按钮模糊跟随「导航栏/侧栏」模糊设置（对所有按钮样式生效）。
        blur: WallpaperScope.barBlurSigmaOf(context),
        child: isPlain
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
              ),
      ),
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
  final double blur;
  final bool useTexture;

  const WallpaperPatch({
    super.key,
    required this.radius,
    this.blur = 0,
    this.useTexture = true,
    super.child,
  });

  void _configure(BuildContext context, RenderWallpaperPatch renderObject) {
    final surface = _WallpaperSurface.of(context);
    renderObject
      ..frame = surface?.frame
      ..box = surface?.box
      ..radius = radius
      ..blur = blur
      ..useTexture = useTexture
      ..blurTexture = surface?.blur;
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

class RenderWallpaperPatch extends RenderProxyBox {
  WallpaperFrame? _frame;
  ValueGetter<RenderBox?>? _box;
  WallpaperBlur? _blurTexture;
  double _radius = 0;
  double _blur = 0;
  bool _useTexture = true;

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

  set blur(double value) {
    if (_blur == value) return;
    _blur = value;
    markNeedsPaint();
  }

  set blurTexture(WallpaperBlur? value) {
    if (identical(_blurTexture, value)) return;
    _blurTexture = value;
    markNeedsPaint();
  }

  set useTexture(bool value) {
    if (_useTexture == value) return;
    _useTexture = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final frame = _frame;
    final backdrop = _box?.call();
    if (frame != null && backdrop != null && backdrop.hasSize) {
      final canvas = context.canvas;
      // 用全局屏幕坐标 + 卡片两条边向量：同时得到位移(dx,dy)与祖先缩放(sx,sy)。
      // 这样在滚动位移、以及任何祖先缩放(如回弹 Transform、缩放动画)下，都能按
      // 「卡片当前在屏幕上的真实位置/大小」去固定壁纸纹理里取对应子矩形，避免错位。
      final g00 = localToGlobal(Offset.zero);
      final g10 = localToGlobal(Offset(size.width, 0));
      final g01 = localToGlobal(Offset(0, size.height));
      final backdropGlobal = backdrop.localToGlobal(Offset.zero);
      final dx = g00.dx - backdropGlobal.dx;
      final dy = g00.dy - backdropGlobal.dy;
      final sx = size.width <= 0 ? 1.0 : (g10.dx - g00.dx) / size.width;
      final sy = size.height <= 0 ? 1.0 : (g01.dy - g00.dy) / size.height;
      final backdropRect = Rect.fromLTWH(
        -dx,
        -dy,
        backdrop.size.width,
        backdrop.size.height,
      );
      final cardRect = offset & size;
      final texture = _blurTexture;
      canvas
        ..save()
        ..clipRSuperellipse(
          RSuperellipse.fromRectAndRadius(cardRect, Radius.circular(_radius)),
        );
      if (_blur > 0 && _useTexture && texture != null) {
        _paintTexture(canvas, texture, dx, dy, sx, sy, cardRect);
      } else {
        _paintRealtime(canvas, frame, backdropRect);
      }
      final stops = frame.stops;
      if (stops.isNotEmpty) {
        _paintStops(canvas, backdropRect, frame);
      }
      canvas.restore();
    }
    super.paint(context, offset);
  }

  // 预模糊纹理：从「整幅壁纸 cover-fit 后按 0.5 降采样」的纹理里，按卡片在屏幕上的
  // 真实位置与大小（含祖先缩放 sx/sy）取出对应子矩形，铺满卡片。每帧仅一次
  // drawImageRect（blit），无实时高斯。
  void _paintTexture(
    Canvas canvas,
    WallpaperBlur texture,
    double dx,
    double dy,
    double sx,
    double sy,
    Rect cardRect,
  ) {
    final k = texture.scale;
    final textureSize = Size(
      texture.image.width.toDouble(),
      texture.image.height.toDouble(),
    );
    final width = (size.width * k * sx)
        .abs()
        .clamp(0.0, textureSize.width)
        .toDouble();
    final height = (size.height * k * sy)
        .abs()
        .clamp(0.0, textureSize.height)
        .toDouble();
    if (width <= 0 || height <= 0) return;
    final left = (dx * k)
        .clamp(0.0, math.max(0.0, textureSize.width - width))
        .toDouble();
    final top = (dy * k)
        .clamp(0.0, math.max(0.0, textureSize.height - height))
        .toDouble();
    canvas.drawImageRect(
      texture.image,
      Rect.fromLTWH(left, top, width, height),
      cardRect,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  // 回退路径：纹理尚未生成时，沿用「整幅壁纸按背景原点对齐再裁剪」的绘制逻辑。
  void _paintRealtime(Canvas canvas, WallpaperFrame frame, Rect backdropRect) {
    final image = frame.image;
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    if (_blur > 0) {
      const downscale = 0.5;
      canvas.save();
      canvas.scale(1 / downscale);
      final scaled = Rect.fromLTWH(
        backdropRect.left * downscale,
        backdropRect.top * downscale,
        backdropRect.width * downscale,
        backdropRect.height * downscale,
      );
      final source = wallpaperSourceRect(imageSize, scaled.size, frame.focus);
      canvas.drawImageRect(
        image,
        source,
        scaled,
        Paint()
          ..filterQuality = FilterQuality.low
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: _blur * downscale,
            sigmaY: _blur * downscale,
            tileMode: TileMode.mirror,
          ),
      );
      canvas.restore();
    } else {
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
    }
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
