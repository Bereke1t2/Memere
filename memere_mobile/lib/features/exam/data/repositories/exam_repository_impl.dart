import 'package:dio/dio.dart';
import 'package:fpdart/fpdart.dart';

import '../../../../core/errors/failures.dart';
import '../../domain/entities/exam_check_entity.dart';
import '../../domain/entities/exam_answer_payload.dart';
import '../../domain/entities/exam_attempt_analytics_entity.dart';
import '../../domain/entities/exam_attempt_entity.dart';
import '../../domain/entities/exam_attempt_history_entity.dart';
import '../../domain/entities/exam_result_entity.dart';
import '../../domain/entities/exam_subject_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../../domain/entities/paginated_mock_exams_entity.dart';
import '../../domain/repositories/exam_repository.dart';
import '../datasources/exam_remote_datasource.dart';

class ExamRepositoryImpl implements ExamRepository {
  const ExamRepositoryImpl(this._remoteDataSource);
  final ExamRemoteDataSource _remoteDataSource;

  @override
  Future<Either<Failure, List<MockExamEntity>>> listExamsByCourse(
      String courseId) async {
    try {
      final exams = await _remoteDataSource.listExamsByCourse(courseId);
      return Right(exams);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, PaginatedMockExamsEntity>> listMockExams({
    int limit = 20,
    String? after,
    String? subject,
    int? grade,
    String? kind,
  }) async {
    try {
      final page = await _remoteDataSource.listMockExams(
        limit: limit,
        after: after,
        subject: subject,
        grade: grade,
        kind: kind,
      );
      return Right(page);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<ExamSubjectEntity>>> listExamSubjects({
    int? grade,
  }) async {
    try {
      return Right(await _remoteDataSource.listExamSubjects(grade: grade));
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ExamAttemptEntity>> startExam(
    String examId, {
    int? durationMinutes,
    ExamMode mode = ExamMode.exam,
    bool includeOld = true,
    bool untimed = false,
    String? retryWrongFrom,
  }) async {
    try {
      final attempt = await _remoteDataSource.startExam(
        examId,
        durationMinutes: durationMinutes,
        mode: mode,
        includeOld: includeOld,
        untimed: untimed,
        retryWrongFrom: retryWrongFrom,
      );
      return Right(attempt);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ExamCheckResult>> checkAnswer({
    required String attemptId,
    required String questionId,
    required Object answer,
  }) async {
    try {
      return Right(await _remoteDataSource.checkAnswer(
        attemptId: attemptId,
        questionId: questionId,
        answer: answer,
      ));
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveProgress({
    required String attemptId,
    required ExamAnswerPayload answers,
  }) async {
    try {
      await _remoteDataSource.saveProgress(
        attemptId: attemptId,
        answers: answers,
      );
      return const Right(null);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ExamResultEntity>> submitExam({
    required String attemptId,
    required ExamAnswerPayload answers,
  }) async {
    try {
      final result = await _remoteDataSource.submitExam(
        attemptId: attemptId,
        answers: answers,
      );
      return Right(result);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ExamResultEntity>> getResult(String attemptId) async {
    try {
      final result = await _remoteDataSource.getResult(attemptId);
      return Right(result);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, ExamAttemptAnalyticsEntity>> getAnalytics(
    String attemptId,
  ) async {
    try {
      final analytics = await _remoteDataSource.getAnalytics(attemptId);
      return Right(analytics);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<ExamAttemptHistoryEntity>>> listMyAttempts({
    String? examId,
  }) async {
    try {
      final attempts = await _remoteDataSource.listMyAttempts(examId: examId);
      return Right(attempts);
    } on DioException catch (e) {
      return Left(ServerFailure.fromDioError(e));
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }
}
