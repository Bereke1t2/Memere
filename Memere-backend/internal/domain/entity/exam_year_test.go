package entity

import "testing"

func TestGuessExamYear(t *testing.T) {
	cases := map[string]int{
		"Mathematics EUEE 2002 E.C.":                                     2002,
		"Mathematics EUEE 2015 E.C. — Natural Science":                   2015,
		"Mathematics EUEE 2018 E.C. — Round 3":                           2018,
		"ESSLCE English Examination (Hamlie 2015 E.C. / July 2023 G.C.)": 2015,
		"Examination Viewer - ESSLCE English 2016 E.C. / 2024 G.C.":      2016,
		"2015 E.C Grade 12 Geography EUEE Questions Based on Chapter":    2015,
		"History 2016 EC": 2016,
		"2018 Biology First Round ESSLCE Online Exam":                                0,
		"ESSLCE Biology (October 2022) - Booklet 154":                                0,
		"Examination Viewer - ESSLCE Biology 2013/2014":                              0,
		"Ethiopian ESSLCE Aptitude Vocabulary Question Bank (2017–2018 E.C.)":        0,
		"Ethiopian ESSLCE SAT Vocabulary Question Bank (Set 2: 2012/13 – 2017 E.C.)": 0,
		"Range 2016-2017 EC": 0,
		"Code 12015 E.C.":    0,
		"":                   0,
	}
	for title, want := range cases {
		got := GuessExamYear(title)
		switch {
		case want == 0 && got != nil:
			t.Errorf("GuessExamYear(%q) = %d, want nil", title, *got)
		case want != 0 && (got == nil || *got != want):
			t.Errorf("GuessExamYear(%q) = %v, want %d", title, got, want)
		}
	}
}
