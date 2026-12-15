import 'package:flutter/services.dart';

/// A contact read from the device. Only fields the user explicitly imports are
/// copied into NAMU; nothing leaves the device.
class DeviceContact {
  const DeviceContact({required this.name, this.phone, this.email});

  final String name;
  final String? phone;
  final String? email;

  String get displayName => name.trim();

  String get key =>
      '${displayName.toLowerCase()}|${phone?.trim().toLowerCase() ?? ''}'
      '|${email?.trim().toLowerCase() ?? ''}';

  Map<String, Object?> toMap() => {
    'name': displayName,
    'phone': phone,
    'email': email,
  };
}

class ContactPickResult {
  const ContactPickResult({
    required this.granted,
    required this.contacts,
    this.message,
  });

  final bool granted;
  final List<DeviceContact> contacts;
  final String? message;
}

/// Thin wrapper over the local platform contact channel.
///
/// On Android the first call asks for READ_CONTACTS; a second call after the
/// user grants permission returns the list. Other platforms simply report
/// unavailable so the UI can explain the limitation.
class ContactPickerService {
  ContactPickerService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(_channelName);

  static const String _channelName = 'namu/contacts';
  final MethodChannel _channel;

  Future<ContactPickResult> readContacts() async {
    try {
      final value = await _channel.invokeMethod<dynamic>('queryContacts');
      return parseResult(value);
    } on MissingPluginException {
      return const ContactPickResult(
        granted: false,
        contacts: [],
        message: 'Contact access is only available in the Android build.',
      );
    } catch (error) {
      return ContactPickResult(
        granted: false,
        contacts: const [],
        message: 'Could not read contacts: $error',
      );
    }
  }

  static ContactPickResult parseResult(dynamic value) {
    if (value is! Map) {
      return const ContactPickResult(
        granted: false,
        contacts: [],
        message: 'The contact picker returned no data.',
      );
    }
    final granted = value['granted'] == true;
    final raw = value['contacts'];
    final contacts = <DeviceContact>[];
    final seen = <String>{};
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final rawName = item['name'];
        if (rawName is! String) continue;
        final name = rawName.trim();
        if (name.isEmpty) continue;
        final phoneValue = item['phone']?.toString().trim();
        final emailValue = item['email']?.toString().trim();
        final phone = (phoneValue == null || phoneValue.isEmpty)
            ? null
            : phoneValue;
        final email = (emailValue == null || emailValue.isEmpty)
            ? null
            : emailValue;
        final contact = DeviceContact(name: name, phone: phone, email: email);
        if (seen.add(contact.key)) contacts.add(contact);
      }
    }
    contacts.sort((a, b) {
      final byName = a.displayName.toLowerCase().compareTo(
        b.displayName.toLowerCase(),
      );
      return byName != 0 ? byName : (a.phone ?? '').compareTo(b.phone ?? '');
    });
    final message = value['message'] as String?;
    return ContactPickResult(
      granted: granted,
      contacts: contacts,
      message: (message == null || message.trim().isEmpty) ? null : message,
    );
  }
}
