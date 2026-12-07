# Plan: Play page (study games) and other improvements

Status: planned, not started.
Written: 2026-12-07.

## 1. Swap the Saved tab for a Play tab

Today the bottom bar has 5 tabs: Home, My Courses, Exam, Saved, Profile.

Plan: remove **Saved** and put **Play** in its place.

New bar: **Home · My Courses · Exam · Play · Profile**

Why Saved:
- Saved only lists downloaded courses, quizzes and exams.
- Exam tiles already show download marks, so most of it is covered.

Where the Saved content goes:
- A "Downloaded" filter on the Exam tab and on the course list.
- A "My downloads" section in Profile, where students can see storage and remove items.

Not decided yet: confirm Saved is the page to remove.

Files involved:
- `lib/core/router/app_shell.dart` (nav items)
- `lib/core/router/app_router.dart` (shell branches)
- `lib/features/saved/` (to remove or fold into Profile)

