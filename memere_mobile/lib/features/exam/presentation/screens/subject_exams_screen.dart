import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/failures.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../providers/exam_settings.dart';
import '../utils/chapter_order.dart';
import '../utils/exam_sort.dart';
import '../widgets/exam_empty_state.dart';
import '../widgets/exam_hub_widgets.dart';
import '../widgets/exam_launcher.dart';
import '../widgets/mock_exam_card.dart';

/// One subject's exams: its chapter exams in reading order, and its full mock
/// exams. Opens on Chapters when the subject has any.
class SubjectExamsScreen extends ConsumerWidget {
  const SubjectExamsScreen({super.key, required this.subject});

  final String subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final examsAsync = ref.watch(subjectExamsProvider(subject));

    Future<void> refresh() async {
      ref.invalidate(myAllExamAttemptsProvider);
      ref.invalidate(localExamResultsProvider);
      ref.invalidate(examSubjectsRawProvider);
      await ref
          .refresh(subjectExamsProvider(subject).future)
          .catchError((_) => const SubjectExams(chapters: [], fullMocks: []));
    }

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        backgroundColor: AppColors.bgPrimary,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.textPrimary,
        titleSpacing: 0,
        title: Row(
          children: [
            Icon(subjectIcon(subject),
                size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                subject,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
      body: examsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.brandEmerald,
          ),
        ),
        error: (error, _) => ExamEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Could not load $subject exams',
          body: error is Failure
              ? error.message
              : 'Check your connection and try again.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(subjectExamsProvider(subject)),
        ),
        data: (exams) => _SubjectTabs(exams: exams, onRefresh: refresh),
      ),
    );
  }
}

class _SubjectTabs extends ConsumerWidget {
  const _SubjectTabs({required this.exams, required this.onRefresh});

  final SubjectExams exams;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(examProgressByIdProvider);
    // Old-curriculum chapter exams show only while the hub's switch is on.
    final includeOld = ref.watch(includeOldProvider).valueOrNull ?? true;
    final chapters = includeOld
        ? exams.chapters
        : [
            for (final e in exams.chapters)
              if (oldChapterName(e.chapter) == null) e,
          ];
    final all = [...chapters, ...exams.fullMocks];
    final done = all.where((e) => progress[e.id]?.isCompleted ?? false).length;
    final scores = [
      for (final e in all)
        if (progress[e.id]?.bestPercentage != null)
          progress[e.id]!.bestPercentage!,
    ];
    final avg =
        scores.isEmpty ? null : scores.reduce((a, b) => a + b) / scores.length;

    return DefaultTabController(
      length: 2,
      initialIndex: chapters.isEmpty && exams.fullMocks.isNotEmpty ? 1 : 0,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSizes.screenPaddingH,
              0,
              AppSizes.screenPaddingH,
              AppSizes.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  all.isEmpty
                      ? 'Nothing to practise yet'
                      : [
                          '$done of ${all.length} exams taken',
                          if (avg != null) 'average best score ${avg.round()}%',
                        ].join(' · '),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                ProgressStrip(
                  value: all.isEmpty ? 0 : done / all.length,
                  label: all.isEmpty
                      ? '0%'
                      : '${(done * 100 / all.length).round()}%',
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(
              horizontal: AppSizes.screenPaddingH,
            ),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.bgSecondary,
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: TabBar(
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: AppColors.bgQuaternary,
                borderRadius: BorderRadius.circular(AppSizes.radiusSm),
              ),
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textMuted,
              labelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
              tabs: [
                Tab(height: 36, text: 'Chapters · ${chapters.length}'),
                Tab(height: 36, text: 'Full mocks · ${exams.fullMocks.length}'),
              ],
            ),
          ),
          const SizedBox(height: AppSizes.md),
          Expanded(
            child: TabBarView(
              children: [
                _ChapterList(
                  chapters: chapters,
                  progress: progress,
                  onRefresh: onRefresh,
                ),
                _FullMockGrid(exams: exams.fullMocks, onRefresh: onRefresh),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The sort picked on each tab, kept while the app runs. true = chapters.
final examSortProvider = StateProvider.family<ExamSort, bool>(
  (ref, chapters) => chapters ? ExamSort.curriculum : ExamSort.newest,
);

class _ChapterList extends ConsumerStatefulWidget {
  const _ChapterList({
    required this.chapters,
    required this.progress,
    required this.onRefresh,
  });

  final List<MockExamEntity> chapters;
  final Map<String, ExamProgress> progress;
  final Future<void> Function() onRefresh;

  @override
  ConsumerState<_ChapterList> createState() => _ChapterListState();
}

class _ChapterListState extends ConsumerState<_ChapterList> {
  /// Grades whose units are showing. All start closed, so a subject opens as
  /// a short list of grades.
  final Set<int> _open = {};

  void _toggle(int grade) => setState(
        () => _open.contains(grade) ? _open.remove(grade) : _open.add(grade),
      );

  @override
  Widget build(BuildContext context) {
    final chapters = widget.chapters;
    final progress = widget.progress;
    final onRefresh = widget.onRefresh;
    final sort = ref.watch(examSortProvider(true));
    final downloaded = ref.watch(downloadedExamIdsProvider);
    final sorted = sortExams(chapters, sort, progress);

    // Rows: a header each time the grade changes (chapter order only), then
    // that grade's chapters.
    // Old-curriculum chapters come last, in a section of their own.
    final rows = <Object>[];
    if (sort.groupsByGrade) {
      final current = [
        for (final e in sorted)
          if (oldChapterName(e.chapter) == null) e,
      ];
      final old = [
        for (final e in sorted)
          if (oldChapterName(e.chapter) != null) e,
      ];
      final grades = <int>{for (final e in current) chapterGrade(e)};
      // With one section there is nothing to fold.
      final single = grades.length + (old.isEmpty ? 0 : 1) == 1;
      int? grade;
      for (final exam in current) {
        final g = chapterGrade(exam);
        final open = single || _open.contains(g);
        if (g != grade) {
          grade = g;
          final inGrade = sorted.where((e) => chapterGrade(e) == g).toList();
          rows.add(
            _GradeGroup(
              grade: g,
              total: inGrade.length,
              done: inGrade
                  .where((e) => progress[e.id]?.isCompleted ?? false)
                  .length,
              open: open,
              foldable: !single,
            ),
          );
        }
        if (open) rows.add(exam);
      }
      if (old.isNotEmpty) {
        final open = single || _open.contains(_oldSection);
        rows.add(
          _GradeGroup(
            grade: _oldSection,
            name: 'Old curriculum',
            total: old.length,
            done: old.where((e) => progress[e.id]?.isCompleted ?? false).length,
            open: open,
            foldable: !single,
          ),
        );
        if (open) rows.addAll(old);
      }
    } else {
      rows.addAll(sorted);
    }

    return RefreshIndicator(
      color: AppColors.brandEmerald,
      backgroundColor: AppColors.bgSecondary,
      onRefresh: onRefresh,
      child: chapters.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: AppSizes.xxl),
                ExamEmptyState(
                  icon: Icons.bookmark_outline_rounded,
                  title: 'No chapter exams yet',
                  body:
                      'Chapter exams appear once exams for this subject have questions tagged by chapter.',
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSizes.screenPaddingH,
                0,
                AppSizes.screenPaddingH,
                AppSizes.xl,
              ),
              itemCount: rows.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return _SortBar(
                    count: chapters.length,
                    noun: 'chapter',
                    sort: sort,
                    options: ExamSort.chapterOptions,
                    onChanged: (v) =>
                        ref.read(examSortProvider(true).notifier).state = v,
                  );
                }
                final row = rows[i - 1];
                if (row is _GradeGroup) {
                  return _GradeHeader(
                    group: row,
                    first: i == 1,
                    onTap: row.foldable ? () => _toggle(row.grade) : null,
                  );
                }
                final exam = row as MockExamEntity;
                final oldName = oldChapterName(exam.chapter);
                final label = parseChapter(oldName ?? exam.chapter ?? '');
                final p = progress[exam.id];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ExamListTile(
                    exam: exam,
                    // The pack has no old unit names, so an old chapter is
                    // named by its old grade and unit.
                    title: oldName ?? label.title,
                    badgeText: label.unit != null ? 'U${label.unit}' : null,
                    number: label.unit == null ? i : null,
                    caption: oldName != null
                        ? 'Old curriculum'
                        : sort.groupsByGrade
                            ? (label.unit != null ? 'Unit ${label.unit}' : null)
                            : [
                                'Grade ${chapterGrade(exam)}',
                                if (label.unit != null) 'Unit ${label.unit}',
                              ].join(' · '),
                    downloaded: downloaded.contains(exam.id),
                    progress: p,
                    // An open attempt resumes straight away; otherwise
                    // confirm first, because starting runs the timer.
                    onTap: () => p?.inProgressAttemptId != null
                        ? startExamNow(context, ref, exam)
                        : confirmAndStartExam(context, ref, exam),
                  ),
                );
              },
            ),
    );
  }
}

/// The fold key of the old-curriculum section, which has no grade.
const _oldSection = -1;

class _GradeGroup {
  const _GradeGroup({
    required this.grade,
    this.name,
    required this.total,
    required this.done,
    this.open = true,
    this.foldable = false,
  });

  final int grade;

  /// The section's name when it is not a grade.
  final String? name;
  final int total;
  final int done;

  /// Whether the grade's units are showing.
  final bool open;

  /// Whether tapping the header opens and closes it.
  final bool foldable;
}

/// Starts a grade's section in the chapter list: its name and how much of it
/// is done.
class _GradeHeader extends StatelessWidget {
  const _GradeHeader({required this.group, required this.first, this.onTap});

  final _GradeGroup group;
  final bool first;

  /// Opens or closes the grade; null when it can't fold.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final value = group.total == 0 ? 0.0 : group.done / group.total;
    final units = '${group.total} unit${group.total == 1 ? '' : 's'}';
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.brandEmerald.withAlpha(28),
                  borderRadius: BorderRadius.circular(AppSizes.radiusFull),
                  border: Border.all(
                    color: AppColors.brandEmerald.withAlpha(90),
                  ),
                ),
                child: Text(
                  group.name ?? 'Grade ${group.grade}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.brandEmerald,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  units,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                '${group.done}/${group.total} done',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: group.open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 3,
              color: AppColors.brandEmerald,
              backgroundColor: AppColors.bgTertiary,
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(top: first ? 4 : 10, bottom: 8),
      child: onTap == null
          ? header
          : Semantics(
              button: true,
              expanded: group.open,
              label: '${group.name ?? 'Grade ${group.grade}'}, $units',
              child: Material(
                color: AppColors.bgSecondary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.borderStrong),
                ),
                child: InkWell(
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(14),
                  child: header,
                ),
              ),
            ),
    );
  }
}

/// "12 chapters" and a menu to change the order.
class _SortBar extends StatelessWidget {
  const _SortBar({
    required this.count,
    required this.noun,
    required this.sort,
    required this.options,
    required this.onChanged,
  });

  final int count;
  final String noun;
  final ExamSort sort;
  final List<ExamSort> options;
  final ValueChanged<ExamSort> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Text(
            '$count ${count == 1 ? noun : '${noun}s'}',
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          const Spacer(),
          PopupMenuButton<ExamSort>(
            tooltip: 'Sort',
            initialValue: sort,
            onSelected: onChanged,
            color: AppColors.bgSecondary,
            itemBuilder: (_) => [
              for (final o in options)
                PopupMenuItem(
                  value: o,
                  child: Row(
                    children: [
                      Icon(
                        o == sort ? Icons.check_rounded : null,
                        size: 18,
                        color: AppColors.brandEmerald,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        o.label,
                        style: const TextStyle(color: AppColors.textPrimary),
                      ),
                    ],
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.bgSecondary,
                borderRadius: BorderRadius.circular(AppSizes.radiusFull),
                border: Border.all(color: AppColors.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sort_rounded,
                      size: 16, color: AppColors.textSecondary),
                  const SizedBox(width: 6),
                  Text(
                    sort.label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down_rounded,
                      size: 18, color: AppColors.textSecondary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FullMockGrid extends ConsumerWidget {
  const _FullMockGrid({required this.exams, required this.onRefresh});

  final List<MockExamEntity> exams;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(examSortProvider(false));
    final progress = ref.watch(examProgressByIdProvider);
    final sorted = sortExams(exams, sort, progress);

    return RefreshIndicator(
      color: AppColors.brandEmerald,
      backgroundColor: AppColors.bgSecondary,
      onRefresh: onRefresh,
      child: exams.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: AppSizes.xxl),
                ExamEmptyState(
                  icon: Icons.quiz_outlined,
                  title: 'No full mock exams yet',
                  body:
                      'Full-length mock exams for this subject will show up here.',
                ),
              ],
            )
          : CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSizes.screenPaddingH,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: _SortBar(
                      count: exams.length,
                      noun: 'mock exam',
                      sort: sort,
                      options: ExamSort.fullMockOptions,
                      onChanged: (v) =>
                          ref.read(examSortProvider(false).notifier).state = v,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSizes.screenPaddingH,
                    4,
                    AppSizes.screenPaddingH,
                    AppSizes.xl,
                  ),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.72,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (_, i) => MockExamCard(
                        key: ValueKey(sorted[i].id),
                        exam: sorted[i],
                        cardIndex: i,
                      ),
                      childCount: sorted.length,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
