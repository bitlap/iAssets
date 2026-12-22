import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../serde/replicated_document.dart';
import '../serde/storage_file_lock.dart';
import 'cloud_backend.dart';
import 'google_session.dart';

/// 内容寻址的不可变快照避免覆盖其他设备的离线修改。
/// 重试副本可安全合并；凭证、提醒和隐私偏好不进入 Drive。
class GoogleDriveBackend implements CloudBackend {
  GoogleDriveBackend({
    http.Client? client,
    GoogleSession? session,
    Future<Directory> Function()? supportDirectory,
  }) : _client = client ?? http.Client(),
       _session = session ?? GoogleSession.instance,
       _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;
  final Future<Directory> Function() _supportDirectory;

  static const names = {
    'stock_state.json',
    'asset_sync_state.json',
    'settings_sync_state.json',
    'profit_sync_state.json',
    'portfolio_history.json',
  };
  final http.Client _client;
  final GoogleSession _session;
  String? _root, _account;
  final Map<String, String> _remote = {};
  final Map<String, String> _owners = {};
  final Set<String> _knownContents = {};

  @override
  Future<void> connect() => _session.connect();

  Future<void> _guard(String? expected) async {
    await _session.initialize();
    final id = _session.accountId;
    if (id == null) throw PlatformException(code: 'cloud_sign_in_required');
    if (expected != null && expected != 'google:$id') {
      throw PlatformException(code: 'cloud_account_changed');
    }
  }

  Future<http.Response> _request(
    String method,
    Uri url, {
    String? body,
    String? contentType,
    String? account,
  }) async {
    final expected = account ?? _account;
    await _guard(expected);
    for (var attempt = 0; attempt < 2; attempt++) {
      final token = await _session.accessToken();
      final request = http.Request(method, url)
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $token';
      if (body != null) request.body = body;
      if (contentType != null) request.headers['Content-Type'] = contentType;
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(const Duration(seconds: 30)),
      ).timeout(const Duration(seconds: 30));
      await _guard(expected);
      if (response.statusCode == 401 && attempt == 0) {
        await _session.invalidate(token);
        continue;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        // 错误不得包含令牌、文件、邮箱或服务端正文。
        throw PlatformException(code: 'cloud_http_${response.statusCode}');
      }
      return response;
    }
    throw PlatformException(code: 'cloud_sign_in_required');
  }

  @override
  Future<String?> container() async {
    await _guard(null);
    _account = 'google:${_session.accountId}';
    final support = await _supportDirectory();
    // 用户确认合并前也必须隔离不同账号目录。
    _root = '${support.path}/drive/${storageFingerprint(_account)}';
    return _root;
  }

  @override
  Future<String> accountIdentity(String container) async {
    await _guard(_account);
    return _account!;
  }

  @override
  Future<Object?> prepare() async {
    await _guard(_account);
    if (_root == null) throw PlatformException(code: 'cloud_unavailable');
    final expected = _account!;
    final rootPath = _root!;
    final files = <Map<String, dynamic>>[];
    String? page;
    do {
      final response = await _request(
        'GET',
        Uri.https('www.googleapis.com', '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'pageSize': '1000',
          'q': "trashed = false and appProperties has { key='iassets' and value='replica-v1' }",
          'fields': 'nextPageToken,files(id,appProperties)',
          'pageToken': ?page,
        }),
        account: expected,
      );
      final data = jsonDecode(response.body) as Map;
      files.addAll((data['files'] as List).cast<Map<String, dynamic>>());
      page = data['nextPageToken'] as String?;
    } while (page != null);
    // 完整下载后才切换镜像，不能将部分下载误判为空云端并触发迁移。
    final staged = Directory('$rootPath.staging-${newStorageId()}');
    await staged.create(recursive: true);
    final index = <String, String>{};
    final owners = <String, String>{};
    final known = <String>{};
    try {
      for (final file in files) {
        final props = file['appProperties'] as Map;
        final name = props['name'];
        final digest = props['digest'];
        if (!names.contains(name) ||
            digest is! String ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
          throw const FormatException('Unsupported Drive replica');
        }
        final id = file['id'] as String;
        if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
          throw const FormatException('Invalid Drive id');
        }
        final content = await _request(
          'GET',
          Uri.https('www.googleapis.com', '/drive/v3/files/$id', {
            'alt': 'media',
          }),
          account: expected,
        );
        if (sha256.convert(content.bodyBytes).toString() != digest) {
          throw const FormatException('Incomplete Drive replica');
        }
        final leaf = '$id.json';
        final target = File('${staged.path}/$name.replicas/$leaf');
        await target.parent.create(recursive: true);
        await target.writeAsBytes(content.bodyBytes, flush: true);
        index['$name/$leaf'] = id;
        owners['$name/$leaf'] = props['device'] as String;
        known.add('$name/${props['device']}/$digest');
      }
      await _guard(expected);
      final root = Directory(rootPath);
      final previous = Directory('$rootPath.previous');
      if (await previous.exists()) await previous.delete(recursive: true);
      if (await root.exists()) await root.rename(previous.path);
      await staged.rename(root.path);
      _remote
        ..clear()
        ..addAll(index);
      _knownContents
        ..clear()
        ..addAll(known);
      _owners
        ..clear()
        ..addAll(owners);
      return {'pending': false};
    } finally {
      if (await staged.exists()) await staged.delete(recursive: true);
    }
  }

  @override
  Future<String> deviceIdentity() async {
    // Workmanager 的后台引擎没有 MainActivity；身份不能依赖前台通道。
    final directory = await _supportDirectory();
    await directory.create(recursive: true);
    final lock = await StorageFileLock.acquire(
      '${directory.path}/drive-device.lock',
    );
    try {
      final file = File('${directory.path}/drive-device-id');
      if (await file.exists()) {
        final id = await file.readAsString();
        if (!RegExp(r'^[a-zA-Z0-9_-]{16,128}$').hasMatch(id)) {
          throw PlatformException(code: 'cloud_identity');
        }
        return id;
      }
      final id = newStorageId();
      final pending = File('${file.path}.tmp');
      await pending.writeAsString(id, flush: true);
      await pending.rename(file.path);
      return id;
    } finally {
      lock.close();
    }
  }

  @override
  Future<String> readReplica(String name, String leaf, String account) async {
    await _guard(account);
    if (!names.contains(name) || !_remote.containsKey('$name/$leaf')) {
      throw PlatformException(code: 'cloud_unavailable');
    }
    return File('$_root/$name.replicas/$leaf').readAsString();
  }

  @override
  Future<void> writeReplica(
    String name,
    String device,
    String content,
    String? account,
  ) async {
    await _guard(account);
    if (!names.contains(name) || account == null) {
      throw PlatformException(code: 'cloud_account_changed');
    }
    final digest = sha256.convert(utf8.encode(content)).toString();
    if (_knownContents.contains('$name/$device/$digest')) return;
    final root = Directory(_root!);
    final marker = File('${root.path}/$name.$device.uploaded');
    if (await marker.exists() && await marker.readAsString() == digest) return;
    final boundary = 'iassets-${newStorageId()}';
    final metadata = jsonEncode({
      'name': '$name.$device.$digest.json',
      'parents': ['appDataFolder'],
      'appProperties': {
        'iassets': 'replica-v1',
        'name': name,
        'device': device,
        'digest': digest,
      },
    });
    final uploaded = await _request(
      'POST',
      Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': 'id',
      }),
      contentType: 'multipart/related; boundary=$boundary',
      account: account,
      body:
          '--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$content\r\n--$boundary--\r\n',
    );
    await _guard(account);
    final id = (jsonDecode(uploaded.body) as Map)['id'] as String;
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw const FormatException('Invalid Drive id');
    }
    final confirmed = await _request(
      'GET',
      Uri.https('www.googleapis.com', '/drive/v3/files/$id', {'alt': 'media'}),
      account: account,
    );
    if (sha256.convert(confirmed.bodyBytes).toString() != digest) {
      throw const FormatException('Incomplete Drive upload');
    }
    final leaf = '$id.json';
    final local = File('${root.path}/$name.replicas/$leaf');
    await local.parent.create(recursive: true);
    await local.writeAsBytes(confirmed.bodyBytes, flush: true);
    _remote['$name/$leaf'] = id;
    _owners['$name/$leaf'] = device;
    _knownContents.add('$name/$device/$digest');
    await marker.writeAsString(digest, flush: true);
    // 独立回读后，只清理同设备且被新文档完整包含的副本；保留并发及其他设备副本。
    for (final key in _owners.keys.toList()) {
      if (_owners[key] != device ||
          !key.startsWith('$name/') ||
          key == '$name/$leaf') {
        continue;
      }
      try {
        final old = File(
          '${root.path}/$name.replicas/${key.substring(name.length + 1)}',
        );
        final current = ReplicatedDocument.fromJson(
          ((jsonDecode(content) as Map)['payload'] as Map)
              .cast<String, dynamic>(),
        );
        final previous = ReplicatedDocument.fromJson(
          ((jsonDecode(await old.readAsString()) as Map)['payload'] as Map)
              .cast<String, dynamic>(),
        );
        if (storageFingerprint(
              current.merge(previous).toJson(includePending: false),
            ) !=
            storageFingerprint(current.toJson(includePending: false))) {
          continue;
        }
        await _request(
          'DELETE',
          Uri.https('www.googleapis.com', '/drive/v3/files/${_remote[key]}'),
          account: account,
        );
        _remote.remove(key);
        _owners.remove(key);
        await old.delete();
      } catch (_) {
        // 清理失败保留重复副本，不影响已经确认的上传。
      }
    }
  }
}
