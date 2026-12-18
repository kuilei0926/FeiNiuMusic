import 'package:feiniu_music/app/state/settings_layout_state.dart';
import 'package:feiniu_music/components/focus/tv_focus_scope.dart';
import 'package:feiniu_music/components/focus/tv_focusable.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('TV 页面没有 autofocus 时自动聚焦首个可操作控件', (tester) async {
    final firstNode = FocusNode(debugLabel: 'first');
    final secondNode = FocusNode(debugLabel: 'second');
    addTearDown(firstNode.dispose);
    addTearDown(secondNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: TvFocusScope(
          child: Scaffold(
            body: Row(
              children: [
                Focus(
                  focusNode: firstNode,
                  child: GestureDetector(
                    onTap: () {},
                    child: const SizedBox(width: 100, height: 60, child: Text('首页')),
                  ),
                ),
                const SizedBox(width: 20),
                Focus(
                  focusNode: secondNode,
                  child: GestureDetector(
                    onTap: () {},
                    child: const SizedBox(width: 100, height: 60, child: Text('歌单')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(firstNode.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(secondNode.hasPrimaryFocus, isTrue);
  });

  testWidgets('TV 菜单键对当前聚焦歌曲触发详情操作', (tester) async {
    final previousTvMode = AppLayoutSettings.tvMode.value;
    AppLayoutSettings.tvMode.value = true;
    addTearDown(() => AppLayoutSettings.tvMode.value = previousTvMode);
    var menuInvocations = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TvContextMenuAction(
            onInvoke: () => menuInvocations++,
            child: Focus(
              autofocus: true,
              child: InkWell(
                onTap: () {},
                child: const SizedBox(
                  width: 160,
                  height: 64,
                  child: Text('当前歌曲'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();

    expect(menuInvocations, 1);
  });

}
