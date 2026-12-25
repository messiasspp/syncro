import 'dart:io';

import 'package:flutter/services.dart';

import '../../features/scheduling/domain/services/backup_service.dart';

/// Metadata for a backup or calendar file saved via native document picker or local storage.
class SavedBackupFile {
  final String displayName;
  final String? uri;

  const SavedBackupFile({
    required this.displayName,
    this.uri,
  });
}

/// Content and filename of a backup or calendar file picked via native file chooser.
class PickedBackupFile {
  final String content;
  final String displayName;

  const PickedBackupFile({
    required this.content,
    required this.displayName,
  });
}

/// Handles native Storage Access Framework (SAF) file save/open and Android
/// `FileProvider` share intents, falling back gracefully on non-Android platforms.
class BackupFileService {
  static const MethodChannel _channel =
      MethodChannel('com.messiasspp.syncro/google_calendar_sync');

  const BackupFileService();

  /// Opens the native "Save As" document picker on Android (`ACTION_CREATE_DOCUMENT`),
  /// returning `null` if the user cancels. Falls back to app documents directory elsewhere.
  Future<SavedBackupFile?> saveDocument({
    required String filename,
    required String mimeType,
    required String content,
    required BackupService fallbackBackupService,
  }) async {
    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, dynamic>(
          'saveDocument',
          {
            'filename': filename,
            'mimeType': mimeType,
            'content': content,
          },
        );
        if (raw == null) return null;
        final name = (raw['displayName'] as String?)?.trim();
        return SavedBackupFile(
          displayName: (name != null && name.isNotEmpty) ? name : filename,
          uri: raw['uri'] as String?,
        );
      } on MissingPluginException {
        // Fall through to local file fallback in non-Android test harnesses.
      }
    }

    final file = await fallbackBackupService.saveExportToFile(content, filename);
    return SavedBackupFile(displayName: file.path, uri: file.path);
  }

  /// Opens the native Android document picker (`ACTION_OPEN_DOCUMENT`) so the user
  /// can choose a `.json` or `.ics` file from Downloads, local storage, or Drive.
  /// Returns `null` if cancelled or unsupported.
  Future<PickedBackupFile?> openDocument() async {
    if (!Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('openDocument');
      if (raw == null) return null;
      final content = raw['content'] as String?;
      if (content == null) return null;
      final name = (raw['displayName'] as String?)?.trim();
      return PickedBackupFile(
        content: content,
        displayName: (name != null && name.isNotEmpty) ? name : 'backup',
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Opens the native share sheet (`ACTION_SEND` via `FileProvider`) for [filename].
  /// Returns `false` if sharing is unavailable on this platform.
  Future<bool> shareDocument({
    required String filename,
    required String mimeType,
    required String content,
    required String subject,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final shared = await _channel.invokeMethod<bool>(
        'shareDocument',
        {
          'filename': filename,
          'mimeType': mimeType,
          'content': content,
          'subject': subject,
        },
      );
      return shared ?? false;
    } on MissingPluginException {
      return false;
    }
  }
}
