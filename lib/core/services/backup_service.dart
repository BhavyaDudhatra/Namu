import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../constants/app_constants.dart';
import '../database/app_database.dart';
import 'attachment_service.dart';

class BackupException implements Exception {
  BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

class RestoreResult {
  const RestoreResult({
    required this.entities,
    required this.transactions,
    required this.attachments,
    required this.reminders,
    this.categories = 0,
    this.tags = 0,
    this.paymentModes = 0,
    this.recurringRules = 0,
    this.recurringOccurrences = 0,
    this.templates = 0,
    this.quickSpends = 0,
    this.payableAllocations = 0,
    this.entityGroups = 0,
    this.entityPhones = 0,
    required this.preRestoreBackupPath,
  });

  final int entities;
  final int transactions;
  final int attachments;
  final int reminders;
  final int categories;
  final int tags;
  final int paymentModes;
  final int recurringRules;
  final int recurringOccurrences;
  final int templates;
  final int quickSpends;
  final int payableAllocations;
  final int entityGroups;
  final int entityPhones;
  final String? preRestoreBackupPath;
}

/// Complete, self-contained local backup.
///
/// Format (`*.namu.zip`):
/// ```
/// manifest.json      format/app/schema metadata and row counts
/// database.json      every SQLite table as JSON
/// attachments/...    receipt files referenced by database.json
/// README.txt         short human-readable explanation
/// ```
///
/// Security data (PIN hash/salt) is deliberately **not** backed up. The PIN is
/// bound to this device's secure storage, so a restored file can never silently
/// install a recovery PIN.
class BackupService {
  BackupService(this._database);

  final AppDatabase _database;

  static const String _manifestEntry = 'manifest.json';
  static const String _databaseEntry = 'database.json';
  static const String _readmeEntry = 'README.txt';

  Future<Uint8List> createBackupBytes() async {
    final db = await _database.database;
    final archive = Archive();
    final now = DateTime.now();

    final tables = <String, List<Map<String, Object?>>>{
      'profiles': await db.query('profiles', orderBy: 'id ASC'),
      'entities': await db.query('entities', orderBy: 'id ASC'),
      'entity_groups': await db.query('entity_groups', orderBy: 'id ASC'),
      'entity_phones': await db.query(
        'entity_phones',
        orderBy: 'entity_id ASC, position ASC, id ASC',
      ),
      'transactions': await db.query('transactions', orderBy: 'id ASC'),
      'attachments': await db.query('attachments', orderBy: 'id ASC'),
      'reminders': await db.query('reminders', orderBy: 'id ASC'),
      'activity_logs': await db.query('activity_logs', orderBy: 'id ASC'),
      'settings': await db.query('settings', orderBy: 'id ASC'),
      'receivable_allocations': await db.query(
        'receivable_allocations',
        orderBy: 'id ASC',
      ),
      'payable_allocations': await db.query(
        'payable_allocations',
        orderBy: 'id ASC',
      ),
      'categories': await db.query('categories', orderBy: 'id ASC'),
      'tags': await db.query('tags', orderBy: 'id ASC'),
      'transaction_tags': await db.query(
        'transaction_tags',
        orderBy: 'transaction_id ASC, tag_id ASC',
      ),
      'payment_modes': await db.query('payment_modes', orderBy: 'id ASC'),
      'recurring_rules': await db.query('recurring_rules', orderBy: 'id ASC'),
      'recurring_rule_tags': await db.query(
        'recurring_rule_tags',
        orderBy: 'rule_id ASC, tag_id ASC',
      ),
      'recurring_occurrences': await db.query(
        'recurring_occurrences',
        orderBy: 'id ASC',
      ),
      'transaction_templates': await db.query(
        'transaction_templates',
        orderBy: 'id ASC',
      ),
      'template_tags': await db.query(
        'template_tags',
        orderBy: 'template_id ASC, tag_id ASC',
      ),
      'quick_spends': await db.query('quick_spends', orderBy: 'id ASC'),
    };

    // Copy attachment files into the archive and make every stored path
    // relative to the archive root.
    final attachmentRows = tables['attachments']!;
    var archivedFiles = 0;
    for (final row in attachmentRows) {
      final id = (row['id'] as num?)?.toInt();
      if (id == null) continue;
      final originalPath = row['file_path'] as String? ?? '';
      if (originalPath.isEmpty) continue;
      final file = File(originalPath);
      if (!await file.exists()) {
        row['file_path'] = '';
        continue;
      }
      final originalName =
          (row['file_name'] as String?)?.trim().isNotEmpty == true
          ? row['file_name'] as String
          : p.basename(originalPath);
      final safeName = _sanitizeFileName(originalName);
      final entryName = 'attachments/${id}_$safeName';
      final bytes = await file.readAsBytes();
      archive.addFile(
        ArchiveFile(entryName, bytes.length, bytes)..compress = true,
      );
      row['file_path'] = entryName;
      archivedFiles++;
    }

    final counts = <String, int>{
      'entities': tables['entities']!.length,
      'entityGroups': tables['entity_groups']!.length,
      'entityPhones': tables['entity_phones']!.length,
      'transactions': tables['transactions']!.length,
      'attachments': archivedFiles,
      'reminders': tables['reminders']!.length,
      'activityLogs': tables['activity_logs']!.length,
      'receivableAllocations': tables['receivable_allocations']!.length,
      'payableAllocations': tables['payable_allocations']!.length,
      'categories': tables['categories']!.length,
      'tags': tables['tags']!.length,
      'transactionTags': tables['transaction_tags']!.length,
      'paymentModes': tables['payment_modes']!.length,
      'recurringRules': tables['recurring_rules']!.length,
      'recurringOccurrences': tables['recurring_occurrences']!.length,
      'templates': tables['transaction_templates']!.length,
      'quickSpends': tables['quick_spends']!.length,
    };

    final manifest = <String, Object?>{
      'format': AppConstants.backupFormat,
      'formatVersion': AppConstants.backupFormatVersion,
      'app': AppConstants.appName,
      'appVersion': AppConstants.appVersion,
      'appBuild': AppConstants.appBuild,
      'databaseVersion': AppConstants.databaseVersion,
      'createdAt': now.toUtc().toIso8601String(),
      'createdAtLocal': _dateTimeLabel(now),
      'counts': counts,
      'security': {
        'pinIncluded': false,
        'note':
            'PIN and biometric settings stay on this device and are not '
            'included in the backup.',
      },
    };

    final databaseJson = <String, Object?>{
      'format': AppConstants.backupFormat,
      'formatVersion': AppConstants.backupFormatVersion,
      'databaseVersion': AppConstants.databaseVersion,
      'exportedAt': now.toUtc().toIso8601String(),
      'tables': tables,
    };

    archive.addFile(
      ArchiveFile.string(
        _manifestEntry,
        const JsonEncoder.withIndent('  ').convert(manifest),
      ),
    );
    archive.addFile(
      ArchiveFile.string(
        _databaseEntry,
        const JsonEncoder.withIndent('  ').convert(databaseJson),
      ),
    );
    archive.addFile(ArchiveFile.string(_readmeEntry, _readme(now)));

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw BackupException('The backup archive could not be generated.');
    }
    return Uint8List.fromList(encoded);
  }

  /// Saves an additional copy inside the app's private documents folder before
  /// a destructive restore. The path is returned so the UI can mention it.
  Future<String> createSafetyBackup() async {
    final bytes = await createBackupBytes();
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, AppConstants.backupsFolder));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(
        dir.path,
        'NAMU_pre_restore_${_fileStamp(DateTime.now())}.namu.zip',
      ),
    );
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  /// How often the scheduled local backup runs.
  static const Duration autoBackupInterval = Duration(days: 7);

  /// True when no backup exists yet or the last one is at least
  /// [autoBackupInterval] old.
  static bool autoBackupDue(DateTime? lastBackupAt, DateTime now) {
    if (lastBackupAt == null) return true;
    return now.difference(lastBackupAt) >= autoBackupInterval;
  }

  /// Creates a scheduled backup in app-private storage when due, prunes old
  /// automatic backups (keeping the newest few), records the completion time
  /// and returns the file path. Returns null when disabled or not due.
  /// Intended to run best-effort at app startup; failures must not block UI.
  Future<String?> createAutoBackupIfDue({
    required bool enabled,
    DateTime? lastBackupAt,
    DateTime? now,
  }) async {
    if (!enabled) return null;
    final reference = now ?? DateTime.now();
    if (!autoBackupDue(lastBackupAt, reference)) return null;

    final bytes = await createBackupBytes();
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, AppConstants.backupsFolder));
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      p.join(dir.path, 'NAMU_auto_backup_${_fileStamp(reference)}.namu.zip'),
    );
    await file.writeAsBytes(bytes, flush: true);

    // Keep only the newest five automatic backups on this device.
    final automatic =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => p.basename(f.path).startsWith('NAMU_auto_backup_'))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in automatic.skip(5)) {
      try {
        await old.delete();
      } catch (_) {
        // Pruning is best-effort; a locked old file must not fail startup.
      }
    }

    final db = await _database.database;
    await db.insert('settings', {
      'setting_key': AppConstants.settingLastBackupAt,
      'setting_value': reference.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return file.path;
  }

  /// Validates and restores a backup. Data is only cleared after the archive
  /// has been fully parsed. A safety backup of current data is created when
  /// [makeSafetyBackup] is true.
  Future<RestoreResult> restore({
    required Uint8List bytes,
    bool makeSafetyBackup = true,
  }) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw BackupException('This file is not a valid NAMU backup archive.');
    }

    final manifestFile = _find(archive, _manifestEntry);
    final databaseFile = _find(archive, _databaseEntry);
    if (manifestFile == null || databaseFile == null) {
      throw BackupException(
        'The archive is missing its manifest or database data.',
      );
    }

    final Map<String, Object?> manifest;
    final Map<String, Object?> databaseJson;
    try {
      manifest = _decodeMap(manifestFile.content);
      databaseJson = _decodeMap(databaseFile.content);
    } catch (error) {
      throw BackupException('The backup metadata could not be read.');
    }

    if (manifest['format'] != AppConstants.backupFormat) {
      throw BackupException('This is not a NAMU backup file.');
    }
    final formatVersion = (manifest['formatVersion'] as num?)?.toInt() ?? 0;
    if (formatVersion > AppConstants.backupFormatVersion) {
      throw BackupException(
        'This backup was created by a newer NAMU backup format '
        '($formatVersion). Please update the app first.',
      );
    }
    final dbVersion = (manifest['databaseVersion'] as num?)?.toInt() ?? 0;
    if (dbVersion > AppConstants.databaseVersion) {
      throw BackupException(
        'This backup uses a newer database version ($dbVersion). '
        'Please update NAMU before restoring it.',
      );
    }

    final tablesValue = databaseJson['tables'];
    if (tablesValue is! Map) {
      throw BackupException('The backup does not contain any table data.');
    }
    final tables = <String, List<Map<String, Object?>>>{};
    for (final key in const [
      'profiles',
      'entity_groups',
      'entities',
      'entity_phones',
      'transactions',
      'attachments',
      'reminders',
      'activity_logs',
      'settings',
      'receivable_allocations',
      'payable_allocations',
      'categories',
      'tags',
      'transaction_tags',
      'payment_modes',
      'recurring_rules',
      'recurring_rule_tags',
      'recurring_occurrences',
      'transaction_templates',
      'template_tags',
      'quick_spends',
    ]) {
      tables[key] = _readRows(tablesValue[key]);
    }

    // Templates are additive. Older backups simply have no rows for these
    // keys. Validate the restored relationships before inserting so a hand
    // edited or partial archive cannot leave orphaned links behind.
    _prepareTemplateRows(tables);
    _preparePayableRows(tables);

    // Write attachment files first. If anything fails here, the live database
    // is still untouched.
    final oldAttachmentPaths = <String>[];
    final db = await _database.database;
    final existingRows = await db.query('attachments', columns: ['file_path']);
    for (final row in existingRows) {
      final path = row['file_path'] as String?;
      if (path != null && path.isNotEmpty) oldAttachmentPaths.add(path);
    }

    final restoredAttachmentRows = <Map<String, Object?>>[];
    for (final row in tables['attachments']!) {
      final archivedPath = row['file_path'] as String? ?? '';
      if (archivedPath.isEmpty) {
        row['file_path'] = '';
        restoredAttachmentRows.add(row);
        continue;
      }
      final entry = _find(archive, archivedPath);
      if (entry == null) {
        row['file_path'] = '';
        restoredAttachmentRows.add(row);
        continue;
      }
      final fileName = (row['file_name'] as String?)?.trim().isNotEmpty == true
          ? row['file_name'] as String
          : p.basename(archivedPath);
      final newPath = await AttachmentService.instance.writeRestoredFile(
        fileName,
        _asBytes(entry.content),
      );
      row['file_path'] = newPath;
      restoredAttachmentRows.add(row);
    }
    tables['attachments'] = restoredAttachmentRows;

    String? safetyPath;
    if (makeSafetyBackup) {
      try {
        safetyPath = await createSafetyBackup();
      } catch (error) {
        debugPrint('Pre-restore safety backup failed: $error');
      }
    }

    await db.transaction((txn) async {
      await txn.delete('entity_phones');
      await txn.delete('template_tags');
      await txn.delete('transaction_templates');
      await txn.delete('quick_spends');
      await txn.delete('recurring_occurrences');
      await txn.delete('recurring_rule_tags');
      await txn.delete('recurring_rules');
      await txn.delete('payable_allocations');
      await txn.delete('receivable_allocations');
      await txn.delete('transaction_tags');
      await txn.delete('attachments');
      await txn.delete('reminders');
      await txn.delete('transactions');
      await txn.delete('tags');
      await txn.delete('categories');
      await txn.delete('payment_modes');
      await txn.delete('entities');
      await txn.delete('entity_groups');
      await txn.delete('activity_logs');
      await txn.delete('profiles');
      await txn.delete('settings');

      for (final row in tables['profiles']!) {
        await _insertRestored(txn, 'profiles', row);
      }
      for (final row in tables['categories']!) {
        await _insertRestored(txn, 'categories', row);
      }
      for (final row in tables['tags']!) {
        await _insertRestored(txn, 'tags', row);
      }
      for (final row in tables['payment_modes']!) {
        await _insertRestored(txn, 'payment_modes', row);
      }
      for (final row in tables['entity_groups']!) {
        await _insertRestored(txn, 'entity_groups', row);
      }
      for (final row in tables['entities']!) {
        await _insertRestored(txn, 'entities', row);
      }
      for (final row in tables['entity_phones']!) {
        await _insertRestored(txn, 'entity_phones', row);
      }
      for (final row in tables['transaction_templates']!) {
        await _insertRestored(txn, 'transaction_templates', row);
      }
      for (final row in tables['template_tags']!) {
        await _insertRestored(txn, 'template_tags', row);
      }
      for (final row in tables['quick_spends']!) {
        await _insertRestored(txn, 'quick_spends', row);
      }
      for (final row in tables['transactions']!) {
        await _insertRestored(txn, 'transactions', row);
      }
      for (final row in tables['transaction_tags']!) {
        await _insertRestored(txn, 'transaction_tags', row);
      }
      for (final row in tables['attachments']!) {
        await _insertRestored(txn, 'attachments', row);
      }
      for (final row in tables['recurring_rules']!) {
        await _insertRestored(txn, 'recurring_rules', row);
      }
      for (final row in tables['recurring_rule_tags']!) {
        await _insertRestored(txn, 'recurring_rule_tags', row);
      }
      for (final row in tables['reminders']!) {
        await _insertRestored(txn, 'reminders', row);
      }
      for (final row in tables['activity_logs']!) {
        await _insertRestored(txn, 'activity_logs', row);
      }
      for (final row in tables['settings']!) {
        await _insertRestored(txn, 'settings', row);
      }
      for (final row in tables['receivable_allocations']!) {
        await _insertRestored(txn, 'receivable_allocations', row);
      }
      for (final row in tables['payable_allocations']!) {
        await _insertRestored(txn, 'payable_allocations', row);
      }
      for (final row in tables['recurring_occurrences']!) {
        await _insertRestored(txn, 'recurring_occurrences', row);
      }

      final profileCount = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM profiles'),
      );
      if ((profileCount ?? 0) == 0) {
        await txn.insert('profiles', {
          'name': '',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
      }
    });

    // Clean up files that belonged to the previous dataset once the new data
    // has committed. Files that were reused by the restore are skipped.
    final newPaths = tables['attachments']!
        .map((row) => row['file_path'] as String?)
        .whereType<String>()
        .toSet();
    for (final path in oldAttachmentPaths) {
      if (!newPaths.contains(path)) {
        await AttachmentService.instance.deleteFile(path);
      }
    }

    return RestoreResult(
      entities: tables['entities']!.length,
      transactions: tables['transactions']!.length,
      attachments: tables['attachments']!.length,
      reminders: tables['reminders']!.length,
      categories: tables['categories']!.length,
      tags: tables['tags']!.length,
      paymentModes: tables['payment_modes']!.length,
      recurringRules: tables['recurring_rules']!.length,
      recurringOccurrences: tables['recurring_occurrences']!.length,
      templates: tables['transaction_templates']!.length,
      quickSpends: tables['quick_spends']!.length,
      payableAllocations: tables['payable_allocations']!.length,
      entityGroups: tables['entity_groups']!.length,
      entityPhones: tables['entity_phones']!.length,
      preRestoreBackupPath: safetyPath,
    );
  }

  /// Reads manifest metadata without restoring anything, for the confirmation
  /// screen.
  Future<Map<String, Object?>> inspect(Uint8List bytes) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (error) {
      throw BackupException('This file is not a valid NAMU backup archive.');
    }
    final manifestFile = _find(archive, _manifestEntry);
    if (manifestFile == null) {
      throw BackupException('The backup manifest is missing.');
    }
    final Map<String, Object?> manifest;
    try {
      manifest = _decodeMap(manifestFile.content);
    } catch (error) {
      throw BackupException('The backup manifest could not be read.');
    }
    if (manifest['format'] != AppConstants.backupFormat) {
      throw BackupException('This is not a NAMU backup file.');
    }
    final version = (manifest['formatVersion'] as num?)?.toInt() ?? 0;
    if (version > AppConstants.backupFormatVersion) {
      throw BackupException('This backup needs a newer version of NAMU.');
    }
    return manifest;
  }

  static void _prepareTemplateRows(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final entityIds = tables['entities']!
        .map((row) => (row['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final categoryIds = tables['categories']!
        .map((row) => (row['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final tagIds = tables['tags']!
        .map((row) => (row['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();

    final templates = <Map<String, Object?>>[];
    for (final row in tables['transaction_templates']!) {
      final entityId =
          (row['entityId'] as num?)?.toInt() ??
          (row['entity_id'] as num?)?.toInt();
      if (entityId == null || !entityIds.contains(entityId)) continue;
      final categoryId =
          (row['categoryId'] as num?)?.toInt() ??
          (row['category_id'] as num?)?.toInt();
      final corrected = <String, Object?>{
        for (final entry in row.entries)
          if (entry.key != 'entityId' && entry.key != 'categoryId')
            entry.key: entry.value,
      };
      corrected['entity_id'] = entityId;
      if (categoryId == null || categoryIds.contains(categoryId)) {
        corrected['category_id'] = categoryId;
      } else {
        corrected['category_id'] = null;
      }
      templates.add(corrected);
    }
    tables['transaction_templates'] = templates;

    final templateIds = templates
        .map((row) => (row['id'] as num?)?.toInt())
        .whereType<int>()
        .toSet();
    final links = <Map<String, Object?>>[];
    for (final row in tables['template_tags']!) {
      final templateId =
          (row['templateId'] as num?)?.toInt() ??
          (row['template_id'] as num?)?.toInt();
      final tagId =
          (row['tagId'] as num?)?.toInt() ?? (row['tag_id'] as num?)?.toInt();
      if (templateId == null ||
          tagId == null ||
          !templateIds.contains(templateId) ||
          !tagIds.contains(tagId)) {
        continue;
      }
      links.add({'template_id': templateId, 'tag_id': tagId});
    }
    tables['template_tags'] = links;
  }

  /// Normalizes obligation flags and drops payable links that cannot be
  /// valid in the restored data. Older backups have no payable rows and no
  /// `is_repayable` column value; those transactions restore as ordinary
  /// non-repayable receives.
  static void _preparePayableRows(
    Map<String, List<Map<String, Object?>>> tables,
  ) {
    final byId = <int, Map<String, Object?>>{};
    for (final row in tables['transactions']!) {
      final id = (row['id'] as num?)?.toInt();
      if (id == null) continue;
      final isReceive = row['transaction_type'] == 'receive';
      final repayable =
          isReceive && ((row['is_repayable'] as num?)?.toInt() ?? 0) == 1;
      row['is_repayable'] = repayable ? 1 : 0;
      byId[id] = row;
    }

    final rows = <Map<String, Object?>>[];
    for (final row in tables['payable_allocations']!) {
      final payableId = (row['payable_transaction_id'] as num?)?.toInt();
      final repaymentId = (row['repayment_transaction_id'] as num?)?.toInt();
      final amount = (row['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      if (payableId == null || repaymentId == null || amount <= 0) continue;
      final payable = byId[payableId];
      final repayment = byId[repaymentId];
      if (payable == null || repayment == null) continue;
      if (payable['transaction_type'] != 'receive' ||
          ((payable['is_repayable'] as num?)?.toInt() ?? 0) != 1) {
        continue;
      }
      if (repayment['transaction_type'] != 'send' ||
          ((repayment['is_recoverable'] as num?)?.toInt() ?? 1) != 0) {
        continue;
      }
      if (((payable['entity_id'] as num?)?.toInt()) !=
          ((repayment['entity_id'] as num?)?.toInt())) {
        continue;
      }
      rows.add({
        'id': (row['id'] as num?)?.toInt(),
        'payable_transaction_id': payableId,
        'repayment_transaction_id': repaymentId,
        'allocated_amount_paise': amount,
        'created_at': row['created_at'] as String? ?? '',
      });
    }
    tables['payable_allocations'] = rows;
  }

  ArchiveFile? _find(Archive archive, String name) {
    final normalized = name.replaceAll('\\', '/');
    for (final file in archive.files) {
      if (file.name.replaceAll('\\', '/') == normalized) return file;
    }
    return null;
  }

  Map<String, Object?> _decodeMap(dynamic content) {
    final decoded = jsonDecode(utf8.decode(_asBytes(content)));
    if (decoded is! Map) {
      throw const FormatException('Expected a JSON object.');
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  List<Map<String, Object?>> _readRows(dynamic value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((row) => row.map((key, item) => MapEntry(key.toString(), item)))
        .toList();
  }

  Future<void> _insertRestored(
    Transaction txn,
    String table,
    Map<String, Object?> row,
  ) async {
    try {
      await txn.insert(table, row);
    } catch (error) {
      throw BackupException('Restore failed while writing $table: $error');
    }
  }

  Uint8List _asBytes(dynamic content) {
    if (content is Uint8List) return content;
    if (content is List<int>) return Uint8List.fromList(content);
    throw const FormatException('Unexpected binary attachment content.');
  }

  static String _sanitizeFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .trim();
    if (cleaned.isEmpty) return 'file';
    return cleaned.length > 100
        ? cleaned.substring(cleaned.length - 100)
        : cleaned;
  }

  static String _dateTimeLabel(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(value.day)}-${two(value.month)}-${value.year} '
        '${two(value.hour)}:${two(value.minute)}';
  }

  static String _fileStamp(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}${two(value.month)}${two(value.day)}_'
        '${two(value.hour)}${two(value.minute)}${two(value.second)}';
  }

  static String _readme(DateTime now) {
    return '''
NAMU backup
===========

Created: ${_dateTimeLabel(now)}

This archive contains a complete copy of your NAMU ledger:
  * database.json — all entities, transactions, reminders, settings and logs
  * attachments/ — receipt images and documents
  * manifest.json — format version and row counts for validation

Restore it from NAMU → Settings → Backup & restore.
The PIN/biometric lock is intentionally not included: it remains bound to
the device's secure storage. Set your PIN again after restoring on a new
device.

Amounts are stored as integer paise (1 rupee = 100 paise).
''';
  }
}
