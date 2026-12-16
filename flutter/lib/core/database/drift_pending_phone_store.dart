import 'package:drift/drift.dart';
import 'package:profitnet/core/database/app_database.dart';
import 'package:profitnet/core/session/pending_phone_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'drift_pending_phone_store.g.dart';

/// [PendingPhoneStore] on the `pending_phones` table.
final class DriftPendingPhoneStore implements PendingPhoneStore {
  DriftPendingPhoneStore(this._database);

  final AppDatabase _database;

  @override
  Future<SavedPhone?> read() async {
    final PendingPhoneRow? row = await _database
        .select(_database.pendingPhones)
        .getSingleOrNull();
    return row == null
        ? null
        : SavedPhone(phone: row.phone, savedAt: row.savedAt);
  }

  @override
  Future<void> save(String phone, DateTime savedAt) => _database
      .into(_database.pendingPhones)
      .insertOnConflictUpdate(
        PendingPhonesCompanion.insert(
          id: const Value<int>(PendingPhones.singletonId),
          phone: phone,
          savedAt: savedAt.toUtc(),
        ),
      );

  @override
  Future<void> clear() => _database.delete(_database.pendingPhones).go();
}

@Riverpod(keepAlive: true)
PendingPhoneStore pendingPhoneStore(Ref ref) =>
    DriftPendingPhoneStore(ref.watch(appDatabaseProvider));
