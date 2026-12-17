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

  test('설정이 없으면 실행에 필요한 옵션을 안내한다', () {
    expect(
      () => firebaseOptionsFromEnvironment(
        apiKey: '',
        appId: '',
        senderId: '',
        projectId: '',
        storageBucket: '',
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          '설정 안내',
          contains('--dart-define-from-file=../.env'),
        ),
      ),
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

  test('필수 설정이 있으면 Storage 버킷 없이 초기화 옵션을 구성한다', () {
    final options = firebaseOptionsFromEnvironment(
      apiKey: 'test-key',
      appId: 'test-app',
      senderId: '123',
      projectId: 'demo-project',
      storageBucket: '',
    );
    expect(options.apiKey, 'test-key');
    expect(options.appId, 'test-app');
    expect(options.messagingSenderId, '123');
    expect(options.projectId, 'demo-project');
    expect(options.storageBucket, isNull);
  });

  test('미설정 플랫폼에서 Android 설정을 사용하지 않는다', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(firebaseOptionsFromEnvironment, throwsUnsupportedError);
  });
}
