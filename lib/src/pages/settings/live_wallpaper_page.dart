import 'dart:async';

import 'package:flutter/material.dart';

import 'package:url_launcher/url_launcher_string.dart';

import 'package:lolisnatcher/src/data/booru.dart';
import 'package:lolisnatcher/src/handlers/live_wallpaper_handler.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/widgets/common/flash_elements.dart';
import 'package:lolisnatcher/src/widgets/common/settings_widgets.dart';
import 'package:lolisnatcher/src/widgets/preview/tag_search_query_editor_page.dart';

// TODO move strings to slang localization files (i18n) if this gets upstreamed
class LiveWallpaperPage extends StatefulWidget {
  const LiveWallpaperPage({super.key});

  @override
  State<LiveWallpaperPage> createState() => _LiveWallpaperPageState();
}

class _LiveWallpaperPageState extends State<LiveWallpaperPage> {
  static const List<int> intervals = [0, 5, 15, 30, 60, 180, 360, 720, 1440];
  static const List<int> tintPresets = [
    0xFFFF80AB, // pink
    0xFFB388FF, // purple
    0xFF82B1FF, // blue
    0xFF64FFDA, // teal
    0xFFFFD180, // amber
    0xFFFF8A65, // orange
    0xFF000000, // black
    0xFFFFFFFF, // white
  ];

  final SettingsHandler settingsHandler = SettingsHandler.instance;
  final TextEditingController tagsController = TextEditingController();
  final TextEditingController limitController = TextEditingController();

  LiveWallpaperConfig? config;
  LiveWallpaperStatus status = const LiveWallpaperStatus();
  List<LiveWallpaperShownItem> history = const [];
  Booru? selectedBooru;
  bool isFetching = false;
  String fetchProgress = '';
  Timer? statusTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // keep status (active / current index) fresh while the page is open
    statusTimer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshStatus());
  }

  @override
  void dispose() {
    statusTimer?.cancel();
    tagsController.dispose();
    limitController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loaded = await LiveWallpaperHandler.getConfig();
    final boorus = settingsHandler.booruList;
    Booru? booru;
    for (final b in boorus) {
      if (b.name == loaded.booruName) {
        booru = b;
        break;
      }
    }
    booru ??= boorus.isNotEmpty ? boorus.first : null;

    tagsController.text = loaded.tags.isNotEmpty || loaded.booruName.isNotEmpty ? loaded.tags : (booru?.defTags ?? '');
    limitController.text = loaded.postLimit.toString();
    if (!mounted) return;
    setState(() {
      config = loaded;
      selectedBooru = booru;
    });
    await _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final newStatus = await LiveWallpaperHandler.getStatus();
      final newHistory = await LiveWallpaperHandler.getHistory();
      if (mounted) {
        setState(() {
          status = newStatus;
          history = newHistory;
        });
      }
    } catch (_) {}
  }

  /// Applies a change locally and pushes it to the running wallpaper immediately (live preview).
  void _update(void Function(LiveWallpaperConfig c) change) {
    final c = config;
    if (c == null) return;
    setState(() => change(c));
    unawaited(LiveWallpaperHandler.setConfig(c));
  }

  Future<void> _fetch() async {
    final c = config;
    final booru = selectedBooru;
    if (c == null || booru == null || isFetching) return;
    FocusScope.of(context).unfocus();

    c
      ..booruName = booru.name ?? ''
      ..tags = tagsController.text.trim()
      ..postLimit = (int.tryParse(limitController.text) ?? c.postLimit).clamp(1, 1000);
    await LiveWallpaperHandler.setConfig(c);

    setState(() {
      isFetching = true;
      fetchProgress = 'Searching...';
    });

    try {
      final stored = await LiveWallpaperHandler.buildPlaylist(
        booru: booru,
        tags: c.tags,
        limit: c.postLimit,
        wideMode: c.wideMode,
        minScore: c.minScore,
        minResolution: c.minResolution,
        onProgress: (found, page) {
          if (mounted) setState(() => fetchProgress = 'Found $found images (page $page)');
        },
        onScanProgress: (done, total) {
          if (mounted) setState(() => fetchProgress = 'AI filter: checked $done of $total posts');
        },
      );
      if (!mounted) return;
      FlashElements.showSnackbar(
        context: context,
        title: const Text('Wallpaper playlist updated'),
        content: Text('$stored images from ${booru.name}'),
        leadingIcon: Icons.wallpaper,
        sideColor: Colors.green,
      );
    } catch (e) {
      if (!mounted) return;
      FlashElements.showSnackbar(
        context: context,
        title: const Text('Could not build playlist'),
        content: Text(e.toString()),
        leadingIcon: Icons.error_outline,
        leadingIconColor: Colors.red,
        sideColor: Colors.red,
      );
    } finally {
      if (mounted) {
        setState(() {
          isFetching = false;
          fetchProgress = '';
        });
      }
      unawaited(_refreshStatus());
    }
  }

  String _intervalLabel(int? minutes) {
    if (minutes == null || minutes == 0) return 'Never (manual / double tap only)';
    if (minutes < 60) return 'Every $minutes minutes';
    final hours = minutes ~/ 60;
    return hours == 1 ? 'Every hour' : 'Every $hours hours';
  }

  String _timeAgo(DateTime? date) {
    if (date == null) return 'never';
    final diff = DateTime.now().difference(date);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes} min ago';
    if (diff.inDays < 1) return '${diff.inHours} h ago';
    return '${diff.inDays} d ago';
  }

  Future<void> _openPost(String postUrl) async {
    if (postUrl.isEmpty) return;
    try {
      await launchUrlString(postUrl, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _neverShow(LiveWallpaperShownItem? item) async {
    await LiveWallpaperHandler.neverShow(item?.url);
    if (mounted) {
      FlashElements.showSnackbar(
        context: context,
        title: const Text("Won't show this image again"),
        content: const Text('Undo all of these under Rotation > Never show again'),
      );
    }
    await Future.delayed(const Duration(seconds: 1));
    unawaited(_refreshStatus());
  }

  Widget _thumb(LiveWallpaperShownItem item, {double width = 64, double height = 88}) {
    final colorScheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: width,
        height: height,
        child: item.previewUrl.startsWith('http')
            ? Image.network(
                item.previewUrl,
                headers: item.headers,
                fit: BoxFit.cover,
                cacheWidth: (width * 2).round(),
                errorBuilder: (_, _, _) => ColoredBox(
                  color: colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.image_not_supported_outlined),
                ),
              )
            : ColoredBox(color: colorScheme.surfaceContainerHighest, child: const Icon(Icons.image)),
      ),
    );
  }

  void _historyActions(LiveWallpaperShownItem item) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(padding: const EdgeInsets.all(8), child: _thumb(item, width: 120, height: 160)),
            ListTile(
              leading: const Icon(Icons.wallpaper),
              title: const Text('Show this again'),
              onTap: () async {
                Navigator.of(context).pop();
                await LiveWallpaperHandler.showAgain(item.url);
                await Future.delayed(const Duration(seconds: 2));
                unawaited(_refreshStatus());
              },
            ),
            if (item.postUrl.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Open post'),
                onTap: () {
                  Navigator.of(context).pop();
                  _openPost(item.postUrl);
                },
              ),
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text('Never show again'),
              onTap: () {
                Navigator.of(context).pop();
                _neverShow(item);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _historyStrip() {
    if (history.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Recently shown'),
        SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: history.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) => InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _historyActions(history[i]),
              child: _thumb(history[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Text(
        text,
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _slider({
    required String title,
    required int value,
    required int min,
    required int max,
    required void Function(LiveWallpaperConfig c, int v) apply,
    String Function(int v)? label,
    int? divisions,
  }) {
    return ListTile(
      title: Row(
        children: [
          Expanded(child: Text(title)),
          Text(label?.call(value) ?? '$value'),
        ],
      ),
      subtitle: Slider(
        value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
        min: min.toDouble(),
        max: max.toDouble(),
        divisions: divisions ?? (max - min),
        // update the label while dragging, but only push to the wallpaper when released
        onChanged: (v) => setState(() => apply(config!, v.round())),
        onChangeEnd: (v) => _update((c) => apply(c, v.round())),
      ),
    );
  }

  Widget _statusCard() {
    final colorScheme = Theme.of(context).colorScheme;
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
                  status.isActive ? Icons.check_circle : Icons.wallpaper,
                  color: status.isActive ? Colors.green : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    status.isActive ? 'LoliSnatcher is your live wallpaper' : 'Live wallpaper is not active',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              status.playlistSize > 0
                  ? 'Image ${status.index + 1} of ${status.playlistSize} · changed ${_timeAgo(status.lastChangeAt)} · '
                        'playlist updated ${_timeAgo(status.playlistUpdatedAt)}'
                  : 'No images yet - pick a booru and tags below, then press "Fetch images".',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            if (status.batterySaverPaused) ...[
              const SizedBox(height: 4),
              const Text(
                'Paused while Battery Saver is on (double tap or the Quick Settings tile still work)',
                style: TextStyle(fontSize: 12, color: Colors.orange),
              ),
            ],
            if (status.downloadCount > 0 || status.blockedCount > 0) ...[
              const SizedBox(height: 4),
              Text(
                '${status.downloadCount} images loaded · ${status.blockedCount} times blocked (captcha / rate limit)',
                style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
            if (status.lastError.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: status.consecutiveFailures > 0 ? Colors.orange : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      status.consecutiveFailures > 0
                          ? 'Not changing - ${status.consecutiveFailures} failed tries. Last: ${status.lastError} (${_timeAgo(status.lastErrorAt)})'
                          : 'Last problem ${_timeAgo(status.lastErrorAt)} (recovered): ${status.lastError}',
                      style: TextStyle(
                        fontSize: 12,
                        color: status.consecutiveFailures > 0 ? Colors.orange : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () async {
                    final ok = await LiveWallpaperHandler.openPicker();
                    if (!ok && mounted) {
                      FlashElements.showSnackbar(
                        context: context,
                        title: const Text('Could not open the wallpaper picker'),
                        content: const Text('Set it manually: long press home screen > Wallpapers > Live wallpapers.'),
                        sideColor: Colors.orange,
                      );
                    }
                  },
                  icon: const Icon(Icons.wallpaper),
                  label: Text(status.isActive ? 'Preview' : 'Set as wallpaper'),
                ),
                OutlinedButton.icon(
                  onPressed: status.playlistSize > 0
                      ? () async {
                          await LiveWallpaperHandler.next();
                          await Future.delayed(const Duration(seconds: 2));
                          unawaited(_refreshStatus());
                        }
                      : null,
                  icon: const Icon(Icons.skip_next),
                  label: const Text('Next image'),
                ),
                if (status.current?.postUrl.isNotEmpty == true)
                  OutlinedButton.icon(
                    onPressed: () => _openPost(status.current!.postUrl),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Open post'),
                  ),
                if (status.current != null)
                  OutlinedButton.icon(
                    onPressed: () => _neverShow(null),
                    icon: const Icon(Icons.block),
                    label: const Text('Never show again'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = config;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: const SettingsAppBar(title: 'Live wallpaper'),
      body: c == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                _statusCard(),
                _historyStrip(),

                // ---------------------------------------------------------------- source
                _sectionTitle('Source'),
                SettingsBooruDropdown(
                  value: selectedBooru,
                  title: 'Booru',
                  onChanged: (Booru? newValue) {
                    setState(() {
                      if (newValue != null && newValue.name != selectedBooru?.name && tagsController.text.trim().isEmpty) {
                        tagsController.text = newValue.defTags ?? '';
                      }
                      selectedBooru = newValue;
                    });
                  },
                ),
                // same tag picker as the Snatcher page: live suggestions from the selected booru,
                // search history and pinned tags
                TagSearchBox(
                  controller: tagsController,
                  title: 'Tags',
                  hintText: 'Tap to search tags',
                  booru: selectedBooru,
                  allowMultipleTags: true,
                  clearable: true,
                  onChanged: (_, _) => setState(() {}),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Your hidden tags and filters are applied too.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                SettingsTextInput(
                  controller: limitController,
                  title: 'Max images in playlist',
                  inputType: TextInputType.number,
                  numberButtons: true,
                  numberStep: 50,
                  numberMin: 1,
                  numberMax: 1000,
                  resetText: () => '100',
                ),
                SettingsDropdown<int>(
                  value: c.minScore,
                  items: const [0, 5, 10, 25, 50, 100, 250, 500],
                  onChanged: (v) => _update((c) => c.minScore = v ?? 0),
                  title: 'Minimum score',
                  itemTitleBuilder: (v) => v == null || v == 0 ? 'Any' : '$v+',
                ),
                SettingsDropdown<int>(
                  value: c.minResolution,
                  items: const [0, 720, 1080, 1440, 2160],
                  onChanged: (v) => _update((c) => c.minResolution = v ?? 0),
                  title: 'Minimum resolution',
                  itemTitleBuilder: (v) => v == null || v == 0 ? 'Any' : '${v}p (shorter side)',
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Quality filters apply on the next fetch. Posts the booru gives no score or size for are kept.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: FilledButton.tonalIcon(
                    onPressed: isFetching || selectedBooru == null ? null : _fetch,
                    icon: isFetching
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.download),
                    label: Text(isFetching ? fetchProgress : 'Fetch images & apply'),
                  ),
                ),
                SettingsToggle(
                  value: c.autoRefreshOnLaunch,
                  onChanged: (v) => _update((c) => c.autoRefreshOnLaunch = v),
                  title: 'Refresh playlist on app start',
                  subtitle: const Text('Re-run this search once a day when LoliSnatcher is opened, to get new posts'),
                ),

                // ---------------------------------------------------------------- rotation
                _sectionTitle('Rotation'),
                SettingsDropdown<int>(
                  value: c.intervalMinutes,
                  items: intervals.contains(c.intervalMinutes) ? intervals : [...intervals, c.intervalMinutes],
                  onChanged: (v) => _update((c) => c.intervalMinutes = v ?? 60),
                  title: 'Change image',
                  itemTitleBuilder: _intervalLabel,
                ),
                SettingsToggle(
                  value: c.changeOnWake,
                  onChanged: (v) => _update((c) => c.changeOnWake = v),
                  title: 'New image each time you wake the phone',
                  subtitle: const Text(
                    'Loads the next image when the screen turns off, so it is ready instantly. Works with or without the timer above',
                  ),
                ),
                SettingsToggle(
                  value: c.shuffle,
                  onChanged: (v) => _update((c) => c.shuffle = v),
                  title: 'Shuffle',
                ),
                SettingsToggle(
                  value: c.doubleTapNext,
                  onChanged: (v) => _update((c) => c.doubleTapNext = v),
                  title: 'Double tap for next image',
                  subtitle: const Text('Double tap an empty spot on the home screen'),
                ),
                SettingsToggle(
                  value: c.wifiOnly,
                  onChanged: (v) => _update((c) => c.wifiOnly = v),
                  title: 'Only change on Wi-Fi',
                  subtitle: const Text('Automatic changes wait for an unmetered connection'),
                ),
                SettingsToggle(
                  value: c.pauseOnBatterySaver,
                  onChanged: (v) => _update((c) => c.pauseOnBatterySaver = v),
                  title: 'Pause on Battery Saver',
                  subtitle: const Text('No automatic changes while Battery Saver is on'),
                ),
                SettingsToggle(
                  value: c.prefetch,
                  onChanged: (v) => _update((c) => c.prefetch = v),
                  title: 'Download the next image early',
                  subtitle: const Text('On Wi-Fi, so the next change is instant and works offline'),
                ),
                ListTile(
                  title: const Text('Never show again'),
                  subtitle: Text(
                    status.neverShowCount == 0
                        ? 'No images hidden. Use "Never show again" on the current or a recent image'
                        : '${status.neverShowCount} images hidden from the wallpaper',
                  ),
                  trailing: status.neverShowCount == 0
                      ? null
                      : TextButton(
                          onPressed: () async {
                            await LiveWallpaperHandler.clearNeverShow();
                            unawaited(_refreshStatus());
                          },
                          child: const Text('Reset'),
                        ),
                ),

                // ---------------------------------------------------------------- privacy
                _sectionTitle('Privacy'),
                _slider(
                  title: 'Blur on lock screen',
                  value: c.lockScreenBlur,
                  min: 0,
                  max: 25,
                  label: (v) => v == 0 ? 'Off' : '$v',
                  apply: (c, v) => c.lockScreenBlur = v,
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'Discreet mode: the image is blurred while the phone is locked and sharp once unlocked. '
                    'To also use the wallpaper on the lock screen, choose "Home and lock screen" when setting it.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),

                // ---------------------------------------------------------------- display
                _sectionTitle('Display'),
                SettingsSegmentedButton<LiveWallpaperScaleMode>(
                  value: c.scaleMode,
                  values: LiveWallpaperScaleMode.values,
                  itemTitleBuilder: (m) => m.label,
                  onChanged: (v) => _update((c) => c.scaleMode = v),
                  title: 'Scaling',
                  subtitle: const Text('For images with roughly the same shape as your screen'),
                ),
                SettingsDropdown<LiveWallpaperWideMode>(
                  value: c.wideMode,
                  items: LiveWallpaperWideMode.values,
                  onChanged: (v) => _update((c) => c.wideMode = v ?? LiveWallpaperWideMode.blur),
                  title: 'Landscape & odd-shaped images',
                  subtitle: Text(c.wideMode.description),
                  itemTitleBuilder: (m) => m?.label ?? '',
                  itemSubtitleBuilder: (m) => m?.description ?? '',
                ),
                SettingsToggle(
                  value: c.parallax,
                  onChanged: (v) => _update((c) => c.parallax = v),
                  title: 'Parallax scrolling',
                  subtitle: const Text('Image pans as you swipe between home screen pages (Crop mode)'),
                ),
                SettingsToggle(
                  value: c.kenBurns,
                  onChanged: (v) => _update((c) => c.kenBurns = v),
                  title: 'Pan & zoom animation',
                  subtitle: const Text('Slow "Ken Burns" drift. Uses a little more battery while the home screen is visible'),
                ),
                _slider(
                  title: 'Crossfade',
                  value: c.crossfadeMs,
                  min: 0,
                  max: 3000,
                  divisions: 30,
                  label: (v) => v == 0 ? 'Off' : '${(v / 1000).toStringAsFixed(1)} s',
                  apply: (c, v) => c.crossfadeMs = v,
                ),
                _slider(
                  title: 'Crop focus (tall images)',
                  value: c.cropFocus,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: (v) => v <= 15
                      ? 'Top'
                      : v >= 85
                      ? 'Bottom'
                      : (v - 50).abs() <= 10
                      ? 'Centre'
                      : '$v%',
                  apply: (c, v) => c.cropFocus = v,
                ),
                _slider(
                  title: 'Clock readability',
                  value: c.clockGradient,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: (v) => v == 0 ? 'Off' : '$v%',
                  apply: (c, v) => c.clockGradient = v,
                ),

                // ---------------------------------------------------------------- effects
                _sectionTitle('Effects'),
                _slider(
                  title: 'Blur',
                  value: c.blur,
                  min: 0,
                  max: 25,
                  label: (v) => v == 0 ? 'Off' : '$v',
                  apply: (c, v) => c.blur = v,
                ),
                _slider(
                  title: 'Dim',
                  value: c.dim,
                  min: 0,
                  max: 90,
                  divisions: 18,
                  label: (v) => '$v%',
                  apply: (c, v) => c.dim = v,
                ),
                _slider(
                  title: 'Saturation',
                  value: c.saturation,
                  min: 0,
                  max: 200,
                  divisions: 40,
                  label: (v) => v == 0 ? 'Grayscale' : '$v%',
                  apply: (c, v) => c.saturation = v,
                ),
                _slider(
                  title: 'Vignette',
                  value: c.vignette,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: (v) => v == 0 ? 'Off' : '$v%',
                  apply: (c, v) => c.vignette = v,
                ),
                _slider(
                  title: 'Tint',
                  value: c.tintStrength,
                  min: 0,
                  max: 100,
                  divisions: 20,
                  label: (v) => v == 0 ? 'Off' : '$v%',
                  apply: (c, v) => c.tintStrength = v,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final color in tintPresets)
                        GestureDetector(
                          onTap: () => _update((c) {
                            c.tintColor = color;
                            if (c.tintStrength == 0) c.tintStrength = 30;
                          }),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: Color(color),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c.tintColor == color
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.outlineVariant,
                                width: c.tintColor == color ? 3 : 1,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: OutlinedButton.icon(
                    onPressed: () => _update((c) {
                      final d = LiveWallpaperConfig();
                      c
                        ..blur = d.blur
                        ..dim = d.dim
                        ..saturation = d.saturation
                        ..vignette = d.vignette
                        ..tintStrength = d.tintStrength
                        ..tintColor = d.tintColor;
                    }),
                    icon: const Icon(Icons.restart_alt),
                    label: const Text('Reset effects'),
                  ),
                ),

                // ---------------------------------------------------------------- danger
                SettingsButton(
                  name: 'Clear playlist',
                  icon: const Icon(Icons.delete_outline),
                  drawTopBorder: true,
                  action: () async {
                    await LiveWallpaperHandler.clear();
                    unawaited(_refreshStatus());
                  },
                ),
              ],
            ),
    );
  }
}
