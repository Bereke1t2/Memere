import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/auth/presentation/screens/splash_screen.dart';
import '../../features/auth/presentation/screens/onboarding_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/email_verification_screen.dart';
import '../../features/auth/presentation/providers/auth_state_provider.dart';
import '../../features/courses/presentation/screens/course_detail_screen.dart';
import '../../features/courses/presentation/screens/course_list_screen.dart';
import '../../features/courses/presentation/screens/pdf_reader_screen.dart';
import '../../features/exam/presentation/screens/exam_analytics_screen.dart';
import '../../features/learning/presentation/screens/my_learning_screen.dart';
import '../../features/profile/presentation/screens/profile_screen.dart';
import '../../features/exam/presentation/screens/exam_attempt_screen.dart';
import '../../features/exam/presentation/screens/exam_result_screen.dart';
import '../../features/exam/presentation/screens/mock_exam_catalog_screen.dart';
import '../../features/exam/presentation/screens/subject_exams_screen.dart';
import '../../features/exam/presentation/screens/year_exams_screen.dart';
import '../../features/payment/presentation/screens/payment_result_screen.dart';
import '../../features/payment/presentation/screens/payment_webview_screen.dart';
import '../../features/payment/presentation/screens/purchase_history_screen.dart';
import '../../features/payment/presentation/screens/subscription_plans_screen.dart';
import '../../features/saved/presentation/screens/saved_screen.dart';
import '../../features/quiz/presentation/screens/quiz_attempt_screen.dart';
import '../../features/quiz/presentation/screens/quiz_detail_screen.dart';
import '../../features/quiz/presentation/screens/quiz_result_screen.dart';
import '../../features/video_player/presentation/screens/video_player_screen.dart';
import 'app_shell.dart';

abstract class AppRoutes {
  static const splash = '/';
  static const onboarding = '/onboarding';
  static const login = '/login';
  static const register = '/register';
  static const verifyEmail = '/verify-email';
  static const home = '/home';
  static const learn = '/learn';
  static const saved = '/saved';
  static const profile = '/profile';
  static const courseDetail = '/courses/:courseId';
  static const videoPlayer = '/videos/:videoId';
  static const quizDetail = '/quizzes/:quizId';
  static const quizAttempt = '/quiz-attempts/:attemptId';
  static const quizResult = '/quiz-attempts/:attemptId/result';
  static const mockExams = '/mock-exams';
  static const subjectExams = '/mock-exams/subject/:subject';
  static const yearExams = '/mock-exams/year/:year';
  static const examAttempt = '/exam-attempts/:attemptId';
  static const examResult = '/exam-attempts/:attemptId/results';
  static const examAnalytics = '/exam-attempts/:attemptId/analytics';
  static const paymentWebView = '/payments/:paymentId/webview';
  static const paymentResult = '/payments/:paymentId/result';
  static const purchaseHistory = '/payments';
  static const subscriptionPlans = '/subscription-plans';
  static const pdfReader = '/pdf-reader';

  static String verifyEmailPath({String? email, String? token}) {
    return Uri(
      path: '/verify-email',
      queryParameters: {
        if (email != null && email.isNotEmpty) 'email': email,
        if (token != null && token.isNotEmpty) 'token': token,
      },
    ).toString();
  }

  static String courseDetailPath(String courseId) => '/courses/$courseId';
  static String pdfReaderPath({
    required String title,
    required String pdfUrl,
    String? lessonId,
    String? content,
  }) {
    return Uri(
      path: '/pdf-reader',
      queryParameters: {
        'title': title,
        'pdfUrl': pdfUrl,
        if (lessonId != null && lessonId.isNotEmpty) 'lessonId': lessonId,
        if (content != null && content.isNotEmpty) 'content': content,
      },
    ).toString();
  }
  static String quizDetailPath(String quizId) => '/quizzes/$quizId';
  static String quizResultPath(String attemptId) =>
      '/quiz-attempts/$attemptId/result';

  static String subjectExamsPath(String subject) =>
      '/mock-exams/subject/${Uri.encodeComponent(subject)}';

  static String yearExamsPath(int year) => '/mock-exams/year/$year';

  static String examAttemptPath({
    required String attemptId,
    required String examId,
  }) {
    return Uri(
      path: '/exam-attempts/$attemptId',
      queryParameters: {'examId': examId},
    ).toString();
  }

  static String examResultPath(String attemptId) =>
      '/exam-attempts/$attemptId/results';

  static String examAnalyticsPath(String attemptId) =>
      '/exam-attempts/$attemptId/analytics';

  static String videoPlayerPath({
    required String videoId,
    required String lessonId,
    required String courseId,
    String? title,
  }) {
    final query = {
      'lessonId': lessonId,
      'courseId': courseId,
      if (title != null && title.isNotEmpty) 'title': title,
    };
    return Uri(path: '/videos/$videoId', queryParameters: query).toString();
  }

  static String quizAttemptPath({
    required String attemptId,
    required String quizId,
  }) {
    return Uri(
      path: '/quiz-attempts/$attemptId',
      queryParameters: {'quizId': quizId},
    ).toString();
  }

  static String paymentWebViewPath({
    required String paymentId,
    required String courseId,
    required String redirectUrl,
  }) {
    return Uri(
      path: '/payments/$paymentId/webview',
      queryParameters: {
        'courseId': courseId,
        'redirectUrl': redirectUrl,
      },
    ).toString();
  }

  static String paymentResultPath({
    required String paymentId,
    String courseId = '',
  }) {
    return Uri(
      path: '/payments/$paymentId/result',
      queryParameters: {'courseId': courseId},
    ).toString();
  }
}

class _RouterRefreshNotifier extends ChangeNotifier {
  void trigger() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.onDispose(refreshNotifier.dispose);

  ref.listen(authStateProvider, (_, __) {
    refreshNotifier.trigger();
  });

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final location = state.matchedLocation;
      final authState = ref.read(authStateProvider);
      final isLoggedIn = authState.valueOrNull?.isAuthenticated ?? false;
      final user = authState.valueOrNull?.user;
      final hasSeenOnboarding =
          authState.valueOrNull?.hasSeenOnboarding ?? false;
      final onSplash = location == AppRoutes.splash;
      final onOnboarding = location == AppRoutes.onboarding;
      final onLogin = location == AppRoutes.login;
      final onRegister = location == AppRoutes.register;
      final onVerifyEmail = location == AppRoutes.verifyEmail;
      final onAuthPage = onLogin || onRegister || onOnboarding || onSplash;

      // Hold on the splash while the persisted auth state hydrates.
      if (authState.isLoading && onSplash) {
        return null;
      }

      // If user is currently on email verification screen, stay there unless already verified
      if (onVerifyEmail) {
        if (isLoggedIn && (user?.isEmailVerified ?? false)) {
          return AppRoutes.home;
        }
        return null;
      }

      // First run only: force the one-time onboarding before anything else.
      if (!hasSeenOnboarding && !onAuthPage) {
        return AppRoutes.onboarding;
      }

      if (isLoggedIn) {
        // If an authenticated user's email is unverified and they are on splash (e.g. cold launch after registration),
        // guide them back to verification rather than jumping straight to home.
        if (user != null && !user.isEmailVerified && onSplash) {
          return AppRoutes.verifyEmailPath(email: user.email);
        }
        // Signed-in users never sit on the splash/onboarding/login pages.
        if (onAuthPage) return AppRoutes.home;
        return null;
      }

      // ── Guest (logged-out) browsing ──
      // Land guests inside the app instead of at the login wall.
      if (onSplash || (onOnboarding && hasSeenOnboarding)) {
        return AppRoutes.home;
      }
      // Keep login/register reachable so a guest can upgrade to an account.
      if (onLogin || onRegister) return null;
      // Everything else is open to guests EXCEPT account-only destinations.
      if (_isAccountOnly(location)) return AppRoutes.login;
      return null;
    },
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, __) => const SplashScreen()),
      GoRoute(
          path: AppRoutes.onboarding,
          builder: (_, __) => const OnboardingScreen()),
      GoRoute(path: AppRoutes.login, builder: (_, __) => const LoginScreen()),
      GoRoute(
          path: AppRoutes.register, builder: (_, __) => const RegisterScreen()),
      GoRoute(
        path: AppRoutes.verifyEmail,
        builder: (_, state) {
          final query = state.uri.queryParameters;
          return EmailVerificationScreen(
            email: query['email'],
            initialToken: query['token'],
          );
        },
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, __, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                builder: (_, __) => const CourseListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.learn,
                builder: (_, __) => const MyLearningScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.mockExams,
                builder: (_, __) => const MockExamCatalogScreen(),
                routes: [
                  GoRoute(
                    path: 'subject/:subject',
                    builder: (_, state) => SubjectExamsScreen(
                      subject: state.pathParameters['subject'] ?? '',
                    ),
                  ),
                  GoRoute(
                    path: 'year/:year',
                    builder: (_, state) => YearExamsScreen(
                      year:
                          int.tryParse(state.pathParameters['year'] ?? '') ?? 0,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.saved,
                builder: (_, __) => const SavedScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.profile,
                builder: (_, __) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.courseDetail,
        builder: (_, state) {
          final courseId = state.pathParameters['courseId']!;
          return CourseDetailScreen(courseId: courseId);
        },
      ),
      GoRoute(
        path: AppRoutes.videoPlayer,
        builder: (_, state) {
          final videoId = state.pathParameters['videoId']!;
          final query = state.uri.queryParameters;
          return VideoPlayerScreen(
            videoId: videoId,
            lessonId: query['lessonId'] ?? '',
            courseId: query['courseId'] ?? '',
            title: query['title'],
          );
        },
      ),
      GoRoute(
        path: AppRoutes.pdfReader,
        builder: (_, state) {
          final query = state.uri.queryParameters;
          final extraMap = state.extra is Map<String, dynamic>
              ? state.extra as Map<String, dynamic>
              : null;
          return PdfReaderScreen(
            title: extraMap?['title'] as String? ??
                query['title'] ??
                'Lesson Document',
            pdfUrl: extraMap?['pdfUrl'] as String? ?? query['pdfUrl'] ?? '',
            lessonId:
                extraMap?['lessonId'] as String? ?? query['lessonId'],
            content:
                extraMap?['content'] as String? ?? query['content'],
          );
        },
      ),
      GoRoute(
        path: AppRoutes.quizDetail,
        builder: (_, state) {
          final quizId = state.pathParameters['quizId']!;
          return QuizDetailScreen(quizId: quizId);
        },
      ),
      GoRoute(
        path: AppRoutes.quizAttempt,
        builder: (_, state) {
          final attemptId = state.pathParameters['attemptId']!;
          final quizId = state.uri.queryParameters['quizId'] ?? '';
          return QuizAttemptScreen(attemptId: attemptId, quizId: quizId);
        },
      ),
      GoRoute(
        path: AppRoutes.quizResult,
        builder: (_, state) {
          final attemptId = state.pathParameters['attemptId']!;
          return QuizResultScreen(attemptId: attemptId);
        },
      ),
      GoRoute(
        path: AppRoutes.examAttempt,
        builder: (_, state) {
          final attemptId = state.pathParameters['attemptId']!;
          final examId = state.uri.queryParameters['examId'] ?? '';
          return ExamAttemptScreen(attemptId: attemptId, examId: examId);
        },
      ),
      GoRoute(
        path: AppRoutes.examResult,
        builder: (_, state) {
          final attemptId = state.pathParameters['attemptId']!;
          return ExamResultScreen(attemptId: attemptId);
        },
      ),
      GoRoute(
        path: AppRoutes.examAnalytics,
        builder: (_, state) {
          final attemptId = state.pathParameters['attemptId']!;
          return ExamAnalyticsScreen(attemptId: attemptId);
        },
      ),
      GoRoute(
        path: AppRoutes.paymentWebView,
        builder: (_, state) {
          final paymentId = state.pathParameters['paymentId']!;
          final query = state.uri.queryParameters;
          return PaymentWebViewScreen(
            paymentId: paymentId,
            redirectUrl: query['redirectUrl'] ?? '',
            courseId: query['courseId'] ?? '',
          );
        },
      ),
      GoRoute(
        path: AppRoutes.paymentResult,
        builder: (_, state) {
          final paymentId = state.pathParameters['paymentId']!;
          final courseId = state.uri.queryParameters['courseId'] ?? '';
          return PaymentResultScreen(
            paymentId: paymentId,
            courseId: courseId,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.purchaseHistory,
        builder: (_, __) => const PurchaseHistoryScreen(),
      ),
      GoRoute(
        path: AppRoutes.subscriptionPlans,
        builder: (_, __) => const SubscriptionPlansScreen(),
      ),
    ],
  );
});

/// Routes a guest may NOT view — they need a real account and would otherwise
/// 401 or show nothing useful. Everything else (courses, lessons, quizzes,
/// exams, videos, PDFs, saved, mock-exams, profile) is browsable signed-out;
/// the profile tab renders its own guest state rather than redirecting.
bool _isAccountOnly(String location) {
  return location == AppRoutes.subscriptionPlans ||
      location.startsWith('/payments');
}
