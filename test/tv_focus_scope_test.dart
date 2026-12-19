import 'package:feiniu_music/app/state/settings_layout_state.dart';
import 'package:feiniu_music/components/focus/tv_focus_scope.dart';
import 'package:feiniu_music/components/focus/tv_focusable.dart';
import 'package:feiniu_music/components/dialog/app_dialog.dart';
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

  testWidgets('TV 确认弹窗打开后聚焦取消，关闭后恢复原焦点', (tester) async {
    final previousTvMode = AppLayoutSettings.tvMode.value;
    AppLayoutSettings.tvMode.value = true;
    addTearDown(() => AppLayoutSettings.tvMode.value = previousTvMode);

    final opener = FocusNode(debugLabel: 'dialog-opener');
    addTearDown(opener.dispose);
    late Future<bool?> dialogResult;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              focusNode: opener,
              autofocus: true,
              onPressed: () {
                dialogResult = showDialog<bool>(
                  context: context,
                  builder: (_) => AppDialog(
                    title: 'TV 确认弹窗',
                    contentText: '测试弹窗焦点',
                    onConfirm: () {},
                  ),
                );
              },
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('TV 确认弹窗'), findsOneWidget);

    // AppDialog 在 TV 模式下默认聚焦「取消」，确认键应关闭弹窗而非执行危险操作。
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(await dialogResult, isFalse);
    expect(opener.hasPrimaryFocus, isTrue);
  });

  testWidgets('TV 自定义交互控件可聚焦并响应遥控器方向键', (tester) async {
    final previousTvMode = AppLayoutSettings.tvMode.value;
    AppLayoutSettings.tvMode.value = true;
    addTearDown(() => AppLayoutSettings.tvMode.value = previousTvMode);
    LogicalKeyboardKey? receivedKey;
    var activated = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: TvFocusScope(
          child: Scaffold(
            body: TvFocusable(
              autofocus: true,
              onActivate: () => activated++,
              onDirectionalKey: (key) {
                receivedKey = key;
                return true;
              },
              child: GestureDetector(
                onTap: () {},
                child: const SizedBox(
                  width: 180,
                  height: 72,
                  child: Text('自定义交互控件'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(FocusManager.instance.primaryFocus, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(receivedKey, LogicalKeyboardKey.arrowRight);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(activated, 1);
  });
  testWidgets('TV 长列表超出当前视口后仍可继续聚焦下一项', (tester) async {
    final controller = ScrollController();
    final nodes = List.generate(
      30,
      (index) => FocusNode(debugLabel: 'row-$index'),
    );
    addTearDown(controller.dispose);
    for (final node in nodes) {
      addTearDown(node.dispose);
    }

    await tester.pumpWidget(
      MaterialApp(
        home: TvFocusScope(
          child: Scaffold(
            body: SizedBox(
              height: 120,
              child: ListView.builder(
                controller: controller,
                itemCount: nodes.length,
                itemExtent: 80,
                cacheExtent: 0,
                itemBuilder: (context, index) => Focus(
                  focusNode: nodes[index],
                  child: SizedBox(
                    height: 80,
                    child: Center(child: Text('歌曲 $index')),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(nodes.first.hasPrimaryFocus, isTrue);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
    }

    expect(controller.offset, greaterThan(0));
    expect(nodes.any((node) => node.hasPrimaryFocus), isTrue);
  });

}
