import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'package:lolisnatcher/src/data/booru.dart';
import 'package:lolisnatcher/src/data/booru_item.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/utils/dio_network.dart';
import 'package:lolisnatcher/src/utils/logger.dart';
import 'package:lolisnatcher/src/utils/tools.dart';

/// A one-tap starting point for the block / keep lists. Tag names use the model's (Danbooru) vocabulary.
class AiFilterPreset {
  const AiFilterPreset(this.label, this.block, [this.keep = const []]);
  final String label;
  final List<String> block;
  final List<String> keep;

  static const List<AiFilterPreset> all = [
    AiFilterPreset('Gay male', ['yaoi', 'male_focus', 'bara'], ['futanari', 'hetero']),
    AiFilterPreset('Furry', ['furry', 'furry_male', 'furry_female', 'body_fur']),
    AiFilterPreset('Gore', ['guro']),
    AiFilterPreset('Vore', ['vore']),
    AiFilterPreset('Inflation', ['inflation']),
    AiFilterPreset('Bestiality', ['bestiality']),
    AiFilterPreset('Pregnant', ['pregnant']),
    AiFilterPreset('Diapers', ['diaper']),
    // quality: the closest things a Danbooru-trained tagger knows to "photoshop edit" / low effort uploads
    AiFilterPreset('Photo edits & realistic', ['realistic', 'photorealistic', 'real_life_insert', 'collage']),
    AiFilterPreset('Sketches', ['sketch']),
    AiFilterPreset('Watermarked', ['watermark', 'sample_watermark']),
  ];

  /// Common booru tags the model doesn't know, with its closest tags (empty = no equivalent).
  static const Map<String, List<String>> equivalents = {
    'm/m': ['yaoi'],
    'gay': ['yaoi'],
    'barazoku': ['bara'],
    'solo_male': ['male_focus'],
    'hairy_anus': ['anal_hair'],
    'photoshop': ['realistic', 'real_life_insert', 'collage'],
    'edit': ['real_life_insert', 'collage'],
    'photo_manipulation': ['realistic', 'real_life_insert'],
    '3d': ['realistic'],
    'real': ['realistic', 'photorealistic'],
    'trap': ['otoko_no_ko'],
    'femboy': ['otoko_no_ko'],
    'crossdressing': ['crossdressing'],
    'trans': [],
    'transgender': [],
    'low_quality': [],
    'lowres': [],
    'scat': [],
    'feral': [],
    'anthro': ['furry'],
  };
}

class AiTagFilterConfig {
  AiTagFilterConfig({
    this.enabled = false,
    this.booruNames = const [],
    this.onlySparse = false,
    this.sparseLimit = 15,
    this.useSample = false,
    this.threshold = 0.35,
    this.blockTags = const [],
    this.keepTags = const [],
    this.useHiddenTags = true,
    this.hideUntagged = false,
    this.untaggedLimit = 5,
    this.clipEnabled = false,
    this.clipBooruNames = const [],
    this.clipBlockPhotos = true,
    this.clipPhotoThreshold = 0.85,
    this.clipBlock3d = false,
    this.clip3dThreshold = 0.8,
    this.clipBlockLowQuality = false,
    this.clipLowQualityThreshold = 0.75,
    this.clipLookalikes = true,
    this.clipLookalikeThreshold = 0.9,
  });

  factory AiTagFilterConfig.fromJson(Map<String, dynamic> json) {
    List<String> list(dynamic v) => (v as List?)?.map((e) => e.toString()).toList() ?? const [];
    return AiTagFilterConfig(
      enabled: json['enabled'] == true,
      booruNames: list(json['booruNames']),
      onlySparse: json['onlySparse'] == true,
      sparseLimit: (json['sparseLimit'] as num?)?.toInt() ?? 15,
      useSample: json['useSample'] == true,
      threshold: (json['threshold'] as num?)?.toDouble() ?? 0.35,
      blockTags: list(json['blockTags']),
      keepTags: list(json['keepTags']),
      useHiddenTags: json['useHiddenTags'] != false,
      hideUntagged: json['hideUntagged'] == true,
      untaggedLimit: (json['untaggedLimit'] as num?)?.toInt() ?? 5,
      clipEnabled: json['clipEnabled'] == true,
      clipBooruNames: list(json['clipBooruNames']),
      clipBlockPhotos: json['clipBlockPhotos'] != false,
      clipPhotoThreshold: (json['clipPhotoThreshold'] as num?)?.toDouble() ?? 0.85,
      clipBlock3d: json['clipBlock3d'] == true,
      clip3dThreshold: (json['clip3dThreshold'] as num?)?.toDouble() ?? 0.8,
      clipBlockLowQuality: json['clipBlockLowQuality'] == true,
      clipLowQualityThreshold: (json['clipLowQualityThreshold'] as num?)?.toDouble() ?? 0.75,
      clipLookalikes: json['clipLookalikes'] != false,
      clipLookalikeThreshold: (json['clipLookalikeThreshold'] as num?)?.toDouble() ?? 0.9,
    );
  }

  /// Master switch. Nothing is downloaded or scanned while off.
  bool enabled;

  /// Boorus to scan. Empty = every booru. Favourites / Downloads are never scanned.
  List<String> booruNames;

  /// Only scan posts with fewer than [sparseLimit] tags (the ones a site most likely stripped).
  bool onlySparse;
  int sparseLimit;

  /// Scan the sample image instead of the thumbnail: more accurate, more data and slower.
  bool useSample;

  /// Minimum model confidence (0-1) for a tag to count.
  double threshold;

  /// Hide posts where the model finds any of these tags...
  List<String> blockTags;

  /// ...unless it also finds one of these (e.g. keep futanari or m/f while hiding gay male).
  List<String> keepTags;

  /// Also check the model's tags against the app's normal hidden tags list.
  bool useHiddenTags;

  /// Hide posts with fewer than [untaggedLimit] tags outright, on the selected boorus.
  /// Doesn't need the model.
  bool hideUntagged;
  int untaggedLimit;

  /// Second, optional model (CLIP): judges what an image *looks like* rather than what is in it.
  bool clipEnabled;

  /// Boorus the look check runs on. Empty = every booru.
  List<String> clipBooruNames;

  /// Hide real photos: deepfakes, photoshopped celebrity edits, photo collages.
  bool clipBlockPhotos;
  double clipPhotoThreshold;

  bool clipBlock3d;
  double clip3dThreshold;

  bool clipBlockLowQuality;
  double clipLowQualityThreshold;

  /// Hide posts that look very similar to ones the user flagged.
  bool clipLookalikes;
  double clipLookalikeThreshold;

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'booruNames': booruNames,
    'onlySparse': onlySparse,
    'sparseLimit': sparseLimit,
    'useSample': useSample,
    'threshold': threshold,
    'blockTags': blockTags,
    'keepTags': keepTags,
    'useHiddenTags': useHiddenTags,
    'hideUntagged': hideUntagged,
    'untaggedLimit': untaggedLimit,
    'clipEnabled': clipEnabled,
    'clipBooruNames': clipBooruNames,
    'clipBlockPhotos': clipBlockPhotos,
    'clipPhotoThreshold': clipPhotoThreshold,
    'clipBlock3d': clipBlock3d,
    'clip3dThreshold': clip3dThreshold,
    'clipBlockLowQuality': clipBlockLowQuality,
    'clipLowQualityThreshold': clipLowQualityThreshold,
    'clipLookalikes': clipLookalikes,
    'clipLookalikeThreshold': clipLookalikeThreshold,
  };
}

class AiTaggerStatus {
  const AiTaggerStatus({
    this.supported = true,
    this.downloaded = false,
    this.downloading = false,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.sizeBytes = 0,
    this.loaded = false,
    this.lastInferenceMs = 0,
    this.error,
  });

  factory AiTaggerStatus.fromMap(Map<dynamic, dynamic> map) => AiTaggerStatus(
    supported: map['supported'] != false,
    downloaded: map['downloaded'] == true,
    downloading: map['downloading'] == true,
    downloadedBytes: (map['downloadedBytes'] as num?)?.toInt() ?? 0,
    totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
    sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
    loaded: map['loaded'] == true,
    lastInferenceMs: (map['lastInferenceMs'] as num?)?.toInt() ?? 0,
    error: map['error'] as String?,
  );

  /// False on devices without the bundled engine (only 64-bit ARM is shipped).
  final bool supported;
  final bool downloaded, downloading, loaded;
  final int downloadedBytes, totalBytes, sizeBytes, lastInferenceMs;
  final String? error;

  double? get progress => totalBytes > 0 ? downloadedBytes / totalBytes : null;
}

class _ScanJob {
  _ScanJob(this.item, this.booru, this.onDone);
  final BooruItem item;
  final Booru booru;
  final VoidCallback? onDone;
}


/// Optional on-device AI filtering, used to hide posts whose tags were stripped by the site.
///
/// Two independent, separately downloaded models:
/// - the tagger fills in tags ([BooruItem.aiScores], never mixed into the real tags), checked by [isBlocked];
/// - CLIP describes what an image looks like ([BooruItem.aiClip]), checked by [isClipBlocked]
///   (real photos / deepfakes / edits, 3D, low quality, look-alikes of flagged posts).
/// [BooruItem.isHidden] consults both, so every place that hides or blurs hidden posts
/// (search results, viewer, wallpaper playlist) picks them up without other changes.
class AiTagFilter {
  AiTagFilter._();
  static final AiTagFilter instance = AiTagFilter._();

  static const MethodChannel _channel = MethodChannel('com.noaisu.loliSnatcher/ai_tagger');
  /// Only true when built with --dart-define=LS_AI=true. Otherwise no engine is bundled and every AI feature is hidden.
  static const bool isBuiltIn = bool.fromEnvironment('LS_AI');
  static bool get isSupported => isBuiltIn && Platform.isAndroid;

  static const int _maxQueue = 300;
  static const int _maxCacheEntries = 20000;
  static const int _maxFlaggedLooks = 2000;

  /// Bumped whenever the rules change, so items recompute their hidden state.
  int version = 0;

  AiTagFilterConfig config = AiTagFilterConfig();
  bool _ready = false;
  bool _modelDownloaded = false;
  bool clipDownloaded = false;

  /// Amount of posts waiting for a scan, and scanned this session (for the settings page).
  final ValueNotifier<int> pending = ValueNotifier(0);
  final ValueNotifier<int> scanned = ValueNotifier(0);

  final LinkedHashMap<String, Map<String, double>> _cache = LinkedHashMap();
  final LinkedHashMap<String, Float32List> _clipCache = LinkedHashMap();
  final Queue<_ScanJob> _queue = Queue();
  final Set<String> _queuedKeys = {};
  final Set<String> _failedKeys = {};
  final Map<VoidCallback, Timer> _refilterTimers = {};
  bool _processing = false;
  Timer? _saveTimer;
  Timer? _clipSaveTimer;

  bool get _taggerActive => config.enabled && _modelDownloaded;
  bool get _clipActive => config.clipEnabled && clipDownloaded;
  bool get isActive => isSupported && _ready && (_taggerActive || _clipActive);

  /// Whether the viewer / drawer should offer flagging ("hiding" in lite builds / without models).
  /// Hiding posts by hand works everywhere; the models only add learning on top.
  bool get canFlag => _ready;

  /// Whether flagging also teaches an AI model (otherwise it just hides the post).
  bool get flagTeachesAi => isSupported && (_modelDownloaded || clipDownloaded);

  // ------------------------------------------------------------------ flagging

  /// Posts the user flagged by hand (cache keys). Always hidden, even if the models missed them.
  final Set<String> _flagged = {};

  /// What the flagged posts look like (CLIP), for hiding look-alikes.
  final LinkedHashMap<String, Float32List> _flaggedLooks = LinkedHashMap();
  int get flaggedCount => _flagged.length;
  int get flaggedLooksCount => _flaggedLooks.length;

  bool isFlagged(BooruItem item) {
    if (_flagged.isEmpty) return false;
    final key = _keyOf(item);
    return key != null && _flagged.contains(key);
  }

  Future<void> _saveFlagged() async {
    try {
      final file = await _file('ai_flagged.json');
      await file.writeAsString(jsonEncode(_flagged.toList()));
      final looks = await _file('ai_flagged_looks.json');
      await looks.writeAsString(jsonEncode(_flaggedLooks.map((k, v) => MapEntry(k, _encodeVec(v)))));
    } catch (_) {}
  }

  void _bump() {
    version++;
    SettingsHandler.instance.tagsFiltersMetadataVersion++;
  }

  void _rememberLook(BooruItem item) {
    final key = _keyOf(item);
    final look = item.aiClip;
    if (key == null || look == null || !_flagged.contains(key)) return;
    _flaggedLooks[key] = look;
    while (_flaggedLooks.length > _maxFlaggedLooks) {
      _flaggedLooks.remove(_flaggedLooks.keys.first);
    }
  }

  /// Hides [item] for good and makes sure it has been scanned, so the caller can offer its tags.
  /// Returns the tagger's scores (null if it isn't downloaded or the scan failed).
  Future<Map<String, double>?> flag(BooruItem item, Booru booru) async {
    final key = _keyOf(item);
    if (key == null) return null;
    _flagged.add(key);
    _bump();
    if ((item.aiScores == null && _modelDownloaded) || (item.aiClip == null && clipDownloaded)) {
      await _loadCaches();
      _failedKeys.remove(key);
      await _scan(item, booru, force: true);
    }
    _rememberLook(item);
    _bump();
    await _saveFlagged();
    return item.aiScores;
  }

  /// Flags many posts at once (multi-select). Hides them right away; scanning happens in the background
  /// so their look is learned for the "looks like flagged posts" rule.
  Future<int> flagAll(Iterable<BooruItem> items, Booru booru) async {
    int added = 0;
    final toScan = <BooruItem>[];
    for (final item in items) {
      final key = _keyOf(item);
      if (key == null) continue;
      if (_flagged.add(key)) added++;
      toScan.add(item);
    }
    _bump();
    await _saveFlagged();
    if (_modelDownloaded || clipDownloaded) {
      unawaited(() async {
        await _loadCaches();
        for (final item in toScan) {
          _failedKeys.remove(_keyOf(item));
          await _scan(item, booru, force: true);
          _rememberLook(item);
        }
        _bump();
        await _saveFlagged();
      }());
    }
    return added;
  }

  Future<void> unflagAll(Iterable<BooruItem> items) async {
    bool changed = false;
    for (final item in items) {
      final key = _keyOf(item);
      if (key != null && _flagged.remove(key)) {
        _flaggedLooks.remove(key);
        changed = true;
      }
    }
    if (changed) {
      _bump();
      await _saveFlagged();
    }
  }

  Future<void> unflag(BooruItem item) => unflagAll([item]);

  Future<void> clearFlagged() async {
    _flagged.clear();
    _flaggedLooks.clear();
    _bump();
    await _saveFlagged();
  }

  /// Adds [tags] to the block list (and drops them from the keep list).
  Future<void> addBlockTags(Iterable<String> tags) async {
    final add = tags.map(_norm).where((t) => t.isNotEmpty).toSet();
    if (add.isEmpty) return;
    final next = AiTagFilterConfig.fromJson(config.toJson())
      ..blockTags = {...config.blockTags, ...add}.toList()
      ..keepTags = config.keepTags.where((t) => !add.contains(_norm(t))).toList();
    await saveConfig(next);
  }

  // ------------------------------------------------------------------ setup / persistence

  Future<File> _file(String name) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/$name');
  }

  Future<void> init() async {
    if (_ready) return;
    try {
      // posts hidden by hand: available in every build
      final flaggedFile = await _file('ai_flagged.json');
      if (await flaggedFile.exists()) {
        _flagged.addAll((jsonDecode(await flaggedFile.readAsString()) as List).map((e) => e.toString()));
      }
    } catch (e) {
      Logger.Inst().log('hidden posts load failed: $e', 'AiTagFilter', 'init', null);
    }
    if (!isSupported) {
      _ready = true;
      version++;
      return;
    }
    try {
      final configFile = await _file('ai_tag_filter.json');
      if (await configFile.exists()) {
        config = AiTagFilterConfig.fromJson(jsonDecode(await configFile.readAsString()) as Map<String, dynamic>);
      }
      final looksFile = await _file('ai_flagged_looks.json');
      if (await looksFile.exists()) {
        (jsonDecode(await looksFile.readAsString()) as Map<String, dynamic>).forEach((k, v) {
          final vec = _decodeVec(v as String);
          if (vec != null) _flaggedLooks[k] = vec;
        });
      }
      if (config.enabled || config.clipEnabled) await _loadCaches();
      _modelDownloaded = (await status()).downloaded;
      clipDownloaded = (await clipStatus()).downloaded;
      if (config.clipEnabled || clipDownloaded) await _loadPrompts();
    } catch (e, s) {
      Logger.Inst().log('init failed: $e', 'AiTagFilter', 'init', null, s: s);
    }
    _ready = true;
    version++;
  }

  bool _cacheLoaded = false;

  Future<void> _loadCaches() async {
    if (_cacheLoaded) return;
    _cacheLoaded = true;
    try {
      final cacheFile = await _file('ai_tag_cache.json');
      if (await cacheFile.exists()) {
        final Map<String, dynamic> raw = jsonDecode(await cacheFile.readAsString()) as Map<String, dynamic>;
        raw.forEach((key, value) {
          _cache[key] = (value as Map).map((k, v) => MapEntry(k.toString(), (v as num).toDouble()));
        });
      }
      final clipFile = await _file('ai_clip_cache.json');
      if (await clipFile.exists()) {
        final Map<String, dynamic> raw = jsonDecode(await clipFile.readAsString()) as Map<String, dynamic>;
        raw.forEach((key, value) {
          final vec = _decodeVec(value as String);
          if (vec != null) _clipCache[key] = vec;
        });
      }
    } catch (e) {
      Logger.Inst().log('cache load failed: $e', 'AiTagFilter', '_loadCaches', null);
    }
  }

  Future<void> saveConfig(AiTagFilterConfig newConfig) async {
    if (newConfig.enabled || newConfig.clipEnabled) await _loadCaches();
    if (newConfig.clipEnabled) await _loadPrompts();
    config = newConfig;
    _bump();
    final file = await _file('ai_tag_filter.json');
    await file.writeAsString(jsonEncode(config.toJson()));
  }

  void _scheduleCacheSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 5), () async {
      try {
        final file = await _file('ai_tag_cache.json');
        await file.writeAsString(jsonEncode(_cache));
      } catch (_) {}
    });
  }

  void _scheduleClipSave() {
    _clipSaveTimer?.cancel();
    _clipSaveTimer = Timer(const Duration(seconds: 5), () async {
      try {
        final file = await _file('ai_clip_cache.json');
        await file.writeAsString(jsonEncode(_clipCache.map((k, v) => MapEntry(k, _encodeVec(v)))));
      } catch (_) {}
    });
  }

  Future<void> clearCache() async {
    _cache.clear();
    _clipCache.clear();
    _failedKeys.clear();
    for (final name in ['ai_tag_cache.json', 'ai_clip_cache.json']) {
      final file = await _file(name);
      if (await file.exists()) await file.delete();
    }
  }

  int get cacheSize => max(_cache.length, _clipCache.length);

  /// Embeddings are stored as int8 in base64 (scaled to the vector's largest value, re-normalised on load):
  /// 512 bytes per post instead of ~5 KB of JSON.
  static String _encodeVec(Float32List v) {
    double peak = 0;
    for (final x in v) {
      peak = max(peak, x.abs());
    }
    final scale = peak > 0 ? 127 / peak : 0;
    final bytes = Int8List(v.length);
    for (int i = 0; i < v.length; i++) {
      bytes[i] = (v[i] * scale).round().clamp(-127, 127);
    }
    return base64Encode(bytes.buffer.asUint8List());
  }

  static Float32List? _decodeVec(String s) {
    try {
      final bytes = Int8List.view(base64Decode(s).buffer);
      final v = Float32List(bytes.length);
      double n = 0;
      for (int i = 0; i < bytes.length; i++) {
        v[i] = bytes[i].toDouble();
        n += v[i] * v[i];
      }
      n = sqrt(n);
      if (n > 0) {
        for (int i = 0; i < v.length; i++) {
          v[i] /= n;
        }
      }
      return v;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ model management

  Future<AiTaggerStatus> status() async {
    if (!isSupported) return const AiTaggerStatus();
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('status');
    final s = res == null ? const AiTaggerStatus() : AiTaggerStatus.fromMap(res);
    if (s.downloaded != _modelDownloaded) {
      _modelDownloaded = s.downloaded;
      version++;
    }
    return s;
  }

  Future<void> downloadModel() => _channel.invokeMethod('download');
  Future<void> cancelDownload() => _channel.invokeMethod('cancelDownload');

  Future<void> deleteModel() async {
    _queue.clear();
    _queuedKeys.clear();
    pending.value = 0;
    await _channel.invokeMethod('delete');
    _modelDownloaded = false;
    version++;
  }

  Future<AiTaggerStatus> clipStatus() async {
    if (!isSupported) return const AiTaggerStatus();
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('clipStatus');
    final s = res == null ? const AiTaggerStatus() : AiTaggerStatus.fromMap(res);
    if (s.downloaded != clipDownloaded) {
      clipDownloaded = s.downloaded;
      version++;
    }
    return s;
  }

  Future<void> downloadClip() => _channel.invokeMethod('clipDownload');
  Future<void> cancelClipDownload() => _channel.invokeMethod('clipCancelDownload');

  Future<void> deleteClip() async {
    await _channel.invokeMethod('clipDelete');
    clipDownloaded = false;
    version++;
  }

  List<String>? _vocabulary;

  /// The model's general tags (Danbooru names), for suggestions in the settings page.
  Future<List<String>> vocabulary() async {
    if (_vocabulary != null) return _vocabulary!;
    final res = await _channel.invokeListMethod<String>('vocabulary');
    return _vocabulary = res ?? const [];
  }

  // ------------------------------------------------------------------ rules (tagger)

  static String _norm(String tag) => tag.trim().toLowerCase().replaceAll(' ', '_');

  /// Whether the tagger's [scores] mean the post should be treated as hidden.
  bool isBlocked(Map<String, double>? scores) {
    if (scores == null || scores.isEmpty || !config.enabled) return false;
    final double t = config.threshold;
    bool found(String tag) => (scores[_norm(tag)] ?? 0) >= t;

    if (config.keepTags.any(found)) return false;
    if (config.blockTags.any(found)) return true;
    if (config.useHiddenTags) {
      final hidden = SettingsHandler.instance.hiddenTags;
      for (final entry in scores.entries) {
        if (entry.value >= t && hidden.contains(entry.key)) return true;
      }
    }
    return false;
  }

  /// Whether [item] should be hidden for having (almost) no tags. Works without the model.
  bool hidesAsUntagged(Booru booru, BooruItem item) {
    if (!isSupported || !_ready || !config.hideUntagged) return false;
    if (item.tagsList.length >= config.untaggedLimit) return false;
    return _booruSelected(booru, item);
  }

  /// Whether the model can output [tag] (null while the vocabulary isn't loaded).
  bool? knowsTag(String tag) {
    final v = _vocabulary;
    if (v == null || v.isEmpty) return null;
    return (_vocabularySet ??= v.toSet()).contains(_norm(tag));
  }

  Set<String>? _vocabularySet;

  /// The model's tags above the threshold, best first (for showing in the viewer / debugging).
  List<String> confidentTags(Map<String, double>? scores) {
    if (scores == null) return const [];
    final list = scores.entries.where((e) => e.value >= config.threshold).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return list.map((e) => e.key).toList();
  }

  // ------------------------------------------------------------------ rules (CLIP)

  /// Description embeddings, precomputed offline with the CLIP text encoder (scripts/clip_prompts.py).
  Map<String, List<Float32List>> _prompts = const {};
  double _logitScale = 100;

  Future<void> _loadPrompts() async {
    if (_prompts.isNotEmpty) return;
    try {
      final raw = jsonDecode(await rootBundle.loadString('assets/ai/clip_prompts.json')) as Map<String, dynamic>;
      _logitScale = (raw['logitScale'] as num?)?.toDouble() ?? 100;
      _prompts = (raw['groups'] as Map<String, dynamic>).map(
        (group, rows) => MapEntry(
          group,
          (rows as List).map((r) => Float32List.fromList((r as List).map((x) => (x as num).toDouble()).toList())).toList(),
        ),
      );
    } catch (e) {
      Logger.Inst().log('prompts load failed: $e', 'AiTagFilter', '_loadPrompts', null);
    }
  }

  static double _dot(Float32List a, Float32List b) {
    double s = 0;
    final n = min(a.length, b.length);
    for (int i = 0; i < n; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  /// Softmax over the [groups]' descriptions; returns each group's share (0-1).
  Map<String, double> _groupShares(Float32List look, List<String> groups) {
    final logits = <String, List<double>>{
      for (final g in groups) g: [for (final p in _prompts[g] ?? const <Float32List>[]) _dot(look, p) * _logitScale],
    };
    final all = logits.values.expand((e) => e).toList();
    if (all.isEmpty) return const {};
    final m = all.reduce(max);
    double total = 0;
    final sums = <String, double>{};
    logits.forEach((g, l) {
      final s = l.fold<double>(0, (acc, x) => acc + exp(x - m));
      sums[g] = s;
      total += s;
    });
    return sums.map((g, s) => MapEntry(g, total > 0 ? s / total : 0));
  }

  /// How the image looks: photo / drawing / render3d / lowq shares (for the flag sheet and settings).
  Map<String, double> describeLook(Float32List? look) {
    if (look == null || _prompts.isEmpty) return const {};
    return {
      ..._groupShares(look, const ['photo', 'drawing', 'render3d']),
      'lowq': _groupShares(look, const ['lowq', 'hq'])['lowq'] ?? 0,
    };
  }

  /// Highest similarity (cosine, -1..1) to any flagged post's look.
  double lookalikeScore(Float32List look, {String? ignoreKey}) {
    double best = -1;
    _flaggedLooks.forEach((key, v) {
      if (key == ignoreKey) return;
      final d = _dot(look, v);
      if (d > best) best = d;
    });
    return best;
  }

  /// Whether CLIP's view of [item] means the post should be treated as hidden.
  bool isClipBlocked(BooruItem item) {
    final look = item.aiClip;
    if (look == null || !config.clipEnabled) return false;
    if (_prompts.isNotEmpty) {
      if (config.clipBlockPhotos || config.clipBlock3d) {
        final shares = _groupShares(look, const ['photo', 'drawing', 'render3d']);
        if (config.clipBlockPhotos && (shares['photo'] ?? 0) >= config.clipPhotoThreshold) return true;
        if (config.clipBlock3d && (shares['render3d'] ?? 0) >= config.clip3dThreshold) return true;
      }
      if (config.clipBlockLowQuality &&
          (_groupShares(look, const ['lowq', 'hq'])['lowq'] ?? 0) >= config.clipLowQualityThreshold) {
        return true;
      }
    }
    if (config.clipLookalikes && _flaggedLooks.isNotEmpty) {
      if (lookalikeScore(look, ignoreKey: _keyOf(item)) >= config.clipLookalikeThreshold) return true;
    }
    return false;
  }

  // ------------------------------------------------------------------ scanning

  static String? _keyOf(BooruItem item) {
    final md5 = item.md5String;
    if (md5 != null && md5.isNotEmpty) return 'md5:$md5';
    if (item.fileURL.isNotEmpty) return item.fileURL;
    return null;
  }

  static bool _isUserCollection(Booru booru) => booru.type?.isFavourites == true || booru.type?.isDownloads == true;

  bool _booruSelected(Booru booru, BooruItem item) {
    // Favourites / Downloads were picked by the user themselves: never filter them
    if (_isUserCollection(booru)) return false;
    if (config.booruNames.isEmpty) return true;
    return config.booruNames.contains(booru.name);
  }

  bool _clipBooruSelected(Booru booru) {
    if (_isUserCollection(booru)) return false;
    if (config.clipBooruNames.isEmpty) return true;
    return config.clipBooruNames.contains(booru.name);
  }

  bool _needsTags(Booru booru, BooruItem item) {
    if (!_taggerActive || item.aiScores != null || !_booruSelected(booru, item)) return false;
    return !(config.onlySparse && item.tagsList.length >= config.sparseLimit);
  }

  bool _needsClip(Booru booru, BooruItem item) => _clipActive && item.aiClip == null && _clipBooruSelected(booru);

  bool _wants(Booru booru, BooruItem item) =>
      (_needsTags(booru, item) || _needsClip(booru, item)) && _imageUrl(item).isNotEmpty;

  String _imageUrl(BooruItem item) {
    // videos: their thumbnail is still an image
    if (config.useSample && item.mediaType.value.isImage && item.sampleURL.isNotEmpty) return item.sampleURL;
    return item.thumbnailURL.isNotEmpty ? item.thumbnailURL : (item.mediaType.value.isImage ? item.sampleURL : '');
  }

  /// Applies whatever is already cached for [item]; returns true if nothing is left to scan.
  bool _applyCached(Booru booru, BooruItem item, String key) {
    item.aiScores ??= _cache[key];
    item.aiClip ??= _clipCache[key];
    return !_needsTags(booru, item) && !_needsClip(booru, item);
  }

  /// Called by `BooruHandler.filterFetched` before filtering: applies cached results synchronously
  /// and queues the rest. [refilter] is called (debounced) when queued scans finish.
  void prepare(Iterable<BooruItem> items, Booru booru, VoidCallback refilter) {
    if (!isActive) return;
    for (final item in items) {
      if (!_wants(booru, item)) continue;
      final key = _keyOf(item);
      if (key == null || _failedKeys.contains(key)) continue;
      if (_applyCached(booru, item, key)) continue;
      if (_queuedKeys.add(key)) {
        _queue.add(_ScanJob(item, booru, refilter));
        while (_queue.length > _maxQueue) {
          final dropped = _queue.removeFirst();
          _queuedKeys.remove(_keyOf(dropped.item));
        }
      }
    }
    pending.value = _queue.length;
    unawaited(_process());
  }

  /// Scans [items] right away and waits (used when building the wallpaper playlist).
  Future<void> scanAll(List<BooruItem> items, Booru booru, {void Function(int done, int total)? onProgress}) async {
    if (!isActive) return;
    final todo = items.where((i) => _wants(booru, i)).toList();
    int done = 0;
    for (final item in todo) {
      await _scan(item, booru);
      onProgress?.call(++done, todo.length);
    }
  }

  Future<void> _process() async {
    if (_processing) return;
    _processing = true;
    try {
      while (_queue.isNotEmpty && isActive) {
        final job = _queue.removeFirst();
        _queuedKeys.remove(_keyOf(job.item));
        pending.value = _queue.length;
        if (_wants(job.booru, job.item) && await _scan(job.item, job.booru)) {
          final cb = job.onDone;
          if (cb != null) {
            _refilterTimers[cb]?.cancel();
            _refilterTimers[cb] = Timer(const Duration(milliseconds: 600), () {
              _refilterTimers.remove(cb);
              cb();
            });
          }
        }
      }
    } finally {
      _processing = false;
      pending.value = _queue.length;
    }
  }

  /// Runs whichever models [item] still needs on one download of its image.
  /// [force] runs every downloaded model regardless of the booru / on-off settings (used when flagging).
  /// Returns true when the item got new results.
  Future<bool> _scan(BooruItem item, Booru booru, {bool force = false}) async {
    final key = _keyOf(item);
    if (key == null) return false;
    item.aiScores ??= _cache[key];
    item.aiClip ??= _clipCache[key];
    final wantTags = item.aiScores == null && (force ? _modelDownloaded : _needsTags(booru, item));
    final wantClip = item.aiClip == null && (force ? clipDownloaded : _needsClip(booru, item));
    if (!wantTags && !wantClip) return item.aiScores != null || item.aiClip != null;

    try {
      final url = _imageUrl(item);
      if (url.isEmpty) throw Exception('no image url');
      final res = await DioNetwork.get(
        url,
        headers: await Tools.getFileCustomHeaders(booru, item: item, checkForReferer: true),
        options: Options(responseType: ResponseType.bytes),
      );
      final data = res.data;
      if (data is! List<int>) throw Exception('no image data');
      final bytes = data is Uint8List ? data : Uint8List.fromList(data);

      if (wantTags) {
        final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('tag', {'bytes': bytes});
        final scores = <String, double>{
          for (final e in (raw ?? const {}).entries) e.key.toString(): (e.value as num).toDouble(),
        };
        _cache[key] = scores;
        while (_cache.length > _maxCacheEntries) {
          _cache.remove(_cache.keys.first);
        }
        _scheduleCacheSave();
        item.aiScores = scores;
      }
      if (wantClip) {
        final look = await _channel.invokeMethod<Float32List>('clipEmbed', {'bytes': bytes});
        if (look != null) {
          _clipCache[key] = look;
          while (_clipCache.length > _maxCacheEntries) {
            _clipCache.remove(_clipCache.keys.first);
          }
          _scheduleClipSave();
          item.aiClip = look;
        }
      }
      scanned.value++;
      return true;
    } catch (e) {
      _failedKeys.add(key);
      Logger.Inst().log('scan failed for ${item.postURL}: $e', 'AiTagFilter', '_scan', null);
      return false;
    }
  }
}
