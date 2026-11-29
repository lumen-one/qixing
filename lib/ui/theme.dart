import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

/// 视觉规范（ui-interaction.md §8）：**2014 年那版 Material Design**
/// （[决议](docs/decisions/2026-11-29-material-design-1.md)）——数字纸、
/// 分层阴影、印刷式排版。
///
/// 与原来那套 M3 写法的差别只有三条，但每条都影响全局：
///
/// 1. **配色是三元组，不是种子**。`ColorScheme.fromSeed` 算出来的主色只用一次
///    （取它那套 surface 角色的缺省值），其余角色全部手工填：`primary` 管面板头
///    与主结构、`accent`（亮色 A200）只管 FAB 与选中态、`surface` 是纸、`onSurface`
///    是墨。种子算出的主色偏浅，托白字发虚——这是原来最难看的一处。
/// 2. **几何回到 2dp**。卡片 / 按钮 / 输入框 / 对话框一律 2dp 圆角，圆形元素保持
///    全圆。层级只由阴影表达：`surfaceTint` 全透明，M3 的染色层级在这个面板上
///    只会把相邻面积糊成一片。
/// 3. **排版是固定六档**：caption 12 / body2 13 / body1 14 / subhead 16 / title 20 /
///    display 34。原来 10.5–13px 的混排折叠到这几档，行高按印刷品收紧。
///
/// 组件大量使用 [AppColors.primary]（进程内当前主色，由装配点按设置在启动与
/// 切换时调用 [AppColors.applyPreset]），切换后整体重建即可生效。
enum AppThemePreset {
  /// 靛蓝 500 + 粉 A200：Google 自家演示里用得最多的一组。
  indigo('indigo', '靛蓝',
      primary: Color(0xFF3F51B5),
      primaryDark: Color(0xFF303F9F),
      accent: Color(0xFFFF4081),
      startLight: Color(0xFF5C6BC0),
      startDark: Color(0xFF7986CB),
      deadlineLight: Color(0xFFC2185B),
      deadlineDark: Color(0xFFF06292)),

  /// 青绿 + 琥珀。500 级托不住白字（3.1:1），面板头取 700。
  teal('teal', '青绿',
      primary: Color(0xFF00796B),
      primaryDark: Color(0xFF00695C),
      accent: Color(0xFFFFD740),
      startLight: Color(0xFF00897B),
      startDark: Color(0xFF4DB6AC),
      deadlineLight: Color(0xFFEF6C00),
      deadlineDark: Color(0xFFFFB74D)),

  /// 深橙 + 蓝 A200。保品牌橙：Orange 800 托白字 4.6:1，是橙系里最浅的合格档。
  ///
  /// 截止色取青绿不取靛蓝：靛蓝在满屏橙里像可点的链接，青绿是橙的补色、
  /// 又离"逾期红"足够远，三颗点（开始 / 截止 / 完成）在灰度里也分得开。
  orange('orange', '深橙',
      primary: Color(0xFFEF6C00),
      primaryDark: Color(0xFFE65100),
      accent: Color(0xFF448AFF),
      startLight: Color(0xFFE65100),
      startDark: Color(0xFFFFB74D),
      deadlineLight: Color(0xFF00695C),
      deadlineDark: Color(0xFF4DB6AC));

  const AppThemePreset(
    this.id,
    this.label, {
    required this.primary,
    required this.primaryDark,
    required this.accent,
    required this.startLight,
    required this.startDark,
    required this.deadlineLight,
    required this.deadlineDark,
  });

  final String id;
  final String label;

  /// 主色（500 级，橙这套是 800）：面板头、按钮、编号、选中高亮。
  final Color primary;

  /// 主色的深档（700 级）：按下态、状态栏。
  final Color primaryDark;

  /// 强调色（A200）：**只给 FAB 与选中态**。压在纸上做正文太刺眼，
  /// 正文式的强调一律用 [primary]。
  final Color accent;

  /// 日历格子里的开始色（浅色底 / 深色底）。见 [CalendarDotColors]。
  final Color startLight;
  final Color startDark;

  /// 日历格子里的截止色（浅色底 / 深色底）。
  final Color deadlineLight;
  final Color deadlineDark;

  /// 当前明暗下的那三颗点（日历弹窗消费）。
  CalendarDotColors dotsFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return CalendarDotColors(
      start: dark ? startDark : startLight,
      deadline: dark ? deadlineDark : deadlineLight,
      done: dark ? CalendarDotColors.doneDark : CalendarDotColors.doneLight,
    );
  }

  /// 当前明暗下的记录段四色（主线记录页消费），见 [MainlineBandColors]。
  List<Color> bandsFor(Brightness brightness) =>
      MainlineBandColors.of(brightness, this);

  static AppThemePreset fromId(String? id) => AppThemePreset.values.firstWhere(
        (p) => p.id == id,
        orElse: () => AppThemePreset.orange,
      );
}

/// 明暗模式（§8）：**跟随系统（默认）/ 浅色 / 深黑**，一组三选一。
///
/// 与 [AppThemePreset] 正交：预设换**主色与强调色**，明暗换**中性底与明度**。
/// 设置里存 id（`settings.json` 的 `theme_mode`），枚举与 [themeMode] 映射
/// 都在这里——application 层只看见字符串，同 [AppThemePreset] 的模式。
enum AppThemeMode {
  system('system', '跟随系统'),
  light('light', '浅色'),
  dark('dark', '深黑');

  const AppThemeMode(this.id, this.label);

  final String id;
  final String label;

  static AppThemeMode fromId(String? id) => AppThemeMode.values.firstWhere(
        (m) => m.id == id,
        orElse: () => AppThemeMode.system,
      );

  /// 映射成 Flutter 的 ThemeMode（两个引擎的 MaterialApp 消费它）。
  ThemeMode get themeMode => switch (this) {
        AppThemeMode.system => ThemeMode.system,
        AppThemeMode.light => ThemeMode.light,
        AppThemeMode.dark => ThemeMode.dark,
      };
}

class AppColors {
  /// 当前主色（主题预设的 primary）；默认深橙。
  static Color primary = AppThemePreset.orange.primary;

  /// 当前强调色（A200）：只给 FAB 与选中态。
  static Color accent = AppThemePreset.orange.accent;

  /// 当前预设：日历的点色板要从它取（[AppThemePreset.dotsFor]）。
  static AppThemePreset preset = AppThemePreset.orange;

  /// 逾期红（MD1 的 Red 700）——状态语义，不随预设变化。
  ///
  /// 不能跟主色同族：主橙 #EF6C00 与原来的 #D84315 只差 15° 色相，灰度下几乎同色，
  /// 截图里"编号 1"和逾期圆点看着是一个颜色。Red 700 拉开到 40°，托白字 5.9:1。
  static const Color overdue = Color(0xFFD32F2F);

  /// 逾期红的**暗色提亮变体**（§8）：同一个"逾期"语义，在深色底上换亮一档
  /// （Red 200），小字徽标对暖深褐底的对比度约 8:1。语义色"不随预设变"与
  /// "随明暗提亮"是两回事——前者防装饰性漂移，后者保可读性。
  static const Color overdueOnDark = Color(0xFFEF9A9A);

  /// 当前明暗下的逾期色：徽标 / 圆点 / 组头统一走这里，别直接引 [overdue]。
  static Color overdueFor(Brightness brightness) =>
      brightness == Brightness.dark ? overdueOnDark : overdue;

  /// 开始型的标记橙（列表组头、编排时间轴用它）——状态语义，不随预设变化。
  /// 列表行右端那一签不走这颗色，它取日历点色板（§8：那颗要跟着预设换）。
  static const Color timeBadge = Color(0xFFF57C00);

  /// 纸白底（浅色）。
  static const Color paper = Color(0xFFFAF7F2);

  /// 卡（浅色）：MD1 的白卡，压在纸上一档。
  static const Color cardLight = Color(0xFFFFFFFF);

  /// 深灰底（暖深褐）。
  static const Color darkSurface = Color(0xFF1E1B18);

  static const Color darkCard = Color(0xFF2A2622);

  /// 墨色：MD1 的正文色是 87% 黑，这里换成暖调的两个值。
  static const Color inkLight = Color(0xFF221F1C);
  static const Color inkDark = Color(0xFFF2EDE6);

  /// 二级文字（MD1 的 secondary text 54% 等效），与纸同族。
  static const Color mutedLight = Color(0xFF6F675E);
  static const Color mutedDark = Color(0xFFB5ABA0);

  /// 分隔线。
  static const Color lineLight = Color(0xFFE3DCD2);
  static const Color lineDark = Color(0xFF3B3630);

  /// 错误红（浅色取 Red 800：托白字 5.9:1）。
  static const Color errorLight = Color(0xFFC62828);
  static const Color errorDark = Color(0xFFEF9A9A);

  /// 应用主题预设（装配点在启动与设置变更时调用）。
  static void applyPreset(AppThemePreset preset) {
    AppColors.preset = preset;
    primary = preset.primary;
    accent = preset.accent;
  }
}

/// 日历格子下面那三颗点（§8）：开始型 / 截止型 / 已干完。
///
/// 三色是**三层深浅**，不是三个平级的色相——截止最重、开始居中、完成最淡。浅色底上是
/// 6.2 / 4.5 / 3.6 对白卡的对比，深色底反过来（变亮才是变重，4.6 / 5.8 / 3.6）。这层明度差
/// 是给灰度截图和色弱视角留的：只靠两个色相分类型时（比如橙与蓝），这两点在灰度里只差
/// 1.5:1，等于同一个亮度。
///
/// 色值写死在 [AppThemePreset] 上而不是从 primary 算：主色是给按钮托白字用的，明度受
/// 文本对比约束；点要的是 4dp 下三档可辨。两者需求不同，硬绑在一起就有一头要妥协。
class CalendarDotColors {
  /// 开始型（含例行实例）：这天有事开始。
  final Color start;

  /// 截止型：这天的活要收尾。
  final Color deadline;

  /// 已经干完的，不分类型——干完这件事盖过类型本身。
  final Color done;

  const CalendarDotColors({
    required this.start,
    required this.deadline,
    required this.done,
  });

  /// 完成色全主题共用的一颗暖灰：它跟纸白 / 暖深褐底同族，干完的活退回纸面里，
  /// 不参与彩色点的竞争。
  static const Color doneLight = Color(0xFF938476);
  static const Color doneDark = Color(0xFF8B7A68);
}

/// 主线记录页的四色轮（`docs/decisions/2026-11-07-mainline-record-decoupled.md`）。
///
/// 四个色相从主色起每 90° 取一个，**同一明度、同一饱和度**——段与段之间没有等级，
/// 谁深谁浅都会被读成"重要 / 次要"。色相整圈均分也让它离语义色（逾期红、完成暖灰）
/// 足够远：那两颗是状态，这四个只是标签。换主题整套跟着转，不会出现"日历是一套色系、
/// 按钮是另一套"。
class MainlineBandColors {
  static const int count = 4;

  static List<Color> of(Brightness brightness, AppThemePreset preset) {
    final dark = brightness == Brightness.dark;
    final base = HSLColor.fromColor(preset.primary);
    return [
      for (var i = 0; i < count; i++)
        HSLColor.fromAHSL(
          1,
          (base.hue + i * 90) % 360,
          dark ? 0.42 : 0.55,
          dark ? 0.66 : 0.46,
        ).toColor(),
    ];
  }

  /// 色带铺在日期数字后面，浓度要压到数字仍清楚；深色底上反过来要更浓才看得出来。
  static double bandAlpha(Brightness brightness) =>
      brightness == Brightness.dark ? 0.34 : 0.30;

  /// 选中那天的色带：同一色相加深一档（不是换色，选中的是"这一段"）。
  static double bandAlphaSelected(Brightness brightness) =>
      brightness == Brightness.dark ? 0.58 : 0.52;
}

/// MD1 的六档排版。列表正文 body2，行说明 caption，页名 subhead，大数字 display。
///
/// 只改字号 / 字重 / 行高，不换字体：中文字体的包体代价（思源黑体两个字重 3–5MB）
/// 换不来这一处观感，拉丁字母与数字本来就会落到系统自带的 Roboto / Segoe UI。
TextTheme _typography(TextTheme t) => t.copyWith(
      displayLarge: t.displayLarge?.copyWith(fontSize: 45, height: 1.12),
      displayMedium: t.displayMedium?.copyWith(fontSize: 40, height: 1.14),
      displaySmall:
          t.displaySmall?.copyWith(fontSize: 34, height: 1.18, letterSpacing: 0),
      headlineLarge:
          t.headlineLarge?.copyWith(fontSize: 28, height: 1.2, letterSpacing: 0),
      headlineMedium:
          t.headlineMedium?.copyWith(fontSize: 24, height: 1.24, letterSpacing: 0),
      headlineSmall:
          t.headlineSmall?.copyWith(fontSize: 20, height: 1.25, letterSpacing: 0),
      titleLarge: t.titleLarge?.copyWith(
          fontSize: 20,
          height: 1.25,
          fontWeight: FontWeight.w500,
          letterSpacing: 0),
      titleMedium: t.titleMedium?.copyWith(
          fontSize: 16,
          height: 1.3,
          fontWeight: FontWeight.w500,
          letterSpacing: 0),
      titleSmall: t.titleSmall?.copyWith(
          fontSize: 14,
          height: 1.35,
          fontWeight: FontWeight.w500,
          letterSpacing: 0),
      bodyLarge:
          t.bodyLarge?.copyWith(fontSize: 14, height: 1.45, letterSpacing: 0),
      bodyMedium:
          t.bodyMedium?.copyWith(fontSize: 13, height: 1.45, letterSpacing: 0),
      bodySmall:
          t.bodySmall?.copyWith(fontSize: 12, height: 1.4, letterSpacing: 0),
      labelLarge: t.labelLarge?.copyWith(
          fontSize: 14,
          height: 1.3,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.3),
      labelMedium: t.labelMedium?.copyWith(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2),
      labelSmall: t.labelSmall?.copyWith(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w400,
          letterSpacing: 0.1),
    );

ThemeData buildAppTheme(Brightness brightness,
    {AppThemePreset preset = AppThemePreset.orange}) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? AppColors.darkSurface : AppColors.paper;
  final card = dark ? AppColors.darkCard : AppColors.cardLight;
  final ink = dark ? AppColors.inkDark : AppColors.inkLight;
  final muted = dark ? AppColors.mutedDark : AppColors.mutedLight;
  final line = dark ? AppColors.lineDark : AppColors.lineLight;

  /// MD1 的强调色全是 A200 那种亮色，上面压深字才是原味（Material 色卡对 A200 标的就是
  /// black 87%）。用白字的话对比度不到 2:1。
  const onAccent = Color(0xFF1A1A1A);

  /// 先让 fromSeed 铺满那些我们不关心的角色（surfaceContainer 全家、tonal 变体），
  /// 再把在意的逐个压掉。手写 `ColorScheme(...)` 要填几十个必填字段，不值得。
  final scheme = ColorScheme.fromSeed(
    seedColor: preset.primary,
    brightness: brightness,
  ).copyWith(
    primary: preset.primary,
    onPrimary: Colors.white,
    primaryContainer:
        Color.alphaBlend(preset.primary.withValues(alpha: dark ? 0.28 : 0.10),
            surface),
    onPrimaryContainer: dark ? Colors.white : preset.primaryDark,
    secondary: preset.accent,
    onSecondary: onAccent,
    secondaryContainer:
        Color.alphaBlend(preset.accent.withValues(alpha: dark ? 0.24 : 0.14),
            surface),
    onSecondaryContainer: dark ? Colors.white : const Color(0xFF3A332C),
    tertiary: preset.primaryDark,
    onTertiary: Colors.white,
    surface: surface,
    onSurface: ink,
    onSurfaceVariant: muted,
    // M3 用 tint 表示高度，MD1 用阴影。留着 tint 会把每张白卡染成主色。
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: card,
    surfaceContainerLow: card,
    surfaceContainer: card,
    surfaceContainerHigh: card,
    surfaceContainerHighest: card,
    outline: dark ? const Color(0xFF5A5248) : const Color(0xFFCFC5B8),
    outlineVariant: line,
    shadow: Colors.black,
    scrim: Colors.black,
    error: dark ? AppColors.errorDark : AppColors.errorLight,
    onError: dark ? const Color(0xFF3A0A0A) : Colors.white,
    inverseSurface: dark ? AppColors.paper : AppColors.darkSurface,
    onInverseSurface: dark ? AppColors.inkLight : AppColors.inkDark,
    inversePrimary: preset.primaryDark,
  );

  const square = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(2)),
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: surface,
    canvasColor: surface,
    dividerColor: line,
    // MD1 的按下反馈是 bounded ink ripple；M3 默认的 InkSparkle 是 Android 12 的水波，
    // 在纸上会散成一圈亮斑。
    splashFactory: InkRipple.splashFactory,
    splashColor: preset.primary.withValues(alpha: 0.12),
    highlightColor: preset.primary.withValues(alpha: 0.06),
    hoverColor: preset.primary.withValues(alpha: 0.04),
    focusColor: preset.primary.withValues(alpha: 0.12),
    visualDensity: VisualDensity.standard,
  );

  return base.copyWith(
    textTheme: _typography(base.textTheme),
    primaryTextTheme: _typography(base.primaryTextTheme),
    iconTheme: IconThemeData(color: muted, size: 20),
    cardTheme: CardThemeData(
      elevation: 2,
      color: card,
      shadowColor: Colors.black26,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: square,
    ),
    dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: preset.primary,
        foregroundColor: Colors.white,
        disabledBackgroundColor: line,
        disabledForegroundColor: muted,
        elevation: 2,
        shadowColor: Colors.black38,
        shape: square,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        textStyle: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0.3),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: preset.primary,
        foregroundColor: Colors.white,
        elevation: 2,
        shadowColor: Colors.black38,
        shape: square,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: preset.primary,
        shape: square,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        textStyle: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w500, letterSpacing: 0.3),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: preset.primary,
        side: BorderSide(color: line),
        shape: square,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: preset.accent,
      foregroundColor: onAccent,
      elevation: 6,
      focusElevation: 6,
      hoverElevation: 8,
      highlightElevation: 12,
      // MD1 的 FAB 是正圆，M3 是 16dp 的圆角方形。
      shape: const CircleBorder(),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: preset.primary,
      foregroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 4,
      scrolledUnderElevation: 4,
      shadowColor: Colors.black38,
      iconTheme: const IconThemeData(color: Colors.white, size: 20),
      titleTextStyle: const TextStyle(
          fontSize: 20, fontWeight: FontWeight.w500, color: Colors.white),
      // 主色底上的状态栏要白图标：系统按背景亮度自己算会选黑的，
      // 橙底（#EF6C00）算出来是「亮底配深图标」，在安卓上看不清。
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      elevation: 24,
      shadowColor: Colors.black45,
      shape: square,
      titleTextStyle: TextStyle(
          fontSize: 20, fontWeight: FontWeight.w500, color: ink),
      contentTextStyle: TextStyle(fontSize: 14, height: 1.45, color: ink),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: card,
      elevation: 16,
      modalElevation: 16,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
      ),
      showDragHandle: false,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: const Color(0xFF323232),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
      actionTextColor: preset.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 6,
      shape: square,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: square,
      textStyle: TextStyle(fontSize: 14, color: ink),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3B3630) : const Color(0xFF4A443D),
        borderRadius: BorderRadius.circular(2),
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: 12),
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      labelStyle: TextStyle(color: muted),
      floatingLabelStyle: TextStyle(color: preset.primary),
      hintStyle: TextStyle(color: muted.withValues(alpha: 0.7)),
      helperStyle: TextStyle(color: muted, fontSize: 12),
      errorStyle: TextStyle(color: scheme.error, fontSize: 12),
      border: UnderlineInputBorder(borderSide: BorderSide(color: line)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: line)),
      focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: preset.primary, width: 2)),
      errorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: scheme.error)),
      focusedErrorBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: scheme.error, width: 2)),
      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
    ),
    listTileTheme: ListTileThemeData(
      textColor: ink,
      iconColor: muted,
      selectedColor: preset.primary,
      shape: square,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? preset.primary
              : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: BorderSide(color: muted, width: 2),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(2)),
      ),
    ),
    // 开关是「选中态」，按 MD1 该用主色；强调色（A200）只留给 FAB。
    // 原来用 accent，整页唯一的蓝开关在橙界面里非常跳。
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? preset.primary : null),
      trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? Color.alphaBlend(
                  preset.primary.withValues(alpha: 0.42), surface)
              : line),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: preset.primary),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: preset.primary,
      selectionColor: preset.primary.withValues(alpha: 0.24),
      selectionHandleColor: preset.primary,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(3),
      radius: const Radius.circular(1),
      thumbColor: WidgetStatePropertyAll(muted.withValues(alpha: 0.45)),
    ),
    // Android Lollipop 的 activity 过渡就是"淡入 + 从下方推上来"，
    // 也就是 Flutter 的 FadeUpwardsPageTransitionsBuilder。M3 默认的 Zoom 是 2018 年那套。
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
      },
    ),
  );
}

/// 编号样式：大而醒目（主色），今日清单的主视觉锚点。
TextStyle numberStyle(TextTheme t) =>
    (t.titleLarge ?? const TextStyle()).copyWith(
      color: AppColors.primary,
      fontWeight: FontWeight.w700,
      fontSize: 20,
    );

/// 一次性淡入 + 轻微上移：空态、刚浮出来的按钮块用它。
///
/// 只是一段 260ms 的出现动画，不需要控制器与状态——TweenAnimationBuilder
/// 自己把 0→1 跑一遍就结束，页面来回切时重建即重播。
class FadeIn extends StatelessWidget {
  final Widget child;

  /// 起始位移（dp）：淡入的同时从下方 [offset] 处归位。
  final double offset;

  const FadeIn({super.key, required this.child, this.offset = 8});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        builder: (context, value, child) => Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * offset),
            child: child,
          ),
        ),
        child: child,
      );
}

/// 对话框进出：从 0.94 倍缩放 + 淡入（220ms 缓出）。
///
/// 系统默认的 showDialog 只有遮罩渐显，对话框本体是硬切；给一点缩放之后
/// "它是从页面上长出来的"，而不是"贴在屏幕上"。所有自绘对话框统一走这里，
/// 免得各写一套过渡。
Future<T?> showScaledDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => builder(context),
      transitionBuilder: (context, animation, _, child) {
        final curved =
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
