import 'package:flutter/material.dart';

import 'package:get/get.dart' hide FirstWhereOrNullExt;

import 'package:lolisnatcher/gen/strings.g.dart';
import 'package:lolisnatcher/src/data/booru.dart';
import 'package:lolisnatcher/src/data/booru_item.dart';
import 'package:lolisnatcher/src/handlers/ai_tag_filter_handler.dart';
import 'package:lolisnatcher/src/widgets/common/flash_elements.dart';
import 'package:lolisnatcher/src/pages/snatcher_page.dart';
import 'package:lolisnatcher/src/utils/extensions.dart';
import 'package:lolisnatcher/src/widgets/common/settings_widgets.dart';
import 'package:lolisnatcher/src/widgets/drawers/downloads/dd_controller.dart';

class DDSelectionActions extends StatelessWidget {
  const DDSelectionActions({
    required this.controller,
    required this.toggleDrawer,
    super.key,
  });

  final DownloadsDrawerController controller;
  final VoidCallback toggleDrawer;

  @override
  Widget build(BuildContext context) {
    final searchHandler = controller.searchHandler;

    return Obx(() {
      final selected = searchHandler.currentSelectedOrNull ?? [];
      if (selected.isNotEmpty) {
        final int favSelectedCount = selected.where((item) => item.isFavourite.value == true).length;
        final int unfavSelectedCount = selected.where((item) => item.isFavourite.value == false).length;
        final bool hasFavsSelected = favSelectedCount > 0;
        final bool isAllSelectedFavs = selected.length == favSelectedCount;

        final int downloadsSelectedCount = selected.where((item) => item.isSnatched.value == true).length;
        final bool hasDownloadsSelected = downloadsSelectedCount > 0;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsButton(
              name: '${context.loc.settings.downloads.snatchSelected} (${selected.length.toFormattedString()})',
              icon: const Icon(Icons.download_sharp),
              action: () => controller.onStartSnatching(context, false),
              onLongPress: () => controller.onStartSnatching(context, true),
              drawTopBorder: true,
            ),
            if (hasDownloadsSelected)
              SettingsButton(
                name:
                    '${context.loc.settings.downloads.removeSnatchedStatusFromSelected} (${downloadsSelectedCount.toFormattedString()})',
                icon: const Icon(Icons.file_download_off_outlined),
                action: controller.removeSnatchedStatusFromSelected,
              ),
            if (!isAllSelectedFavs)
              SettingsButton(
                name: '${context.loc.settings.downloads.favouriteSelected} (${unfavSelectedCount.toFormattedString()})',
                icon: const Icon(Icons.favorite, color: Colors.red),
                action: controller.favouriteSelected,
              ),
            if (hasFavsSelected)
              SettingsButton(
                name: '${context.loc.settings.downloads.unfavouriteSelected} (${favSelectedCount.toFormattedString()})',
                icon: const Icon(Icons.favorite_border),
                action: controller.unfavouriteSelected,
              ),
            ..._aiFlagButtons(context, selected.cast<BooruItem>()),
            SettingsButton(
              name: context.loc.settings.downloads.clearSelected,
              icon: const Icon(Icons.delete_forever),
              action: () => searchHandler.currentTabOrNull?.selected.clear(),
            ),
          ],
        );
      } else {
        return SettingsButton(
          name: context.loc.selectAll,
          icon: const Icon(Icons.select_all),
          action: () {
            final currentTab = searchHandler.currentTabOrNull;
            final currentFetched = searchHandler.currentFetchedOrNull;
            if (currentTab == null || currentFetched == null) return;
            currentTab.selected.addAll(currentFetched);
          },
          drawTopBorder: true,
        );
      }
    });
  }
}

extension on DDSelectionActions {
  /// "Flag selected for AI filter": hides the picked posts for good and teaches the filter what they look like.
  List<Widget> _aiFlagButtons(BuildContext context, List<BooruItem> selected) {
    final filter = AiTagFilter.instance;
    final searchHandler = controller.searchHandler;
    final booru = searchHandler.currentBooruOrNull;
    if (!filter.canFlag || booru == null || booru.type?.isFavourites == true || booru.type?.isDownloads == true) {
      return const [];
    }
    final flaggedCount = selected.where(filter.isFlagged).length;
    // with an AI model it's "flagging" (hide + learn), otherwise plain hiding
    final ai = filter.flagTeachesAi;
    return [
      if (flaggedCount < selected.length)
        SettingsButton(
          name: '${ai ? 'Flag selected for AI filter' : 'Hide selected'} '
              '(${(selected.length - flaggedCount).toFormattedString()})',
          icon: Icon(ai ? Icons.flag : Icons.visibility_off, color: Theme.of(context).colorScheme.error),
          action: () async {
            final items = [...selected];
            final added = await filter.flagAll(items, booru);
            searchHandler.currentTabOrNull?.selected.clear();
            searchHandler.filterCurrentFetched();
            toggleDrawer();
            final removed = controller.settingsHandler.filterHated;
            FlashElements.showSnackbar(
              title: Text('${ai ? 'Flagged' : 'Hid'} $added post${added == 1 ? '' : 's'}'),
              content: Text(
                [
                  if (ai) 'The AI also learns their look to catch similar posts.',
                  if (!removed) 'They show as hidden posts - turn on "Remove hidden" in Filters to drop them entirely.',
                  'Undo from the drawer (select them again) or Settings > Filters.',
                ].join(' '),
              ),
              sideColor: Colors.orange,
              leadingIcon: ai ? Icons.flag : Icons.visibility_off,
            );
          },
        ),
      if (flaggedCount > 0)
        SettingsButton(
          name: '${ai ? 'Unflag' : 'Unhide'} selected ($flaggedCount)',
          icon: const Icon(Icons.outlined_flag),
          action: () async {
            await filter.unflagAll([...selected]);
            searchHandler.filterCurrentFetched();
          },
        ),
    ];
  }
}

class DDNavigationButtons extends StatelessWidget {
  const DDNavigationButtons({
    required this.controller,
    required this.toggleDrawer,
    super.key,
  });

  final DownloadsDrawerController controller;
  final VoidCallback toggleDrawer;

  @override
  Widget build(BuildContext context) {
    final searchHandler = controller.searchHandler;
    final settingsHandler = controller.settingsHandler;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsButton(
          name: context.loc.snatcher.title,
          icon: const Icon(Icons.download_sharp),
          page: () => const SnatcherPage(),
        ),
        SettingsButton(
          name: context.loc.snatcher.snatchingHistory,
          icon: const Icon(Icons.file_download_outlined),
          action: () {
            final Booru? downloadsBooru = settingsHandler.booruList.firstWhereOrNull(
              (booru) => booru.type?.isDownloads == true,
            );
            final bool hasDownloads = downloadsBooru != null;

            if (!hasDownloads) {
              return;
            }

            searchHandler.addTabByString(
              '',
              switchToNew: true,
              customBooru: downloadsBooru,
            );
            toggleDrawer();
          },
        ),
      ],
    );
  }
}
