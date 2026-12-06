import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../../../core/offline/download_store.dart';
import '../../../../core/offline/offline_providers.dart';
import '../../../../core/storage/hive/models/offline_exam.dart';
import 'exam_download_provider.dart';

/// Exams fetched for this app session only, never saved. A guest takes an exam
/// online from one of these, graded on the device, without downloading it.
final streamedExamsProvider =
    StateProvider<Map<String, OfflineExam>>((ref) => const {});

/// The full exam (with answer key) for on-device grading: the downloaded copy
/// when there is one, else the copy fetched for this session.
OfflineExam? examPackage(
  DownloadStore store,
  Map<String, OfflineExam> streamed,
  String examId,
) =>
    store.getOfflineExam(examId) ?? streamed[examId];

/// Ids of the downloaded exams, for the "downloaded" marks on the exam lists.
final downloadedExamIdsProvider = Provider<Set<String>>((ref) {
  final items = ref.watch(downloadedExamsProvider).valueOrNull ?? const [];
  return {for (final item in items) item.id};
});

/// The key the subject is saved under in a device-graded exam result, so the
/// hub can count it towards the right subject even when the exam was not
/// downloaded.
const localResultSubjectKey = 'exam_subject';

/// A result graded on this device (guest, or offline).
class LocalExamResult {
  const LocalExamResult({
    required this.examId,
    required this.subject,
    required this.percentage,
  });

  final String examId;
  final String subject;
  final double percentage;
}

/// Exam results graded on this device. Refresh it (invalidate) after grading.
final localExamResultsProvider = Provider<List<LocalExamResult>>((ref) {
  final downloads = ref.read(downloadStoreProvider);
  final out = <LocalExamResult>[];
  final List<Map<String, dynamic>> stored;
  try {
    stored = ref.read(offlineAttemptStoreProvider).listResults();
  } on HiveError {
    return out; // storage not open (tests, or a failed start)
  }
  for (final json in stored) {
    final examId = json['exam_id'];
    if (examId is! String || examId.isEmpty) continue;
    final pct = json['percentage'];
    var subject = json[localResultSubjectKey];
    if (subject is! String || subject.isEmpty) {
      subject = downloads.getOfflineExam(examId)?.subject ?? '';
    }
    out.add(
      LocalExamResult(
        examId: examId,
        subject: subject,
        percentage: pct is num ? pct.toDouble() : 0,
      ),
    );
  }
  return out;
});
