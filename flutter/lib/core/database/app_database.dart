import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_database.g.dart';

/// Single-row table with the local onboarding progress of the signed-in
/// user. No row means "nobody is signed in on this device".
@DataClassName('OnboardingProgressRow')
class OnboardingProgress extends Table {
  /// Always [singletonId]; the table holds at most one row.
  IntColumn get id => integer()();

  /// Key of the step to resume at (an `OnboardingStepKey`, owned by the
  /// onboarding feature); `NULL` once onboarding has been completed.
  /// Schema version 2 stored the same text through an enum converter.
  TextColumn get pendingStep => text().nullable()();

  TextColumn get displayName => text().withDefault(const Constant(''))();

  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};

  static const int singletonId = 1;
}

/// Single-row table with the phone number a code was last requested for,
/// while nobody is signed in (spec 7.5). Lets the app reopen on the Phone
/// step with the number filled in. The row is deleted as soon as the code
/// has been verified and ignored (then deleted) once older than 24 hours.
@DataClassName('PendingPhoneRow')
class PendingPhones extends Table {
  /// Always [singletonId]; the table holds at most one row.
  IntColumn get id => integer()();

  /// E.164 form, e.g. `+40712345678`.
  TextColumn get phone => text()();

  DateTimeColumn get savedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};

  static const int singletonId = 1;
}

/// The local SQLite database.
@DriftDatabase(tables: <Type>[OnboardingProgress, PendingPhones])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'profitnet'));

  // Bump on every schema change and add a step to [migration].
  //  * 1: onboarding_progress
  //  * 2: + pending_phones
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator migrator) => migrator.createAll(),
    onUpgrade: (Migrator migrator, int from, int to) async {
      if (from < 2) {
        await migrator.createTable(pendingPhones);
      }
    },
  );
}

@Riverpod(keepAlive: true)
AppDatabase appDatabase(Ref ref) {
  final AppDatabase database = AppDatabase();
  ref.onDispose(database.close);
  return database;
}
