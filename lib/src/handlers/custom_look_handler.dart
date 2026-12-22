import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'package:lolisnatcher/src/handlers/service_handler.dart';
import 'package:lolisnatcher/src/utils/logger.dart';

enum PinShortcutResult { ok, unsupported, badImage, cancelled }

/// Lets users use their own pictures for the loading animation and a home screen icon,
/// instead of the artwork that ships with the app.
class CustomLookHandler {
  CustomLookHandler._();
  static final CustomLookHandler instance = CustomLookHandler._();

  static const String _loadingName = 'loading_custom';
  static const List<String> _exts = ['gif', 'png', 'jpg', 'jpeg', 'webp'];

  /// Path of the user's loading image, null when the built-in one is used.
  final ValueNotifier<String?> loadingImagePath = ValueNotifier(null);

  bool _inited = false;

  Future<void> init() async {
    if (_inited) return;
    _inited = true;
    try {
      final dir = await ServiceHandler.getConfigDir();
      for (final ext in _exts) {
        final file = File('$dir$_loadingName.$ext');
        if (await file.exists()) {
          loadingImagePath.value = file.path;
          return;
        }
      }
    } catch (e, s) {
      Logger.Inst().log('could not find loading image: $e', 'CustomLookHandler', 'init', LogTypes.exception, s: s);
    }
  }

  /// Asks for a picture or gif and uses it as the loading image. Returns false if nothing was picked.
  Future<bool> pickLoadingImage() async {
    final picked = await _pickImage();
    if (picked == null) return false;
    await _deleteLoadingImage();
    final dir = await ServiceHandler.getConfigDir();
    final ext = _exts.contains(picked.ext) ? picked.ext : 'png';
    final file = File('$dir$_loadingName.$ext');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(picked.bytes, flush: true);
    await FileImage(file).evict();
    loadingImagePath.value = file.path;
    return true;
  }

  Future<void> resetLoadingImage() async {
    await _deleteLoadingImage();
    loadingImagePath.value = null;
  }

  Future<void> _deleteLoadingImage() async {
    final current = loadingImagePath.value;
    if (current == null) return;
    final file = File(current);
    await FileImage(file).evict();
    if (await file.exists()) await file.delete();
  }

  /// Asks for a picture and offers to put it on the home screen as a shortcut to the app.
  Future<PinShortcutResult> pinHomeScreenIcon() async {
    final picked = await _pickImage();
    if (picked == null) return PinShortcutResult.cancelled;
    try {
      final String? result = await ServiceHandler.platform.invokeMethod('pinHomeShortcut', {'bytes': picked.bytes});
      switch (result) {
        case 'ok':
          return PinShortcutResult.ok;
        case 'bad_image':
          return PinShortcutResult.badImage;
        default:
          return PinShortcutResult.unsupported;
      }
    } catch (e, s) {
      Logger.Inst().log('could not pin shortcut: $e', 'CustomLookHandler', 'pinHomeScreenIcon', LogTypes.exception, s: s);
      return PinShortcutResult.unsupported;
    }
  }

  Future<({Uint8List bytes, String ext})?> _pickImage() async {
    final uri = await ServiceHandler.getImageSAFUri();
    if (uri.isEmpty) return null;
    final bytes = await ServiceHandler.getSAFFile(uri);
    if (bytes == null || bytes.isEmpty) return null;
    final ext = (await ServiceHandler.getSAFFileExtension(uri)).toLowerCase().replaceAll('.', '');
    return (bytes: bytes, ext: ext);
  }
}
