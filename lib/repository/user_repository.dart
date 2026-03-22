import '../data/database_migration_helper.dart';
import '../models/preference_model.dart';
import '../models/user_model.dart';

class UserRepository {
  UserRepository(this._db);

  final DatabaseMigrationHelper _db;

  Future<List<UserModel>> getUsers({String search = ''}) {
    return _db.getUsers(search: search);
  }

  Future<int> createUser(UserModel user) => _db.insertUser(user);

  Future<void> updateUser(UserModel user) => _db.updateUser(user);

  Future<void> deleteUser(int id) => _db.deleteUser(id);

  Future<PreferenceModel?> getPreferenceForUser(int userId) {
    return _db.getPreferenceForUser(userId);
  }

  Future<void> savePreference(PreferenceModel preference) {
    return _db.upsertPreference(preference);
  }

  Future<Map<String, dynamic>> validateIntegrity() {
    return _db.validateDataIntegrity();
  }
}
