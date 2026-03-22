class PreferenceModel {
  final int? id;
  final int userId;
  final String theme;
  final String language;

  const PreferenceModel({
    this.id,
    required this.userId,
    required this.theme,
    required this.language,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'theme': theme,
      'language': language,
    };
  }

  factory PreferenceModel.fromMap(Map<String, dynamic> map) {
    return PreferenceModel(
      id: map['id'] as int?,
      userId: map['userId'] as int,
      theme: (map['theme'] ?? 'light') as String,
      language: (map['language'] ?? 'uk') as String,
    );
  }
}
