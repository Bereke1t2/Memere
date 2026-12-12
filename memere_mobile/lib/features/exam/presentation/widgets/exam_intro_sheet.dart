import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/entities/exam_check_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../providers/exam_settings.dart';
import '../utils/chapter_order.dart';
import 'exam_download_button.dart';

/// Longest timer a student may pick (the server has the same limit).
const maxExamTimerMinutes = 600;

/// "2h 30m", "2h" or "45 min".
String examTimeLabel(int minutes) {
  final h = minutes ~/ 60;
  final r = minutes % 60;
  if (h > 0 && r > 0) return '${h}h ${r}m';
  if (h > 0) return '${h}h';
  return '$minutes min';
}

/// The recommended time for this sitting: the exam's own time, shrunk in
/// step with the question count when some questions are left out and the
/// student wants the time fitted. 0 when the exam has no timer.
int examRecommendedMinutes(MockExamEntity exam, ExamSettings settings) {
  if (exam.durationMinutes <= 0) return 0;
  final count = examQuestionCount(exam, settings);
  if (settings.fitTime &&
      exam.questionCount > 0 &&
      count > 0 &&
      count < exam.questionCount) {
    return (exam.durationMinutes * count / exam.questionCount)
        .round()
        .clamp(1, maxExamTimerMinutes)
        .toInt();
  }
  return exam.durationMinutes;
}

/// The timer in minutes for [exam] under [settings]; 0 when there is none.
int examTimerMinutes(MockExamEntity exam, ExamSettings settings) {
  if (exam.durationMinutes <= 0 || !settings.timed) return 0;
  return (examRecommendedMinutes(exam, settings) * settings.scale)
      .round()
      .clamp(1, maxExamTimerMinutes)
      .toInt();
}

/// Whether leaving out old questions makes this sitting shorter.
bool examIsTrimmed(MockExamEntity exam, ExamSettings settings) =>
    examQuestionCount(exam, settings) < exam.questionCount;

/// How many questions the student will get under [settings].
int examQuestionCount(MockExamEntity exam, ExamSettings settings) =>
    settings.includeOld || !examHasOldChoice(exam)
        ? exam.questionCount
        : exam.questionCount - exam.oldQuestionCount;

/// Whether [exam] offers the old-curriculum switch: a full exam with some
/// questions only in the old curriculum and some in the new one.
bool examHasOldChoice(MockExamEntity exam) =>
    !exam.isChapterExam &&
    exam.oldQuestionCount > 0 &&
    exam.oldQuestionCount < exam.questionCount;

/// What the student chose on the intro sheet.
class ExamStartChoice {
  const ExamStartChoice(this.settings);

  final ExamSettings settings;
}

/// The sheet a student sees when they tap an exam: what the exam is, in a
/// few lines, with Start and Customize. The options stay out of the way
/// until asked for. Pops an [ExamStartChoice] when the student starts.
class ExamIntroSheet extends ConsumerStatefulWidget {
  const ExamIntroSheet({
    super.key,
    required this.exam,
    required this.initialSettings,
    this.startCustomizing = false,
  });

  final MockExamEntity exam;
  final ExamSettings initialSettings;

  /// Opens straight on the Customize view (used by previews).
  final bool startCustomizing;

  @override
  ConsumerState<ExamIntroSheet> createState() => _ExamIntroSheetState();
}

class _ExamIntroSheetState extends ConsumerState<ExamIntroSheet> {
  late ExamSettings _settings = _valid(widget.initialSettings);
  late bool _customizing = widget.startCustomizing;

  MockExamEntity get exam => widget.exam;

  /// Saved settings may not fit this exam (an exam with no old questions
  /// cannot leave them out).
  ExamSettings _valid(ExamSettings s) {
    final fitted = s.forKind(chapter: widget.exam.isChapterExam);
    return examHasOldChoice(widget.exam)
        ? fitted
        : fitted.copyWith(includeOld: true);
  }

  void _change(ExamSettings Function(ExamSettings) change) =>
      setState(() => _settings = _valid(change(_settings)));

  void _start() => Navigator.of(context).pop(ExamStartChoice(_settings));

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          22,
          12,
          22,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              if (_customizing)
                _CustomizeView(
                  exam: exam,
                  settings: _settings,
                  onChanged: _change,
                  // Reset keeps the hub-wide old-curriculum choice.
                  onReset: () => _change(
                    (s) => ExamSettings.defaultsFor(
                      chapter: exam.isChapterExam,
                    ).copyWith(includeOld: widget.initialSettings.includeOld),
                  ),
                  onDone: () => setState(() => _customizing = false),
                )
              else
                _IntroView(
                  exam: exam,
                  settings: _settings,
                  onCustomize: () => setState(() => _customizing = true),
                  onStart: _start,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IntroView extends ConsumerWidget {
  const _IntroView({
    required this.exam,
    required this.settings,
    required this.onCustomize,
    required this.onStart,
  });

  final MockExamEntity exam;
  final ExamSettings settings;
  final VoidCallback onCustomize;
  final VoidCallback onStart;

  String get _kind {
    final subject = exam.subject.trim().toUpperCase();
    if (exam.isChapterExam) return '$subject · CHAPTER EXAM';
    if (exam.year != null) return '$subject · ${exam.year} E.C.';
    return '$subject · GRADE ${exam.grade}';
  }

  /// One line that says how the exam will run, so a student can start
  /// without opening Customize.
  String get _summary {
    final minutes = examTimerMinutes(exam, settings);
    final preset = settings.timerPreset;
    return [
      settings.isPractice ? 'Practice' : 'Exam mode',
      minutes > 0
          ? 'Timer ${examTimeLabel(minutes)}'
              '${preset == TimerPreset.recommended ? '' : ' (${preset.label.toLowerCase()})'}'
          : 'No timer',
      if (exam.isChapterExam)
        settings.showYear ? 'Years shown' : 'Years hidden'
      else ...[
        settings.showTopic ? 'Topics shown' : 'Topics hidden',
        if (settings.showUnit) 'Units shown',
      ],
      if (examHasOldChoice(exam) && !settings.includeOld) 'New curriculum only',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded = ref.watch(downloadedExamIdsProvider).contains(exam.id);
    final attempts =
        ref.watch(examAttemptsByExamProvider(exam.id)).valueOrNull ?? const [];
    // Practice scores are not the student's best on the real thing.
    final best = attempts
        .where((a) => !a.isPractice)
        .map((a) => a.percentage)
        .whereType<double>()
        .fold<double?>(null, (b, p) => b == null || p > b ? p : b);
    final description = exam.instructions?.trim() ?? '';
    final minutes = examTimerMinutes(exam, settings);
    final count = examQuestionCount(exam, settings);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _kind,
          style: const TextStyle(
            fontSize: 11.5,
            letterSpacing: 0.6,
            fontWeight: FontWeight.w800,
            color: AppColors.brandEmerald,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          exam.displayTitle,
          style: const TextStyle(
            fontSize: 20,
            height: 1.25,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
        ),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            description,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppColors.textSecondary,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            if (count > 0) ...[
              Expanded(
                child: _Fact(
                  icon: Icons.quiz_outlined,
                  value: '$count',
                  label: 'Questions',
                ),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: _Fact(
                icon: Icons.timer_outlined,
                value: minutes > 0 ? examTimeLabel(minutes) : 'None',
                label: 'Time',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _Fact(
                icon: Icons.flag_outlined,
                value: '${exam.passMarks}/${exam.totalMarks}',
                label: 'To pass',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OfflineStatusChip(downloaded: downloaded),
            if (best != null) _BestChip(percent: best),
          ],
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: onCustomize,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(
                  settings.isPractice
                      ? Icons.school_outlined
                      : Icons.tune_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _summary,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: onCustomize,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.borderStrong),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text(
                    'Customize',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: onStart,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.brandEmerald,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    settings.isPractice ? 'Practice' : 'Start',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _CustomizeView extends StatelessWidget {
  const _CustomizeView({
    required this.exam,
    required this.settings,
    required this.onChanged,
    required this.onReset,
    required this.onDone,
  });

  final MockExamEntity exam;
  final ExamSettings settings;

  /// Applies a change to the current settings (not a copy from this build,
  /// so quick taps never undo each other).
  final ValueChanged<ExamSettings Function(ExamSettings)> onChanged;
  final VoidCallback onReset;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final hasTimer = exam.durationMinutes > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: onDone,
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back_rounded),
              color: AppColors.textPrimary,
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 4),
            const Expanded(
              child: Text(
                'Customize',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            TextButton(
              onPressed: onReset,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              child: const Text('Reset'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const _SectionLabel('Mode'),
        const SizedBox(height: 4),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _ModeCard(
                  icon: Icons.assignment_outlined,
                  title: 'Exam',
                  body: 'Answers and score at the end. Counts for points.',
                  selected: !settings.isPractice,
                  onTap: () => onChanged(
                    (s) =>
                        s.withMode(ExamMode.exam, chapter: exam.isChapterExam),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModeCard(
                  icon: Icons.school_outlined,
                  title: 'Practice',
                  body: 'See the answer and explanation right away.',
                  selected: settings.isPractice,
                  onTap: () => onChanged(
                    (s) => s.withMode(
                      ExamMode.practice,
                      chapter: exam.isChapterExam,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (settings.isPractice) ...[
          const SizedBox(height: 8),
          const Text(
            'Practice counts as done, but not for points or the leaderboard.',
            style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: 16),
        const _SectionLabel('Timer'),
        if (!hasTimer)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'This exam has no timer.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          )
        else ...[
          if (settings.isPractice)
            _Toggle(
              icon: Icons.timer_off_outlined,
              title: 'No timer',
              subtitle: 'Take as long as you need',
              value: settings.timerOff,
              onChanged: (v) => onChanged((s) => s.copyWith(timerOff: v)),
            ),
          if (settings.timed) ...[
            const SizedBox(height: 6),
            _TimerPresets(
              exam: exam,
              settings: settings,
              onPicked: (p) => onChanged((s) => s.copyWith(timerPreset: p)),
            ),
            if (settings.timerPreset == TimerPreset.custom) ...[
              const SizedBox(height: 10),
              TimerField(
                minutes: examTimerMinutes(exam, settings),
                recommended: examRecommendedMinutes(exam, settings),
                onChanged: (m) => onChanged(
                  (s) => s.copyWith(
                    timerPreset: TimerPreset.custom,
                    timerScale: m / examRecommendedMinutes(exam, s),
                  ),
                ),
                onUseRecommended: () => onChanged(
                  (s) => s.copyWith(timerPreset: TimerPreset.recommended),
                ),
              ),
            ],
          ],
        ],
        const SizedBox(height: 16),
        const _SectionLabel('While answering'),
        if (exam.isChapterExam)
          _Toggle(
            icon: Icons.event_outlined,
            title: 'Show year',
            subtitle: 'The exam year each question came from, like "2015 E.C."',
            value: settings.showYear,
            onChanged: (v) => onChanged((s) => s.copyWith(showYear: v)),
          )
        else ...[
          _Toggle(
            icon: Icons.sell_outlined,
            title: 'Show topic',
            subtitle: 'A tag like "Genetics" on each question',
            value: settings.showTopic,
            onChanged: (v) => onChanged((s) => s.copyWith(showTopic: v)),
          ),
          _Toggle(
            icon: Icons.menu_book_rounded,
            title: 'Show unit',
            subtitle: 'The unit each question comes from',
            value: settings.showUnit,
            onChanged: (v) => onChanged((s) => s.copyWith(showUnit: v)),
          ),
        ],
        const SizedBox(height: 12),
        const _SectionLabel('Curriculum'),
        if (examHasOldChoice(exam)) ...[
          _Toggle(
            icon: Icons.history_edu_outlined,
            title: 'Include old curriculum',
            subtitle: '${exam.oldQuestionCount} of ${exam.questionCount} '
                'questions are only in the old curriculum',
            value: settings.includeOld,
            onChanged: (v) => onChanged((s) => s.copyWith(includeOld: v)),
          ),
          if (!settings.includeOld && hasTimer)
            _Toggle(
              icon: Icons.av_timer_rounded,
              title: 'Fit time to question count',
              subtitle: settings.fitTime
                  ? 'Recommended ${examTimeLabel(examRecommendedMinutes(exam, settings))} '
                      'for ${examQuestionCount(exam, settings)} questions'
                  : 'Keep the full ${examTimeLabel(exam.durationMinutes)}',
              value: settings.fitTime,
              onChanged: (v) => onChanged((s) => s.copyWith(fitTime: v)),
            ),
          if (!settings.includeOld)
            const Text(
              "Without them, this sitting won't count for points or the leaderboard.",
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _curriculumNote(exam),
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
          ),
        const SizedBox(height: 12),
        const _SectionLabel('Offline'),
        const SizedBox(height: 4),
        ExamDownloadButton(examId: exam.id, title: exam.title),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: onDone,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.bgQuaternary,
              foregroundColor: AppColors.textPrimary,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: const Text(
              'Done',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ],
    );
  }
}

/// Why an exam has no old-curriculum switch.
String _curriculumNote(MockExamEntity exam) {
  if (exam.isChapterExam) {
    return oldChapterName(exam.chapter) != null
        ? 'Every question is only in the old curriculum.'
        : 'Chapter exams only have new curriculum questions.';
  }
  if (exam.questionCount > 0 && exam.oldQuestionCount >= exam.questionCount) {
    return 'Every question is only in the old curriculum.';
  }
  return 'Every question is in the new curriculum.';
}

/// Fast, Recommended, Relaxed and Custom, each with its minutes.
class _TimerPresets extends StatelessWidget {
  const _TimerPresets({
    required this.exam,
    required this.settings,
    required this.onPicked,
  });

  final MockExamEntity exam;
  final ExamSettings settings;
  final ValueChanged<TimerPreset> onPicked;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final p in TimerPreset.values) ...[
          if (p != TimerPreset.values.first) const SizedBox(width: 8),
          Expanded(
            child: _PresetChip(
              label: p.label,
              detail: p == TimerPreset.custom
                  ? 'Type it'
                  : examTimeLabel(
                      examTimerMinutes(exam, settings.copyWith(timerPreset: p)),
                    ),
              selected: settings.timerPreset == p,
              onTap: () => onPicked(p),
            ),
          ),
        ],
      ],
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? AppColors.brandEmerald.withAlpha(26)
            : AppColors.bgTertiary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? AppColors.brandEmerald : AppColors.borderStrong,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            child: Column(
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? AppColors.brandEmerald
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of the two mode choices.
class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppColors.brandEmerald : AppColors.borderStrong;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected
            ? AppColors.brandEmerald.withAlpha(26)
            : AppColors.bgTertiary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: color, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      icon,
                      size: 18,
                      color: selected
                          ? AppColors.brandEmerald
                          : AppColors.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if (selected)
                      const Icon(
                        Icons.check_circle_rounded,
                        size: 16,
                        color: AppColors.brandEmerald,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 11.5,
                    height: 1.35,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The timer, typed in minutes.
class TimerField extends StatefulWidget {
  const TimerField({
    super.key,
    required this.minutes,
    required this.recommended,
    required this.onChanged,
    this.onUseRecommended,
  });

  final int minutes;
  final int recommended;
  final ValueChanged<int> onChanged;

  /// Called by "Use recommended"; without it the field types the
  /// recommended minutes in itself.
  final VoidCallback? onUseRecommended;

  @override
  State<TimerField> createState() => _TimerFieldState();
}

class _TimerFieldState extends State<TimerField> {
  late final _controller = TextEditingController(text: '${widget.minutes}');
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    // Leaving the field with a bad value puts back the last good one.
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        _controller.text = '${widget.minutes}';
        setState(() => _error = null);
      }
    });
  }

  @override
  void didUpdateWidget(TimerField old) {
    super.didUpdateWidget(old);
    // Reset or a mode change moved the timer: show it, unless the student
    // is typing.
    if (!_focus.hasFocus && _controller.text != '${widget.minutes}') {
      _controller.text = '${widget.minutes}';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String raw) {
    final value = int.tryParse(raw);
    if (value == null || value < 1) {
      setState(() => _error = 'Enter at least 1 minute');
      return;
    }
    if (value > maxExamTimerMinutes) {
      setState(() => _error = 'At most $maxExamTimerMinutes minutes');
      return;
    }
    setState(() => _error = null);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final isRecommended = widget.minutes == widget.recommended;
    final longLabel = widget.recommended >= 60
        ? ' (${examTimeLabel(widget.recommended)})'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(3),
          ],
          onChanged: _typed,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.textPrimary,
          ),
          decoration: InputDecoration(
            labelText: 'Time in minutes',
            suffixText: 'min',
            errorText: _error,
            prefixIcon: const Icon(Icons.timer_outlined, size: 20),
            filled: true,
            fillColor: AppColors.bgTertiary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.brandEmerald),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recommended ${widget.recommended} min$longLabel',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
            if (!isRecommended)
              TextButton(
                onPressed: () {
                  _controller.text = '${widget.recommended}';
                  setState(() => _error = null);
                  final use = widget.onUseRecommended;
                  if (use != null) {
                    use();
                  } else {
                    widget.onChanged(widget.recommended);
                  }
                },
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.brandEmerald,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Use recommended'),
              ),
          ],
        ),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.value, required this.label});

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.bgTertiary,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.textMuted),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _BestChip extends StatelessWidget {
  const _BestChip({required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    const color = AppColors.brandAmber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.emoji_events_outlined, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            'Your best ${percent.round()}%',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          letterSpacing: 0.6,
          fontWeight: FontWeight.w800,
          color: AppColors.textMuted,
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      contentPadding: EdgeInsets.zero,
      dense: true,
      activeTrackColor: AppColors.brandEmerald,
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      secondary: Icon(icon, size: 20, color: AppColors.textSecondary),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
      ),
    );
  }
}

/// Says whether an exam is saved on the device or taken online.
class OfflineStatusChip extends StatelessWidget {
  const OfflineStatusChip({super.key, required this.downloaded});

  final bool downloaded;

  @override
  Widget build(BuildContext context) {
    final color = downloaded ? AppColors.brandEmerald : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            downloaded ? Icons.download_done_rounded : Icons.cloud_outlined,
            size: 15,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            downloaded ? 'Works offline' : 'Online',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
