import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';

/// App 入口。
void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // 锁定竖屏（密码库工具类不需要横屏）。
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  runApp(const RanzhiApp());
}
