import 'package:feiniu_music/app/theme/app_tokens.dart';
import 'package:feiniu_music/components/common/setting_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpSection(
    WidgetTester tester, {
    required bool hasLeadingIcons,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          extensions: const [AppTokens.dark],
        ),
        home: Scaffold(
          body: AppSettingSection(
            title: '外观',
            showDividers: true,
            hasLeadingIcons: hasLeadingIcons,
            children: [
              AppSettingTile(
                leading: hasLeadingIcons
                    ? const Icon(Icons.palette_outlined)
                    : null,
                title: '应用外观',
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {},
              ),
              AppSettingTile(
                leading: hasLeadingIcons
                    ? const Icon(Icons.album_outlined)
                    : null,
                title: '播放器外观',
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('分组卡片为不透明 surface、圆角 16', (tester) async {
    await pumpSection(tester, hasLeadingIcons: false);
    final card = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(AppSettingSection),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(card.color, AppTokens.dark.surface);
    expect(card.borderRadius, BorderRadius.circular(AppRadius.lg));
    expect(
      tester.widget<Text>(find.text('外观')).style?.color,
      AppTokens.dark.textSecondary,
    );
  });

  testWidgets('分隔线从文字左缘开始，与标题文字对齐', (tester) async {
    await pumpSection(tester, hasLeadingIcons: true);
    final divider = tester.widget<Divider>(find.byType(Divider));
    final titleLeft = tester.getTopLeft(find.text('应用外观')).dx;
    final cardLeft = tester.getTopLeft(find.byType(AppSettingSection)).dx;
    expect(divider.indent, titleLeft - cardLeft);
    expect(divider.color, AppTokens.dark.separator);
  });

  testWidgets('导航行高度不低于 52，箭头用 tertiary 色', (tester) async {
    await pumpSection(tester, hasLeadingIcons: true);
    expect(
      tester.getSize(find.byType(ListTile).first).height,
      greaterThanOrEqualTo(52),
    );
    final chevron = find.byIcon(Icons.chevron_right_rounded);
    expect(
      IconTheme.of(tester.element(chevron)).color,
      AppTokens.dark.textTertiary,
    );
  });
}
