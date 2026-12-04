package exam

import (
	"testing"

	"github.com/Bereke1t2/Memere/memere-backend/internal/domain/repository"
)

func TestChapterExamTitle(t *testing.T) {
	g := repository.ChapterGroup{Subject: "Mathematics", Grade: 12}
	cases := map[string]string{
		"Unit 3: Cell Biology":            "Mathematics · Grade 12 · Unit 3: Cell Biology",
		"Grade 10 Unit 5: Circles":        "Mathematics · Grade 10 Unit 5: Circles",
		"grade 9 unit 1: further on sets": "Mathematics · grade 9 unit 1: further on sets",
		"Gradebook basics":                "Mathematics · Grade 12 · Gradebook basics",
	}
	for chapter, want := range cases {
		if got := chapterExamTitle(g, chapter); got != want {
			t.Errorf("chapterExamTitle(%q) = %q, want %q", chapter, got, want)
		}
	}
}
