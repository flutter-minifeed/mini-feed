import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// 설정을 따로 전달하지 않으면 FlutterFire가 Android의 기본 앱을 사용한다.
/// 기본 앱은 Google Services 플러그인이 google-services.json으로 구성한다.
FirebaseOptions? firebaseOptionsFromEnvironment({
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

  if (apiKey.isEmpty &&
      appId.isEmpty &&
      senderId.isEmpty &&
      projectId.isEmpty &&
      storageBucket.isEmpty) {
    return null;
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
      '전달한 Firebase 설정을 모두 채우거나 생략해 Android 기본 설정을 사용하세요.',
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
