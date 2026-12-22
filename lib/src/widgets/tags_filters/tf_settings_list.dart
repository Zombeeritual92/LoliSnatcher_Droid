import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:lolisnatcher/src/handlers/ai_tag_filter_handler.dart';
import 'package:lolisnatcher/src/handlers/search_handler.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/widgets/common/settings_widgets.dart';

class TagsFiltersSettingsList extends StatelessWidget {
  const TagsFiltersSettingsList({
    required this.scrollController,
    required this.filterHated,
    required this.onFilterHatedChanged,
    required this.filterMarked,
    required this.onFilterMarkedChanged,
    required this.filterFavourites,
    required this.onFilterFavouritesChanged,
    required this.filterSnatched,
    required this.onFilterSnatchedChanged,
    required this.filterAi,
    required this.onFilterAiChanged,
    super.key,
  });

  final ScrollController scrollController;
  final bool filterHated;
  final Function(bool) onFilterHatedChanged;
  final bool filterMarked;
  final Function(bool) onFilterMarkedChanged;
  final bool filterFavourites;
  final Function(bool) onFilterFavouritesChanged;
  final bool filterSnatched;
  final Function(bool) onFilterSnatchedChanged;
  final bool filterAi;
  final Function(bool) onFilterAiChanged;

  @override
  Widget build(BuildContext context) {
    return ListView(
      controller: scrollController,
      children: [
        const SettingsButton(name: '', enabled: false),
        //
        SettingsToggle(
          title: context.loc.settings.itemFilters.removeHidden,
          value: filterHated,
          onChanged: onFilterHatedChanged,
          trailingIcon: const Icon(CupertinoIcons.eye_slash),
        ),
        SettingsToggle(
          title: context.loc.settings.itemFilters.removeMarked,
          value: filterMarked,
          onChanged: onFilterMarkedChanged,
          trailingIcon: const Icon(
            Icons.star,
            color: Colors.yellow,
          ),
        ),
        SettingsToggle(
          title: context.loc.settings.itemFilters.removeFavourited,
          value: filterFavourites,
          onChanged: onFilterFavouritesChanged,
          trailingIcon: const Icon(Icons.favorite, color: Colors.red),
        ),
        SettingsToggle(
          title: context.loc.settings.itemFilters.removeSnatched,
          value: filterSnatched,
          onChanged: onFilterSnatchedChanged,
          trailingIcon: const Icon(Icons.file_download_outlined),
        ),
        SettingsToggle(
          title: context.loc.settings.itemFilters.removeAI,
          value: filterAi,
          onChanged: onFilterAiChanged,
          trailingIcon: const FaIcon(FontAwesomeIcons.robot, size: 20),
        ),
        const _HiddenPostsTile(),
      ],
    );
  }
}

/// Posts hidden by hand (drawer "Hide selected" / viewer hide button), with a way to bring them back.
class _HiddenPostsTile extends StatefulWidget {
  const _HiddenPostsTile();

  @override
  State<_HiddenPostsTile> createState() => _HiddenPostsTileState();
}

class _HiddenPostsTileState extends State<_HiddenPostsTile> {
  @override
  Widget build(BuildContext context) {
    final filter = AiTagFilter.instance;
    final count = filter.flaggedCount;
    return ListTile(
      leading: const Icon(Icons.visibility_off),
      title: const Text('Posts you hid by hand'),
      subtitle: Text(
        count == 0
            ? 'None yet. Long-press posts to select them, then use "Hide selected" in the side drawer'
            : '$count hidden - they count as hidden posts (removed if "Remove hidden" is on, otherwise marked)',
      ),
      trailing: count == 0
          ? null
          : TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Unhide all?'),
                    content: Text('Bring back all $count posts you hid by hand?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Unhide all')),
                    ],
                  ),
                );
                if (ok != true) return;
                await filter.clearFlagged();
                SearchHandler.instance.filterCurrentFetched();
                if (mounted) setState(() {});
              },
              child: const Text('Unhide all'),
            ),
    );
  }
}
