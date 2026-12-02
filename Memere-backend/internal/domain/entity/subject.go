package entity

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// Subjects group exams on the student hub and decide which chapter exams a
// question feeds, so one subject must have exactly one spelling. Authors type
// subjects freely ("chemistry", "Math", "Pyschology"); NormalizeSubject maps
// them to one canonical name.
//
// A known subject or alias (case-insensitive, spacing ignored) maps to its
// canonical name. Anything else is kept as typed, with spacing tidied and the
// first letter capitalized, so a new subject still looks right.
func NormalizeSubject(s string) string {
	s = strings.Join(strings.Fields(s), " ")
	if s == "" {
		return ""
	}
	if canon, ok := subjectAliases[strings.ToLower(s)]; ok {
		return canon
	}
	r, size := utf8.DecodeRuneInString(s)
	return string(unicode.ToUpper(r)) + s[size:]
}

// NormalizeSubjectPtr is NormalizeSubject for an optional tag: nil stays nil
// and a blank tag becomes nil.
func NormalizeSubjectPtr(s *string) *string {
	if s == nil {
		return nil
	}
	n := NormalizeSubject(*s)
	if n == "" {
		return nil
	}
	return &n
}

// CanonicalSubjects are the subject names the platform uses, in display order.
var CanonicalSubjects = []string{
	"Mathematics",
	"Mathematics (Social)",
	"Physics",
	"Chemistry",
	"Biology",
	"English",
	"Scholastic Aptitude",
	"Geography",
	"History",
	"Economics",
	"Civics",
	"Psychology",
	"Amharic",
	"Information Technology",
}

var subjectAliases = func() map[string]string {
	m := map[string]string{}
	for _, s := range CanonicalSubjects {
		m[strings.ToLower(s)] = s
	}
	for alias, canon := range map[string]string{
		"math":                         "Mathematics",
		"maths":                        "Mathematics",
		"math natural":                 "Mathematics",
		"mathematics natural":          "Mathematics",
		"mathematics (natural)":        "Mathematics",
		"math social":                  "Mathematics (Social)",
		"maths social":                 "Mathematics (Social)",
		"social math":                  "Mathematics (Social)",
		"mathematics social":           "Mathematics (Social)",
		"math (social)":                "Mathematics (Social)",
		"aptitude":                     "Scholastic Aptitude",
		"sat":                          "Scholastic Aptitude",
		"scholastic aptitude test":     "Scholastic Aptitude",
		"pyschology":                   "Psychology",
		"civic":                        "Civics",
		"civics and ethical education": "Civics",
		"it":                           "Information Technology",
		"ict":                          "Information Technology",
	} {
		m[alias] = canon
	}
	return m
}()
