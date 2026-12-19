import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 极简 ZIP 打包器（仅 store 不压缩）：
///  - JPEG 照片本身已压缩，store 模式体积几乎不变、打包极快；
///  - 不依赖任何第三方包，纯 dart:io，避免旧版 Flutter 的依赖兼容问题；
///  - 文件名用 UTF-8 标记（flag bit 11），中文路径不会乱码。
class ZipWriter {
  final RandomAccessFile _raf;
  int _offset = 0;
  final List<_ZipEntry> _entries = <_ZipEntry>[];

  ZipWriter._(this._raf);

  static Future<ZipWriter> create(String path) async {
    final file = File(path);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    final raf = await file.open(mode: FileMode.write);
    return ZipWriter._(raf);
  }

  static final List<int> _crcTable = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int crc32(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }

  static int _crcUpdate(int c, List<int> data) {
    for (final b in data) {
      c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return c;
  }

  static ByteData _localHeader({
    required int dosTime,
    required int dosDate,
    required int crc,
    required int size,
    required int nameLength,
  }) {
    final header = ByteData(30);
    header.setUint32(0, 0x04034b50, Endian.little); // 签名
    header.setUint16(4, 20, Endian.little); // 解压所需版本
    header.setUint16(6, 0x0800, Endian.little); // UTF-8 文件名
    header.setUint16(8, 0, Endian.little); // 压缩方式：store
    header.setUint16(10, dosTime, Endian.little);
    header.setUint16(12, dosDate, Endian.little);
    header.setUint32(14, crc, Endian.little);
    header.setUint32(18, size, Endian.little); // 压缩后大小
    header.setUint32(22, size, Endian.little); // 原始大小
    header.setUint16(26, nameLength, Endian.little);
    header.setUint16(28, 0, Endian.little); // extra 长度
    return header;
  }

  Future<void> addBytes(String entryName, List<int> data) async {
    final nameBytes = utf8.encode(entryName);
    final crc = crc32(data);
    final now = DateTime.now();
    final dosTime = (now.hour << 11) | (now.minute << 5) | (now.second ~/ 2);
    final dosDate = (((now.year - 1980).clamp(0, 127)) << 9) |
        (now.month << 5) |
        now.day;
    final offset = _offset;

    final header = _localHeader(
      dosTime: dosTime,
      dosDate: dosDate,
      crc: crc,
      size: data.length,
      nameLength: nameBytes.length,
    );
    await _raf.writeFrom(header.buffer.asUint8List());
    await _raf.writeFrom(nameBytes);
    await _raf.writeFrom(data);
    _offset += 30 + nameBytes.length + data.length;

    _entries.add(_ZipEntry(
      nameBytes: nameBytes,
      crc: crc,
      size: data.length,
      offset: offset,
      dosTime: dosTime,
      dosDate: dosDate,
    ));
  }

  /// 把文件流式写入 ZIP：边读边算 CRC 边写盘，不把整张照片读进内存。
  /// 本地文件头先写占位值，写完后再回填 CRC 与大小。
  Future<void> addFile(String entryName, File file) async {
    final nameBytes = utf8.encode(entryName);
    final now = DateTime.now();
    final dosTime = (now.hour << 11) | (now.minute << 5) | (now.second ~/ 2);
    final dosDate = (((now.year - 1980).clamp(0, 127)) << 9) |
        (now.month << 5) |
        now.day;
    final offset = _offset;

    final header = _localHeader(
      dosTime: dosTime,
      dosDate: dosDate,
      crc: 0,
      size: 0,
      nameLength: nameBytes.length,
    );
    await _raf.writeFrom(header.buffer.asUint8List());
    await _raf.writeFrom(nameBytes);

    var crc = 0xFFFFFFFF;
    var written = 0;
    await for (final chunk in file.openRead()) {
      crc = _crcUpdate(crc, chunk);
      await _raf.writeFrom(chunk);
      written += chunk.length;
    }
    final finalCrc = (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
    final dataEnd = offset + 30 + nameBytes.length + written;

    // 回填本地头里的 CRC、压缩大小、原始大小。
    final patch = ByteData(12);
    patch.setUint32(0, finalCrc, Endian.little);
    patch.setUint32(4, written, Endian.little);
    patch.setUint32(8, written, Endian.little);
    await _raf.setPosition(offset + 14);
    await _raf.writeFrom(patch.buffer.asUint8List());
    await _raf.setPosition(dataEnd);
    _offset = dataEnd;

    _entries.add(_ZipEntry(
      nameBytes: nameBytes,
      crc: finalCrc,
      size: written,
      offset: offset,
      dosTime: dosTime,
      dosDate: dosDate,
    ));
  }

  Future<void> finish() async {
    final cdStart = _offset;
    for (final e in _entries) {
      final header = ByteData(46);
      header.setUint32(0, 0x02014b50, Endian.little); // 中央目录签名
      header.setUint16(4, 20, Endian.little); // 制作版本
      header.setUint16(6, 20, Endian.little); // 解压所需版本
      header.setUint16(8, 0x0800, Endian.little); // UTF-8
      header.setUint16(10, 0, Endian.little); // store
      header.setUint16(12, e.dosTime, Endian.little);
      header.setUint16(14, e.dosDate, Endian.little);
      header.setUint32(16, e.crc, Endian.little);
      header.setUint32(20, e.size, Endian.little);
      header.setUint32(24, e.size, Endian.little);
      header.setUint16(28, e.nameBytes.length, Endian.little);
      header.setUint16(30, 0, Endian.little); // extra
      header.setUint16(32, 0, Endian.little); // comment
      header.setUint16(34, 0, Endian.little); // 起始磁盘
      header.setUint16(36, 0, Endian.little); // 内部属性
      header.setUint32(38, 0, Endian.little); // 外部属性
      header.setUint32(42, e.offset, Endian.little); // 本地头偏移

      await _raf.writeFrom(header.buffer.asUint8List());
      await _raf.writeFrom(e.nameBytes);
      _offset += 46 + e.nameBytes.length;
    }
    final cdSize = _offset - cdStart;

    // End of central directory（22 字节）。
    final eocd = ByteData(22);
    eocd.setUint32(0, 0x06054b50, Endian.little);
    eocd.setUint16(4, 0, Endian.little); // 当前磁盘号
    eocd.setUint16(6, 0, Endian.little); // 中央目录所在磁盘
    eocd.setUint16(8, _entries.length, Endian.little);
    eocd.setUint16(10, _entries.length, Endian.little);
    eocd.setUint32(12, cdSize, Endian.little);
    eocd.setUint32(16, cdStart, Endian.little);
    eocd.setUint16(20, 0, Endian.little); // 注释长度
    await _raf.writeFrom(eocd.buffer.asUint8List());
    _offset += 22;

    await _raf.flush();
    await _raf.close();
  }
}

class _ZipEntry {
  final List<int> nameBytes;
  final int crc;
  final int size;
  final int offset;
  final int dosTime;
  final int dosDate;

  const _ZipEntry({
    required this.nameBytes,
    required this.crc,
    required this.size,
    required this.offset,
    required this.dosTime,
    required this.dosDate,
  });
}
