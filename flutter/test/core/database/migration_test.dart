import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:profitnet/core/database/app_database.dart';
import 'package:profitnet/core/database/drift_session_progress_store.dart';
import 'package:profitnet/core/session/session_progress_store.dart';

import 'generated_schema/schema.dart';
import 'generated_schema/schema_v1.dart' as v1;

/// Migration tests on the schema dumps in `drift_schemas/` (F-12).
///
/// After changing a table: bump `AppDatabase.schemaVersion`, add the step to
/// its `migration`, then from the package root
///
/// ```sh
/// dart run drift_dev schema dump lib/core/database/app_database.dart drift_schemas/
/// dart run drift_dev schema generate drift_schemas/ test/core/database/generated_schema/
/// ```
///
/// and extend these tests (see flutter/README.md, "Database migrations").
void main() {
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  test('the current schema version has a dump', () async {
    final AppDatabase database = AppDatabase(
      DatabaseConnection(
        // Never opened: only the version is read.
        LazyDatabase(() => throw StateError('not opened')),
      ),
    );
    addTearDown(database.close);
    expect(GeneratedHelper.versions, contains(database.schemaVersion));
    expect(GeneratedHelper.versions.last, database.schemaVersion);
  });

  test('a fresh install creates exactly the current schema', () async {
    // An empty database: `onCreate` runs, then the result is compared with
    // the dump of the current version.
    final AppDatabase database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);

    await verifier.migrateAndValidate(database, GeneratedHelper.versions.last);
  });

  for (final int from in GeneratedHelper.versions.where(
    (int v) => v < GeneratedHelper.versions.last,
  )) {
    test('upgrading from v$from yields the current schema', () async {
      final int current = GeneratedHelper.versions.last;
      final AppDatabase database = AppDatabase(
        (await verifier.schemaAt(from)).newConnection(),
      );
      addTearDown(database.close);

      await verifier.migrateAndValidate(database, current);
    });
  }

  test('v1 -> current keeps the onboarding progress', () async {
    final InitializedSchema schema = await verifier.schemaAt(1);
    final v1.DatabaseAtV1 old = v1.DatabaseAtV1(schema.newConnection());
    await old.customStatement(
      'INSERT INTO onboarding_progress '
      '(id, pending_step, display_name, updated_at) '
      "VALUES (1, 'location', 'Ioana', '2026-11-30T10:00:00.000Z')",
    );
    await old.close();

    final AppDatabase database = AppDatabase(schema.newConnection());
    addTearDown(database.close);
    await verifier.migrateAndValidate(database, GeneratedHelper.versions.last);

    final SessionProgress? progress = await DriftSessionProgressStore(database)
        .read();
    expect(progress?.displayName, 'Ioana');
    expect(progress?.pendingStep, 'location');
  });
}
