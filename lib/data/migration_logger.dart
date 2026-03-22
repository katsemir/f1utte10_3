import 'package:flutter/foundation.dart';

class MigrationLogger {
  static final MigrationLogger instance = MigrationLogger._internal();

  MigrationLogger._internal();

  final List<String> _logs = <String>[];

  List<String> get logs => List<String>.unmodifiable(_logs);

  void clear() => _logs.clear();

  void log(String message) {
    final line = '[${DateTime.now().toIso8601String()}] $message';
    _logs.add(line);
    debugPrint(line);
  }
}
