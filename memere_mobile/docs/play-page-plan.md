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

## 2. The Play page

### Main idea

Downloaded exams already store each question's correct answers and explanation
on the phone (see `lib/core/storage/hive/models/offline_question.dart` and
`lib/core/grading/offline_grader.dart`). So games can work fully offline and do
not need backend changes at first. They also use the real exam questions
students are already practicing.

Flow: pick a subject (and a grade or unit if you want), then pick a game.

### Games

1. **Flashcards**
   - Front: the question. Back: the answer and explanation.
   - Swipe right for "I knew it" and left for "Again".
   - Missed cards come back sooner (simple spaced repetition).
   - The only game that uses short-answer questions.

2. **Speed round**
   - 60 seconds, as many true/false or multiple-choice questions as you can.
   - Every 3 right answers in a row adds a little bonus time.

3. **Survival**
   - 3 lives, the questions keep coming and one wrong answer costs a life.
   - The score is how far you got.

4. **Mistake review**
   - A game made from questions the student got wrong in past exams.
   - The most useful one for learning.

Question types: true/false, multiple choice and multiple select fit the fast games.
Short answer only goes in Flashcards.

### Shared across all games

- Daily streak (play once a day to keep it).
- XP, shown in Profile.
- Best score per game per subject, with a "beat your record" prompt.
- Short animations for right, wrong and new-record moments (`lottie` is already in the app).

## 3. Build order

**Phase 1: offline, mobile only**
- Swap the tab (section 1).
- Flashcards, Speed round, Survival from downloaded exams.
- Streak, XP and best scores kept on the phone in Hive.

**Phase 2**
- Mistake review.
- "Download a subject to play" for students with nothing downloaded.

**Phase 3: backend**
- Sync XP and streaks to the server.
- Weekly leaderboard per grade or school.

Not decided yet: all three games in Phase 1, or only Flashcards and Speed round first.

## 4. Other improvements

- **"Continue where you left off" card on Home** for the last video, course or exam.
- **Better progress screen**: show weak topics by subject and unit from exam
  results, with a button to practice them. This links straight to the games.
- **Streak reminders** with the push notifications the app already has
  (for example "Keep your 5 day streak").
- **Bump the version name**: `pubspec.yaml` still says `1.0.0+1`, and only the
  build number goes up (109 as of 2026-12-07). Bump the version name for each
  production release so releases are easy to tell apart.
- **Make production releases harder to miss**: merges to `main` only go to the
  internal track. Production needs a manual workflow run. Add a short release
  checklist, or have a version tag start the production deploy.
