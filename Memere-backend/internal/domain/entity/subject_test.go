package entity

import "testing"

func TestNormalizeSubject(t *testing.T) {
	cases := map[string]string{
		"chemistry":                 "Chemistry",
		"  english ":                "English",
		"Math":                      "Mathematics",
		"MATHS":                     "Mathematics",
		"Math social":               "Mathematics (Social)",
		"math  (social)":            "Mathematics (Social)",
		"aptitude":                  "Scholastic Aptitude",
		"Pyschology":                "Psychology",
		"Biology":                   "Biology",
		"Mathematics":               "Mathematics",
		"astronomy":                 "Astronomy",
		"ethiopian  history of art": "Ethiopian history of art",
		"":                          "",
		"   ":                       "",
	}
	for in, want := range cases {
		if got := NormalizeSubject(in); got != want {
			t.Errorf("NormalizeSubject(%q) = %q, want %q", in, got, want)
		}
	}
	if NormalizeSubjectPtr(nil) != nil {
		t.Error("nil should stay nil")
	}
	blank := "  "
	if NormalizeSubjectPtr(&blank) != nil {
		t.Error("blank should become nil")
	}
}
