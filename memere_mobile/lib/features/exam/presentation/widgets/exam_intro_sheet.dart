import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../providers/exam_settings.dart';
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

/// The timer in minutes for [exam] under [settings]; 0 when untimed.
int examTimerMinutes(MockExamEntity exam, ExamSettings settings) {
  if (exam.durationMinutes <= 0) return 0;
  return (exam.durationMinutes * settings.timerScale)
      .round()
      .clamp(1, maxExamTimerMinutes)
      .toInt();
}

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
  late ExamSettings _settings = widget.initialSettings;
  late bool _customizing = widget.startCustomizing;

  MockExamEntity get exam => widget.exam;

  void _setMinutes(int m) {
    final minutes = m.clamp(1, maxExamTimerMinutes).toInt();
    setState(
      () => _settings =
          _settings.copyWith(timerScale: minutes / exam.durationMinutes),
    );
  }

  void _start() => Navigator.of(context).pop(ExamStartChoice(_settings));

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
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
                  onMinutes: _setMinutes,
                  onChanged: (change) =>
                      setState(() => _settings = change(_settings)),
                  onReset: () => setState(
                    () => _settings = ExamSettings.defaultsFor(
                      chapter: exam.isChapterExam,
                    ),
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
    return [
      minutes > 0 ? 'Timer ${examTimeLabel(minutes)}' : 'No timer',
      settings.showTopic ? 'Topics shown' : 'Topics hidden',
      if (!exam.isChapterExam && settings.showUnit) 'Units shown',
      if (settings.shuffle) 'Shuffled',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloaded = ref.watch(downloadedExamIdsProvider).contains(exam.id);
    final attempts =
        ref.watch(examAttemptsByExamProvider(exam.id)).valueOrNull ?? const [];
    final best = attempts
        .map((a) => a.percentage)
        .whereType<double>()
        .fold<double?>(null, (b, p) => b == null || p > b ? p : b);
    final description = exam.instructions?.trim() ?? '';
    final minutes = examTimerMinutes(exam, settings);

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
            if (exam.questionCount > 0) ...[
              Expanded(
                child: _Fact(
                  icon: Icons.quiz_outlined,
                  value: '${exam.questionCount}',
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
                const Icon(
                  Icons.tune_rounded,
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
                  label: const Text(
                    'Start',
                    style: TextStyle(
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
    required this.onMinutes,
    required this.onChanged,
    required this.onReset,
    required this.onDone,
  });

  final MockExamEntity exam;
  final ExamSettings settings;
  final ValueChanged<int> onMinutes;

  /// Applies a change to the current settings (not a copy from this build,
  /// so quick taps never undo each other).
  final ValueChanged<ExamSettings Function(ExamSettings)> onChanged;
  final VoidCallback onReset;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final timed = exam.durationMinutes > 0;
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
        const SizedBox(height: 10),
        if (timed)
          TimerPicker(
            minutes: examTimerMinutes(exam, settings),
            recommended: exam.durationMinutes,
            onChanged: onMinutes,
          )
        else
          const Text(
            'This exam has no timer.',
            style: TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        const SizedBox(height: 16),
        const _SectionLabel('While answering'),
        _Toggle(
          icon: Icons.sell_outlined,
          title: 'Show topic',
          subtitle: 'A tag like "Genetics" on each question',
          value: settings.showTopic,
          onChanged: (v) => onChanged((s) => s.copyWith(showTopic: v)),
        ),
        if (!exam.isChapterExam)
          _Toggle(
            icon: Icons.menu_book_rounded,
            title: 'Show unit',
            subtitle: 'The unit each question comes from',
            value: settings.showUnit,
            onChanged: (v) => onChanged((s) => s.copyWith(showUnit: v)),
          ),
        _Toggle(
          icon: Icons.shuffle_rounded,
          title: 'Shuffle questions',
          subtitle: 'Ask the questions in a mixed order',
          value: settings.shuffle,
          onChanged: (v) => onChanged((s) => s.copyWith(shuffle: v)),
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

/// Lets the student set the timer: step it by a minute or by five, or pick a
/// quick pace relative to the recommended time.
class TimerPicker extends StatelessWidget {
  const TimerPicker({
    super.key,
    required this.minutes,
    required this.recommended,
    required this.onChanged,
  });

  final int minutes;
  final int recommended;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final presets = <(String, int)>[
      ('Faster', (recommended * 0.75).round()),
      ('Recommended', recommended),
      ('Relaxed', (recommended * 1.5).round()),
      ('Double', recommended * 2),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.bgTertiary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined,
                  size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              const Text(
                'Your timer',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recommended ${examTimeLabel(recommended)}',
                  textAlign: TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                tooltip: 'Less time',
                onTap: minutes > 1 ? () => onChanged(minutes - 1) : null,
                onLongPress: () => onChanged(minutes - 5),
              ),
              Expanded(
                child: Text(
                  examTimeLabel(minutes),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                tooltip: 'More time',
                onTap: minutes < maxExamTimerMinutes
                    ? () => onChanged(minutes + 1)
                    : null,
                onLongPress: () => onChanged(minutes + 5),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (label, value) in presets)
                if (value >= 1 && value <= maxExamTimerMinutes)
                  ChoiceChip(
                    label: Text(label),
                    selected: minutes == value,
                    onSelected: (_) => onChanged(value),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: minutes == value
                          ? Colors.white
                          : AppColors.textSecondary,
                    ),
                    selectedColor: AppColors.brandEmerald,
                    backgroundColor: AppColors.bgSecondary,
                    side: const BorderSide(color: AppColors.borderStrong),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                  ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Hold - or + to change by 5 minutes.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.onLongPress,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.bgSecondary,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.borderStrong),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              icon,
              size: 20,
              color:
                  onTap == null ? AppColors.textMuted : AppColors.textPrimary,
            ),
          ),
        ),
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
