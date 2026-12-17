import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 数据库、背景图等应用自有文件的存放目录。
///
/// 其他平台的「文档目录」是应用私有或约定俗成的位置；Linux 上它是用户自己的
/// `~/Documents`，不该放应用数据，而且要靠 `xdg-user-dir` 命令定位，精简系统
/// 没装时会直接抛异常，所以改用 `~/.local/share/com.feiniu.music`。
Future<Directory> appDataDirectory() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.linux
    ? getApplicationSupportDirectory()
    : getApplicationDocumentsDirectory();
