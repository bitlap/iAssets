import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_sign_in_android/google_sign_in_android.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:path_provider/path_provider.dart';

/// 不保存密码或 OAuth 令牌；仅在用户主动开启同步时允许显示授权界面。
class GoogleSession {
  GoogleSession._();
  static final instance = GoogleSession._();
  static const clientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static const scope = 'https://www.googleapis.com/auth/drive.appdata';
  final GoogleSignInAndroid _auth = GoogleSignInAndroid();
  Future<void>? _initializing;
  GoogleSignInUserData? _user;

  bool get configured => clientId.endsWith('.apps.googleusercontent.com');
  String? get accountId => _user?.id;

  Future<File> _accountFile() async => File(
    '${(await getApplicationSupportDirectory()).path}/google-account.json',
  );

  Future<void> initialize() => _initializing ??= () async {
    if (!configured) throw PlatformException(code: 'cloud_not_configured');
    await _auth.init(const InitParameters(serverClientId: clientId));
    final file = await _accountFile();
    if (await file.exists()) {
      final value = jsonDecode(await file.readAsString()) as Map;
      _user = GoogleSignInUserData(
        email: value['email'] as String,
        id: value['id'] as String,
      );
    }
  }();

  Future<void> connect() async {
    await initialize();
    final result = await _auth.authenticate(
      const AuthenticateParameters(scopeHint: [scope]),
    );
    _user = result.user;
    await accessToken(prompt: true);
    final file = await _accountFile();
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(
      jsonEncode({'id': _user!.id, 'email': _user!.email}),
      flush: true,
    );
    await pending.rename(file.path);
  }

  Future<String> accessToken({bool prompt = false}) async {
    await initialize();
    final user = _user;
    if (user == null) throw PlatformException(code: 'cloud_sign_in_required');
    final token = await _auth.clientAuthorizationTokensForScopes(
      ClientAuthorizationTokensForScopesParameters(
        request: AuthorizationRequestDetails(
          scopes: const [scope],
          userId: user.id,
          email: user.email,
          promptIfUnauthorized: prompt,
        ),
      ),
    );
    if (token == null || token.accessToken.isEmpty) {
      throw PlatformException(code: 'cloud_sign_in_required');
    }
    return token.accessToken;
  }

  Future<void> invalidate(String token) => _auth.clearAuthorizationToken(
    ClearAuthorizationTokenParams(accessToken: token),
  );
}
