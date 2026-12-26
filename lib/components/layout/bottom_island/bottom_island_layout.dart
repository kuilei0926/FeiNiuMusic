import 'dart:math' as math;

/// 手机底部栏的几何：上层迷你播放卡片、下层标签栏。
/// 高度不含系统底部安全区，[occupiedHeight] 才把安全区算进去。
class BottomIslandLayout {
  static const List<int> _allDestinations = [0, 1, 2, 3, 4];

  /// 迷你播放卡片与标签栏之间的间距。
  static const double stackGap = 0;

  final List<int> navigationIndices;
  final bool playerVisible;
  final double navigationHeight;
  final double playerHeight;
  final double contentHeight;
  final double bottomGap;
  final double bottomInset;

  const BottomIslandLayout._({
    required this.navigationIndices,
    required this.playerVisible,
    required this.navigationHeight,
    required this.playerHeight,
    required this.contentHeight,
    required this.bottomGap,
    required this.bottomInset,
  });

  double get occupiedHeight =>
      contentHeight == 0 ? 0 : contentHeight + bottomGap + bottomInset;

  double scrollPadding({double contentGap = 24}) =>
      occupiedHeight + _nonNegative(contentGap, 'contentGap');

  factory BottomIslandLayout.resolve({
    required double width,
    double textScale = 1,
    double bottomInset = 0,
    bool safeAreaConsumed = false,
    bool hasNavigation = true,
    bool glassNavigation = false,
    bool showPlayer = true,
    bool isVisible = true,
    bool keyboardVisible = false,
    bool keepVisibleWithKeyboard = false,
    bool isLargeLayout = false,
  }) {
    _nonNegative(width, 'width');
    _nonNegative(bottomInset, 'bottomInset');
    if (!textScale.isFinite || textScale <= 0) {
      throw ArgumentError.value(textScale, 'textScale', 'Must be positive');
    }

    final hidden =
        !isVisible ||
        isLargeLayout ||
        width == 0 ||
        (keyboardVisible && !keepVisibleWithKeyboard);
    final navigation = hasNavigation && !hidden;
    final player = showPlayer && !hidden;
    final scale = math.max(1.0, textScale);
    // 标签栏：24 图标 + 标签一行 + 上下留白；播放器：两行文字 + 留白。
    final navHeight = navigation ? math.max(glassNavigation ? 56.0 : 52.0, 36 + 16 * scale) : 0.0;
    final playerHeight = player ? math.max(64.0, 32 + 32 * scale) : 0.0;
    final contentHeight = navigation && player
        ? playerHeight + stackGap + navHeight
        : math.max(navHeight, playerHeight);

    return BottomIslandLayout._(
      navigationIndices: navigation ? _allDestinations : const <int>[],
      playerVisible: player,
      navigationHeight: navHeight,
      playerHeight: playerHeight,
      contentHeight: contentHeight,
      // 系统手势条本身已留出底部空间；没有安全区时（实体导航键、横屏等）
      // 再抬一点，避免内容贴着屏幕边缘。
      bottomGap: contentHeight == 0
          ? 0
          : safeAreaConsumed || bottomInset == 0
          ? 8
          : 0,
      bottomInset: safeAreaConsumed ? 0 : bottomInset,
    );
  }

  static double _nonNegative(double value, String name) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError.value(value, name, 'Must be finite and non-negative');
    }
    return value;
  }
}
