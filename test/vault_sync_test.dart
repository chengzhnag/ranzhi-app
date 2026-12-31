import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranzhi_app/core/crypto/key_derivation.dart';
import 'package:ranzhi_app/core/storage/vault_cipher.dart';
import 'package:ranzhi_app/core/storage/vault_database.dart';
import 'package:ranzhi_app/features/password_vault/data/vault_entry.dart';
import 'package:ranzhi_app/features/sync/data/sync_config.dart';
import 'package:ranzhi_app/features/sync/data/sync_repository.dart';
import 'package:ranzhi_app/features/sync/data/webdav_client.dart';

/// 内存版 WebDAV 客户端：不触发任何真实网络请求。
class _FakeWebDavClient extends WebDavClient {
  final Map<String, Uint8List> files = {};
  final Map<String, String> etags = {};
  int _etagSeq = 0;

  _FakeWebDavClient()
      : super(baseUrl: 'https://dav.example.test', username: 'u', password: 'p');

  @override
  Future<void> ensureDirectory(String remotePath) async {}

  @override
  Future<String?> fetchEtag(String remotePath) async => etags[remotePath];

  @override
  Future<String?> upload(
    String remotePath,
    List<int> bytes, {
    String? ifMatch,
  }) async {
    if (ifMatch != null && etags[remotePath] != ifMatch) {
      throw const EtagConflictException();
    }
    files[remotePath] = Uint8List.fromList(bytes);
    etags[remotePath] = 'etag-${++_etagSeq}';
    return etags[remotePath];
  }

  @override
  Future<List<int>?> download(String remotePath) async => files[remotePath];

  @override
  Future<void> delete(String remotePath) async {
    files.remove(remotePath);
    etags.remove(remotePath);
  }

  @override
  void close() {}
}

class _MemorySyncStateStore implements SyncStateStore {
  final Map<String, String> etags = {};
  final Map<String, DateTime> times = {};
  List<int>? salt;

  @override
  Future<String?> readEtag(String path) async => etags[path];

  @override
  Future<DateTime?> readSyncTime(String path) async => times[path];

  @override
  Future<void> saveState(String path, String etag) async {
    etags[path] = etag;
    times[path] = DateTime.now();
  }

  @override
  Future<List<int>?> readLocalSalt() async => salt;
}

const _remotePath = 'ranzhi/vault.db';
const _masterPassword = 'Ranzhi-Str0ng-Master!';

String _deriveKey(String password, List<int> salt) =>
    KeyDerivation.deriveBase64(password, Uint8List.fromList(salt));

Uint8List _salt(int seed) =>
    Uint8List.fromList(List<int>.generate(16, (i) => (i * 13 + seed) % 256));

SyncRepository _makeRepo(
  VaultDatabase database,
  _FakeWebDavClient client,
  _MemorySyncStateStore state,
) {
  return SyncRepository(
    config: const SyncConfig(
      serverUrl: 'https://dav.example.test',
      username: 'u',
      password: 'p',
      remotePath: _remotePath,
    ),
    database: database,
    client: client,
    stateStore: state,
  );
}

Future<ConflictChoice> _neverConflict() async => ConflictChoice.cancel;

VaultEntry _entry(String title) => VaultEntry(
      title: title,
      username: 'user@$title.test',
      password: 'pwd-$title',
      createdAt: 1700000000000,
      updatedAt: 1700000000000,
    );

bool _containsUtf8(List<int> bytes, String text) {
  final needle = utf8.encode(text);
  for (int i = 0; i <= bytes.length - needle.length; i++) {
    var ok = true;
    for (int j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

void main() {
  late Directory tempDir;
  late List<String> dbPaths;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ranzhi_vault_sync_');
    dbPaths = [];
  });

  tearDown(() async {
    for (final path in dbPaths) {
      final file = File(path);
      if (await file.exists()) await file.delete();
      for (final suffix in ['.tmp', '.sync_tmp', '.sync_bak']) {
        final extra = File('$path$suffix');
        if (await extra.exists()) await extra.delete();
      }
    }
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<VaultDatabase> _newDevice(String name) async {
    final path = '${tempDir.path}/$name-vault.db';
    dbPaths.add(path);
    return VaultDatabase(dbPathOverride: path);
  }

  test('首次同步上传带盐的 RZS1 文件，主密码与 dbKey 不上传', () async {
    final salt = _salt(1);
    final dbKey = _deriveKey(_masterPassword, salt);
    final db = await _newDevice('a');
    await db.open(dbKey);
    await db.save([_entry('微信'), _entry('邮箱')]);

    final client = _FakeWebDavClient();
    final state = _MemorySyncStateStore()..salt = salt;
    final repo = _makeRepo(db, client, state);
    final result = await repo.sync(
      dbKey: dbKey,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repo.close();
    await db.close();

    expect(result.success, isTrue);
    expect(result.decision, SyncDecision.upload);
    final uploaded = client.files[_remotePath]!;
    expect(uploaded.sublist(0, 4), VaultCipher.syncMagic);
    expect(uploaded.sublist(4, 20), salt);
    // 云端文件不含主密码或 dbKey 明文。
    expect(_containsUtf8(uploaded, _masterPassword), isFalse);
    expect(_containsUtf8(uploaded, dbKey), isFalse);
    final envelope = VaultCipher.unwrapSync(uploaded)!;
    expect(VaultCipher.decrypt(envelope.vaultBytes, dbKey), contains('微信'));
  });

  test('换机 / 重装后用同一主密码直接从 WebDAV 同步恢复', () async {
    // 设备 A：上传带 A 盐的云端文件。
    final saltA = _salt(1);
    final keyA = _deriveKey(_masterPassword, saltA);
    final dbA = await _newDevice('a');
    await dbA.open(keyA);
    await dbA.save([_entry('微信'), _entry('银行卡')]);
    final client = _FakeWebDavClient();
    final repoA = _makeRepo(dbA, client, _MemorySyncStateStore()..salt = saltA);
    expect(
      (await repoA.sync(
        dbKey: keyA,
        masterPassword: _masterPassword,
        resolveConflict: _neverConflict,
      )).success,
      isTrue,
    );
    repoA.close();
    await dbA.close();

    // 设备 B：全新安装，随机盐与 dbKey 完全不同，本地为空。
    final saltB = _salt(77);
    final keyB = _deriveKey(_masterPassword, saltB);
    expect(keyB, isNot(keyA));
    final dbB = await _newDevice('b');
    await dbB.open(keyB);
    expect(dbB.entries, isEmpty);

    final stateB = _MemorySyncStateStore()..salt = saltB;
    final repoB = _makeRepo(dbB, client, stateB);
    final result = await repoB.sync(
      dbKey: keyB,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repoB.close();

    expect(result.success, isTrue, reason: result.message);
    expect(result.decision, SyncDecision.download);
    expect(dbB.entries.map((e) => e.title).toList(), ['微信', '银行卡']);
    // 本地文件已用设备 B 自己的密钥重新加密，后续解锁与上传都正常。
    final localBytes = await File(await dbB.dbFilePath).readAsBytes();
    expect(localBytes.sublist(0, 4), [0x52, 0x5A, 0x56, 0x31]);
    expect(VaultCipher.decrypt(localBytes, keyB), contains('银行卡'));
    await dbB.close();

    // 设备 B 再改一笔上传，云端文件换成 B 的盐。
    await dbB.open(keyB);
    stateB.times[_remotePath] =
        DateTime.now().subtract(const Duration(seconds: 3));
    await dbB.save([...dbB.entries, _entry('社保')]);
    final repoB2 = _makeRepo(dbB, client, stateB);
    expect(
      (await repoB2.sync(
        dbKey: keyB,
        masterPassword: _masterPassword,
        resolveConflict: _neverConflict,
      )).decision,
      SyncDecision.upload,
    );
    repoB2.close();
    await dbB.close();
    expect(client.files[_remotePath]!.sublist(4, 20), saltB);
  });

  test('主密码错误时拒绝覆盖本地数据', () async {
    final saltA = _salt(1);
    final keyA = _deriveKey(_masterPassword, saltA);
    final dbA = await _newDevice('a');
    await dbA.open(keyA);
    await dbA.save([_entry('微信')]);
    final client = _FakeWebDavClient();
    final repoA = _makeRepo(dbA, client, _MemorySyncStateStore()..salt = saltA);
    await repoA.sync(
      dbKey: keyA,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repoA.close();
    await dbA.close();

    final saltB = _salt(9);
    final keyB = _deriveKey(_masterPassword, saltB);
    final dbB = await _newDevice('b');
    await dbB.open(keyB);
    await dbB.save([_entry('本机原有')]);
    final repoB = _makeRepo(dbB, client, _MemorySyncStateStore()..salt = saltB);
    final result = await repoB.sync(
      dbKey: keyB,
      masterPassword: 'wrong-master-password',
      resolveConflict: _neverConflict,
    );
    repoB.close();

    expect(result.success, isFalse);
    expect(result.message, contains('无法用当前主密码解开'));
    expect(dbB.entries.map((e) => e.title).toList(), ['本机原有']);
    await dbB.close();
  });

  test('旧版无盐 RZV1 云端文件在同机仍可下载恢复', () async {
    final salt = _salt(3);
    final key = _deriveKey(_masterPassword, salt);
    final db = await _newDevice('legacy');
    await db.open(key);
    await db.save([_entry('旧版记录')]);
    final client = _FakeWebDavClient();
    client.files[_remotePath] = Uint8List.fromList(
      await File(await db.dbFilePath).readAsBytes(),
    );
    client.etags[_remotePath] = 'legacy-etag';
    await db.save([]);

    final repo = _makeRepo(db, client, _MemorySyncStateStore()..salt = salt);
    final result = await repo.sync(
      dbKey: key,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repo.close();

    expect(result.success, isTrue);
    expect(result.decision, SyncDecision.download);
    expect(db.entries.map((e) => e.title).toList(), ['旧版记录']);
    // 下载恢复后顺手把云端旧文件升级为带盐格式。
    final after = VaultCipher.unwrapSync(client.files[_remotePath]!);
    expect(after, isNotNull);
    expect(after!.hasSalt, isTrue);
    await db.close();
  });

  test('旧版已同步过的文件再次同步会自动升级为带盐格式，而非提示已是最新', () async {
    final saltA = _salt(3);
    final keyA = _deriveKey(_masterPassword, saltA);
    final dbA = await _newDevice('legacy-upgrade');
    await dbA.open(keyA);
    await dbA.save([_entry('微信'), _entry('银行卡')]);

    // 模拟方案 A 之前上传的旧版无盐 RZV1 文件，且 ETag 与本地基线一致。
    final client = _FakeWebDavClient();
    client.files[_remotePath] = Uint8List.fromList(
      await File(await dbA.dbFilePath).readAsBytes(),
    );
    client.etags[_remotePath] = 'legacy-etag';
    final stateA = _MemorySyncStateStore()
      ..salt = saltA
      ..etags[_remotePath] = 'legacy-etag'
      ..times[_remotePath] = DateTime.now().add(const Duration(seconds: 20));

    final repoA = _makeRepo(dbA, client, stateA);
    final first = await repoA.sync(
      dbKey: keyA,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    expect(first.success, isTrue);
    expect(first.message, contains('升级'));
    final upgraded = VaultCipher.unwrapSync(client.files[_remotePath]!);
    expect(upgraded, isNotNull);
    expect(upgraded!.hasSalt, isTrue);
    expect(upgraded.salt, saltA);
    expect(upgraded.vaultBytes.toList(), client.files[_remotePath]!.skip(20).toList());
    expect(client.etags[_remotePath], isNot('legacy-etag'));

    // 第二次同步不再需要升级，回到「已是最新」。
    final second = await repoA.sync(
      dbKey: keyA,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    expect(second.decision, SyncDecision.upToDate);
    expect(second.message, contains('已是最新'));
    repoA.close();

    // 换机后仅凭原主密码即可从云端恢复这两条记录。
    final saltB = _salt(77);
    final keyB = _deriveKey(_masterPassword, saltB);
    final dbB = await _newDevice('restored');
    await dbB.open(keyB);
    final repoB = _makeRepo(dbB, client, _MemorySyncStateStore()..salt = saltB);
    final restore = await repoB.sync(
      dbKey: keyB,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repoB.close();
    expect(restore.success, isTrue);
    expect(restore.decision, SyncDecision.download);
    expect(dbB.entries.map((e) => e.title).toList(), ['微信', '银行卡']);
    await dbA.close();
    await dbB.close();
  });

  test('无主密码（指纹解锁）遇到跨设备云端文件时给出明确提示', () async {
    final saltA = _salt(1);
    final keyA = _deriveKey(_masterPassword, saltA);
    final dbA = await _newDevice('a');
    await dbA.open(keyA);
    await dbA.save([_entry('微信')]);
    final client = _FakeWebDavClient();
    final repoA = _makeRepo(dbA, client, _MemorySyncStateStore()..salt = saltA);
    await repoA.sync(
      dbKey: keyA,
      masterPassword: _masterPassword,
      resolveConflict: _neverConflict,
    );
    repoA.close();
    await dbA.close();

    final saltB = _salt(55);
    final keyB = _deriveKey(_masterPassword, saltB);
    final dbB = await _newDevice('b');
    await dbB.open(keyB);
    await dbB.save([_entry('本机原有')]);
    final repoB = _makeRepo(dbB, client, _MemorySyncStateStore()..salt = saltB);
    final result = await repoB.sync(
      dbKey: keyB,
      masterPassword: null,
      resolveConflict: _neverConflict,
    );
    repoB.close();

    expect(result.success, isFalse);
    expect(result.message, contains('请先用主密码解锁'));
    expect(dbB.entries.map((e) => e.title).toList(), ['本机原有']);
    await dbB.close();
  });
}
