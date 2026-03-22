Практична робота 10.3 варіант 1: Міграція версій бази даних (SQLite)

Що реалізовано

- SQLite через `sqflite`
- Система міграцій версій 1 → 4
- `onCreate` для нової БД одразу у фінальній схемі
- `onUpgrade` для міграції з будь-якої версії до останньої
- Repository Pattern
- Перевірка цілісності через `PRAGMA integrity_check`
- Rollback при помилці через транзакції
- Тест міграції
- UI для перегляду версії БД, структури таблиці, індексів, схеми, логів
- Кнопка запуску migration test
- Демо-міграція з v1 / v2 / v3 до v4

Еволюція схеми
Версія 1
```sql
CREATE TABLE users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  email TEXT NOT NULL
);
```

Версія 2
```sql
ALTER TABLE users ADD COLUMN phone TEXT;
```

Версія 3
```sql
CREATE TABLE preferences (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  userId INTEGER NOT NULL,
  theme TEXT NOT NULL DEFAULT 'light',
  language TEXT NOT NULL DEFAULT 'uk',
  FOREIGN KEY (userId) REFERENCES users (id) ON DELETE CASCADE
);
```

Версія 4
```sql
CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_pref_user ON preferences(userId);
```

Структура проєкту
```text
lib/
  data/
    database_migration_helper.dart
    migration_logger.dart
  models/
    user_model.dart
    preference_model.dart
  repository/
    user_repository.dart
  screens/
    migration_test_screen.dart
    user_form_screen.dart
  widgets/
    info_card.dart
  main.dart
```

Як запустити
```bash
flutter pub get
flutter run
```