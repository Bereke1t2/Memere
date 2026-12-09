package entity

import (
	"regexp"
	"strconv"
	"strings"
)

// Exam years are Ethiopian-calendar years. These bounds match the CHECK on
// courses.exams.exam_year.
const (
	MinExamYear = 1950
	MaxExamYear = 2100
)

// examYearPattern finds a four-digit year written before "E.C" ("2015 E.C.",
// "2015 EC", "2015 E.C").
var examYearPattern = regexp.MustCompile(`(\d{4}) ?E\.? ?C`)

// GuessExamYear returns the Ethiopian-calendar year a title states plainly,
// like "Mathematics EUEE 2015 E.C." or "History 2016 E.C. / 2024 G.C.". A
// year that ends a range ("2012/13 – 2017 E.C.", "2017–2018 E.C.") belongs to
// a multi-year question bank rather than one exam, so it is not used. Returns
// nil when the title gives no clear year. Kept in step with the backfill in
// migration 0031.
func GuessExamYear(title string) *int {
	for _, m := range examYearPattern.FindAllStringSubmatchIndex(title, -1) {
		start := m[2]
		if start > 0 && isASCIIDigit(title[start-1]) {
			continue // part of a longer number
		}
		before := strings.TrimRight(title[:start], " ")
		if strings.HasSuffix(before, "-") || strings.HasSuffix(before, "–") {
			continue // the end of a year range
		}
		year, err := strconv.Atoi(title[m[2]:m[3]])
		if err != nil || year < MinExamYear || year > MaxExamYear {
			continue
		}
		return &year
	}
	return nil
}

func isASCIIDigit(b byte) bool { return b >= '0' && b <= '9' }
