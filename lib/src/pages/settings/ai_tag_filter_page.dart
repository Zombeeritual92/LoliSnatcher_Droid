import 'dart:async';

import 'package:flutter/material.dart';

import 'package:lolisnatcher/src/handlers/ai_tag_filter_handler.dart';
import 'package:lolisnatcher/src/handlers/search_handler.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/widgets/common/flash_elements.dart';
import 'package:lolisnatcher/src/widgets/common/settings_widgets.dart';

// TODO move strings to slang localization files (i18n) if this gets upstreamed
class AiTagFilterPage extends StatefulWidget {
  const AiTagFilterPage({super.key});

  @override
  State<AiTagFilterPage> createState() => _AiTagFilterPageState();
}

class _AiTagFilterPageState extends State<AiTagFilterPage> {
  final AiTagFilter filter = AiTagFilter.instance;
  final SettingsHandler settingsHandler = SettingsHandler.instance;

  late AiTagFilterConfig config;
  AiTaggerStatus status = const AiTaggerStatus();
  AiTaggerStatus clipStatus = const AiTaggerStatus();
  List<String> vocabulary = const [];
  Timer? statusTimer;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    statusTimer = Timer.periodic(const Duration(seconds: 1), (_) => _refreshStatus());
  }

  @override
  void dispose() {
    statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    await filter.init();
    config = AiTagFilterConfig.fromJson(filter.config.toJson());
    await _refreshStatus();
    if (mounted) setState(() => loading = false);
  }

  Future<void> _refreshStatus() async {
    try {
      final s = await filter.status();
      final cs = await filter.clipStatus();
      if (s.downloaded && vocabulary.isEmpty) {
        vocabulary = await filter.vocabulary();
      }
      if (mounted) {
        setState(() {
          status = s;
          clipStatus = cs;
        });
      }
    } catch (_) {}
  }

  void _update(void Function(AiTagFilterConfig c) change) {
    setState(() => change(config));
    unawaited(_saveAndRefilter());
  }

  /// Saves, then re-applies the filter to the open tab, so edits show up without a new search
  /// (same as hiding a tag from the tag view).
  Future<void> _saveAndRefilter() async {
    await filter.saveConfig(config);
    SearchHandler.instance.filterCurrentFetched();
  }

  String _mb(int bytes) => '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold),
      ),
    );
  }

  // ------------------------------------------------------------------ model card

  Widget _modelCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final Widget body;
    if (!status.supported) {
      body = Text(
        'Not available on this device. The AI engine is only included for 64-bit ARM phones, to keep the app small.',
        style: TextStyle(color: colorScheme.onSurfaceVariant),
      );
    } else if (status.downloading) {
      final p = status.progress;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p == null
                ? 'Downloading… ${_mb(status.downloadedBytes)}'
                : 'Downloading… ${_mb(status.downloadedBytes)} of ${_mb(status.totalBytes)}',
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: p),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: filter.cancelDownload,
            icon: const Icon(Icons.close),
            label: const Text('Cancel (can resume later)'),
          ),
        ],
      );
    } else if (status.downloaded) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Model ready · ${_mb(status.sizeBytes)} · ${filter.cacheSize} posts remembered'
            '${status.lastInferenceMs > 0 ? ' · ${status.lastInferenceMs} ms per image' : ''}',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          ValueListenableBuilder<int>(
            valueListenable: filter.pending,
            builder: (context, pending, _) => ValueListenableBuilder<int>(
              valueListenable: filter.scanned,
              builder: (context, scanned, _) => Text(
                'Checked $scanned posts this session${pending > 0 ? ' · $pending waiting' : ''}',
                style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await filter.clearCache();
                  if (mounted) setState(() {});
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Forget results'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await filter.deleteModel();
                  _update((c) => c.enabled = false);
                  await _refreshStatus();
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete model'),
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Recognises what is in an image and fills in tags a site stripped, so your filters can still hide '
            'those posts. Runs fully on this phone - images are never uploaded anywhere.\n\n'
            'Needs a one-time download of about 380 MB (WD ViT tagger v3 by SmilingWolf, Apache-2.0) from Hugging Face. '
            'Wi-Fi recommended.',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          if (status.error != null) ...[
            const SizedBox(height: 8),
            Text(status.error!, style: const TextStyle(color: Colors.orange, fontSize: 12)),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () async {
              await filter.downloadModel();
              await _refreshStatus();
            },
            icon: const Icon(Icons.download),
            label: Text(status.downloadedBytes > 0 ? 'Resume download' : 'Download model (~380 MB)'),
          ),
        ],
      );
    }

    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  status.downloaded ? Icons.check_circle : Icons.auto_awesome,
                  color: status.downloaded ? Colors.green : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('On-device AI tagger', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            body,
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ tag lists

  Widget _tagList({
    required String title,
    required String subtitle,
    required List<String> tags,
    required void Function(List<String> tags) save,
    required Color color,
  }) {
    final unknown = tags.where((t) => filter.knowsTag(t) == false).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 16)),
          Text(subtitle, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in tags)
                InputChip(
                  avatar: unknown.contains(tag) ? const Icon(Icons.warning_amber_rounded, size: 18, color: Colors.orange) : null,
                  label: Text(tag),
                  side: BorderSide(color: unknown.contains(tag) ? Colors.orange : color),
                  onDeleted: () => save(tags.where((t) => t != tag).toList()),
                ),
            ],
          ),
          // site-style tags (m/m, photoshop, solo_male...) that the Danbooru-trained model never outputs
          for (final tag in unknown) _unknownTagHint(tag, tags, save),
          const SizedBox(height: 6),
          _TagAdder(
            vocabulary: vocabulary,
            onAdd: (tag) {
              if (!tags.contains(tag)) save([...tags, tag]);
            },
          ),
        ],
      ),
    );
  }

  Widget _unknownTagHint(String tag, List<String> tags, void Function(List<String> tags) save) {
    final suggestions = (AiFilterPreset.equivalents[tag] ?? const <String>[])
        .where((t) => filter.knowsTag(t) != false && !tags.contains(t))
        .toList();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            suggestions.isEmpty
                ? '"$tag" is not a tag the AI knows, so it never matches - the model has no equivalent.'
                : '"$tag" is not a tag the AI knows, so it never matches. Use instead:',
            style: const TextStyle(fontSize: 12, color: Colors.orange),
          ),
          for (final s in suggestions)
            ActionChip(
              label: Text(s),
              visualDensity: VisualDensity.compact,
              onPressed: () => save([...tags.where((t) => t != tag), ...suggestions.where((x) => x == s)]),
            ),
        ],
      ),
    );
  }

  void _togglePreset(AiFilterPreset preset, bool on) {
    _update((c) {
      if (on) {
        c.blockTags = {...c.blockTags, ...preset.block}.toList();
        c.keepTags = {...c.keepTags, ...preset.keep}.toList();
      } else {
        // leave keep tags alone: the user may have added them on purpose, and they only ever un-hide
        c.blockTags = c.blockTags.where((t) => !preset.block.contains(t)).toList();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const SettingsAppBar(title: 'AI tag filter'),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _modelCard(),
                SettingsToggle(
                  value: config.enabled && status.downloaded,
                  onChanged: status.downloaded
                      ? (v) => _update((c) => c.enabled = v)
                      : (_) => FlashElements.showSnackbar(
                          context: context,
                          title: const Text('Download the model first'),
                          sideColor: Colors.orange,
                        ),
                  title: 'Use AI tag filter',
                  subtitle: const Text(
                    'Posts the AI tags with a blocked tag are treated like posts with your hidden tags '
                    '(removed or blurred, depending on your filter settings)',
                  ),
                ),

                // ---------------------------------------------------------------- what to hide
                _sectionTitle('What to hide'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in AiFilterPreset.all)
                        FilterChip(
                          label: Text(preset.label),
                          selected: preset.block.every(config.blockTags.contains),
                          onSelected: (v) => _togglePreset(preset, v),
                        ),
                    ],
                  ),
                ),
                _tagList(
                  title: 'Hide when the AI finds',
                  subtitle: 'Tag names use Danbooru style (e.g. male_focus). Start typing for suggestions',
                  tags: config.blockTags,
                  save: (t) => _update((c) => c.blockTags = t),
                  color: Colors.red.withValues(alpha: 0.6),
                ),
                _tagList(
                  title: 'But keep when it also finds',
                  subtitle: 'Wins over the list above - e.g. futanari or hetero keeps futa and m/f posts '
                      'that also have a man in them',
                  tags: config.keepTags,
                  save: (t) => _update((c) => c.keepTags = t),
                  color: Colors.green.withValues(alpha: 0.6),
                ),
                SettingsToggle(
                  value: config.useHiddenTags,
                  onChanged: (v) => _update((c) => c.useHiddenTags = v),
                  title: 'Also use my hidden tags',
                  subtitle: const Text('Hide posts where the AI finds a tag from your normal hidden tags list'),
                ),

                // ---------------------------------------------------------------- no AI needed
                SettingsToggle(
                  value: config.hideUntagged,
                  onChanged: (v) => _update((c) => c.hideUntagged = v),
                  title: 'Hide barely tagged posts',
                  subtitle: Text(
                    'Hide posts with fewer than ${config.untaggedLimit} tags on the boorus below - for sites full of '
                    'untagged uploads. Works without the AI',
                  ),
                ),
                if (config.hideUntagged)
                  ListTile(
                    title: Row(
                      children: [
                        const Expanded(child: Text('Hide when fewer than')),
                        Text('${config.untaggedLimit} tags'),
                      ],
                    ),
                    subtitle: Slider(
                      value: config.untaggedLimit.toDouble(),
                      min: 1,
                      max: 20,
                      divisions: 19,
                      onChanged: (v) => setState(() => config.untaggedLimit = v.round()),
                      onChangeEnd: (v) => _update((c) => c.untaggedLimit = v.round()),
                    ),
                  ),

                // ---------------------------------------------------------------- where / how
                _sectionTitle('Where to scan'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        config.booruNames.isEmpty
                            ? 'All boorus (tap to only scan some)'
                            : 'Only these boorus',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final b in settingsHandler.booruList)
                            if (b.name != null && b.type?.isFavourites != true && b.type?.isDownloads != true)
                              FilterChip(
                                label: Text(b.name!),
                                selected: config.booruNames.contains(b.name),
                                onSelected: (v) => _update(
                                  (c) => c.booruNames = v
                                      ? [...c.booruNames, b.name!]
                                      : c.booruNames.where((n) => n != b.name).toList(),
                                ),
                              ),
                        ],
                      ),
                    ],
                  ),
                ),
                SettingsToggle(
                  value: config.onlySparse,
                  onChanged: (v) => _update((c) => c.onlySparse = v),
                  title: 'Only posts with few tags',
                  subtitle: Text(
                    'Skip posts that have ${config.sparseLimit} or more tags - stripped posts usually have very few. '
                    'Faster, but misses posts that were only partly stripped',
                  ),
                ),
                if (config.onlySparse)
                  ListTile(
                    title: Row(
                      children: [
                        const Expanded(child: Text('Tag limit')),
                        Text('< ${config.sparseLimit} tags'),
                      ],
                    ),
                    subtitle: Slider(
                      value: config.sparseLimit.toDouble(),
                      min: 3,
                      max: 40,
                      divisions: 37,
                      onChanged: (v) => setState(() => config.sparseLimit = v.round()),
                      onChangeEnd: (v) => _update((c) => c.sparseLimit = v.round()),
                    ),
                  ),
                SettingsToggle(
                  value: config.useSample,
                  onChanged: (v) => _update((c) => c.useSample = v),
                  title: 'Scan the larger sample image',
                  subtitle: const Text('More accurate than the thumbnail, but uses more data and is slower'),
                ),
                ListTile(
                  title: Row(
                    children: [
                      const Expanded(child: Text('Strictness')),
                      Text('${(config.threshold * 100).round()}% sure'),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Slider(
                        value: config.threshold,
                        min: 0.15,
                        max: 0.9,
                        divisions: 15,
                        onChanged: (v) => setState(() => config.threshold = v),
                        onChangeEnd: (v) => _update((c) => c.threshold = v),
                      ),
                      const Text(
                        'Lower hides more (including some false alarms), higher only hides clear cases. 35% is a good start',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),

                // ---------------------------------------------------------------- CLIP
                _sectionTitle('Photo & deepfake detector'),
                ..._clipSection(),

                // ---------------------------------------------------------------- flagging
                _sectionTitle('Flagged posts'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Flag a post from the viewer with the flag button (tap: hide it and pick tags to block, '
                    'long-press: just hide it), or long-press posts in the grid to select them and use '
                    '"Flag selected" in the side drawer.\n'
                    'Flagged: ${filter.flaggedCount}'
                    '${filter.flaggedLooksCount > 0 ? ' · ${filter.flaggedLooksCount} looks learned for look-alikes' : ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (filter.flaggedCount > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () async {
                          await filter.clearFlagged();
                          SearchHandler.instance.filterCurrentFetched();
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.outlined_flag),
                        label: const Text('Unflag all'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  // ------------------------------------------------------------------ CLIP section

  Widget _percentSlider({
    required String title,
    required double value,
    required double min,
    required double max,
    required void Function(double v) set,
    String? hint,
  }) {
    return ListTile(
      title: Row(
        children: [
          Expanded(child: Text(title)),
          Text('${(value * 100).round()}%'),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: ((max - min) * 100 / 5).round(),
            onChanged: (v) => setState(() => set(v)),
            onChangeEnd: (v) => _update((c) => set(v)),
          ),
          if (hint != null) Text(hint, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  List<Widget> _clipSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final s = clipStatus;
    final Widget body;
    if (!s.supported) {
      body = Text('Not available on this device.', style: TextStyle(color: colorScheme.onSurfaceVariant));
    } else if (s.downloading) {
      final p = s.progress;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Downloading… ${_mb(s.downloadedBytes)}${p == null ? '' : ' of ${_mb(s.totalBytes)}'}'),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: p),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: filter.cancelClipDownload,
            icon: const Icon(Icons.close),
            label: const Text('Cancel (can resume later)'),
          ),
        ],
      );
    } else if (s.downloaded) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Model ready · ${_mb(s.sizeBytes)}${s.lastInferenceMs > 0 ? ' · ${s.lastInferenceMs} ms per image' : ''}',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              await filter.deleteClip();
              _update((c) => c.clipEnabled = false);
              await _refreshStatus();
            },
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete model'),
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Judges what an image looks like rather than what is in it: catches real photos, deepfakes and '
            'photoshopped celebrity edits (which the tagger cannot see, it only knows drawn art), and learns '
            'the look of posts you flag to hide look-alikes. Runs on this phone; works without the tagger.\n\n'
            'One-time download of about 90 MB (OpenAI CLIP ViT-B/32, MIT) from Hugging Face.',
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
          if (s.error != null) ...[
            const SizedBox(height: 8),
            Text(s.error!, style: const TextStyle(color: Colors.orange, fontSize: 12)),
          ],
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () async {
              await filter.downloadClip();
              await _refreshStatus();
            },
            icon: const Icon(Icons.download),
            label: Text(s.downloadedBytes > 0 ? 'Resume download' : 'Download model (~90 MB)'),
          ),
        ],
      );
    }

    final boorus = settingsHandler.booruList
        .where((b) => b.name != null && b.type?.isFavourites != true && b.type?.isDownloads != true)
        .toList();

    return [
      Card(
        margin: const EdgeInsets.all(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    s.downloaded ? Icons.check_circle : Icons.photo_camera_outlined,
                    color: s.downloaded ? Colors.green : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Photo & look detector (CLIP)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              body,
            ],
          ),
        ),
      ),
      SettingsToggle(
        value: config.clipEnabled && s.downloaded,
        onChanged: s.downloaded
            ? (v) => _update((c) => c.clipEnabled = v)
            : (_) => FlashElements.showSnackbar(
                context: context,
                title: const Text('Download the model first'),
                sideColor: Colors.orange,
              ),
        title: 'Use photo & look detector',
      ),
      if (config.clipEnabled && s.downloaded) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                config.clipBooruNames.isEmpty ? 'All boorus (tap to only check some)' : 'Only these boorus',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final b in boorus)
                    FilterChip(
                      label: Text(b.name!),
                      selected: config.clipBooruNames.contains(b.name),
                      onSelected: (v) => _update(
                        (c) => c.clipBooruNames = v
                            ? [...c.clipBooruNames, b.name!]
                            : c.clipBooruNames.where((n) => n != b.name).toList(),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        SettingsToggle(
          value: config.clipBlockPhotos,
          onChanged: (v) => _update((c) => c.clipBlockPhotos = v),
          title: 'Hide real photos, deepfakes & photo edits',
          subtitle: const Text('Drawn art (even realistic) is kept'),
        ),
        if (config.clipBlockPhotos)
          _percentSlider(
            title: 'Hide when it looks like a photo',
            value: config.clipPhotoThreshold,
            min: 0.5,
            max: 0.98,
            set: (v) => config.clipPhotoThreshold = v,
            hint: 'Real photos score ~95%, realistic paintings 65-80%, anime ~5%. 85% is a good start',
          ),
        SettingsToggle(
          value: config.clipBlock3d,
          onChanged: (v) => _update((c) => c.clipBlock3d = v),
          title: 'Hide 3D renders',
        ),
        if (config.clipBlock3d)
          _percentSlider(
            title: 'Hide when it looks 3D',
            value: config.clip3dThreshold,
            min: 0.5,
            max: 0.98,
            set: (v) => config.clip3dThreshold = v,
          ),
        SettingsToggle(
          value: config.clipBlockLowQuality,
          onChanged: (v) => _update((c) => c.clipBlockLowQuality = v),
          title: 'Hide low quality images',
          subtitle: const Text('Blurry, heavily compressed or crudely drawn. Rougher guess than the others'),
        ),
        if (config.clipBlockLowQuality)
          _percentSlider(
            title: 'Hide when it looks low quality',
            value: config.clipLowQualityThreshold,
            min: 0.5,
            max: 0.98,
            set: (v) => config.clipLowQualityThreshold = v,
          ),
        SettingsToggle(
          value: config.clipLookalikes,
          onChanged: (v) => _update((c) => c.clipLookalikes = v),
          title: 'Hide look-alikes of flagged posts',
          subtitle: Text(
            filter.flaggedLooksCount == 0
                ? 'Flag some posts first - the detector learns what they look like'
                : 'Learned from ${filter.flaggedLooksCount} flagged posts',
          ),
        ),
        if (config.clipLookalikes)
          _percentSlider(
            title: 'How similar',
            value: config.clipLookalikeThreshold,
            min: 0.75,
            max: 0.98,
            set: (v) => config.clipLookalikeThreshold = v,
            hint: 'Lower hides more of the same style, higher only near-copies (edits of the same photo, reposts)',
          ),
      ],
    ];
  }
}

/// Text field with suggestions from the model's tag vocabulary.
class _TagAdder extends StatefulWidget {
  const _TagAdder({required this.vocabulary, required this.onAdd});

  final List<String> vocabulary;
  final void Function(String tag) onAdd;

  @override
  State<_TagAdder> createState() => _TagAdderState();
}

class _TagAdderState extends State<_TagAdder> {
  TextEditingController? _controller;
  FocusNode? _focusNode;

  void _submit(String value) {
    final tag = value.trim().toLowerCase().replaceAll(' ', '_');
    if (tag.isEmpty) return;
    widget.onAdd(tag);
    _controller?.clear();
  }

  @override
  Widget build(BuildContext context) {
    final bool known = widget.vocabulary.isNotEmpty;
    return Autocomplete<String>(
      optionsBuilder: (value) {
        final q = value.text.trim().toLowerCase().replaceAll(' ', '_');
        if (q.isEmpty || !known) return const Iterable<String>.empty();
        final starts = widget.vocabulary.where((t) => t.startsWith(q));
        final contains = widget.vocabulary.where((t) => !t.startsWith(q) && t.contains(q));
        return [...starts.take(15), ...contains.take(10)];
      },
      onSelected: _submit,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        _controller = controller;
        _focusNode = focusNode;
        return TextField(
          controller: controller,
          focusNode: _focusNode,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            hintText: known ? 'Add a tag' : 'Add a tag (suggestions after the model is downloaded)',
            suffixIcon: IconButton(icon: const Icon(Icons.add), onPressed: () => _submit(controller.text)),
          ),
          onSubmitted: _submit,
        );
      },
    );
  }
}
