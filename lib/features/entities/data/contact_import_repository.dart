import '../../../core/services/contact_picker_service.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import 'entity_repository.dart';

class ContactImportOutcome {
  const ContactImportOutcome({required this.created, required this.skipped});

  final int created;
  final int skipped;
}

/// Converts selected device contacts into local entities.
///
/// Contacts with the same name and type as an existing entity are skipped, so
/// importing twice never silently creates duplicates. Only name, phone and
/// email are copied; opening balance and credit limit are never imported.
class ContactImportRepository {
  ContactImportRepository(this._entities);
  final EntityRepository _entities;

  Future<ContactImportOutcome> import(
    Iterable<DeviceContact> contacts, {
    required EntityType type,
  }) async {
    var created = 0;
    var skipped = 0;
    final namesInBatch = <String>{};
    final now = DateTime.now();

    for (final contact in contacts) {
      final name = contact.displayName;
      if (name.isEmpty) {
        skipped++;
        continue;
      }
      final key = name.toLowerCase();
      if (!namesInBatch.add(key)) {
        skipped++;
        continue;
      }
      final existing = await _entities.findByNameAndType(name, type);
      if (existing != null) {
        skipped++;
        continue;
      }
      await _entities.create(
        LedgerEntity(
          type: type,
          name: name,
          phone: contact.phone,
          email: contact.email,
          createdAt: now,
          updatedAt: now,
        ),
      );
      created++;
    }
    return ContactImportOutcome(created: created, skipped: skipped);
  }
}
