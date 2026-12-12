import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/exam_check_entity.dart';

/// How fast the timer runs, as a share of the recommended time.
enum TimerPreset {
  fast('fast', 'Fast', 0.75),
  recommended('recommended', 'Recommended', 1),
  relaxed('relaxed', 'Relaxed', 1.5),
  custom('custom', 'Custom', 1);

  const TimerPreset(this.wire, this.label, this.scale);

  final String wire;
  final String label;

  /// The share of the recommended time. Custom uses the typed minutes
  /// instead (kept in [ExamSettings.timerScale]).
  final double scale;

  static TimerPreset parse(Object? raw) => TimerPreset.values.firstWhere(
        (p) => p.wire == raw,
        orElse: () => TimerPreset.recommended,
      );

  /// The preset a saved scale matches, for saves made before presets.
  static TimerPreset fromScale(double scale) => TimerPreset.values.firstWhere(
        (p) => p != TimerPreset.custom && p.scale == scale,
        orElse: () => TimerPreset.custom,
      );
}

/// How a student wants an exam to run. Chapter exams and full (year) exams
/// keep separate defaults, and every started attempt keeps its own copy so a
/// resumed exam looks the same as when it began.
class ExamSettings {
  const ExamSettings({
    this.mode = ExamMode.exam,
    this.timerPreset = TimerPreset.recommended,
    this.timerScale = 1,
    this.timerOff = false,
    required this.showTopic,
    required this.showUnit,
    this.showYear = true,
    this.includeOld = true,
    this.fitTime = true,
  });

  /// Fast, recommended, relaxed or custom.
  final TimerPreset timerPreset;

  /// Exam (graded at the end) or practice (each answer checked right away).
  final ExamMode mode;

  /// The custom timer as a share of the recommended time. Only used when
  /// [timerPreset] is custom; see [scale].
  final double timerScale;

  /// The timer as a share of the recommended time (1.0 = as recommended).
  double get scale =>
      timerPreset == TimerPreset.custom ? timerScale : timerPreset.scale;

  /// No timer at all. Only practice can turn the timer off.
  final bool timerOff;

  /// Show each question's topic tag.
  final bool showTopic;

  /// Show each question's unit, like "Grade 12 Unit 3: Ecology".
  final bool showUnit;

  /// On a chapter exam, show the exam year each question came from.
  final bool showYear;

  /// Include questions that are only in the old curriculum.
  final bool includeOld;

  /// When some questions are left out, shrink the recommended time in step
  /// with the question count.
  final bool fitTime;

  bool get isPractice => mode == ExamMode.practice;

  /// Whether the timer runs: always in exam mode, and in practice unless the
  /// student turned it off.
  bool get timed => !isPractice || !timerOff;

  /// What each question shows by default. A chapter exam is one unit, so
  /// topic and unit say nothing new: it shows the year each question came
  /// from instead. A full exam in exam mode feels like the real thing (no
  /// topic or unit); in practice both show.
  static ExamSettings defaultsFor({
    required bool chapter,
    ExamMode mode = ExamMode.exam,
  }) {
    final practice = mode == ExamMode.practice;
    return ExamSettings(
      mode: mode,
      showTopic: !chapter && practice,
      showUnit: !chapter && practice,
    );
  }

  /// Fits these settings to the kind of exam: a chapter exam never shows
  /// topic or unit (older saves may have them on).
  ExamSettings forKind({required bool chapter}) =>
      chapter ? copyWith(showTopic: false, showUnit: false) : this;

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
    ).forKind(chapter: chapter);
  }

  ExamSettings copyWith({
    ExamMode? mode,
    TimerPreset? timerPreset,
    double? timerScale,
    bool? timerOff,
    bool? showTopic,
    bool? showUnit,
    bool? showYear,
    bool? includeOld,
    bool? fitTime,
  }) =>
      ExamSettings(
        mode: mode ?? this.mode,
        timerPreset: timerPreset ?? this.timerPreset,
        timerScale: timerScale ?? this.timerScale,
        timerOff: timerOff ?? this.timerOff,
        showTopic: showTopic ?? this.showTopic,
        showUnit: showUnit ?? this.showUnit,
        showYear: showYear ?? this.showYear,
        includeOld: includeOld ?? this.includeOld,
        fitTime: fitTime ?? this.fitTime,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.wire,
        'timer_preset': timerPreset.wire,
        'timer_scale': timerScale,
        'timer_off': timerOff,
        'show_topic': showTopic,
        'show_unit': showUnit,
        'show_year': showYear,
        'include_old': includeOld,
        'fit_time': fitTime,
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

    final mode =
        json.containsKey('mode') ? ExamMode.parse(json['mode']) : fallback.mode;
    final timerScale =
        scale is num && scale > 0 ? scale.toDouble() : fallback.timerScale;
    return ExamSettings(
      mode: mode,
      // Saves from before presets only have a scale.
      timerPreset: json.containsKey('timer_preset')
          ? TimerPreset.parse(json['timer_preset'])
          : TimerPreset.fromScale(timerScale),
      timerScale: timerScale,
      timerOff: mode == ExamMode.practice && flag('timer_off', false),
      showTopic: flag('show_topic', fallback.showTopic),
      showUnit: flag('show_unit', fallback.showUnit),
      showYear: flag('show_year', fallback.showYear),
      includeOld: flag('include_old', fallback.includeOld),
      fitTime: flag('fit_time', fallback.fitTime),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ExamSettings &&
      other.mode == mode &&
      other.timerPreset == timerPreset &&
      other.timerScale == timerScale &&
      other.timerOff == timerOff &&
      other.showTopic == showTopic &&
      other.showUnit == showUnit &&
      other.showYear == showYear &&
      other.includeOld == includeOld &&
      other.fitTime == fitTime;

  @override
  int get hashCode => Object.hash(mode, timerPreset, timerScale, timerOff,
      showTopic, showUnit, showYear, includeOld, fitTime);
}

/// Saves exam settings on the device.
class ExamSettingsStore {
  ExamSettingsStore([Future<SharedPreferences>? prefs])
      : _prefs = prefs ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefs;

  static const _attemptsKey = 'exam_settings_attempts';
  static const _includeOldKey = 'exam_include_old';

  /// How many attempts keep their settings; older ones are dropped.
  static const keptAttempts = 30;

  static String _defaultsKey(bool chapter) =>
      chapter ? 'exam_settings_chapter' : 'exam_settings_full';

  /// The hub-wide choice to include old-curriculum questions. Every exam
  /// starts from it; the Customize screen can change it for one sitting.
  Future<bool> includeOld() async {
    final prefs = await _prefs;
    return prefs.getBool(_includeOldKey) ?? true;
  }

  Future<void> setIncludeOld(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_includeOldKey, value);
  }

  Future<ExamSettings> defaults({required bool chapter}) async {
    final prefs = await _prefs;
    final includeOld = prefs.getBool(_includeOldKey) ?? true;
    final fallback = ExamSettings.defaultsFor(chapter: chapter);
    final raw = prefs.getString(_defaultsKey(chapter));
    ExamSettings saved = fallback;
    if (raw != null) {
      try {
        saved = ExamSettings.fromJson(jsonDecode(raw), fallback);
      } catch (_) {}
    }
    return saved.forKind(chapter: chapter).copyWith(includeOld: includeOld);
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

/// The hub-wide "include old curriculum" choice, shared by the hub switch and
/// every exam's starting settings.
class IncludeOldNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() => ref.read(examSettingsStoreProvider).includeOld();

  Future<void> set(bool value) async {
    state = AsyncData(value);
    await ref.read(examSettingsStoreProvider).setIncludeOld(value);
  }
}

final includeOldProvider =
    AsyncNotifierProvider<IncludeOldNotifier, bool>(IncludeOldNotifier.new);
