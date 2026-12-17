import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Android 빌드에 전달한 설정으로 초기화한다. 실제 설정값은 소스에 두지 않는다.
FirebaseOptions firebaseOptionsFromEnvironment({
  String apiKey = const String.fromEnvironment('FIREBASE_API_KEY'),
  String appId = const String.fromEnvironment('FIREBASE_APP_ID'),
  String senderId = const String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  ),
  String projectId = const String.fromEnvironment('FIREBASE_PROJECT_ID'),
  String storageBucket = const String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
  ),
}) {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
    throw UnsupportedError('현재 Firebase 연결은 Android만 지원합니다.');
  }

  final missingKeys = <String>[
    if (apiKey.trim().isEmpty) 'FIREBASE_API_KEY',
    if (appId.trim().isEmpty) 'FIREBASE_APP_ID',
    if (senderId.trim().isEmpty) 'FIREBASE_MESSAGING_SENDER_ID',
    if (projectId.trim().isEmpty) 'FIREBASE_PROJECT_ID',
  ];
  if (missingKeys.isNotEmpty) {
    throw StateError(
      'Firebase 설정 누락: ${missingKeys.join(', ')}. '
      'README의 백엔드 설정을 확인하고 --dart-define-from-file=../.env 옵션으로 실행하세요.',
    );
  }

  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
    storageBucket: storageBucket.isEmpty ? null : storageBucket,
  );
}
