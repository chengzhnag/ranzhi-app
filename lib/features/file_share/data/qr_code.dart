/// 轻量二维码生成器（字节模式、纠错等级 M、版本 1–10）。
/// 只用于把局域网访问地址画到屏幕上，避免为一个小功能引入第三方依赖。
/// 版本 1–10 最多可容纳 213 字节，足够放局域网地址与提示文字。
class QrCode {
  final int version;

  /// 矩阵边长（不含四周留白），等于 17 + 4 * version。
  final int size;

  /// [y][x] 为 true 表示黑块。
  final List<List<bool>> modules;

  const QrCode._({
    required this.version,
    required this.size,
    required this.modules,
  });

  bool isDark(int x, int y) => modules[y][x];

  /// 把一段文本编码成二维码。文本按 UTF-8 字节写入。
  factory QrCode.encodeText(String text) {
    final bytes = _utf8Encode(text);
    final version = _pickVersion(bytes.length);
    final spec = _versionSpecs[version]!;
    final dataCapacity = spec.fold<int>(0, (sum, g) => sum + g[0] * g[1]);
    final capacityBits = dataCapacity * 8;
    final countBits = version <= 9 ? 8 : 16;

    // 1. 组装比特流：模式指示符(0100) + 字符计数 + 数据 + 结束符 + 补齐。
    final bits = <int>[];
    void appendBits(int value, int length) {
      for (var i = length - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    appendBits(0x4, 4);
    appendBits(bytes.length, countBits);
    for (final b in bytes) {
      appendBits(b, 8);
    }
    final terminator = capacityBits - bits.length;
    for (var i = 0; i < terminator && i < 4; i++) {
      bits.add(0);
    }
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final dataCodewords = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var b = 0;
      for (var j = 0; j < 8; j++) {
        b = (b << 1) | bits[i + j];
      }
      dataCodewords.add(b);
    }
    var padToggle = false;
    while (dataCodewords.length < dataCapacity) {
      dataCodewords.add(padToggle ? 0x11 : 0xEC);
      padToggle = !padToggle;
    }

    // 2. 分块并计算 Reed-Solomon 纠错码。
    final dataBlocks = <List<int>>[];
    final eccBlocks = <List<int>>[];
    var eccLen = 0;
    var offset = 0;
    for (final group in spec) {
      final blockCount = group[0];
      final dataLen = group[1];
      eccLen = group[2];
      for (var i = 0; i < blockCount; i++) {
        final block = dataCodewords.sublist(offset, offset + dataLen);
        offset += dataLen;
        dataBlocks.add(block);
        eccBlocks.add(_rsRemainder(block, eccLen));
      }
    }

    // 3. 按块交错排列数据码与纠错码。
    final codewords = <int>[];
    var maxDataLen = 0;
    for (final b in dataBlocks) {
      if (b.length > maxDataLen) maxDataLen = b.length;
    }
    for (var i = 0; i < maxDataLen; i++) {
      for (final b in dataBlocks) {
        if (i < b.length) codewords.add(b[i]);
      }
    }
    for (var i = 0; i < eccLen; i++) {
      for (final b in eccBlocks) {
        codewords.add(b[i]);
      }
    }

    // 4. 画功能图形、填入数据，再选最优掩码。
    final size = 17 + 4 * version;
    final modules = List<List<bool>>.generate(
      size,
      (_) => List<bool>.filled(size, false, growable: false),
      growable: false,
    );
    final isFunc = List<List<bool>>.generate(
      size,
      (_) => List<bool>.filled(size, false, growable: false),
      growable: false,
    );

    void setFunc(int x, int y, bool dark) {
      if (x < 0 || x >= size || y < 0 || y >= size) return;
      modules[y][x] = dark;
      isFunc[y][x] = true;
    }

    // 定位/定时/校正图形与格式区。
    for (var i = 0; i < size; i++) {
      setFunc(6, i, i % 2 == 0);
      setFunc(i, 6, i % 2 == 0);
    }
    void drawFinder(int cx, int cy) {
      for (var dy = -4; dy <= 4; dy++) {
        for (var dx = -4; dx <= 4; dx++) {
          final dist = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
          setFunc(cx + dx, cy + dy, dist != 2 && dist != 4);
        }
      }
    }

    drawFinder(3, 3);
    drawFinder(size - 4, 3);
    drawFinder(3, size - 4);

    final align = _alignmentPositions[version]!;
    for (var i = 0; i < align.length; i++) {
      for (var j = 0; j < align.length; j++) {
        final skipCorner = (i == 0 && j == 0) ||
            (i == 0 && j == align.length - 1) ||
            (i == align.length - 1 && j == 0);
        if (skipCorner) continue;
        final cx = align[i];
        final cy = align[j];
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final dist = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
            setFunc(cx + dx, cy + dy, dist != 1);
          }
        }
      }
    }

    void drawFormatBits(int mask) {
      final data = mask; // 纠错等级 M 的格式位为 00。
      var rem = data;
      for (var i = 0; i < 10; i++) {
        rem = (rem << 1) ^ ((rem >> 9) * 0x537);
      }
      final format = ((data << 10) | rem) ^ 0x5412;
      bool bit(int i) => ((format >> i) & 1) != 0;
      for (var i = 0; i <= 5; i++) {
        setFunc(8, i, bit(i));
      }
      setFunc(8, 7, bit(6));
      setFunc(8, 8, bit(7));
      setFunc(7, 8, bit(8));
      for (var i = 9; i < 15; i++) {
        setFunc(14 - i, 8, bit(i));
      }
      for (var i = 0; i < 8; i++) {
        setFunc(size - 1 - i, 8, bit(i));
      }
      for (var i = 8; i < 15; i++) {
        setFunc(8, size - 15 + i, bit(i));
      }
      setFunc(8, size - 8, true);
    }

    // 先占位写入一份格式位，标记这些模块属于功能图形。
    drawFormatBits(0);

    if (version >= 7) {
      var rem = version;
      for (var i = 0; i < 12; i++) {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
      }
      final vbits = (version << 12) | rem;
      for (var i = 0; i < 18; i++) {
        final dark = ((vbits >> i) & 1) != 0;
        final a = size - 11 + i % 3;
        final b = i ~/ 3;
        setFunc(a, b, dark);
        setFunc(b, a, dark);
      }
    }

    // 数据区按蛇形两列一组填入。
    final totalBits = codewords.length * 8;
    var bitIndex = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final x = right - j;
          final upward = ((right + 1) & 2) == 0;
          final y = upward ? size - 1 - vert : vert;
          if (!isFunc[y][x] && bitIndex < totalBits) {
            final byte = codewords[bitIndex >> 3];
            modules[y][x] = ((byte >> (7 - (bitIndex & 7))) & 1) != 0;
            bitIndex++;
          }
        }
      }
    }

    bool maskApplies(int mask, int x, int y) {
      switch (mask) {
        case 0:
          return (x + y) % 2 == 0;
        case 1:
          return y % 2 == 0;
        case 2:
          return x % 3 == 0;
        case 3:
          return (x + y) % 3 == 0;
        case 4:
          return ((x ~/ 3) + (y ~/ 2)) % 2 == 0;
        case 5:
          return (x * y) % 2 + (x * y) % 3 == 0;
        case 6:
          return ((x * y) % 2 + (x * y) % 3) % 2 == 0;
        default:
          return ((x + y) % 2 + (x * y) % 3) % 2 == 0;
      }
    }

    List<List<bool>> applyMask(int mask) {
      final out = List<List<bool>>.generate(
        size,
        (y) => List<bool>.generate(
          size,
          (x) => isFunc[y][x] ? modules[y][x] : modules[y][x] ^ maskApplies(mask, x, y),
          growable: false,
        ),
        growable: false,
      );
      return out;
    }

    var bestMask = 0;
    var bestScore = 1 << 30;
    var best = modules;
    for (var mask = 0; mask < 8; mask++) {
      final candidate = applyMask(mask);
      final score = _penalty(candidate, size);
      if (score < bestScore) {
        bestScore = score;
        bestMask = mask;
        best = candidate;
      }
    }

    // 用最终矩阵重画格式位（格式位所在位置是功能模块，不受掩码影响）。
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        modules[y][x] = best[y][x];
      }
    }
    drawFormatBits(bestMask);

    return QrCode._(
      version: version,
      size: size,
      modules: modules,
    );
  }
}

// ── 版本与纠错参数（纠错等级 M）──────────────────────────────────────────

/// 每个版本的分块规格：group = [块数, 每块数据码字数, 每块纠错码字数]。
const Map<int, List<List<int>>> _versionSpecs = {
  1: [
    [1, 16, 10]
  ],
  2: [
    [1, 28, 16]
  ],
  3: [
    [1, 44, 26]
  ],
  4: [
    [2, 32, 18]
  ],
  5: [
    [2, 43, 24]
  ],
  6: [
    [4, 27, 16]
  ],
  7: [
    [4, 31, 18]
  ],
  8: [
    [2, 38, 22],
    [2, 39, 22]
  ],
  9: [
    [3, 36, 22],
    [2, 37, 22]
  ],
  10: [
    [4, 43, 26],
    [1, 44, 26]
  ],
};

const Map<int, List<int>> _alignmentPositions = {
  1: [],
  2: [6, 18],
  3: [6, 22],
  4: [6, 26],
  5: [6, 30],
  6: [6, 34],
  7: [6, 22, 38],
  8: [6, 24, 42],
  9: [6, 26, 46],
  10: [6, 28, 50],
};

int _pickVersion(int byteLength) {
  for (var v = 1; v <= 10; v++) {
    final spec = _versionSpecs[v]!;
    final dataCapacity = spec.fold<int>(0, (sum, g) => sum + g[0] * g[1]);
    final countBits = v <= 9 ? 8 : 16;
    final needBits = 4 + countBits + byteLength * 8;
    if (needBits <= dataCapacity * 8) return v;
  }
  throw ArgumentError('文本过长，无法生成二维码');
}

List<int> _utf8Encode(String text) {
  final out = <int>[];
  for (final rune in text.runes) {
    if (rune <= 0x7F) {
      out.add(rune);
    } else if (rune <= 0x7FF) {
      out.add(0xC0 | (rune >> 6));
      out.add(0x80 | (rune & 0x3F));
    } else if (rune <= 0xFFFF) {
      out.add(0xE0 | (rune >> 12));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    } else {
      out.add(0xF0 | (rune >> 18));
      out.add(0x80 | ((rune >> 12) & 0x3F));
      out.add(0x80 | ((rune >> 6) & 0x3F));
      out.add(0x80 | (rune & 0x3F));
    }
  }
  return out;
}

// ── GF(256) 与 Reed-Solomon ──────────────────────────────────────────────

final List<int> _gfExp = _buildGfExp();
final List<int> _gfLog = _buildGfLog();

List<int> _buildGfExp() {
  final exp = List<int>.filled(512, 0);
  var x = 1;
  for (var i = 0; i < 255; i++) {
    exp[i] = x;
    x <<= 1;
    if ((x & 0x100) != 0) x ^= 0x11D;
  }
  for (var i = 255; i < 512; i++) {
    exp[i] = exp[i - 255];
  }
  return exp;
}

List<int> _buildGfLog() {
  final log = List<int>.filled(256, 0);
  for (var i = 0; i < 255; i++) {
    log[_gfExp[i]] = i;
  }
  return log;
}

int _gfMul(int a, int b) {
  if (a == 0 || b == 0) return 0;
  return _gfExp[_gfLog[a] + _gfLog[b]];
}

List<int> _rsRemainder(List<int> data, int degree) {
  // 生成多项式 ∏(x - α^i)，系数按最高次在前排列，首项为 1。
  var gen = <int>[1];
  for (var i = 0; i < degree; i++) {
    final root = _gfExp[i];
    final next = List<int>.filled(gen.length + 1, 0);
    for (var j = 0; j < gen.length; j++) {
      next[j] ^= gen[j];
      next[j + 1] ^= _gfMul(gen[j], root);
    }
    gen = next;
  }
  final res = List<int>.filled(degree, 0);
  for (final b in data) {
    final factor = b ^ res[0];
    for (var i = 0; i < degree - 1; i++) {
      res[i] = res[i + 1];
    }
    res[degree - 1] = 0;
    for (var i = 0; i < degree; i++) {
      res[i] ^= _gfMul(gen[i + 1], factor);
    }
  }
  return res;
}

// ── 掩码评分 ─────────────────────────────────────────────────────────────

int _penalty(List<List<bool>> m, int size) {
  var score = 0;

  // 规则 1：同色连续 5 个以上。
  for (var y = 0; y < size; y++) {
    var runColor = m[y][0];
    var runLen = 1;
    for (var x = 1; x < size; x++) {
      if (m[y][x] == runColor) {
        runLen++;
        if (runLen == 5) score += 3;
        if (runLen > 5) score += 1;
      } else {
        runColor = m[y][x];
        runLen = 1;
      }
    }
  }
  for (var x = 0; x < size; x++) {
    var runColor = m[0][x];
    var runLen = 1;
    for (var y = 1; y < size; y++) {
      if (m[y][x] == runColor) {
        runLen++;
        if (runLen == 5) score += 3;
        if (runLen > 5) score += 1;
      } else {
        runColor = m[y][x];
        runLen = 1;
      }
    }
  }

  // 规则 2：2×2 同色块。
  for (var y = 0; y < size - 1; y++) {
    for (var x = 0; x < size - 1; x++) {
      final c = m[y][x];
      if (c == m[y][x + 1] && c == m[y + 1][x] && c == m[y + 1][x + 1]) {
        score += 3;
      }
    }
  }

  // 规则 3：类似定位图形的 1:1:3:1:1 序列（带 4 个浅色）。
  const patternA = [true, false, true, true, true, false, true, false, false, false, false];
  const patternB = [false, false, false, false, true, false, true, true, true, false, true];

  bool matches(List<bool> seq, List<bool> pattern, int start) {
    for (var i = 0; i < pattern.length; i++) {
      if (seq[start + i] != pattern[i]) return false;
    }
    return true;
  }

  for (var y = 0; y < size; y++) {
    final row = m[y];
    for (var x = 0; x <= size - 11; x++) {
      if (matches(row, patternA, x) || matches(row, patternB, x)) {
        score += 40;
      }
    }
  }
  for (var x = 0; x < size; x++) {
    final col = List<bool>.generate(size, (y) => m[y][x]);
    for (var y = 0; y <= size - 11; y++) {
      if (matches(col, patternA, y) || matches(col, patternB, y)) {
        score += 40;
      }
    }
  }

  // 规则 4：黑块占比偏离 50%。
  var dark = 0;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (m[y][x]) dark++;
    }
  }
  final percent = dark * 100 ~/ (size * size);
  score += ((percent - 50).abs() ~/ 5) * 10;
  return score;
}
