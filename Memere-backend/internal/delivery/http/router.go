package http

import (
	"log"
	"strings"

	"github.com/gin-gonic/gin"
	"github.com/jackc/pgx/v5/pgxpool"
	redis "github.com/redis/go-redis/v9"

	"github.com/Bereke1t2/Memere/memere-backend/config"
	"github.com/Bereke1t2/Memere/memere-backend/internal/delivery/middleware"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/entity"
	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
	"github.com/Bereke1t2/Memere/memere-backend/pkg/jwt"
)

// Deps bundles everything NewRouter needs: the constructed handlers, the JWT
// manager (for per-route auth), the Redis client (for rate limiting), the
// HTTP config, and the DB/cache handles for the health probe.
type Deps struct {
	Config    *config.Config
	DB        *pgxpool.Pool
	Cache     *redis.Client
	JWT       *jwt.Manager
	// Sessions is the Redis SessionRepository used for the JTI denylist check in
	// RequireAuth. Optional: when nil the denylist check is skipped.
	Sessions  repository.SessionRepository
	Auth      *AuthHandler
	Courses   *CourseHandler
	Quizzes   *QuizHandler
	Exams     *ExamHandler
	Analytics *AnalyticsHandler
	Video     *VideoHandler

	// QuestionImages stores and serves question figures. Nil leaves its routes
	// unregistered.
	QuestionImages *QuestionImageHandler

	// Phase 4 (payments) handlers. Nil when payments are not configured, in which
	// case their routes are not registered.
	Payments      *PaymentHandler
	Enrollments   *EnrollmentHandler
	Subscriptions *SubscriptionHandler
	Revenue       *RevenueHandler

	// Phase 5 handlers. Non-nil when the respective feature is wired.
	Progress      *ProgressHandler
	Notifications *NotificationHandler
	Certificates  *CertificateHandler
	Admin         *AdminHandler
	CourseAccess  *CourseAccessHandler

	// Google Drive object-storage backend (STORAGE_PROVIDER=gdrive). Both are nil
	// for the S3/MinIO backend, leaving their routes unregistered.
	//   Media       — the signed /media proxy that streams Drive objects (public).
	//   GoogleOAuth — the one-time admin connect/callback flow for the Drive account.
	Media       *MediaHandler
	GoogleOAuth *GoogleOAuthHandler

	// Jobs exposes the periodic sweeps as authenticated /internal/jobs/* endpoints
	// for an external scheduler (Cloud Scheduler). Nil, or an empty
	// INTERNAL_JOB_TOKEN, leaves those routes unregistered (local dev drives the
	// sweeps with in-process tickers instead).
	Jobs *JobsHandler

	// SystemUsage serves the admin usage & limits page (Postgres, Redis, object
	// storage and API traffic). Nil leaves its route unregistered.
	SystemUsage *SystemUsageHandler
}

// NewRouter assembles the Gin engine: the global middleware stack (in order),
// the health probe, and the versioned /api/v1 routes with their per-route
// auth/role middleware.
func NewRouter(deps Deps) *gin.Engine {
	gin.SetMode(gin.ReleaseMode)
	r := gin.New()

	// Client-IP resolution for the rate limiter and access logs. Gin reads
	// X-Forwarded-For only from proxies it trusts; behind Cloud Run set
	// TRUSTED_PROXIES to the fronting range so real client IPs are used and a
	// forged header can't spoof them. Empty (default) keeps Gin's built-in
	// behavior; an invalid value is logged and ignored rather than crashing boot.
	if proxies := nonEmptyStrings(deps.Config.HTTP.TrustedProxies); len(proxies) > 0 {
		if err := r.SetTrustedProxies(proxies); err != nil {
			log.Printf("router: invalid TRUSTED_PROXIES %v, keeping default: %v", proxies, err)
		}
	}

	// Global middleware — order matters (spec §3.2, Phase 6 §12):
	//  1. SecurityHeaders — hardening headers on every response
	//  2. RequestID       — correlation id available to every subsequent layer
	//  3. Recovery        — catches panics before they can abort tracing spans
	//  4. Tracing         — opens OTel span; uses request_id attribute
	//  5. Logger          — slog access log; enriches ctx with request-scoped logger
	//  6. Metrics         — records Prometheus RED metrics after the handler returns
	//  7. BodyLimit       — rejects oversized JSON bodies (1 MiB default)
	//  8. CORS            — sets Access-Control-* headers (fail-closed in prod)
	//  9. RateLimit       — Redis fixed-window; runs after logging so blocks appear
	// 10. Compress        — gzip response bodies > 1 KiB when client supports it
	r.Use(middleware.SecurityHeaders())
	r.Use(middleware.RequestID())
	r.Use(middleware.Recovery())
	r.Use(middleware.Tracing())
	r.Use(middleware.Logger())
	r.Use(middleware.Metrics())
	r.Use(middleware.Traffic(middleware.DefaultTraffic))
	r.Use(middleware.BodyLimit(deps.Config.Security.BodyLimitBytes))
	r.Use(middleware.CORS(deps.Config.HTTP.CORSAllowedOrigins, deps.Config.App.IsProduction()))
	r.Use(middleware.RateLimit(deps.Cache, deps.Config.HTTP.RateLimitRPM))
	r.Use(middleware.Compress())

	r.GET("/healthz", healthHandler(deps.DB, deps.Cache))
	r.GET("/readyz", readyzHandler(deps.DB, deps.Cache))
	r.GET("/health", healthHandler(deps.DB, deps.Cache)) // legacy alias kept for backwards compat
	r.GET("/version", versionHandler())

	// Internal job endpoints for an external scheduler (Cloud Scheduler) to drive
	// the periodic sweeps when the in-process tickers are disabled on a
	// scale-to-zero deployment. Registered only when a handler AND a shared token
	// are configured, so they never exist unauthenticated. Guarded by the
	// constant-time InternalToken check (INTERNAL_JOB_TOKEN); excluded from the
	// public API surface (not under /api/v1) and from user auth entirely.
	if deps.Jobs != nil && deps.Config.Jobs.InternalToken != "" {
		internal := r.Group("/internal/jobs", middleware.InternalToken(deps.Config.Jobs.InternalToken))
		{
			internal.POST("/sweep-attempts", deps.Jobs.SweepAttempts)
			internal.POST("/sweep-subscriptions", deps.Jobs.SweepSubscriptions)
			internal.POST("/sweep-engagement", deps.Jobs.SweepEngagement)
		}
	}

	requireAuth := middleware.RequireAuth(deps.JWT, deps.Sessions)
	optionalAuth := middleware.OptionalAuth(deps.JWT)
	teacherOrAdmin := middleware.RequireRole(entity.RoleTeacher, entity.RoleAdmin)
	adminOnly := middleware.RequireRole(entity.RoleAdmin)
	loginLimit := middleware.LoginRateLimit(deps.Cache, deps.Config.HTTP.LoginRateLimit, deps.Config.HTTP.LoginRateWindow)
	userLimit := middleware.UserRateLimit(deps.Cache, 30)
	webhookLimit := middleware.ProviderWebhookRateLimit(deps.Cache, 120)

	v1 := r.Group("/api/v1")

	// Auth routes.
	authGroup := v1.Group("/auth")
	{
		authGroup.POST("/register", deps.Auth.Register)
		authGroup.POST("/verify-email", deps.Auth.VerifyEmail)
		authGroup.POST("/resend-verification", deps.Auth.ResendVerification)
		authGroup.POST("/login", loginLimit, deps.Auth.Login)
		authGroup.POST("/refresh", deps.Auth.Refresh)
		authGroup.POST("/logout", requireAuth, deps.Auth.Logout)
		authGroup.GET("/me", requireAuth, deps.Auth.Me)
		authGroup.DELETE("/me", requireAuth, deps.Auth.DeleteAccount)
	}

	// Course routes. Reads use OptionalAuth so visibility adapts to the viewer;
	// writes require auth and the teacher/admin role (ownership is enforced in
	// the usecase).
	courses := v1.Group("/courses")
	{
		courses.GET("", optionalAuth, deps.Courses.List)
		courses.GET("/:id", optionalAuth, deps.Courses.Get)
		courses.GET("/:id/sections", optionalAuth, deps.Courses.ListSections)
		// Public thumbnail bytes (marketing content; served cacheable + unsigned).
		courses.GET("/:id/thumbnail", deps.Courses.ServeCourseThumbnail)

		courses.POST("", requireAuth, teacherOrAdmin, deps.Courses.Create)
		courses.PUT("/:id", requireAuth, teacherOrAdmin, deps.Courses.Update)
		courses.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Courses.Delete)
		courses.POST("/:id/publish", requireAuth, teacherOrAdmin, deps.Courses.Publish)
		courses.POST("/:id/sections", requireAuth, teacherOrAdmin, deps.Courses.AddSection)
		courses.POST("/:id/thumbnail", requireAuth, teacherOrAdmin, deps.Courses.UploadCourseThumbnail)

		if deps.CourseAccess != nil {
			courses.GET("/:id/access-status", optionalAuth, deps.CourseAccess.GetAccessStatus)
			courses.POST("/:id/request-access", requireAuth, deps.CourseAccess.RequestAccess)
		}
	}

	// Section-scoped lesson routes & section update/delete.
	sections := v1.Group("/sections")
	{
		sections.GET("/:id/lessons", optionalAuth, deps.Courses.ListLessons)
		sections.POST("/:id/lessons", requireAuth, teacherOrAdmin, deps.Courses.AddLesson)
		sections.PUT("/:id", requireAuth, teacherOrAdmin, deps.Courses.UpdateSection)
		sections.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Courses.DeleteSection)
	}

	// Lesson update/delete and PDF routes.
	lessons := v1.Group("/lessons")
	{
		lessons.PUT("/:id", requireAuth, teacherOrAdmin, deps.Courses.UpdateLesson)
		lessons.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Courses.DeleteLesson)
		lessons.POST("/:id/pdf", requireAuth, teacherOrAdmin, deps.Courses.UploadLessonPDF)
		lessons.GET("/:id/pdf", optionalAuth, deps.Courses.DownloadLessonPDF)
	}

	// Quiz/exam authoring nested under a course.
	courses.GET("/:id/quizzes", optionalAuth, deps.Quizzes.ListByCourse)
	courses.POST("/:id/quizzes", requireAuth, teacherOrAdmin, deps.Quizzes.CreateQuiz)
	courses.GET("/:id/exams", optionalAuth, deps.Exams.ListByCourse)
	courses.POST("/:id/exams", requireAuth, teacherOrAdmin, deps.Exams.CreateExam)

	// Quiz authoring + taking. Authoring is teacher/admin; taking is open to
	// guests (optionalAuth) so unregistered users can attempt quizzes, with
	// ownership enforced in the usecase via the shared GuestUserID (not middleware).
	quizzes := v1.Group("/quizzes")
	{
		// Standalone authoring: create/list a quiz without going through a course.
		// The listing and the import both return or accept authoring data, so both
		// are teacher/admin-only; ownership is re-checked in the usecase.
		quizzes.POST("", requireAuth, teacherOrAdmin, deps.Quizzes.CreateStandaloneQuiz)
		quizzes.GET("", requireAuth, teacherOrAdmin, deps.Quizzes.ListQuizzes)
		quizzes.POST("/import", requireAuth, teacherOrAdmin, deps.Quizzes.ImportQuiz)
		quizzes.POST("/:id/questions", requireAuth, teacherOrAdmin, deps.Quizzes.AddQuestion)
		// Authoring read: questions WITH answer keys, for the editor. Teacher/admin
		// only — this is the deliberate counterpart to GET /quizzes/:id, which
		// serves the student the answer-key-free view (Non-Negotiable #1).
		quizzes.GET("/:id/questions", requireAuth, teacherOrAdmin, deps.Quizzes.GetQuizForAuthoring)
		quizzes.PUT("/:id/questions/order", requireAuth, teacherOrAdmin, deps.Quizzes.ReorderQuestions)
		quizzes.PUT("/:id", requireAuth, teacherOrAdmin, deps.Quizzes.UpdateQuiz)
		quizzes.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Quizzes.DeleteQuiz)
		quizzes.GET("/:id", optionalAuth, deps.Quizzes.GetQuiz)
		quizzes.POST("/:id/attempts", optionalAuth, deps.Quizzes.StartAttempt)
		// Offline download: full quiz WITH answer keys, for on-device grading. The
		// sanctioned Non-Negotiable #1 exception — gated exactly like taking the
		// quiz, so re-enabling the paywall auto-restricts keys too (see dto/download.go).
		quizzes.GET("/:id/download", optionalAuth, deps.Quizzes.GetForDownload)
	}
	quizAttempts := v1.Group("/quiz-attempts")
	{
		quizAttempts.PATCH("/:id", optionalAuth, deps.Quizzes.SaveProgress)
		quizAttempts.POST("/:id/submit", optionalAuth, deps.Quizzes.Submit)
		quizAttempts.GET("/:id/result", optionalAuth, deps.Quizzes.GetResult)
	}

	// Per-question editing for QUIZ questions. Exam questions are edited through
	// their exam (PUT/DELETE /exams/:id/questions/:questionId) because a bank
	// question has no quiz_id to derive ownership from; this group rejects them.
	questions := v1.Group("/questions")
	{
		questions.PUT("/:id", requireAuth, teacherOrAdmin, deps.Quizzes.UpdateQuestion)
		questions.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Quizzes.DeleteQuestion)
	}

	// Question figures: uploaded by authors, served publicly (content-addressed,
	// so a URL never changes what it points at).
	if deps.QuestionImages != nil {
		v1.POST("/question-images", requireAuth, teacherOrAdmin, deps.QuestionImages.Upload)
		v1.GET("/question-images/:name", deps.QuestionImages.Serve)
	}

	// Exam authoring + analytics stats (teacher/admin) and the mock-exam catalog.
	exams := v1.Group("/exams")
	{
		// Standalone authoring: create/list an exam without going through a course.
		// This listing includes the caller's unpublished drafts, so it is
		// teacher/admin-only; the public catalog stays on GET /mock-exams.
		exams.POST("", requireAuth, teacherOrAdmin, deps.Exams.CreateStandaloneExam)
		exams.GET("", requireAuth, teacherOrAdmin, deps.Exams.ListExamsForAuthoring)
		exams.POST("/import", requireAuth, teacherOrAdmin, deps.Exams.ImportExam)
		exams.POST("/import/check", requireAuth, teacherOrAdmin, deps.Exams.CheckImportDuplicates)
		exams.POST("/import/tags", requireAuth, teacherOrAdmin, deps.Exams.UpdateImportTags)
		exams.POST("/:id/questions", requireAuth, teacherOrAdmin, deps.Exams.AddQuestion)
		// Authoring read: questions WITH answer keys, for the editor. Teacher/admin
		// only — the student path is GET /mock-exams/:id, which is key-free.
		exams.GET("/:id/questions", requireAuth, teacherOrAdmin, deps.Exams.GetExamForAuthoring)
		exams.PUT("/:id/questions/order", requireAuth, teacherOrAdmin, deps.Exams.ReorderExamQuestions)
		exams.PUT("/:id/questions/:questionId", requireAuth, teacherOrAdmin, deps.Exams.UpdateExamQuestion)
		exams.DELETE("/:id/questions/:questionId", requireAuth, teacherOrAdmin, deps.Exams.RemoveExamQuestion)
		exams.PUT("/:id", requireAuth, teacherOrAdmin, deps.Exams.UpdateExam)
		exams.DELETE("/:id", requireAuth, teacherOrAdmin, deps.Exams.DeleteExam)
		exams.POST("/:id/publish", requireAuth, teacherOrAdmin, deps.Exams.Publish)
		exams.POST("/:id/unpublish", requireAuth, teacherOrAdmin, deps.Exams.Unpublish)
		exams.GET("/:id/stats", requireAuth, teacherOrAdmin, deps.Analytics.ExamStats)
		// Leaderboard: top-N + caller's own rank. Any authenticated student may view.
		exams.GET("/:id/leaderboard", requireAuth, deps.Analytics.Leaderboard)
	}
	mockExams := v1.Group("/mock-exams")
	{
		mockExams.GET("", optionalAuth, deps.Exams.ListMockExams)
		mockExams.GET("/subjects", optionalAuth, deps.Exams.ListExamSubjects)
		mockExams.POST("/:id/start", optionalAuth, deps.Exams.Start)
		mockExams.GET("/:id/attempts", optionalAuth, deps.Exams.ListMyAttempts)
		// Offline download: full exam WITH answer keys + duration, for on-device
		// grading. The sanctioned Non-Negotiable #1 exception — gated exactly like
		// starting the exam (unpublished exams withhold keys). See dto/download.go.
		mockExams.GET("/:id/download", optionalAuth, deps.Exams.GetForDownload)
	}
	examAttempts := v1.Group("/exam-attempts")
	{
		examAttempts.GET("/my", optionalAuth, deps.Exams.ListMyAttempts)
		examAttempts.PATCH("/:id", optionalAuth, deps.Exams.SaveProgress)
		examAttempts.POST("/:id/check", optionalAuth, deps.Exams.Check)
		examAttempts.POST("/:id/submit", optionalAuth, deps.Exams.Submit)
		examAttempts.GET("/:id/results", optionalAuth, deps.Exams.GetResult)
		examAttempts.GET("/:id/analytics", optionalAuth, deps.Analytics.AttemptAnalytics)
	}

	// Student self-analytics.
	v1.GET("/me/trend", requireAuth, deps.Analytics.Trend)
	v1.GET("/me/points", requireAuth, deps.Analytics.Points)

	// Teacher/admin exam-analytics overview: per-exam attempt aggregates for the
	// dashboard. Admins see every exam; teachers only exams under their courses.
	v1.GET("/analytics/exams", requireAuth, teacherOrAdmin, deps.Analytics.ExamsOverview)

	// Video pipeline (Phase 3). Reads (status/stream/download) use OptionalAuth so
	// unregistered guests can watch/download published & free content; access
	// control (owner/admin or free/preview/enrolled/subscribed) is enforced in the
	// usecase, and download tokens are unguessable + bound to the redeemer.
	// Mutations are gated to teacher/admin by role, with course ownership checked
	// in the usecase.
	if deps.Video != nil {
		videos := v1.Group("/videos")
		{
			videos.GET("/:id/status", optionalAuth, deps.Video.Status)
			videos.GET("/:id/stream", optionalAuth, deps.Video.Stream)
			videos.GET("/:id/download-url", optionalAuth, deps.Video.DownloadURL)
			videos.GET("/download/:token", optionalAuth, deps.Video.ConsumeDownload)

			videos.POST("/:id/confirm", requireAuth, teacherOrAdmin, deps.Video.Confirm)
			videos.POST("/:id/retry", requireAuth, teacherOrAdmin, deps.Video.Retry)
		}
		v1.POST("/lessons/:id/videos/upload-url", requireAuth, teacherOrAdmin, deps.Video.RequestUpload)
		// Direct proxied upload: the client streams the full MP4 through the backend
		// (used by the Google Drive backend, which has no client-side presigned PUT).
		v1.POST("/lessons/:id/videos/upload", requireAuth, teacherOrAdmin, deps.Video.UploadDirect)
	}

	// Phase 4 — payments, enrollments, subscriptions, revenue. Registered as a
	// block so an unconfigured payment stack leaves the routes absent rather than
	// nil-panicking.
	if deps.Payments != nil {
		// Provider webhook: PUBLIC and raw-body. It is registered OUTSIDE requireAuth
		// (unauthenticated providers must reach it) and does no JSON binding — the
		// handler reads the raw body itself for signature verification. The global
		// logger redacts bodies, so no payload/secret is logged.
		v1.POST("/webhooks/payments/:provider", webhookLimit, deps.Payments.Webhook)

		payments := v1.Group("/payments")
		{
			payments.POST("/initiate", requireAuth, userLimit, deps.Payments.Initiate)
			payments.GET("", requireAuth, deps.Payments.ListMine)
			payments.GET("/:id/status", requireAuth, deps.Payments.Status)
			payments.POST("/:id/refund", requireAuth, adminOnly, deps.Payments.Refund)
		}

		// Free-course enrollment (paid access goes through the payment flow).
		courses.POST("/:id/enroll-free", requireAuth, deps.Enrollments.EnrollFree)
		v1.GET("/me/enrollments", requireAuth, deps.Enrollments.ListMine)

		// Subscriptions. The plan catalogue is public; everything else is bearer.
		v1.GET("/subscription-plans", deps.Subscriptions.ListPlans)
		subs := v1.Group("/subscriptions")
		{
			subs.POST("", requireAuth, deps.Subscriptions.Subscribe)
			subs.POST("/:id/cancel", requireAuth, deps.Subscriptions.Cancel)
		}
		v1.GET("/me/subscription", requireAuth, deps.Subscriptions.GetMine)

		// Revenue reporting. Platform totals are admin-only; earnings are
		// teacher/admin; per-course sales ownership is checked in the usecase.
		v1.GET("/admin/revenue", requireAuth, adminOnly, deps.Revenue.PlatformRevenue)
		v1.GET("/me/earnings", requireAuth, teacherOrAdmin, deps.Revenue.MyEarnings)
		courses.GET("/:id/sales", requireAuth, deps.Revenue.CourseSales)
	}

	// Phase 5 — progress, notifications, certificates, admin.
	if deps.Progress != nil {
		v1.POST("/lessons/:id/complete", requireAuth, deps.Progress.Complete)
		v1.PUT("/lessons/:id/video-progress", requireAuth, deps.Progress.VideoProgress)
		v1.GET("/courses/:id/progress", requireAuth, deps.Progress.GetCourseProgress)
		v1.GET("/me/dashboard", requireAuth, deps.Progress.GetDashboard)
		v1.GET("/me/streak", requireAuth, deps.Progress.GetStreak)
	}

	if deps.Notifications != nil {
		v1.GET("/me/notifications", requireAuth, deps.Notifications.List)
		v1.GET("/me/notifications/unread-count", requireAuth, deps.Notifications.UnreadCount)
		v1.POST("/me/notifications/:id/read", requireAuth, deps.Notifications.MarkRead)
		v1.POST("/me/notifications/read-all", requireAuth, deps.Notifications.MarkAllRead)
		v1.POST("/me/devices", requireAuth, deps.Notifications.RegisterDevice)
		v1.DELETE("/me/devices/:token", requireAuth, deps.Notifications.UnregisterDevice)
		v1.GET("/me/notification-preferences", requireAuth, deps.Notifications.GetPreferences)
		v1.PUT("/me/notification-preferences", requireAuth, deps.Notifications.UpdatePreferences)
	}

	if deps.Certificates != nil {
		// Public serial verification — no auth required.
		v1.GET("/verify/certificates/:serial", deps.Certificates.Verify)
		v1.POST("/courses/:id/certificate", requireAuth, deps.Certificates.Issue)
		v1.GET("/me/certificates", requireAuth, deps.Certificates.ListMine)
		v1.GET("/certificates/:id/download", requireAuth, deps.Certificates.GetDownloadURL)
	}

	if deps.CourseAccess != nil {
		v1.GET("/me/course-requests", requireAuth, deps.CourseAccess.ListMyRequests)

		teacher := v1.Group("/teacher", requireAuth, teacherOrAdmin)
		{
			teacher.GET("/course-requests", deps.CourseAccess.ListTeacherRequests)
			teacher.POST("/course-requests/:id/approve", deps.CourseAccess.ApproveTeacherRequest)
			teacher.POST("/course-requests/:id/reject", deps.CourseAccess.RejectTeacherRequest)
		}
	}

	if deps.Admin != nil {
		adminGroup := v1.Group("/admin", requireAuth, adminOnly)
		{
			adminGroup.GET("/users", deps.Admin.ListUsers)
			adminGroup.GET("/users/:id", deps.Admin.GetUser)
			adminGroup.POST("/users/:id/approve", deps.Admin.ApproveUser)
			adminGroup.POST("/users/:id/reject", deps.Admin.RejectUser)
			adminGroup.GET("/users/:id/courses", deps.Admin.GetUserCourses)
			adminGroup.POST("/users/:id/grant-access", deps.Admin.GrantCourseAccess)
			adminGroup.POST("/users/:id/revoke-access", deps.Admin.RevokeCourseAccess)
			adminGroup.POST("/users/:id/suspend", deps.Admin.SuspendUser)
			adminGroup.POST("/users/:id/reactivate", deps.Admin.ReactivateUser)
			adminGroup.POST("/users/:id/role", deps.Admin.ChangeRole)

			adminGroup.GET("/course-requests", deps.Admin.ListCourseRequests)
			adminGroup.POST("/course-requests/:id/approve", deps.Admin.ApproveCourseRequest)
			adminGroup.POST("/course-requests/:id/reject", deps.Admin.RejectCourseRequest)

			adminGroup.GET("/courses", deps.Admin.ListCourses)
			adminGroup.POST("/courses/:id/unpublish", deps.Admin.UnpublishCourse)

			adminGroup.GET("/payments", deps.Admin.ListPayments)
			adminGroup.GET("/payments/:id", deps.Admin.GetPaymentDetail)
			adminGroup.POST("/payments/reconcile", deps.Admin.ReconcilePending)

			adminGroup.GET("/announcements", deps.Admin.ListAnnouncements)
			adminGroup.POST("/announcements", deps.Admin.Broadcast)
			adminGroup.DELETE("/announcements/:id", deps.Admin.DeleteAnnouncement)

			adminGroup.GET("/analytics/overview", deps.Admin.Overview)
			// Server internals (memory, goroutines, pools) are admin-only: they
			// help an attacker time or size a load attack.
			adminGroup.GET("/system/stats", systemStatsHandler(deps.DB, deps.Cache))
			if deps.SystemUsage != nil {
				adminGroup.GET("/system/usage", deps.SystemUsage.Get)
			}
			adminGroup.GET("/analytics/revenue", deps.Admin.RevenueBreakdown)
			adminGroup.GET("/analytics/engagement", deps.Admin.GetEngagementStats)
		}
	}

	// Google Drive backend (STORAGE_PROVIDER=gdrive). The media proxy is PUBLIC but
	// every URL is HMAC-signed with a short expiry (minted only after the video
	// usecase's access check), so Drive is never exposed publicly and no Google
	// credential ever reaches a client.
	if deps.Media != nil {
		v1.GET("/media", deps.Media.Serve)
	}
	// One-time admin flow to connect the single admin-owned Drive account. Connect/
	// Status require an admin bearer; Callback is PUBLIC because Google redirects the
	// admin's browser to it with no bearer (CSRF is enforced by a one-time state).
	if deps.GoogleOAuth != nil {
		v1.GET("/admin/google/connect", requireAuth, adminOnly, deps.GoogleOAuth.Connect)
		v1.GET("/admin/google/status", requireAuth, adminOnly, deps.GoogleOAuth.Status)
		v1.GET("/admin/google/callback", deps.GoogleOAuth.Callback)
	}

	return r
}

// nonEmptyStrings returns s without empty/whitespace-only entries, so a stray
// "" from an env value like TRUSTED_PROXIES="," can't be misread as a real
// (and dangerously broad) proxy entry.
func nonEmptyStrings(s []string) []string {
	out := make([]string, 0, len(s))
	for _, v := range s {
		if strings.TrimSpace(v) != "" {
			out = append(out, v)
		}
	}
	return out
}
