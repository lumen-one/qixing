import 'package:flutter/widgets.dart';

/// 动效档位与曲线，毫秒数的唯一来源（`docs/ui-interaction.md` §8 的动效口径）。
///
/// 档位按"这是什么动作"分，不按数值拼凑：同一件事在哪一页都该用同一档。
/// 调用点写档位名，不写裸 [Duration]。
///
/// 每个档位在读取那一刻问一次系统的「移除动画」开关，开着就退化成
/// [Duration.zero]——无障碍用不着调用点各自处理。
abstract final class Motion {
  /// 不该有过程的地方（编排页「展开即落位」）。
  static Duration get instant => Duration.zero;

  /// 小件状态：徽标、组头数字、页名切换、双钮 ↔ 批处理条。
  static Duration get quick => _at(160);

  /// 退场与弹回：覆盖页退出、松手弹回、清单行离开。
  static Duration get base => _at(200);

  /// 尺寸与外观：`AnimatedSize`、页序圆点换色、速记标签切换。
  static Duration get settle => _at(220);

  /// 进场与位移：面板滑入、跳页、覆盖页进入、覆盖页内翻页。
  static Duration get enter => _at(260);

  /// 长距离位移：跨一屏以上的滚动定位与整块换位。
  static Duration get travel => _at(320);

  /// 快记从方块展开成输入条：两段式，不进档位。
  static Duration get expand => _at(360);

  /// 日签定位后的闪烁衰减，不是过渡。
  static Duration get flash => _at(1200);

  /// 首帧错峰入场时相邻两项的间隔。只把入场排开，本身不是一次过渡。
  static Duration get stagger => _at(40);

  /// 悬浮面板静止松手后补满：起点越靠内越慢，120–220ms。
  ///
  /// 接着速度的那一支不按时长收，走临界阻尼弹簧（`overlay_panel_shell.dart`）。
  static Duration settleSweep(double start) =>
      _at((120 + 100 * (1 - start).abs()).round().clamp(120, 220));

  /// 一切进场与形变。
  static const Curve standard = Curves.easeOutCubic;

  /// 退场：加速离开。
  static const Curve exit = Curves.easeInCubic;

  /// 纯透明度。
  static const Curve fade = Curves.linear;

  /// 闪烁衰减：比 [standard] 平缓，一秒多里把高亮磨掉。
  static const Curve decay = Curves.easeOut;

  static bool get _reduceMotion =>
      WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
          .disableAnimations;

  static Duration _at(int ms) =>
      _reduceMotion ? Duration.zero : Duration(milliseconds: ms);
}
