import 'package:flutter/material.dart';

import '../../app/state/settings_style.dart';
import '../../components/index.dart';

class SettingsStyleSection extends StatelessWidget {
  const SettingsStyleSection({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: SettingsStyle.options,
      builder: (context, options, _) => AppSettingSection(
        title: '个性化',
        children: [
          AppSettingDropdown<bool>(
            title: '界面风格',
            items: {true: StyleOption.miuix.label, false: 'Material'},
            value: options.contains(StyleOption.miuix),
            onChanged: (value) =>
                SettingsStyle.update(StyleOption.miuix, value),
          ),
          if (options.contains(StyleOption.miuix))
            AppSettingTile(
              title: 'HyperOS 风格设置',
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SettingsStylePage(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class SettingsStylePage extends StatelessWidget {
  const SettingsStylePage({super.key});

  @override
  Widget build(BuildContext context) {
    return AppPageScaffold(
      settingsLayout: true,
      appBar: const AppTopBar(title: 'HyperOS 风格设置'),
      showMiniPlayer: false,
      body: ValueListenableBuilder(
        valueListenable: SettingsStyle.options,
        builder: (context, options, _) {
          Widget toggle(StyleOption option) => AppSettingSwitchTile(
            title: option.label,
            value: options.contains(option),
            onChanged: (value) => SettingsStyle.update(option, value),
          );
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              24 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              AppSettingSection(
                title: '应用范围',
                children: [
                  toggle(StyleOption.pages),
                  toggle(StyleOption.navigation),
                  toggle(StyleOption.player),
                  toggle(StyleOption.dialogs),
                ],
              ),
              const SizedBox(height: 16),
              AppSettingSection(
                title: '导航与交互',
                children: [
                  toggle(StyleOption.largeTitle),
                  toggle(StyleOption.glass),
                  toggle(StyleOption.search),
                ],
              ),
              const SizedBox(height: 16),
              AppSettingSection(
                title: '列表与颜色',
                children: [
                  toggle(StyleOption.icons),
                  toggle(StyleOption.headings),
                  toggle(StyleOption.compact),
                  toggle(StyleOption.dividers),
                  toggle(StyleOption.accent),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
