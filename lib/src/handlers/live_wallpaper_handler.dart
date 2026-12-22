import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:lolisnatcher/src/data/booru.dart';
import 'package:lolisnatcher/src/data/booru_item.dart';
import 'package:lolisnatcher/src/handlers/ai_tag_filter_handler.dart';
import 'package:lolisnatcher/src/handlers/booru_handler.dart';
import 'package:lolisnatcher/src/handlers/booru_handler_factory.dart';
import 'package:lolisnatcher/src/handlers/settings_handler.dart';
import 'package:lolisnatcher/src/utils/logger.dart';
import 'package:lolisnatcher/src/utils/tools.dart';

enum LiveWallpaperScaleMode {
  crop('Crop to fill screen'),
  fit('Fit whole image'),
  fill('Stretch');

  const LiveWallpaperScaleMode(this.label);
  final String label;

  static LiveWallpaperScaleMode fromName(String? name) =>
      LiveWallpaperScaleMode.values.firstWhere((e) => e.name == name, orElse: () => LiveWallpaperScaleMode.crop);
}

/// How to show images whose shape is far from the screen's (e.g. landscape images on a phone).
enum LiveWallpaperWideMode {
  blur('Fit with blurred background', 'Whole image over a blurred copy of itself'),
  bars('Fit with bars', 'Whole image on the background colour'),
  crop('Crop & pan', 'Fill the screen, pan across it with parallax or pan & zoom'),
  skip('Skip', "Don't show them");

  const LiveWallpaperWideMode(this.label, this.description);
  final String label;
  final String description;

  static LiveWallpaperWideMode fromName(String? name) =>
      LiveWallpaperWideMode.values.firstWhere((e) => e.name == name, orElse: () => LiveWallpaperWideMode.blur);
}

/// Mirrors the native `WallpaperConfig` (android/.../wallpaper/WallpaperConfig.kt).
class LiveWallpaperConfig {
  LiveWallpaperConfig({
    this.intervalMinutes = 60,
    this.changeOnWake = false,
    this.scaleMode = LiveWallpaperScaleMode.crop,
    this.wideMode = LiveWallpaperWideMode.blur,
    this.blur = 0,
    this.dim = 0,
    this.saturation = 100,
    this.tintColor = 0xFFFF80AB,
    this.tintStrength = 0,
    this.vignette = 0,
    this.parallax = true,
    this.kenBurns = false,
    this.crossfadeMs = 1000,
    this.wifiOnly = false,
    this.shuffle = true,
    this.doubleTapNext = true,
    this.backgroundColor = 0xFF000000,
    this.booruName = '',
    this.tags = '',
    this.postLimit = 100,
    this.autoRefreshOnLaunch = true,
    this.lockScreenBlur = 0,
    this.cropFocus = 50,
    this.clockGradient = 0,
    this.pauseOnBatterySaver = true,
    this.prefetch = true,
    this.minScore = 0,
    this.minResolution = 0,
  });

  factory LiveWallpaperConfig.fromMap(Map<dynamic, dynamic> map) {
    final d = LiveWallpaperConfig();
    int i(String k, int def) => (map[k] as num?)?.toInt() ?? def;
    bool b(String k, bool def) => map[k] as bool? ?? def;
    String s(String k, String def) => map[k] as String? ?? def;
    return LiveWallpaperConfig(
      intervalMinutes: i('intervalMinutes', d.intervalMinutes),
      changeOnWake: b('changeOnWake', d.changeOnWake),
      scaleMode: LiveWallpaperScaleMode.fromName(map['scaleMode'] as String?),
      wideMode: LiveWallpaperWideMode.fromName(map['wideMode'] as String?),
      blur: i('blur', d.blur),
      dim: i('dim', d.dim),
      saturation: i('saturation', d.saturation),
      tintColor: i('tintColor', d.tintColor),
      tintStrength: i('tintStrength', d.tintStrength),
      vignette: i('vignette', d.vignette),
      parallax: b('parallax', d.parallax),
      kenBurns: b('kenBurns', d.kenBurns),
      crossfadeMs: i('crossfadeMs', d.crossfadeMs),
      wifiOnly: b('wifiOnly', d.wifiOnly),
      shuffle: b('shuffle', d.shuffle),
      doubleTapNext: b('doubleTapNext', d.doubleTapNext),
      backgroundColor: i('backgroundColor', d.backgroundColor),
      booruName: s('booruName', d.booruName),
      tags: s('tags', d.tags),
      postLimit: i('postLimit', d.postLimit),
      autoRefreshOnLaunch: b('autoRefreshOnLaunch', d.autoRefreshOnLaunch),
      lockScreenBlur: i('lockScreenBlur', d.lockScreenBlur),
      cropFocus: i('cropFocus', d.cropFocus),
      clockGradient: i('clockGradient', d.clockGradient),
      pauseOnBatterySaver: b('pauseOnBatterySaver', d.pauseOnBatterySaver),
      prefetch: b('prefetch', d.prefetch),
      minScore: i('minScore', d.minScore),
      minResolution: i('minResolution', d.minResolution),
    );
  }

  int intervalMinutes;
  bool changeOnWake;
  LiveWallpaperScaleMode scaleMode;
  LiveWallpaperWideMode wideMode;
  int blur;
  int dim;
  int saturation;
  int tintColor;
  int tintStrength;
  int vignette;
  bool parallax;
  bool kenBurns;
  int crossfadeMs;
  bool wifiOnly;
  bool shuffle;
  bool doubleTapNext;
  int backgroundColor;
  String booruName;
  String tags;
  int postLimit;
  bool autoRefreshOnLaunch;

  /// Blur while the lock screen is showing (discreet mode), 0 = off.
  int lockScreenBlur;

  /// Which part of a tall image stays visible when cropping: 0 top, 50 centre, 100 bottom.
  int cropFocus;

  /// Dark gradient behind the clock / status bar, 0..100.
  int clockGradient;
  bool pauseOnBatterySaver;
  bool prefetch;

  /// Playlist quality filters (0 = off).
  int minScore;
  int minResolution;

  Map<String, dynamic> toMap() => {
    'intervalMinutes': intervalMinutes,
    'changeOnWake': changeOnWake,
    'scaleMode': scaleMode.name,
    'wideMode': wideMode.name,
    'blur': blur,
    'dim': dim,
    'saturation': saturation,
    'tintColor': tintColor,
    'tintStrength': tintStrength,
    'vignette': vignette,
    'parallax': parallax,
    'kenBurns': kenBurns,
    'crossfadeMs': crossfadeMs,
    'wifiOnly': wifiOnly,
    'shuffle': shuffle,
    'doubleTapNext': doubleTapNext,
    'backgroundColor': backgroundColor,
    'booruName': booruName,
    'tags': tags,
    'postLimit': postLimit,
    'autoRefreshOnLaunch': autoRefreshOnLaunch,
    'lockScreenBlur': lockScreenBlur,
    'cropFocus': cropFocus,
    'clockGradient': clockGradient,
    'pauseOnBatterySaver': pauseOnBatterySaver,
    'prefetch': prefetch,
    'minScore': minScore,
    'minResolution': minResolution,
  };
}

/// An image the wallpaper showed (or is showing).
class LiveWallpaperShownItem {
  const LiveWallpaperShownItem({
    required this.url,
    this.headers = const {},
    this.postUrl = '',
    this.id = '',
    this.thumbUrl = '',
    this.shownAt,
  });

  factory LiveWallpaperShownItem.fromMap(Map<dynamic, dynamic> map) {
    final int at = (map['shownAt'] as num?)?.toInt() ?? 0;
    return LiveWallpaperShownItem(
      url: map['url'] as String? ?? '',
      headers: (map['headers'] as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ?? const {},
      postUrl: map['postUrl'] as String? ?? '',
      id: map['id']?.toString() ?? '',
      thumbUrl: map['thumbUrl'] as String? ?? '',
      shownAt: at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null,
    );
  }

  final String url;
  final Map<String, String> headers;
  final String postUrl;
  final String id;
  final String thumbUrl;
  final DateTime? shownAt;

  /// Thumbnail if known, otherwise the image itself.
  String get previewUrl => thumbUrl.isNotEmpty ? thumbUrl : url;
}

class LiveWallpaperStatus {
  const LiveWallpaperStatus({
    this.isActive = false,
    this.playlistSize = 0,
    this.index = -1,
    this.lastChangeAt,
    this.playlistUpdatedAt,
    this.currentPostUrl = '',
    this.lastError = '',
    this.lastErrorAt,
    this.consecutiveFailures = 0,
    this.blockedCount = 0,
    this.downloadCount = 0,
    this.current,
    this.neverShowCount = 0,
    this.batterySaverPaused = false,
  });

  factory LiveWallpaperStatus.fromMap(Map<dynamic, dynamic> map) {
    DateTime? date(String k) {
      final int v = (map[k] as num?)?.toInt() ?? 0;
      return v > 0 ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    }

    return LiveWallpaperStatus(
      isActive: map['isActive'] as bool? ?? false,
      playlistSize: (map['playlistSize'] as num?)?.toInt() ?? 0,
      index: (map['index'] as num?)?.toInt() ?? -1,
      lastChangeAt: date('lastChangeAt'),
      playlistUpdatedAt: date('playlistUpdatedAt'),
      currentPostUrl: map['currentPostUrl'] as String? ?? '',
      lastError: map['lastError'] as String? ?? '',
      lastErrorAt: date('lastErrorAt'),
      consecutiveFailures: (map['consecutiveFailures'] as num?)?.toInt() ?? 0,
      blockedCount: (map['blockedCount'] as num?)?.toInt() ?? 0,
      downloadCount: (map['downloadCount'] as num?)?.toInt() ?? 0,
      current: map['current'] is Map ? LiveWallpaperShownItem.fromMap(map['current'] as Map) : null,
      neverShowCount: (map['neverShowCount'] as num?)?.toInt() ?? 0,
      batterySaverPaused: map['batterySaverPaused'] == true,
    );
  }

  final bool isActive;
  final int playlistSize;
  final int index;
  final DateTime? lastChangeAt;
  final DateTime? playlistUpdatedAt;
  final String currentPostUrl;
  final String lastError;
  final DateTime? lastErrorAt;

  /// Rotation attempts in a row that failed to show a new image, 0 = last change worked.
  final int consecutiveFailures;

  /// How many times a server refused us (captcha / rate limit / auth) since the playlist was cleared.
  final int blockedCount;
  final int downloadCount;

  /// The image on screen right now.
  final LiveWallpaperShownItem? current;

  /// Images the user chose to never show again.
  final int neverShowCount;

  /// Automatic changes are paused because Battery Saver is on.
  final bool batterySaverPaused;
}

/// Bridge to the native Android live wallpaper service.
///
/// Posts are fetched here with LoliSnatcher's own booru handlers (so every booru type, login,
/// and the user's hidden tag / content filters work the same as in the app), then handed to the
/// native side as a playlist of direct image urls + request headers.
class LiveWallpaperHandler {
  static const MethodChannel _channel = MethodChannel('com.noaisu.loliSnatcher/wallpaper');
  static const int _maxPages = 25;
  static const Duration _autoRefreshAge = Duration(hours: 24);

  /// Keep in sync with WallpaperConfig.MISMATCH_RATIO on the native side.
  static const double _mismatchRatio = 1.35;

  static bool get isSupported => Platform.isAndroid;

  static bool _isRefreshing = false;

  static Future<LiveWallpaperConfig> getConfig() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getConfig');
    return res == null ? LiveWallpaperConfig() : LiveWallpaperConfig.fromMap(res);
  }

  static Future<void> setConfig(LiveWallpaperConfig config) async {
    await _channel.invokeMethod('setConfig', config.toMap());
  }

  static Future<LiveWallpaperStatus> getStatus() async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('getStatus');
    return res == null ? const LiveWallpaperStatus() : LiveWallpaperStatus.fromMap(res);
  }

  static Future<void> next() => _channel.invokeMethod('next');

  /// Recently shown images, newest first.
  static Future<List<LiveWallpaperShownItem>> getHistory() async {
    final res = await _channel.invokeListMethod<Map<dynamic, dynamic>>('getHistory');
    return (res ?? const []).map(LiveWallpaperShownItem.fromMap).toList();
  }

  static Future<void> showAgain(String url) => _channel.invokeMethod('showHistory', {'url': url});

  /// [url] null = the image on screen now.
  static Future<void> neverShow([String? url]) => _channel.invokeMethod('neverShow', {'url': url});

  static Future<void> clearNeverShow() => _channel.invokeMethod('clearNeverShow');

  static Future<bool> openPicker() async => await _channel.invokeMethod<bool>('openPicker') ?? false;

  static Future<void> clear() => _channel.invokeMethod('clear');

  static Future<void> _reportError(String message, {bool blocked = false}) async {
    try {
      await _channel.invokeMethod('reportError', {'message': message, 'blocked': blocked});
    } catch (_) {}
  }

  static bool _looksBlocked(String error) {
    final e = error.toLowerCase();
    return e.contains('403') || e.contains('429') || e.contains('503') || e.contains('captcha') || e.contains('cloudflare');
  }

  /// Searches [booru] with [tags] and stores up to [limit] still images as the wallpaper playlist.
  ///
  /// Returns the amount of stored items. Throws [LiveWallpaperException] when nothing usable was found.
  static Future<int> buildPlaylist({
    required Booru booru,
    required String tags,
    required int limit,
    LiveWallpaperWideMode wideMode = LiveWallpaperWideMode.blur,
    // quality filters, 0 = off. Posts without score / size info are kept
    int minScore = 0,
    int minResolution = 0,
    // false for background refreshes: never pop up a captcha screen the user didn't ask for
    bool withCaptchaCheck = true,
    void Function(int found, int page)? onProgress,
    // AI tag filter scanning progress (only when that filter is on)
    void Function(int done, int total)? onScanProgress,
  }) async {
    // the native side also checks after download, this just avoids fetching images we'd skip anyway
    final double? screenAspect = wideMode == LiveWallpaperWideMode.skip ? _screenAspect() : null;

    final factoryResult = BooruHandlerFactory().getBooruHandler([booru], null);
    final BooruHandler handler = factoryResult.booruHandler;
    handler.pageNum = factoryResult.startingPage;

    // Favourites / Downloads have no base url - their items come from many sites, so work out
    // headers (user agent, referer, cookies) per item from its post url, like the image viewer does
    final bool perItemSource = booru.baseURL?.isNotEmpty != true;
    final Map<String, String> booruHeaders = perItemSource
        ? const {}
        : await Tools.getFileCustomHeaders(booru, checkForReferer: true);
    final Map<String, Map<String, String>> headersByHost = {};
    final List<Map<String, dynamic>> items = [];
    final Set<String> seen = {};
    int pages = 0;

    while (items.length < limit && !handler.locked && pages < _maxPages) {
      handler.pageNum++;
      pages++;
      final int before = handler.fetched.length;
      await handler.search(tags, null, withCaptchaCheck: withCaptchaCheck);

      // wait for the AI tag filter on this page, so stripped-tag posts can't slip into the playlist
      if (AiTagFilter.instance.isActive && handler.fetched.length > before) {
        await AiTagFilter.instance.scanAll(
          handler.fetched.sublist(before),
          booru,
          onProgress: onScanProgress,
        );
        handler.filterFetched();
      }

      for (final BooruItem item in handler.filteredFetched.toList()) {
        if (items.length >= limit) break;
        if (!_isUsable(item)) continue;
        if (screenAspect != null && _isMismatched(item, screenAspect)) continue;
        if (minScore > 0) {
          final int? score = int.tryParse(item.score ?? '');
          if (score != null && score < minScore) continue;
        }
        if (minResolution > 0) {
          final double? w = item.fileWidth, h = item.fileHeight;
          if (w != null && h != null && (w < h ? w : h) < minResolution) continue;
        }

        final String url = _pickUrl(item);
        if (url.isEmpty || !seen.add(url)) continue;

        Map<String, String> headers = booruHeaders;
        String cookieUrl = booru.baseURL ?? '';
        if (perItemSource) {
          final Uri? postUri = Uri.tryParse(item.postURL);
          if (postUri != null && postUri.host.isNotEmpty) {
            cookieUrl = '${postUri.scheme}://${postUri.host}';
            headers = headersByHost[postUri.host] ??= await Tools.getFileCustomHeaders(
              booru,
              item: item,
              checkForReferer: true,
            );
          } else {
            cookieUrl = ''; // local file (Downloads) or unknown origin
            headers = const {};
          }
        }

        items.add({
          'url': url,
          'headers': headers,
          'postUrl': item.postURL,
          'id': item.serverId ?? '',
          // native side reads fresh webview cookies (cf_clearance) for this url at download time
          'cookieUrl': cookieUrl,
          'thumbUrl': item.thumbnailURL,
        });
      }
      onProgress?.call(items.length, pages);

      if (handler.fetched.length == before) break; // no more results
    }

    if (items.isEmpty) {
      if (handler.errorString.isNotEmpty) {
        await _reportError(
          'Search on ${booru.name} failed: ${handler.errorString}',
          blocked: _looksBlocked(handler.errorString),
        );
      }
      throw LiveWallpaperException(
        handler.errorString.isNotEmpty
            ? 'Search failed: ${handler.errorString}'
            : 'No images found for these tags (videos are skipped).',
      );
    }

    final int stored = await _channel.invokeMethod<int>('setPlaylist', {'items': items, 'showNow': true}) ?? 0;
    Logger.Inst().log(
      'Stored $stored items from ${booru.name} ($pages pages)',
      'LiveWallpaperHandler',
      'buildPlaylist',
      null,
    );
    return stored;
  }

  static double? _screenAspect() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return null;
    final Size size = views.first.physicalSize;
    return size.height > 0 ? size.width / size.height : null;
  }

  /// Unknown sizes count as fitting, the native side decides after download.
  static bool _isMismatched(BooruItem item, double screenAspect) {
    final double w = item.fileWidth ?? 0, h = item.fileHeight ?? 0;
    if (w <= 0 || h <= 0) return false;
    final double ratio = (w / h) / screenAspect;
    return ratio > _mismatchRatio || ratio < 1 / _mismatchRatio;
  }

  static bool _isUsable(BooruItem item) {
    final MediaType type = item.mediaType.value;
    return type.isImageOrAnimation || type.isNeedToGuess;
  }

  /// Prefer full resolution, fall back to the sample for very large files or when no file url exists.
  static String _pickUrl(BooruItem item) {
    final bool tooLarge = (item.fileSize ?? 0) > 25 * 1024 * 1024 || (item.fileWidth ?? 0) > 8000 || (item.fileHeight ?? 0) > 8000;
    if (item.fileURL.isNotEmpty && !tooLarge) return item.fileURL;
    if (item.sampleURL.isNotEmpty) return item.sampleURL;
    return item.fileURL;
  }

  /// Called after app start: re-fetches the playlist if the wallpaper is in use and the playlist is stale,
  /// so new posts show up without having to open the settings page.
  static Future<void> refreshOnLaunchIfNeeded() async {
    if (!isSupported || _isRefreshing) return;
    _isRefreshing = true;
    try {
      // let the app finish starting first
      await Future.delayed(const Duration(seconds: 10));

      final config = await getConfig();
      if (!config.autoRefreshOnLaunch || config.booruName.isEmpty) return;

      final status = await getStatus();
      if (!status.isActive) return;
      final updated = status.playlistUpdatedAt;
      if (updated != null && DateTime.now().difference(updated) < _autoRefreshAge) return;

      final Booru? booru = SettingsHandler.instance.booruList.firstWhereOrNull((b) => b.name == config.booruName);
      if (booru == null) return;

      await buildPlaylist(
        booru: booru,
        tags: config.tags,
        limit: config.postLimit,
        wideMode: config.wideMode,
        minScore: config.minScore,
        minResolution: config.minResolution,
        withCaptchaCheck: false,
      );
    } catch (e, s) {
      Logger.Inst().log(e.toString(), 'LiveWallpaperHandler', 'refreshOnLaunchIfNeeded', null, s: s);
    } finally {
      _isRefreshing = false;
    }
  }
}

class LiveWallpaperException implements Exception {
  const LiveWallpaperException(this.message);
  final String message;

  @override
  String toString() => message;
}

extension<T> on Iterable<T> {
  T? firstWhereOrNull(bool Function(T) test) {
    for (final e in this) {
      if (test(e)) return e;
    }
    return null;
  }
}
