import 'dart:async';

import 'package:flutter/services.dart';

import '../app_controller.dart';

/// 原生 ↔ 悬浮面板的事件/命令通道（窗口显隐、收起、进应用）。
class OverlayBridge {
  static const MethodChannel channel = MethodChannel('gtd/overlay');

  final StreamController<OverlayWindowState> _states =
      StreamController<OverlayWindowState>.broadcast();

  /// 原生侧的面板状态（展开/收起 + 把手停靠侧）。
  Stream<OverlayWindowState> get states => _states.stream;

  /// 原生把手"拉开"手势的跟手事件（ui-interaction.md §6.0）。
  final StreamController<OverlayDragEvent> _drags =
      StreamController<OverlayDragEvent>.broadcast();

  Stream<OverlayDragEvent> get drags => _drags.stream;

  /// 系统返回键：安卓覆盖窗口上由原生扣下再发过来。
  ///
  /// 覆盖窗口不是 Activity，Flutter 的 `popRoute` 不会从这里进来，`PopScope`
  /// 在真机上收不到——所以原生先截 `KEYCODE_BACK`，再发这一条。
  final StreamController<void> _backs = StreamController<void>.broadcast();

  Stream<void> get backs => _backs.stream;

  /// 应用发来的"展开并定位"请求（`docs/sockets/delivery.md` 的反向通道）。
  ///
  /// 面板壳要等 `overlayMain` 装配完才挂监听，原生可能在这之前就发了：没有监听者
  /// 时先存最后一条，第一个监听者上来时补投一次（与 `state` 的 3s 补发同理）。
  late final StreamController<PanelFocusRequest> _focuses =
      StreamController<PanelFocusRequest>.broadcast(onListen: () {
    final pending = _lastFocus;
    if (pending == null) return;
    _lastFocus = null;
    _focuses.add(pending);
  });

  PanelFocusRequest? _lastFocus;

  Stream<PanelFocusRequest> get focuses => _focuses.stream;

  OverlayBridge() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'openAndFocus' && call.arguments is Map) {
        final m = Map<String, Object?>.from(call.arguments as Map);
        final request = PanelFocusRequest(
          taskId: m['taskId'] as String?,
          noteDay: m['noteDay'] as String?,
          page: m['page'] as String?,
        );
        if (_focuses.hasListener) {
          _focuses.add(request);
        } else {
          _lastFocus = request;
        }
      }
      if (call.method == 'state' && call.arguments is Map) {
        final m = Map<String, Object?>.from(call.arguments as Map);
        _states.add(OverlayWindowState(
          expanded: m['expanded'] == true,
          dockedRight: m['dockedRight'] != false,
          // 原生把手中心 Y（逻辑像素）：面板垂直居中于它；缺失 = 贴顶。
          handleCenterY: (m['handle_center_y'] as num?)?.toDouble(),
        ));
      }
      // 跟手拉开：dx = 手指距贴边位置的逻辑像素（朝屏内为正）。
      if (call.method == 'panelDrag' && call.arguments is Map) {
        final m = Map<String, Object?>.from(call.arguments as Map);
        _drags.add(PanelDragProgress((m['dx'] as num?)?.toDouble() ?? 0));
      }
      // 松手：open = 原生判定补满全开（否则滑回屏外后调 collapse）。
      // velocity = 松手瞬间朝屏内的横向速度（逻辑像素/秒），收尾弹簧拿它当初速度。
      if (call.method == 'panelDragEnd' && call.arguments is Map) {
        final m = Map<String, Object?>.from(call.arguments as Map);
        _drags.add(PanelDragEnd(
          m['open'] == true,
          velocity: (m['velocity'] as num?)?.toDouble() ?? 0,
        ));
      }
      // 快记（§6.8）：坐标是方块中心，相对面板窗口。
      if (call.arguments case {'x': final num x, 'y': final num y}) {
        final position = Offset(x.toDouble(), y.toDouble());
        switch (call.method) {
          case 'quickNoteStart':
            if (call.arguments case {
              'left': final num left,
              'top': final num top,
              'right': final num right,
              'bottom': final num bottom,
            }) {
              _drags.add(QuickNoteStart(
                position,
                Rect.fromLTRB(
                  left.toDouble(),
                  top.toDouble(),
                  right.toDouble(),
                  bottom.toDouble(),
                ),
              ));
            }
          case 'quickNoteMove':
            _drags.add(QuickNoteMove(position));
          case 'quickNoteReturn':
            _drags.add(QuickNoteReturn(position));
          case 'quickNoteOpen':
            _drags.add(QuickNoteOpen(position));
        }
      }
      if (call.method == 'quickNoteCancel') _drags.add(const QuickNoteCancel());
      // 冷启动预热（§6.0）：原生已把面板窗口挂上（屏外、不接触摸），
      // 这里在 progress=0 下把树建好；真拉开时只剩 setState。
      if (call.method == 'panelWarmup') _drags.add(const PanelWarmup());
      // 预热窗口到点被摘：树可以卸了，下次按下再建。
      if (call.method == 'panelCooldown') _drags.add(const PanelCooldown());
      // 系统返回键（原生扣下来的 `KEYCODE_BACK`）。
      if (call.method == 'panelBack') _backs.add(null);

      return null;
    });
  }

  /// 告知原生"面板侧已就绪"（之后原生才会投递状态）。
  Future<void> notifyReady() async {
    await _invoke('notifyReady');
  }

  /// 上报面板完全展开时的范围（面板窗口内的逻辑像素）。
  Future<void> notifyPanelBounds(Rect bounds) async {
    await _invoke('panelBounds', {
      'left': bounds.left,
      'top': bounds.top,
      'right': bounds.right,
      'bottom': bounds.bottom,
    });
  }

  /// 收起悬浮面板（窗口隐藏，把手重新出现）。
  Future<void> collapse() async {
    await _invoke('collapse');
  }

  /// **进应用**：打开应用本体（设置页），可选定位到某条周期规则。
  Future<void> openApp({String target = 'settings', String? routineId}) async {
    await _invoke('openApp', {'target': target, 'routineId': routineId});
  }

  Future<void> _invoke(String method, [Map<String, Object?>? args]) async {
    try {
      await channel.invokeMethod<Object?>(method, args);
    } catch (_) {
      // 原生不可用（桌面/老版本）：面板退化为"进应用"，不崩。
    }
  }
}

class OverlayWindowState {
  final bool expanded;
  final bool dockedRight;

  /// 原生把手的中心 Y（逻辑像素）；null = 原生没广播（老版本 / 桌面），
  /// 面板贴顶展开（向后兼容）。
  final double? handleCenterY;

  const OverlayWindowState({
    required this.expanded,
    required this.dockedRight,
    this.handleCenterY,
  });
}

/// 把手"拉开"手势的跟手事件（§6.0）：[PanelDragProgress] 带手指进度，
/// [PanelDragEnd] 是松手时原生的展开/收回判定。
sealed class OverlayDragEvent {
  const OverlayDragEvent();
}

/// 拖动进行中：dx = 手指相对贴边位置的逻辑像素（朝屏内为正）。
class PanelDragProgress extends OverlayDragEvent {
  final double dx;

  const PanelDragProgress(this.dx);
}

/// 松手：open = 补满全展开（否则滑回屏外、面板收起）。
class PanelDragEnd extends OverlayDragEvent {
  final bool open;

  /// 松手瞬间朝屏内的横向速度（逻辑像素/秒）。
  ///
  /// 补满 / 滑回按它跑弹簧，手指甩过来时面板接得上速度，不会在松手那一帧
  /// "一顿"重新起步。老原生或测试没带这个字段 = 0（退回固定时长的缓出）。
  final double velocity;

  const PanelDragEnd(this.open, {this.velocity = 0});
}

/// 进入快记态：面板淡出，方块在 [position] 进场。
class QuickNoteStart extends OverlayDragEvent {
  final Offset position;
  final Rect returnBounds;

  const QuickNoteStart(this.position, this.returnBounds);
}

/// 快记方块跟手移动。
class QuickNoteMove extends OverlayDragEvent {
  final Offset position;

  const QuickNoteMove(this.position);
}

/// 指尖回到框内，侧边栏立即接回手势，方块从当前位置融入面板。
class QuickNoteReturn extends OverlayDragEvent {
  final Offset position;

  const QuickNoteReturn(this.position);
}

/// 快记被回拖取消：方块缩回白条，面板恢复跟手。
class QuickNoteCancel extends OverlayDragEvent {
  const QuickNoteCancel();
}

/// 快记松手：方块从 [position] 飞向屏幕中央。
class QuickNoteOpen extends OverlayDragEvent {
  final Offset position;

  const QuickNoteOpen(this.position);
}

/// 预热：原生已把面板窗口挂好（屏外、不接触摸、不抢焦点），让宿主在 progress=0
/// 下把面板树建起来（ui-interaction.md §6.0）。真拉开时不再付首帧构建的代价。
class PanelWarmup extends OverlayDragEvent {
  const PanelWarmup();
}

/// 预热结束：原生要摘窗口了，面板树可以卸掉（下次按下再建）。
class PanelCooldown extends OverlayDragEvent {
  const PanelCooldown();
}

/// 悬浮面板里点『编辑规则』时：把用户带进应用的设置页并定位该规则
/// （悬浮窗没有设置页，装配点在悬浮入口装配完成后接上这条线）。
void wireOverlaySettingsNavigation(
    AppController controller, OverlayBridge bridge) {
  controller.onOpenSettingsRequested = (routineId) async {
    await bridge.openApp(target: 'settings', routineId: routineId);
    await bridge.collapse();
  };
}

/// 一次"展开并定位"请求（原生 → 面板，反向通道）。
///
/// 三个字段都可空；全空 = 落设置里的 `default_page`。
class PanelFocusRequest {
  /// 任务 id：按现有 `locateTask` 的规则落页并高亮（已删 / 已完成沿用提示）。
  final String? taskId;

  /// 日签日期（`yyyy-MM-dd`）：落今日页并高亮那一行；不是今天只落页。
  final String? noteDay;

  /// 面板页：`today` / `notes` / `pool` / `completed` / `plan`。
  final String? page;

  const PanelFocusRequest({this.taskId, this.noteDay, this.page});
}
