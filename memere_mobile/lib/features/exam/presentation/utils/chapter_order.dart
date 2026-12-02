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
