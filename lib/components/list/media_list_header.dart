import 'package:flutter/material.dart';

import 'multi_select_toggle_button.dart';
import 'select_all_button.dart';
import 'sort_action_button.dart';

class MediaListHeader extends StatelessWidget {
  final bool multiSelect;
  final bool isAllSelected;
  final int selectedCount;
  final int totalCount;
  final VoidCallback onToggleSelectAll;
  final VoidCallback onSort;
  final VoidCallback onToggleMultiSelect;
  final bool compact;
  final bool showSort;

  const MediaListHeader({
    super.key,
    required this.multiSelect,
    required this.isAllSelected,
    required this.selectedCount,
    required this.totalCount,
    required this.onToggleSelectAll,
    required this.onSort,
    required this.onToggleMultiSelect,
    this.compact = false,
    this.showSort = true,
  });

  @override
  Widget build(BuildContext context) {
    final leading = multiSelect
        ? SelectAllButton(
            isAllSelected: isAllSelected,
            selectedCount: selectedCount,
            totalCount: totalCount,
            onTap: onToggleSelectAll,
          )
        : const SizedBox.shrink();
    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showSort) SortActionButton(onTap: onSort),
        MultiSelectToggleButton(
          enabled: multiSelect,
          onTap: onToggleMultiSelect,
        ),
      ],
    );
    return Padding(
      padding: compact ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 0, 4, 0),
      child: Row(
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (multiSelect) leading else if (!compact) const Spacer(),
          if (multiSelect) const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}


/// 歌曲列表上方独立的顺序播放与随机播放操作。
class LibraryPlaybackActions extends StatelessWidget {
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final bool enabled;

  const LibraryPlaybackActions({
    super.key,
    required this.onPlay,
    required this.onShuffle,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? Colors.white : Colors.black;
    final foreground = isDark ? Colors.black : Colors.white;

    Widget actionButton({
      required IconData icon,
      required String label,
      required VoidCallback onPressed,
    }) {

      return Expanded(
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              height: 46,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 19, color: foreground),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Row(
            children: [
              actionButton(
                icon: Icons.play_arrow_rounded,
                label: '播放',
                onPressed: onPlay,
              ),
              const SizedBox(width: 10),
              actionButton(
                icon: Icons.shuffle_rounded,
                label: '随机',
                onPressed: onShuffle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
