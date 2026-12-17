import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minifeed/firebase_config.dart';

void main() {
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('환경 설정이 없으면 Firebase 초기화에 Android 기본 설정을 사용한다', () {
    expect(
      firebaseOptionsFromEnvironment(
        apiKey: '',
        appId: '',
        senderId: '',
        projectId: '',
        storageBucket: '',
      ),
      isNull,
    );
  });

  test('일부 설정만 전달하면 누락된 항목을 알려준다', () {
    expect(
      () => firebaseOptionsFromEnvironment(
        apiKey: 'test-key',
        appId: '',
        senderId: '123',
        projectId: 'demo-project',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          '설정 안내',
          contains('FIREBASE_APP_ID'),
        ),
      ),
    );
  });

  test('기존 방식으로 전달한 설정은 그대로 사용한다', () {
    final options = firebaseOptionsFromEnvironment(
      apiKey: 'test-key',
      appId: 'test-app',
      senderId: '123',
      projectId: 'demo-project',
      storageBucket: '',
    );
    expect(options?.apiKey, 'test-key');
    expect(options?.appId, 'test-app');
    expect(options?.messagingSenderId, '123');
    expect(options?.projectId, 'demo-project');
    expect(options?.storageBucket, isNull);
  });

  test('미설정 플랫폼에서 Android 설정을 사용하지 않는다', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(firebaseOptionsFromEnvironment, throwsUnsupportedError);
  });
}
