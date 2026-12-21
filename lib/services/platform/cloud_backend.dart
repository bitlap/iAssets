import 'dart:io';

import 'package:flutter/services.dart';

import 'google_drive_backend.dart';

/// 共用 CRDT 解决冲突；平台仅传输独立副本并提供稳定账号身份。
abstract class CloudBackend {
  static final CloudBackend instance = Platform.isAndroid
      ? GoogleDriveBackend()
      : const IcloudBackend();

  Future<String?> container();
  Future<String> accountIdentity(String container);
  Future<Object?> prepare();
  Future<String> deviceIdentity();
  Future<void> writeReplica(
    String name,
    String device,
    String content,
    String? account,
  );
  Future<String> readReplica(String name, String leaf, String account);
  Future<void> connect();
}

class IcloudBackend implements CloudBackend {
  const IcloudBackend();
  static const channel = MethodChannel('org.bitlap.assets/icloud');
  @override
  Future<String?> container() =>
      channel.invokeMethod<String>('getContainerUrl');
  @override
  Future<String> accountIdentity(String container) async {
    final value = await channel.invokeMethod<String>('getSyncAccountIdentity');
    if (value == null || value.isEmpty) {
      throw PlatformException(code: 'cloud_unavailable');
    }
    return value;
  }

  @override
  Future<Object?> prepare() => channel.invokeMethod<Object?>('prepareSync');
  @override
  Future<String> deviceIdentity() async {
    final value = await channel.invokeMethod<String>('getSyncDeviceIdentity');
    if (value == null) throw PlatformException(code: 'cloud_identity');
    return value;
  }

  @override
  Future<void> writeReplica(
    String name,
    String device,
    String content,
    String? account,
  ) => channel.invokeMethod('writeReplica', {
    'name': name,
    'device': device,
    'content': content,
    'account': account,
  });
  @override
  Future<String> readReplica(String name, String leaf, String account) async =>
      (await channel.invokeMethod<String>('readReplica', {
        'name': name,
        'leaf': leaf,
        'account': account,
      }))!;
  @override
  Future<void> connect() async {}
}
