import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/exam_check_entity.dart';

/// How a student wants an exam to run. Chapter exams and full (year) exams
/// keep separate defaults, and every started attempt keeps its own copy so a
/// resumed exam looks the same as when it began.
class ExamSettings {
  const ExamSettings({
    this.mode = ExamMode.exam,
    this.timerScale = 1,
    this.timerOff = false,
    required this.showTopic,
    required this.showUnit,
    this.includeOld = true,
  });

  /// Exam (graded at the end) or practice (each answer checked right away).
  final ExamMode mode;

  /// The timer as a share of the recommended time (1.0 = as recommended).
  final double timerScale;

  /// No timer at all. Only practice can turn the timer off.
  final bool timerOff;

  /// Show each question's topic tag.
  final bool showTopic;

  /// Show each question's unit, like "Grade 12 Unit 3: Ecology".
  final bool showUnit;

  /// Include questions that are only in the old curriculum.
  final bool includeOld;

  bool get isPractice => mode == ExamMode.practice;

  /// Whether the timer runs: always in exam mode, and in practice unless the
  /// student turned it off.
  bool get timed => !isPractice || !timerOff;

  /// What each question shows by default. Chapter exams are for study, so
  /// the topic shows. A full exam in exam mode feels like the real thing (no
  /// topic or unit); in practice both show.
  static ExamSettings defaultsFor({
    required bool chapter,
    ExamMode mode = ExamMode.exam,
  }) {
    final practice = mode == ExamMode.practice;
    return ExamSettings(
      mode: mode,
      showTopic: chapter || practice,
      showUnit: !chapter && practice,
    );
  }

  static final chapterDefaults = defaultsFor(chapter: true);
  static final fullDefaults = defaultsFor(chapter: false);

  /// Switches mode and resets what each question shows to that mode's
  /// defaults. Timer and old-curriculum choices stay.
  ExamSettings withMode(ExamMode next, {required bool chapter}) {
    final d = defaultsFor(chapter: chapter, mode: next);
    return copyWith(
      mode: next,
      showTopic: d.showTopic,
      showUnit: d.showUnit,
      timerOff: next == ExamMode.practice ? timerOff : false,
    );
  }

  ExamSettings copyWith({
    ExamMode? mode,
    double? timerScale,
    bool? timerOff,
    bool? showTopic,
    bool? showUnit,
    bool? includeOld,
  }) =>
      ExamSettings(
        mode: mode ?? this.mode,
        timerScale: timerScale ?? this.timerScale,
        timerOff: timerOff ?? this.timerOff,
        showTopic: showTopic ?? this.showTopic,
        showUnit: showUnit ?? this.showUnit,
        includeOld: includeOld ?? this.includeOld,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.wire,
        'timer_scale': timerScale,
        'timer_off': timerOff,
        'show_topic': showTopic,
        'show_unit': showUnit,
        'include_old': includeOld,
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

    final mode = json.containsKey('mode')
        ? ExamMode.parse(json['mode'])
        : fallback.mode;
    return ExamSettings(
      mode: mode,
      timerScale:
          scale is num && scale > 0 ? scale.toDouble() : fallback.timerScale,
      timerOff: mode == ExamMode.practice && flag('timer_off', false),
      showTopic: flag('show_topic', fallback.showTopic),
      showUnit: flag('show_unit', fallback.showUnit),
      includeOld: flag('include_old', fallback.includeOld),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExamSettings &&
      other.mode == mode &&
      other.timerScale == timerScale &&
      other.timerOff == timerOff &&
      other.showTopic == showTopic &&
      other.showUnit == showUnit &&
      other.includeOld == includeOld;

  @override
  int get hashCode =>
      Object.hash(mode, timerScale, timerOff, showTopic, showUnit, includeOld);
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
