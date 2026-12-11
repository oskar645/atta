import 'package:atta/src/theme/action_button_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('primary filled button colors follow brightness; disabled stays native', () {
    final light = AttaActionButtonColors.theme(Brightness.light).style!;
    final dark = AttaActionButtonColors.theme(Brightness.dark).style!;

    expect(light.backgroundColor!.resolve({}), const Color(0xFF242830));
    expect(light.foregroundColor!.resolve({}), Colors.white);
    expect(dark.backgroundColor!.resolve({}), const Color(0xFFE8EAF0));
    expect(dark.foregroundColor!.resolve({}), const Color(0xFF17191E));
    expect(light.backgroundColor!.resolve({WidgetState.disabled}), isNull);
    expect(dark.foregroundColor!.resolve({WidgetState.disabled}), isNull);
  });
}
