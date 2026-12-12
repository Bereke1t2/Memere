import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/router/app_router.dart';
import '../../../auth/presentation/providers/auth_state_provider.dart';
import '../../../progress/presentation/providers/progress_providers.dart';
import '../../domain/entities/exam_subject_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_settings.dart';
import '../providers/exam_hub_providers.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../widgets/exam_empty_state.dart';
import '../widgets/exam_hub_widgets.dart';
import '../widgets/exam_launcher.dart';

/// How the hub home lists exams: by subject, or past entrance exams by year.
enum ExamHubView { subjects, years }

/// The hub view picked last, kept while the app runs.
final examHubViewProvider =
    StateProvider<ExamHubView>((ref) => ExamHubView.subjects);

/// The exam hub: pick a subject, then practise it chapter by chapter or with
/// full mock exams, or pick a year to see that year's entrance exams. Search
/// finds any exam by name, subject or chapter, and an unfinished attempt is
/// one tap away at the top.
class MockExamCatalogScreen extends ConsumerStatefulWidget {
  const MockExamCatalogScreen({super.key});

  @override
  ConsumerState<MockExamCatalogScreen> createState() =>
      _MockExamCatalogScreenState();
}

class _MockExamCatalogScreenState extends ConsumerState<MockExamCatalogScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref
      ..invalidate(myAllExamAttemptsProvider)
      ..invalidate(studentPointsProvider)
      ..invalidate(allHubExamsProvider)
      ..invalidate(localExamResultsProvider)
      ..invalidate(examSubjectsRawProvider)
      ..invalidate(examYearsProvider);
    await ref
        .refresh(examSubjectsProvider.future)
        .catchError((_) => const <ExamSubjectEntity>[]);
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.trim().isNotEmpty;
    final view = ref.watch(examHubViewProvider);

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.brandEmerald,
          backgroundColor: AppColors.bgSecondary,
          onRefresh: _refresh,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              const SliverToBoxAdapter(child: _HubTopBar()),
              SliverToBoxAdapter(
                child: _SearchField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v),
                  onClear: () {
                    _searchController.clear();
                    setState(() => _query = '');
                  },
                ),
              ),
              if (searching)
                _SearchResults(query: _query)
              else ...[
                const _ContinueSliver(),
                SliverToBoxAdapter(
                  child: _HubViewSwitch(
                    view: view,
                    onChanged: (v) =>
                        ref.read(examHubViewProvider.notifier).state = v,
                  ),
                ),
                const SliverToBoxAdapter(child: _OldCurriculumRow()),
                if (view == ExamHubView.subjects)
                  const _SubjectGridSliver()
                else
                  const _YearListSliver(),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: AppSizes.xl)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HubTopBar extends ConsumerWidget {
  const _HubTopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAuthenticated =
        ref.watch(authStateProvider).valueOrNull?.isAuthenticated ?? false;
    final pointsText = !isAuthenticated
        ? '0 pts'
        : ref.watch(studentPointsProvider).when(
              data: (pts) => '${_formatPoints(pts.totalPoints)} pts',
              loading: () => '... pts',
              error: (_, __) => '0 pts',
            );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        AppSizes.sm,
        AppSizes.screenPaddingH,
        AppSizes.md,
      ),
      child: Row(
        children: [
          const Icon(Icons.school_rounded,
              color: AppColors.brandEmerald, size: 22),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Mirkuz Exam Hub',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
                letterSpacing: -0.4,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.bgSecondary,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: Row(
              children: [
                const Icon(Icons.stars_rounded,
                    color: AppColors.brandAmber, size: 16),
                const SizedBox(width: 5),
                Text(
                  pointsText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The hub-wide "include old curriculum" switch. Every exam starts from
/// it; an exam's Customize screen can still change it for one sitting.
class _OldCurriculumRow extends ConsumerWidget {
  const _OldCurriculumRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final include = ref.watch(includeOldProvider).valueOrNull ?? true;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        0,
        AppSizes.screenPaddingH,
        AppSizes.xs,
      ),
      child: Row(
        children: [
          const Icon(Icons.history_edu_outlined,
              size: 18, color: AppColors.textSecondary),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Include old curriculum',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                Text(
                  include
                      ? 'Exams keep questions only in the old curriculum'
                      : 'Exams leave out questions only in the old curriculum',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: include,
            activeTrackColor: AppColors.brandEmerald,
            thumbColor: const WidgetStatePropertyAll(Colors.white),
            onChanged: (v) => ref.read(includeOldProvider.notifier).set(v),
          ),
        ],
      ),
    );
  }
}

String _formatPoints(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value.toStringAsFixed(1);
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        0,
        AppSizes.screenPaddingH,
        AppSizes.md,
      ),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (_, value, __) => TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search exams, subjects or chapters',
            hintStyle:
                const TextStyle(color: AppColors.textMuted, fontSize: 14),
            prefixIcon:
                const Icon(Icons.search_rounded, color: AppColors.textMuted),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded,
                        color: AppColors.textMuted),
                    onPressed: onClear,
                  ),
            filled: true,
            fillColor: AppColors.bgSecondary,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              borderSide: const BorderSide(color: AppColors.borderStrong),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              borderSide: const BorderSide(color: AppColors.borderFocused),
            ),
          ),
        ),
      ),
    );
  }
}

class _ContinueSliver extends ConsumerWidget {
  const _ContinueSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(continueExamProvider).valueOrNull;
    if (pending == null) return const SliverToBoxAdapter();
    final exam = pending.$1;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        0,
        AppSizes.screenPaddingH,
        AppSizes.lg,
      ),
      sliver: SliverToBoxAdapter(
        // Starting an exam with an open attempt resumes that attempt.
        child: ContinueExamCard(
          exam: exam,
          onTap: () => startExamNow(context, ref, exam),
        ),
      ),
    );
  }
}

class _SubjectGridSliver extends ConsumerWidget {
  const _SubjectGridSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subjectsAsync = ref.watch(examSubjectsProvider);

    return subjectsAsync.when(
      loading: () => const _SubjectGridSkeleton(),
      error: (error, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: ExamEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Could not load exams',
          body: error is Failure
              ? error.message
              : 'Check your connection and try again.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(examSubjectsRawProvider),
        ),
      ),
      data: (subjects) {
        if (subjects.isEmpty) {
          return const SliverFillRemaining(
            hasScrollBody: false,
            child: ExamEmptyState(
              icon: Icons.inbox_outlined,
              title: 'No exams yet',
              body: 'New mock exams and chapter exams will show up here.',
            ),
          );
        }
        return SliverMainAxisGroup(
          slivers: [
            const SliverToBoxAdapter(child: _SectionLabel('Subjects')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.screenPaddingH,
              ),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 150,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, i) => SubjectTile(
                    subject: subjects[i],
                    onTap: () => context.push(
                      AppRoutes.subjectExamsPath(subjects[i].subject),
                    ),
                  ),
                  childCount: subjects.length,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Switches the hub home between "Subjects" and "Years".
class _HubViewSwitch extends StatelessWidget {
  const _HubViewSwitch({required this.view, required this.onChanged});

  final ExamHubView view;
  final ValueChanged<ExamHubView> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget option(ExamHubView value, IconData icon, String label) {
      final selected = view == value;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? AppColors.bgQuaternary : Colors.transparent,
            borderRadius: BorderRadius.circular(AppSizes.radiusSm),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppSizes.radiusSm),
              onTap: () => onChanged(value),
              child: SizedBox(
                height: 36,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      size: 16,
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: selected
                            ? AppColors.textPrimary
                            : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        0,
        AppSizes.screenPaddingH,
        AppSizes.md,
      ),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.bgSecondary,
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          border: Border.all(color: AppColors.borderStrong),
        ),
        child: Row(
          children: [
            option(ExamHubView.subjects, Icons.grid_view_rounded, 'Subjects'),
            const SizedBox(width: 4),
            option(ExamHubView.years, Icons.calendar_month_rounded, 'Years'),
          ],
        ),
      ),
    );
  }
}

/// Past entrance exams grouped by year, newest first.
class _YearListSliver extends ConsumerWidget {
  const _YearListSliver();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final yearsAsync = ref.watch(examYearsProvider);
    final progress = ref.watch(examProgressByIdProvider);

    return yearsAsync.when(
      loading: () => SliverPadding(
        padding:
            const EdgeInsets.symmetric(horizontal: AppSizes.screenPaddingH),
        sliver: SliverList.separated(
          itemCount: 5,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, __) => Container(
            height: 76,
            decoration: BoxDecoration(
              color: AppColors.bgSecondary,
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.border),
            ),
          ),
        ),
      ),
      error: (error, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: ExamEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Could not load exams',
          body: error is Failure
              ? error.message
              : 'Check your connection and try again.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(examYearsProvider),
        ),
      ),
      data: (years) {
        if (years.isEmpty) {
          return const SliverFillRemaining(
            hasScrollBody: false,
            child: ExamEmptyState(
              icon: Icons.calendar_month_rounded,
              title: 'No exams by year yet',
              body:
                  'Past entrance exams show up here once their year is set. You can still find every exam under Subjects.',
            ),
          );
        }
        return SliverMainAxisGroup(
          slivers: [
            const SliverToBoxAdapter(
              child: _SectionLabel('Entrance exams by year'),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSizes.screenPaddingH,
              ),
              sliver: SliverList.separated(
                itemCount: years.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final group = years[i];
                  final done = group.exams
                      .where((e) => progress[e.id]?.isCompleted ?? false)
                      .length;
                  return YearTile(
                    group: group,
                    done: done,
                    onTap: () =>
                        context.push(AppRoutes.yearExamsPath(group.year)),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSizes.screenPaddingH,
        0,
        AppSizes.screenPaddingH,
        AppSizes.sm,
      ),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.textMuted,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _SubjectGridSkeleton extends StatelessWidget {
  const _SubjectGridSkeleton();

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSizes.screenPaddingH),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          mainAxisExtent: 150,
        ),
        delegate: SliverChildBuilderDelegate(
          (_, __) => Container(
            decoration: BoxDecoration(
              color: AppColors.bgSecondary,
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.border),
            ),
          ),
          childCount: 6,
        ),
      ),
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults({required this.query});

  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final examsAsync = ref.watch(allHubExamsProvider);
    final progress = ref.watch(examProgressByIdProvider);

    return examsAsync.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(AppSizes.xl),
          child: Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.brandEmerald,
            ),
          ),
        ),
      ),
      error: (error, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: ExamEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Search is unavailable',
          body: error is Failure ? error.message : 'Check your connection.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(allHubExamsProvider),
        ),
      ),
      data: (exams) {
        final hits = searchExams(exams, query);
        if (hits.isEmpty) {
          return const SliverFillRemaining(
            hasScrollBody: false,
            child: ExamEmptyState(
              icon: Icons.search_off_rounded,
              title: 'No matching exams',
              body: 'Try a subject name, a chapter, or part of an exam title.',
            ),
          );
        }
        return SliverPadding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSizes.screenPaddingH,
          ),
          sliver: SliverList.separated(
            itemCount: hits.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) => ExamListTile(
              exam: hits[i],
              progress: progress[hits[i].id],
              showSubject: true,
              onTap: () => confirmAndStartExam(context, ref, hits[i]),
            ),
          ),
        );
      },
    );
  }
}

/// Matches every word of [query] against an exam's title, subject and
/// chapter, so "bio unit 3" finds Biology's Unit 3 exam.
List<MockExamEntity> searchExams(List<MockExamEntity> exams, String query) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return exams;
  return exams.where((e) {
    final hay = '${e.title} ${e.subject} ${e.chapter ?? ''}'.toLowerCase();
    return words.every(hay.contains);
  }).toList();
}
