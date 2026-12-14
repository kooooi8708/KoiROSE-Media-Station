import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 使用宿主快捷键设置的字符串，不能把用户改过的组合键重新绑定成固定值。
/// 当前 rosex 桥接的 SingleActivator 只公开四个修饰键。
SingleActivator? stationShortcut(String binding) {
  final tokens = binding.trim().toLowerCase().split('+');
  bool control = false;
  bool alt = false;
  bool shift = false;
  bool meta = false;
  for (var i = 0; i < tokens.length - 1; i++) {
    final part = tokens[i].trim();
    if (part == 'ctrl' || part == 'control') {
      control = true;
    } else if (part == 'alt' || part == 'option') {
      alt = true;
    } else if (part == 'shift') {
      shift = true;
    } else if (part == 'meta' ||
        part == 'cmd' ||
        part == 'win' ||
        part == 'command' ||
        part == 'windows') {
      meta = true;
    } else {
      return null;
    }
  }
  var label = tokens.last.trim().replaceAll(' ', '');
  if (label.length == 4 && label.startsWith('key')) label = label.substring(3);
  if (label.length == 6 && label.startsWith('digit'))
    label = label.substring(5);
  if (label.isEmpty) return null;
  // 避免将不完整或格式错误的绑定注册成聊天输入所用的单个字符。
  if (!control && !alt && !meta && label.length == 1) return null;
  final trigger = _keyForLabel(label);
  if (trigger == null) return null;
  return SingleActivator(trigger,
      control: control, alt: alt, shift: shift, meta: meta);
}

LogicalKeyboardKey? _keyForLabel(String label) {
  if (label == 'k') return LogicalKeyboardKey.keyK;
  if (label.length == 1) {
    return LogicalKeyboardKey.findKeyByKeyId(label.codeUnitAt(0));
  }
  if (label == 'esc') return LogicalKeyboardKey.escape;
  if (label == 'space') return LogicalKeyboardKey.space;
  if (label == 'del') return LogicalKeyboardKey.delete;
  if (label == 'ctrl' ||
      label == 'control' ||
      label == 'shift' ||
      label == 'alt' ||
      label == 'meta') return null;
  for (final key in LogicalKeyboardKey.knownLogicalKeys) {
    if (key.keyLabel.toLowerCase().replaceAll(' ', '') == label) return key;
  }
  return null;
}
