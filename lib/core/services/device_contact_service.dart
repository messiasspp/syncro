import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Represents basic identity & contact fields imported from the device's
/// native address book.
class PickedContact {
  final String name;
  final String? phone;
  final String? email;

  const PickedContact({
    required this.name,
    this.phone,
    this.email,
  });
}

/// Thrown when the user denies runtime Contacts access (`READ_CONTACTS`).
class ContactPermissionDeniedException implements Exception {
  const ContactPermissionDeniedException();
}

/// Native bridge for requesting Contacts permission and picking an existing
/// contact from the device's address book.
class DeviceContactService {
  const DeviceContactService();

  static const MethodChannel _channel =
      MethodChannel('com.messiasspp.syncro/google_calendar_sync');

  Future<PickedContact?> pickContact() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) {
      return null;
    }

    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'pickDeviceContact',
      );
      if (raw == null) return null;

      final name = (raw['name'] as String? ?? '').trim();
      final phoneRaw = (raw['phone'] as String? ?? '').trim();
      final emailRaw = (raw['email'] as String? ?? '').trim();

      return PickedContact(
        name: name,
        phone: phoneRaw.isEmpty ? null : phoneRaw,
        email: emailRaw.isEmpty ? null : emailRaw,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        throw const ContactPermissionDeniedException();
      }
      return null;
    }
  }
}

/// Provider exposing [DeviceContactService] so UI sheets and tests can override it.
final deviceContactServiceProvider = Provider<DeviceContactService>((ref) {
  return const DeviceContactService();
});
