import 'package:flutter/material.dart';

import 'package:lolisnatcher/src/data/booru_item.dart';
import 'package:lolisnatcher/src/handlers/ai_tag_filter_handler.dart';

/// Tags the model finds on a large share of all posts: blocking one of them hides far more than intended.
const Set<String> _veryCommonTags = {
  '1girl', '1boy', '2girls', '2boys', 'multiple_girls', 'multiple_boys', 'solo', 'solo_focus',
  'breasts', 'large_breasts', 'medium_breasts', 'small_breasts', 'nipples', 'navel', 'ass', 'thighs',
  'long_hair', 'short_hair', 'looking_at_viewer', 'blush', 'smile', 'open_mouth', 'simple_background',
  'white_background', 'nude', 'completely_nude', 'penis', 'pussy', 'sex', 'hetero', 'cum', 'censored',
  'uncensored', 'black_hair', 'blonde_hair', 'brown_hair', 'blue_eyes', 'red_eyes', 'thighhighs', 'feet',
};

/// Shown after a post was flagged in the viewer: lets the user block the tags the AI saw on it.
/// Returns true if the user pressed Undo.
Future<bool> showAiFlagSheet(BuildContext context, BooruItem item, Map<String, double>? scores) async {
  final res = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AiFlagSheet(item: item, scores: scores),
  );
  return res == true;
}

class _AiFlagSheet extends StatefulWidget {
  const _AiFlagSheet({required this.item, required this.scores});

  final BooruItem item;
  final Map<String, double>? scores;

  @override
  State<_AiFlagSheet> createState() => _AiFlagSheetState();
}

class _AiFlagSheetState extends State<_AiFlagSheet> {
  final AiTagFilter filter = AiTagFilter.instance;
  final Set<String> selected = {};
  late final List<MapEntry<String, double>> suggestions;
  late bool turnOn = !filter.config.enabled;

  @override
  void initState() {
    super.initState();
    final blocked = filter.config.blockTags.toSet();
    final list = (widget.scores ?? const <String, double>{}).entries
        .where((e) => e.value >= 0.25 && !blocked.contains(e.key))
        .toList()
      ..sort((a, b) {
        // specific tags first: they're the useful ones to block
        final ca = _veryCommonTags.contains(a.key), cb = _veryCommonTags.contains(b.key);
        if (ca != cb) return ca ? 1 : -1;
        return b.value.compareTo(a.value);
      });
    suggestions = list.take(40).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final keep = filter.config.keepTags.toSet();
    final scanned = widget.scores != null;
    final look = filter.describeLook(widget.item.aiClip);
    String pct(String k) => '${((look[k] ?? 0) * 100).round()}%';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.flag, color: theme.colorScheme.error),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Flagged: this post is now hidden', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                  TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Undo')),
                ],
              ),
              const SizedBox(height: 8),
              if (look.isNotEmpty) ...[
                Text(
                  'Looks like: real photo ${pct('photo')} · drawing ${pct('drawing')} · 3D ${pct('render3d')} · '
                  'low quality ${pct('lowq')}',
                  style: theme.textTheme.bodySmall,
                ),
                Text(
                  'Its look was learned: similar-looking posts get hidden too (if "Look-alikes" is on).',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
              ],
              if (!scanned && look.isEmpty)
                const Text("The AI couldn't scan this post (the image didn't load), so there are no tags to suggest.")
              else if (!scanned)
                const SizedBox.shrink()
              else if (suggestions.isEmpty)
                const Text('The AI found nothing new on it: everything it saw is already on your block list.')
              else ...[
                const Text('Block everything with these tags too? Pick the ones you want hidden:'),
                const SizedBox(height: 4),
                Text(
                  'Greyed tags appear on most posts; blocking them hides a lot. Tags on your keep list are marked ★.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final e in suggestions)
                          FilterChip(
                            label: Text(
                              '${keep.contains(e.key) ? '★ ' : ''}${e.key.replaceAll('_', ' ')}  ${(e.value * 100).round()}%',
                              style: _veryCommonTags.contains(e.key) && !selected.contains(e.key)
                                  ? TextStyle(color: theme.disabledColor)
                                  : null,
                            ),
                            selected: selected.contains(e.key),
                            onSelected: (v) => setState(() => v ? selected.add(e.key) : selected.remove(e.key)),
                          ),
                      ],
                    ),
                  ),
                ),
                if (!filter.config.enabled)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: turnOn,
                    onChanged: (v) => setState(() => turnOn = v ?? false),
                    title: const Text('Also turn the AI tag filter on'),
                    subtitle: const Text('Block tags only work while it is on'),
                  ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Just hide this one')),
                  const SizedBox(width: 8),
                  if (scanned && suggestions.isNotEmpty)
                    FilledButton(
                      onPressed: selected.isEmpty
                          ? null
                          : () async {
                              await filter.addBlockTags(selected);
                              if (turnOn && !filter.config.enabled) {
                                await filter.saveConfig(
                                  AiTagFilterConfig.fromJson(filter.config.toJson())..enabled = true,
                                );
                              }
                              if (context.mounted) Navigator.of(context).pop(false);
                            },
                      child: Text(selected.isEmpty ? 'Block tags' : 'Block ${selected.length} tag${selected.length == 1 ? '' : 's'}'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
