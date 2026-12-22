import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:path_provider/path_provider.dart';

import 'package:lolisnatcher/src/boorus/downloads_handler.dart';
import 'package:lolisnatcher/src/boorus/favourites_handler.dart';
import 'package:lolisnatcher/src/boorus/hydrus_handler.dart';
import 'package:lolisnatcher/src/boorus/mergebooru_handler.dart';
import 'package:lolisnatcher/src/boorus/worldxyz_handler.dart';
import 'package:lolisnatcher/src/data/booru_item.dart';
import 'package:lolisnatcher/src/data/tag.dart';
import 'package:lolisnatcher/src/data/tag_type.dart';
import 'package:lolisnatcher/src/handlers/booru_handler.dart';
import 'package:lolisnatcher/src/handlers/search_handler.dart';
import 'package:lolisnatcher/src/utils/logger.dart';

/// Keeps the posts a tab has already loaded, so the app can carry on where the user left off.
///
/// Android often closes the app while it sits in the background. The saved tab list only knows
/// the site and the tags, so on return every tab started again from page 1, and because new
/// posts are uploaded all the time, page 1 no longer matched what the user had seen.
///
/// On leaving the app the loaded posts, page number and scroll position of every tab are
/// written to a file, and put back when the tabs are restored. Posts that moved to a later page
/// because of new uploads show up again in the next page, but those are dropped by the usual
/// duplicate check, so nothing is skipped.
class TabSnapshotHandler {
  TabSnapshotHandler._();
  static final TabSnapshotHandler instance = TabSnapshotHandler._();

  static const int _version = 1;

  /// Snapshots older than this are ignored, so opening the app the next day shows new posts.
  static const Duration maxAge = Duration(hours: 24);

  /// Very long tabs are skipped, to keep the file small and saving quick.
  static const int maxItemsPerTab = 5000;

  List<Map<String, dynamic>>? _loaded;
  Future<void>? _saving;

  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/tab_snapshots.json');
  }

  static bool canSnapshot(BooruHandler handler) {
    // these keep paging state of their own (cursors, id lists, several sites) or read local data
    return handler is! MergebooruHandler &&
        handler is! WorldXyzHandler &&
        handler is! HydrusHandler &&
        handler is! FavouritesHandler &&
        handler is! DownloadsHandler;
  }

  static String _signature(SearchTab tab) {
    final secondary = tab.secondaryBoorus.value?.map((b) => b.name ?? '').join(',') ?? '';
    return '${tab.selectedBooru.value.name}|$secondary|${tab.tags.trim()}';
  }

  /// Saves the loaded posts of every tab. Called when the app goes to the background.
  Future<void> save(List<SearchTab> tabs) async {
    if (_saving != null) return _saving;
    return _saving = _save(tabs).whenComplete(() => _saving = null);
  }

  Future<void> _save(List<SearchTab> tabs) async {
    try {
      final List<Map<String, dynamic>> entries = [];
      for (final tab in tabs) {
        final handler = tab.booruHandler;
        final items = handler.fetched;
        if (!canSnapshot(handler) || items.isEmpty || items.length > maxItemsPerTab) {
          entries.add({'sig': _signature(tab)});
          continue;
        }
        entries.add({
          'sig': _signature(tab),
          'page': handler.pageNum,
          'prevTags': handler.prevTags,
          'locked': handler.locked,
          'total': handler.totalCount.value,
          'scroll': tab.scrollPosition,
          'items': items.map(_itemToMap).toList(),
        });
      }

      final String json = await compute(_encode, {
        'v': _version,
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'tabs': entries,
      });
      final file = await _file();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(json, flush: true);
      await tmp.rename(file.path);
    } catch (e, s) {
      Logger.Inst().log('could not save tab snapshot: $e', 'TabSnapshotHandler', 'save', LogTypes.exception, s: s);
    }
  }

  /// Reads the saved snapshot. Call before the tabs are restored.
  Future<void> load() async {
    _loaded = null;
    try {
      final file = await _file();
      if (!await file.exists()) return;
      final Map<String, dynamic> data = await compute(_decode, await file.readAsString());
      final int savedAt = data['savedAt'] ?? 0;
      final age = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(savedAt));
      if (data['v'] != _version || age > maxAge || age.isNegative) return;
      _loaded = (data['tabs'] as List).cast<Map<String, dynamic>>();
    } catch (e, s) {
      Logger.Inst().log('could not read tab snapshot: $e', 'TabSnapshotHandler', 'load', LogTypes.exception, s: s);
    }
  }

  /// Puts the saved posts back into [tab] if the snapshot at [index] belongs to the same search.
  /// Returns true when the tab was filled, so it doesn't need to search again.
  bool applyTo(SearchTab tab, int index) {
    final snapshots = _loaded;
    if (snapshots == null || index < 0 || index >= snapshots.length) return false;
    final snap = snapshots[index];
    final handler = tab.booruHandler;
    if (snap['sig'] != _signature(tab) || snap['items'] == null || !canSnapshot(handler)) return false;

    try {
      final items = (snap['items'] as List).map((m) => _itemFromMap(m as Map<String, dynamic>)).toList();
      if (items.isEmpty) return false;
      handler.fetched.value = items;
      handler.locked = snap['locked'] == true;
      // The page number goes up before a page has loaded, so a snapshot taken mid-load (or after a failed
      // load) is one page ahead. Step back one: that page loads again and its repeats are hidden as
      // duplicates, instead of a page being skipped.
      final int page = snap['page'] ?? handler.pageNum;
      handler.pageNum = handler.locked ? page : max(handler.pageNum, page - 1);
      handler.prevTags = snap['prevTags'] ?? '';
      handler.totalCount.value = snap['total'] ?? 0;
      tab.scrollPosition = (snap['scroll'] as num?)?.toDouble() ?? 0;
      handler.filterFetched();
      // favourite / downloaded marks may have changed since the snapshot was taken
      // (0 = the list was empty before, same as after a first page load)
      unawaited(handler.setMultipleTrackedValues(0, items.length));
      return true;
    } catch (e, s) {
      Logger.Inst().log('could not apply tab snapshot: $e', 'TabSnapshotHandler', 'applyTo', LogTypes.exception, s: s);
      return false;
    }
  }

  /// Frees the loaded snapshot once the tabs are restored.
  void done() => _loaded = null;

  static Map<String, dynamic> _itemToMap(BooruItem item) {
    return {
      'f': item.fileURL,
      's': item.sampleURL,
      't': item.thumbnailURL,
      'p': item.postURL,
      'tags': item.tagsList.map((t) => [t.fullString, t.tagType.name]).toList(),
      'ext': item.fileExt,
      'media': item.mediaType.value.name,
      // favouriting (double tap) only works once these are known, so keep them even if the db refresh fails
      'fav': item.isFavourite.value ?? false,
      'snatched': item.isSnatched.value ?? false,
      if (item.fileNameExtras.isNotEmpty) 'extras': item.fileNameExtras,
      'size': item.fileSize,
      'fw': item.fileWidth,
      'fh': item.fileHeight,
      'sw': item.sampleWidth,
      'sh': item.sampleHeight,
      'pw': item.previewWidth,
      'ph': item.previewHeight,
      'notes': item.hasNotes,
      'comments': item.hasComments,
      'id': item.serverId,
      'rating': item.rating,
      'score': item.score,
      'upId': item.uploaderId,
      'upName': item.uploaderName,
      'desc': item.description,
      'src': item.sources,
      'md5': item.md5String,
      'date': item.postDate,
      'dateFmt': item.postDateFormat,
    }..removeWhere((_, v) => v == null);
  }

  static BooruItem _itemFromMap(Map<String, dynamic> m) {
    double? d(String k) => (m[k] as num?)?.toDouble();
    final item = BooruItem(
      fileURL: m['f'],
      sampleURL: m['s'],
      thumbnailURL: m['t'],
      postURL: m['p'],
      tagsList: (m['tags'] as List).map((t) {
        final pair = t as List;
        final type = TagType.values.firstWhere((v) => v.name == pair[1], orElse: () => TagType.none);
        return Tag(pair[0] as String, tagType: type);
      }).toList(),
      fileExt: m['ext'],
      fileNameExtras: m['extras'] ?? '',
      fileSize: m['size'],
      fileWidth: d('fw'),
      fileHeight: d('fh'),
      sampleWidth: d('sw'),
      sampleHeight: d('sh'),
      previewWidth: d('pw'),
      previewHeight: d('ph'),
      hasNotes: m['notes'],
      hasComments: m['comments'],
      serverId: m['id'],
      rating: m['rating'],
      score: m['score'],
      uploaderId: m['upId'],
      uploaderName: m['upName'],
      description: m['desc'],
      sources: (m['src'] as List?)?.cast<String>(),
      md5String: m['md5'],
      postDate: m['date'],
      postDateFormat: m['dateFmt'],
    );
    final media = MediaType.values.firstWhere((v) => v.name == m['media'], orElse: () => item.mediaType.value);
    item.mediaType.value = media;
    item.isFavourite.value = m['fav'] == true;
    item.isSnatched.value = m['snatched'] == true;
    return item;
  }
}

String _encode(Map<String, dynamic> data) => jsonEncode(data);
Map<String, dynamic> _decode(String data) => jsonDecode(data) as Map<String, dynamic>;
