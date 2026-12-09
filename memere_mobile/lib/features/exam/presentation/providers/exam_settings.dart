import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/exam_question_entity.dart';

/// How a student wants an exam to run. Chapter exams and full (year) exams
/// keep separate defaults, and every started attempt keeps its own copy so a
/// resumed exam looks the same as when it began.
class ExamSettings {
  const ExamSettings({
    required this.timerScale,
    required this.showTopic,
    required this.showUnit,
    required this.shuffle,
  });

  /// The timer as a share of the recommended time (1.0 = as recommended).
  final double timerScale;

  /// Show each question's topic tag.
  final bool showTopic;

  /// Show each question's unit, like "Grade 12 Unit 3: Ecology".
  final bool showUnit;

  /// Ask the questions in a mixed order.
  final bool shuffle;

  /// Chapter exams are for study, so topics show. Full exams feel like the
  /// real thing: no hints about topic or unit.
  static const chapterDefaults = ExamSettings(
    timerScale: 1,
    showTopic: true,
    showUnit: false,
    shuffle: false,
  );
  static const fullDefaults = ExamSettings(
    timerScale: 1,
    showTopic: false,
    showUnit: false,
    shuffle: false,
  );

  static ExamSettings defaultsFor({required bool chapter}) =>
      chapter ? chapterDefaults : fullDefaults;

  ExamSettings copyWith({
    double? timerScale,
    bool? showTopic,
    bool? showUnit,
    bool? shuffle,
  }) =>
      ExamSettings(
        timerScale: timerScale ?? this.timerScale,
        showTopic: showTopic ?? this.showTopic,
        showUnit: showUnit ?? this.showUnit,
        shuffle: shuffle ?? this.shuffle,
      );

  Map<String, dynamic> toJson() => {
        'timer_scale': timerScale,
        'show_topic': showTopic,
        'show_unit': showUnit,
        'shuffle': shuffle,
      };

  /// Reads saved settings, falling back to [fallback] for anything missing or
  /// broken (so a newer field never breaks an older save).
  factory ExamSettings.fromJson(Object? json, ExamSettings fallback) {
    if (json is! Map) return fallback;
    final scale = json['timer_scale'];
    bool flag(String key, bool or) {
      final v = json[key];
      return v is bool ? v : or;
    }

    return ExamSettings(
      timerScale:
          scale is num && scale > 0 ? scale.toDouble() : fallback.timerScale,
      showTopic: flag('show_topic', fallback.showTopic),
      showUnit: flag('show_unit', fallback.showUnit),
      shuffle: flag('shuffle', fallback.shuffle),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExamSettings &&
      other.timerScale == timerScale &&
      other.showTopic == showTopic &&
      other.showUnit == showUnit &&
      other.shuffle == shuffle;

  @override
  int get hashCode => Object.hash(timerScale, showTopic, showUnit, shuffle);
}

/// Saves exam settings on the device.
class ExamSettingsStore {
  ExamSettingsStore([Future<SharedPreferences>? prefs])
      : _prefs = prefs ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;

  static const _attemptsKey = 'exam_settings_attempts';

  /// How many attempts keep their settings; older ones are dropped.
  static const keptAttempts = 30;

  static String _defaultsKey(bool chapter) =>
      chapter ? 'exam_settings_chapter' : 'exam_settings_full';

  Future<ExamSettings> defaults({required bool chapter}) async {
    final prefs = await _prefs;
    final fallback = ExamSettings.defaultsFor(chapter: chapter);
    final raw = prefs.getString(_defaultsKey(chapter));
    if (raw == null) return fallback;
    try {
      return ExamSettings.fromJson(jsonDecode(raw), fallback);
    } catch (_) {
      return fallback;
    }
  }

  Future<void> saveDefaults(ExamSettings s, {required bool chapter}) async {
    final prefs = await _prefs;
    await prefs.setString(_defaultsKey(chapter), jsonEncode(s.toJson()));
  }

  Future<Map<String, dynamic>> _attempts(SharedPreferences prefs) async {
    final raw = prefs.getString(_attemptsKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  /// The settings [attemptId] started with, or null if none were saved
  /// (attempts started before this existed, or on another device).
  Future<ExamSettings?> forAttempt(String attemptId) async {
    final prefs = await _prefs;
    final all = await _attempts(prefs);
    final saved = all[attemptId];
    if (saved == null) return null;
    return ExamSettings.fromJson(saved, ExamSettings.fullDefaults);
  }

  Future<void> saveForAttempt(String attemptId, ExamSettings s) async {
    final prefs = await _prefs;
    final all = await _attempts(prefs)
      ..remove(attemptId)
      ..[attemptId] = s.toJson();
    // Maps keep insertion order, so the oldest attempts come first.
    while (all.length > keptAttempts) {
      all.remove(all.keys.first);
    }
    await prefs.setString(_attemptsKey, jsonEncode(all));
  }
}

final examSettingsStoreProvider =
    Provider<ExamSettingsStore>((ref) => ExamSettingsStore());

/// Puts [questions] in a mixed order that is the same every time for the
/// same [attemptId], so a resumed exam keeps its order.
List<ExamQuestionEntity> shuffleForAttempt(
  List<ExamQuestionEntity> questions,
  String attemptId,
) {
  // FNV-1a: a stable seed, unlike String.hashCode which may change.
  var seed = 0x811c9dc5;
  for (final unit in attemptId.codeUnits) {
    seed = ((seed ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return [...questions]..shuffle(Random(seed));
}
