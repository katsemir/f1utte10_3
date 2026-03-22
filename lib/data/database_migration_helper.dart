import 'dart:async';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/preference_model.dart';
import '../models/user_model.dart';
import 'migration_logger.dart';

class DatabaseMigrationHelper {
  DatabaseMigrationHelper._init();

  static final DatabaseMigrationHelper instance = DatabaseMigrationHelper._init();
  static Database? _database;

  static const int currentVersion = 4;
  static const String dbName = 'app_v$currentVersion.db';

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB(dbName);
    return _database!;
  }

  Future<Database> _initDB(String fileName) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, fileName);

    return openDatabase(
      path,
      version: currentVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
      onDowngrade: onDatabaseDowngradeDelete,
    );
  }

  Future<void> close() async {
    final db = _database;
    if (db != null && db.isOpen) {
      await db.close();
      _database = null;
    }
  }

  Future<void> resetMainDatabase() async {
    await close();
    final dbPath = await getDatabasesPath();
    await deleteDatabase(join(dbPath, dbName));
  }

  Future<void> _createDB(Database db, int version) async {
    final logger = MigrationLogger.instance;
    logger.log('Creating fresh database with schema version $version');
    await db.transaction((txn) async {
      await _createSchemaUpToVersion4(txn);
    });
    await _verifyIntegrity(db);
  }

  Future<void> _createSchemaUpToVersion4(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        email TEXT NOT NULL
      )
    ''');

    await db.execute('ALTER TABLE users ADD COLUMN phone TEXT');

    await db.execute('''
      CREATE TABLE preferences (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        userId INTEGER NOT NULL,
        theme TEXT NOT NULL DEFAULT 'light',
        language TEXT NOT NULL DEFAULT 'uk',
        FOREIGN KEY (userId) REFERENCES users (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_pref_user ON preferences(userId)');
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    final logger = MigrationLogger.instance;
    logger.log('Starting migration from version $oldVersion to $newVersion');

    try {
      await db.transaction((txn) async {
        if (oldVersion < 2) {
          logger.log('Applying migration 1 -> 2: add phone column to users');
          await txn.execute('ALTER TABLE users ADD COLUMN phone TEXT');
        }

        if (oldVersion < 3) {
          logger.log('Applying migration 2 -> 3: create preferences table');
          await txn.execute('''
            CREATE TABLE preferences (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              userId INTEGER NOT NULL,
              theme TEXT NOT NULL DEFAULT 'light',
              language TEXT NOT NULL DEFAULT 'uk',
              FOREIGN KEY (userId) REFERENCES users (id) ON DELETE CASCADE
            )
          ''');

          logger.log('Creating default preferences for existing users');
          await txn.execute('''
            INSERT INTO preferences (userId, theme, language)
            SELECT id, 'light', 'uk'
            FROM users
            WHERE NOT EXISTS (
              SELECT 1 FROM preferences p WHERE p.userId = users.id
            )
          ''');
        }

        if (oldVersion < 4) {
          logger.log('Applying migration 3 -> 4: create performance indexes');
          await txn.execute('CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)');
          await txn.execute('CREATE INDEX IF NOT EXISTS idx_pref_user ON preferences(userId)');
        }
      });

      await _verifyIntegrity(db);
      logger.log('Migration finished successfully');
    } catch (e) {
      logger.log('Migration failed. Transaction rolled back: $e');
      rethrow;
    }
  }

  Future<void> _verifyIntegrity(Database db) async {
    final result = await db.rawQuery('PRAGMA integrity_check');
    final status = result.first['integrity_check'];
    if (status != 'ok') {
      throw Exception('Database integrity check failed: $result');
    }
    MigrationLogger.instance.log('Database integrity check: OK');
  }

  Future<int> getDatabaseVersion() async {
    final db = await database;
    return db.getVersion();
  }

  Future<List<Map<String, dynamic>>> getTableInfo(String tableName) async {
    final db = await database;
    return db.rawQuery('PRAGMA table_info($tableName)');
  }

  Future<List<Map<String, dynamic>>> getIndexList(String tableName) async {
    final db = await database;
    return db.rawQuery('PRAGMA index_list($tableName)');
  }

  Future<String> exportSchema() async {
    final db = await database;
    final tables = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name ASC",
    );
    final indexes = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type='index' AND name NOT LIKE 'sqlite_%' ORDER BY name ASC",
    );

    final schema = StringBuffer();
    schema.writeln('-- Database Version: $currentVersion');
    schema.writeln('-- Generated: ${DateTime.now().toIso8601String()}');
    schema.writeln();
    schema.writeln('-- Tables');
    for (final table in tables) {
      schema.writeln('${table['sql']};');
      schema.writeln();
    }
    schema.writeln('-- Indexes');
    for (final index in indexes) {
      final sql = index['sql'];
      if (sql != null) {
        schema.writeln('$sql;');
        schema.writeln();
      }
    }

    return schema.toString();
  }

  Future<int> insertUser(UserModel user) async {
    final db = await database;
    final id = await db.insert('users', user.toMap()..remove('id'));
    await _ensurePreferencesForUser(db, id);
    return id;
  }

  Future<void> updateUser(UserModel user) async {
    final db = await database;
    await db.update(
      'users',
      user.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: <Object?>[user.id],
    );
    if (user.id != null) {
      await _ensurePreferencesForUser(db, user.id!);
    }
  }

  Future<void> deleteUser(int id) async {
    final db = await database;
    await db.delete('users', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<List<UserModel>> getUsers({String search = ''}) async {
    final db = await database;
    final like = '%${search.trim()}%';
    final rows = await db.rawQuery('''
      SELECT * FROM users
      WHERE ? = '%%' OR name LIKE ? OR email LIKE ? OR IFNULL(phone, '') LIKE ?
      ORDER BY name COLLATE NOCASE ASC
    ''', <Object?>[like, like, like, like]);
    return rows.map(UserModel.fromMap).toList();
  }

  Future<PreferenceModel?> getPreferenceForUser(int userId) async {
    final db = await database;
    final rows = await db.query(
      'preferences',
      where: 'userId = ?',
      whereArgs: <Object?>[userId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return PreferenceModel.fromMap(rows.first);
  }

  Future<void> upsertPreference(PreferenceModel preference) async {
    final db = await database;
    final existing = await getPreferenceForUser(preference.userId);
    if (existing == null) {
      await db.insert('preferences', preference.toMap()..remove('id'));
    } else {
      await db.update(
        'preferences',
        preference.toMap()..remove('id'),
        where: 'userId = ?',
        whereArgs: <Object?>[preference.userId],
      );
    }
  }

  Future<void> _ensurePreferencesForUser(Database db, int userId) async {
    final rows = await db.query(
      'preferences',
      columns: <String>['id'],
      where: 'userId = ?',
      whereArgs: <Object?>[userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      await db.insert('preferences', {
        'userId': userId,
        'theme': 'light',
        'language': 'uk',
      });
    }
  }

  Future<Map<String, dynamic>> validateDataIntegrity() async {
    final db = await database;
    final users = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM users')) ?? 0;
    final prefs = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM preferences')) ?? 0;
    final missingPrefs = Sqflite.firstIntValue(await db.rawQuery('''
      SELECT COUNT(*)
      FROM users u
      LEFT JOIN preferences p ON p.userId = u.id
      WHERE p.id IS NULL
    ''')) ?? 0;
    final dupPrefs = Sqflite.firstIntValue(await db.rawQuery('''
      SELECT COUNT(*) FROM (
        SELECT userId, COUNT(*) c
        FROM preferences
        GROUP BY userId
        HAVING c > 1
      )
    ''')) ?? 0;

    return {
      'usersCount': users,
      'preferencesCount': prefs,
      'missingPreferences': missingPrefs,
      'duplicatePreferences': dupPrefs,
      'isValid': missingPrefs == 0 && dupPrefs == 0,
    };
  }

  Future<void> createSampleDataIfEmpty() async {
    final db = await database;
    final count = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM users')) ?? 0;
    if (count > 0) return;

    await db.transaction((txn) async {
      final aliceId = await txn.insert('users', {
        'name': 'Alice Walker',
        'email': 'alice@example.com',
        'phone': '+380501112233',
      });
      final bobId = await txn.insert('users', {
        'name': 'Bob Stone',
        'email': 'bob@example.com',
        'phone': '+380671234567',
      });
      await txn.insert('preferences', {'userId': aliceId, 'theme': 'dark', 'language': 'uk'});
      await txn.insert('preferences', {'userId': bobId, 'theme': 'light', 'language': 'en'});
    });
  }

  Future<void> testMigration() async {
    final logger = MigrationLogger.instance;
    logger.clear();
    logger.log('=== Migration Test Started ===');

    final dbPath = await getDatabasesPath();
    final testPath = join(dbPath, 'test_migration.db');
    await deleteDatabase(testPath);

    Database? testDb;
    try {
      testDb = await openDatabase(
        testPath,
        version: 1,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) async {
          logger.log('Creating test database version 1');
          await db.execute('''
            CREATE TABLE users (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              email TEXT NOT NULL
            )
          ''');
          await db.insert('users', {
            'name': 'Test User',
            'email': 'test@example.com',
          });
        },
      );

      await testDb.close();

      testDb = await openDatabase(
        testPath,
        version: currentVersion,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onUpgrade: _upgradeDB,
      );

      logger.log('Database opened with target version $currentVersion');

      final users = await testDb.query('users');
      if (users.isEmpty) {
        throw Exception('Users data was not preserved after migration');
      }
      if (users.first['name'] != 'Test User') {
        throw Exception('Existing data mismatch after migration');
      }

      final columns = (await testDb.rawQuery('PRAGMA table_info(users)'))
          .map((row) => row['name'])
          .toList();
      if (!columns.contains('phone')) {
        throw Exception('Phone column was not created');
      }

      final preferences = await testDb.query('preferences');
      if (preferences.isEmpty) {
        throw Exception('Preferences were not created for existing users');
      }

      final indexes = await testDb.rawQuery('PRAGMA index_list(users)');
      final hasIndex = indexes.any((idx) => idx['name'] == 'idx_users_email');
      if (!hasIndex) {
        throw Exception('Email index was not created');
      }

      final integrity = await testDb.rawQuery('PRAGMA integrity_check');
      if (integrity.first['integrity_check'] != 'ok') {
        throw Exception('Integrity check failed after migration');
      }

      logger.log('Migration test passed successfully');
    } catch (e) {
      logger.log('Migration test failed: $e');
      rethrow;
    } finally {
      await testDb?.close();
      await deleteDatabase(testPath);
      logger.log('Temporary test database removed');
    }
  }

  Future<void> seedOldVersionAndUpgrade(int fromVersion) async {
    final logger = MigrationLogger.instance;
    logger.clear();
    logger.log('Preparing migration demo from version $fromVersion');

    if (fromVersion < 1 || fromVersion > currentVersion) {
      throw Exception('Version must be between 1 and $currentVersion');
    }

    await close();
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, dbName);
    await deleteDatabase(path);

    final oldDb = await openDatabase(
      path,
      version: fromVersion,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        logger.log('Creating demo database on version $version');
        await db.execute('''
          CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            email TEXT NOT NULL
          )
        ''');

        await db.insert('users', {
          'name': 'Legacy User',
          'email': 'legacy@example.com',
        });

        if (version >= 2) {
          await db.execute('ALTER TABLE users ADD COLUMN phone TEXT');
          await db.update('users', {'phone': '+380990000001'});
        }

        if (version >= 3) {
          await db.execute('''
            CREATE TABLE preferences (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              userId INTEGER NOT NULL,
              theme TEXT NOT NULL DEFAULT 'light',
              language TEXT NOT NULL DEFAULT 'uk',
              FOREIGN KEY (userId) REFERENCES users (id) ON DELETE CASCADE
            )
          ''');
          await db.insert('preferences', {
            'userId': 1,
            'theme': 'light',
            'language': 'uk',
          });
        }

        if (version >= 4) {
          await db.execute('CREATE INDEX IF NOT EXISTS idx_users_email ON users(email)');
          await db.execute('CREATE INDEX IF NOT EXISTS idx_pref_user ON preferences(userId)');
        }
      },
    );
    await oldDb.close();

    logger.log('Opening same database with target version $currentVersion');
    _database = await _initDB(dbName);
    logger.log('Migration demo complete');
  }
}
