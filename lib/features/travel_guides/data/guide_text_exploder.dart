/// 攻略原文「爆炸分段」：把整段攻略拆成一小块一小块，方便点选/滑选。
///
/// 规则（纯本机、按标点与长度切分，尽量保留原文文字）：
///  - 按行切分；一行过短时整行作一块；
///  - 遇到句末标点（。！？!?；;）断开；
///  - 一行很长时，在逗号/顿号处断开（当前块已满 20 字以上）；
///  - 没有标点的超长句子在 40 字处硬切，避免出现一大堵文字墙。
class GuideTextBlock {
  final String text;
  final int start;
  final int end;

  /// 所在的原始行号，用于渲染时按行分组、保留段落感。
  final int line;

  const GuideTextBlock({
    required this.text,
    required this.start,
    required this.end,
    required this.line,
  });
}

const int _clauseSoftLimit = 20;
const int _blockHardLimit = 40;
const String _sentenceEnds = '。！？!?；;';
const String _clauseEnds = '，,、';
const String _closingMarks = '”’"』」）)】]';

bool _isWhitespaceChar(String ch) =>
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r' || ch == '\u3000';

/// 把原文拆成可点选的小块，返回的 start/end 可直接用于回删原文。
List<GuideTextBlock> explodeGuideText(String raw) {
  final blocks = <GuideTextBlock>[];
  final n = raw.length;
  var line = 0;
  var i = 0;
  while (i < n) {
    final ch = raw[i];
    if (ch == '\n') {
      line++;
      i++;
      continue;
    }
    if (_isWhitespaceChar(ch)) {
      i++;
      continue;
    }
    final start = i;
    var j = i;
    while (j < n) {
      final c = raw[j];
      if (c == '\n' || c == '\r') break;
      j++;
      if (_sentenceEnds.contains(c)) {
        // 句末标点后面的引号、括号跟着上一块走。
        while (j < n && _closingMarks.contains(raw[j])) {
          j++;
        }
        break;
      }
      if (_clauseEnds.contains(c) && (j - start) >= _clauseSoftLimit) {
        break;
      }
      if (j - start >= _blockHardLimit) {
        final spaceCut = _lastSpaceIndex(raw, start, j);
        if (spaceCut > start + 6) j = spaceCut;
        break;
      }
    }
    var end = j;
    while (end > start && _isWhitespaceChar(raw[end - 1])) {
      end--;
    }
    if (end > start) {
      blocks.add(
        GuideTextBlock(
          text: raw.substring(start, end),
          start: start,
          end: end,
          line: line,
        ),
      );
    }
    i = j;
  }
  return blocks;
}

int _lastSpaceIndex(String raw, int start, int end) {
  for (var k = end - 1; k >= start; k--) {
    final c = raw[k];
    if (c == ' ' || c == '\t' || c == '\u3000') return k;
  }
  return -1;
}

/// 把选中的块从原文里移走（连同后面的空白/换行），返回剩下的原文。
String removeGuideBlocks(String raw, Iterable<GuideTextBlock> selected) {
  final list = selected
      .where((b) => b.start >= 0 && b.end <= raw.length && b.end > b.start)
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  if (list.isEmpty) return raw;
  final buf = StringBuffer();
  var cursor = 0;
  for (final b in list) {
    if (b.start < cursor) {
      if (b.end > cursor) cursor = b.end;
      continue;
    }
    buf.write(raw.substring(cursor, b.start));
    var end = b.end;
    while (end < raw.length && _isWhitespaceChar(raw[end])) {
      end++;
    }
    cursor = end;
  }
  if (cursor < raw.length) buf.write(raw.substring(cursor));
  var next = buf.toString();
  next = next.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  return next.trim();
}
