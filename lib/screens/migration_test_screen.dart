import 'package:flutter/material.dart';

import '../data/database_migration_helper.dart';
import '../data/migration_logger.dart';
import '../models/preference_model.dart';
import '../models/user_model.dart';
import '../repository/user_repository.dart';
import '../widgets/info_card.dart';
import 'user_form_screen.dart';

class MigrationTestScreen extends StatefulWidget {
  const MigrationTestScreen({super.key});

  @override
  State<MigrationTestScreen> createState() => _MigrationTestScreenState();
}

class _MigrationTestScreenState extends State<MigrationTestScreen> {
  final _dbHelper = DatabaseMigrationHelper.instance;
  late final UserRepository _repository;
  final _searchController = TextEditingController();

  int? _currentVersion;
  String _schema = '';
  List<Map<String, dynamic>> _usersTableInfo = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _indexes = <Map<String, dynamic>>[];
  List<UserModel> _users = <UserModel>[];
  Map<int, PreferenceModel?> _preferences = <int, PreferenceModel?>{};
  Map<String, dynamic> _integrity = <String, dynamic>{};
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _repository = UserRepository(_dbHelper);
    _initialize();
  }

  Future<void> _initialize() async {
    await _dbHelper.createSampleDataIfEmpty();
    await _loadDatabaseInfo();
  }

  Future<void> _loadDatabaseInfo() async {
    setState(() => _isLoading = true);
    try {
      final version = await _dbHelper.getDatabaseVersion();
      final schema = await _dbHelper.exportSchema();
      final tableInfo = await _dbHelper.getTableInfo('users');
      final indexes = await _dbHelper.getIndexList('users');
      final users = await _repository.getUsers(search: _searchController.text);
      final integrity = await _repository.validateIntegrity();

      final prefs = <int, PreferenceModel?>{};
      for (final user in users) {
        if (user.id != null) {
          prefs[user.id!] = await _repository.getPreferenceForUser(user.id!);
        }
      }

      if (!mounted) return;
      setState(() {
        _currentVersion = version;
        _schema = schema;
        _usersTableInfo = tableInfo;
        _indexes = indexes;
        _users = users;
        _preferences = prefs;
        _integrity = integrity;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _runMigrationTest() async {
    try {
      await _dbHelper.testMigration();
      await _loadDatabaseInfo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Migration test passed!')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Migration test failed: $e')),
      );
    }
  }

  Future<void> _simulateMigration(int fromVersion) async {
    try {
      setState(() => _isLoading = true);
      await _dbHelper.seedOldVersionAndUpgrade(fromVersion);
      await _loadDatabaseInfo();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Migration from v$fromVersion to v${DatabaseMigrationHelper.currentVersion} completed')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Simulation failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _openUserForm([UserModel? user]) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => UserFormScreen(repository: _repository, user: user),
      ),
    );
    if (changed == true) {
      await _loadDatabaseInfo();
    }
  }

  Future<void> _deleteUser(UserModel user) async {
    if (user.id == null) return;
    await _repository.deleteUser(user.id!);
    await _loadDatabaseInfo();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Widget _buildUsersSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Users + Preferences', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(
          controller: _searchController,
          decoration: InputDecoration(
            hintText: 'Search by name, email, phone',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              onPressed: _loadDatabaseInfo,
              icon: const Icon(Icons.refresh),
            ),
          ),
          onSubmitted: (_) => _loadDatabaseInfo(),
        ),
        const SizedBox(height: 12),
        ..._users.map((user) {
          final preference = user.id == null ? null : _preferences[user.id!];
          return Card(
            child: ListTile(
              leading: const Icon(Icons.person),
              title: Text('${user.name} (${user.email})'),
              subtitle: Text(
                'phone: ${user.phone ?? '-'}\n'
                'theme: ${preference?.theme ?? '-'}, language: ${preference?.language ?? '-'}',
              ),
              isThreeLine: true,
              trailing: Wrap(
                spacing: 8,
                children: [
                  IconButton(
                    onPressed: () => _openUserForm(user),
                    icon: const Icon(Icons.edit),
                  ),
                  IconButton(
                    onPressed: () => _deleteUser(user),
                    icon: const Icon(Icons.delete),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildColumnsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Users Table Structure', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._usersTableInfo.map(
          (col) => Card(
            child: ListTile(
              title: Text('${col['name'] ?? ''}'),
              subtitle: Text('${col['type']} ${col['notnull'] == 1 ? 'NOT NULL' : ''}'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildIndexesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Indexes', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._indexes.map(
          (idx) => Card(
            child: ListTile(
              leading: const Icon(Icons.speed),
              title: Text('${idx['name'] ?? ''}'),
              subtitle: Text('Unique: ${idx['unique'] == 1}'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLogsSection() {
    final logs = MigrationLogger.instance.logs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Migration Logs', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            logs.isEmpty ? 'No logs yet.' : logs.join('\n'),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SQLite Migration Test')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _openUserForm(),
        child: const Icon(Icons.add),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDatabaseInfo,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  InfoCard(
                    title: 'Database Version',
                    subtitle: 'Current: $_currentVersion',
                    icon: Icons.info,
                    color: Colors.blue,
                  ),
                  InfoCard(
                    title: 'Integrity Check',
                    subtitle:
                        'valid: ${_integrity['isValid'] ?? false}, users: ${_integrity['usersCount'] ?? 0}, preferences: ${_integrity['preferencesCount'] ?? 0}',
                    icon: Icons.verified,
                    color: Colors.green,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _runMigrationTest,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Run migration test'),
                      ),
                      ElevatedButton.icon(
                        onPressed: _loadDatabaseInfo,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Reload info'),
                      ),
                      PopupMenuButton<int>(
                        onSelected: _simulateMigration,
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 1, child: Text('Simulate migration from v1')),
                          PopupMenuItem(value: 2, child: Text('Simulate migration from v2')),
                          PopupMenuItem(value: 3, child: Text('Simulate migration from v3')),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Chip(
                            avatar: Icon(Icons.upgrade),
                            label: Text('Migration demo'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildUsersSection(),
                  const SizedBox(height: 16),
                  _buildColumnsSection(),
                  const SizedBox(height: 16),
                  _buildIndexesSection(),
                  const SizedBox(height: 16),
                  const Text('Database Schema', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    color: Colors.grey[200],
                    child: SelectableText(
                      _schema,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _buildLogsSection(),
                ],
              ),
            ),
    );
  }
}
