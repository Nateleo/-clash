import 'dart:ui' as ui;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

Future<void> exportClaudeEnvReportImage(GlobalKey boundaryKey) async {
  try {
    final boundary =
        boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) {
      dialogs.showBanner('暂无法截取检测报告', level: BannerLevel.warning);
      return;
    }
    final image = await boundary.toImage(pixelRatio: 2.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      dialogs.showBanner('生成报告图片失败', level: BannerLevel.error);
      return;
    }
    final bytes = byteData.buffer.asUint8List();
    final now = DateTime.now();
    final stamp =
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}-'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final uri = await picker.saveFile('claude-env-check-$stamp.png', bytes);
    if (uri != null) {
      dialogs.showBanner('检测结果图片已保存');
    }
  } catch (e) {
    dialogs.showBanner('保存结果图片失败：${compactError(e)}', level: BannerLevel.error);
  }
}
