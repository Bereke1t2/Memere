/// Orders chapter names the way a student reads them: numbers compare by
/// value, so "Unit 2" comes before "Unit 10", and text compares ignoring case.
int compareChapters(String a, String b) {
  final ta = _tokens(a);
  final tb = _tokens(b);
  for (var i = 0; i < ta.length && i < tb.length; i++) {
    final x = ta[i];
    final y = tb[i];
    final nx = int.tryParse(x);
    final ny = int.tryParse(y);
    final int c;
    if (nx != null && ny != null) {
      c = nx.compareTo(ny);
    } else if (nx != null) {
      c = -1; // numbered chapters before named ones
    } else if (ny != null) {
      c = 1;
    } else {
      c = x.compareTo(y);
    }
    if (c != 0) return c;
  }
  return ta.length.compareTo(tb.length);
}

final _chunk = RegExp(r'\d+|[^\d]+');

List<String> _tokens(String s) => _chunk
    .allMatches(s.trim().toLowerCase())
    .map((m) => m.group(0)!.trim())
    .where((t) => t.isNotEmpty)
    .toList();

/// A chapter name split into its parts. Chapter tags look like
/// "Grade 10 Unit 3: Circles"; the grade and the unit are each optional.
class ChapterLabel {
  const ChapterLabel({this.grade, this.unit, required this.title});

  final int? grade;
  final int? unit;

  /// The name without the grade and unit, or "Unit N" when that is all
  /// there is.
  final String title;
}

final _gradePrefix =
    RegExp(r'^\s*grade\s*(\d+)\s*[,:·\-–]?\s*', caseSensitive: false);
final _unitPrefix = RegExp(
  r'^\s*(?:unit|chapter|ch\.?)\s*(\d+)\s*[:.\-–·]?\s*',
  caseSensitive: false,
);

ChapterLabel parseChapter(String chapter) {
  var rest = chapter.trim();
  int? grade;
  int? unit;
  final g = _gradePrefix.firstMatch(rest);
  if (g != null) {
    grade = int.tryParse(g.group(1)!);
    rest = rest.substring(g.end);
  }
  final u = _unitPrefix.firstMatch(rest);
  if (u != null) {
    unit = int.tryParse(u.group(1)!);
    rest = rest.substring(u.end);
  }
  rest = rest.trim();
  if (rest.isEmpty) {
    rest = unit != null ? 'Unit $unit' : chapter.trim();
  }
  return ChapterLabel(grade: grade, unit: unit, title: rest);
}

/// The server's name for an old-curriculum chapter exam starts with this.
const oldChapterPrefix = 'Old curriculum · ';

/// The old grade and unit of an old-curriculum chapter exam, like
/// "Grade 12 Unit 1", or null for any other chapter.
String? oldChapterName(String? chapter) {
  final c = chapter?.trim() ?? '';
  if (!c.startsWith(oldChapterPrefix)) return null;
  return c.substring(oldChapterPrefix.length).trim();
}
