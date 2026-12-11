# MP3 제출 ZIP 재현 기록

## 예비 압축 결과

2026-12-11에 `main`의 `8d51f6f`로 임시 ZIP을 만들고 빈 폴더에 풀었다. 압축 데이터의 무결성 검사를 통과했고 파일 172개가 풀렸다. 루트에 `app/`, `README.md`, `GUIDELINES.md`, `.env.example`, `screenshots/`가 있었다. README의 새 Firebase 프로젝트 설정에 필요한 `firestore.rules`도 포함했다.

`.env.example`의 설정 키 5개는 모두 빈 값이었다. 압축을 푼 파일 목록에서 실제 `.env`, `google-services.json`, `local.properties`, 서명 키 파일, 빌드 캐시와 팀 내부 문서 경로는 발견되지 않았다. 최종본의 소스·이미지와 이력에 민감정보가 있는지는 별도 점검 항목이다.

예비 ZIP에는 원본 학습 데이터가 없다. `app/assets/ml/`에는 추론 모델 `best.tflite`와 특성 8,192개·분류 이름 8개가 든 사전 `features.json` 두 파일이 있다. 게시글·댓글 예시와 테스트 입력은 팀이 만든 시험 자료다. 확인한 Git 이력의 파일 경로에서도 원본 데이터셋은 발견되지 않았다.

현재 `screenshots/`의 12장은 피드·글쓰기 등 이전 단계 화면이다. 팀원이 [#119](https://github.com/flutter-minifeed/mini-feed/issues/119)의 캡처를 반영한 뒤 그 커밋으로 제출 ZIP을 만든다.

## 최종본 만들기

저장소 루트에서 실행한다. `<제출 커밋 SHA>`에는 팀 서버 신고 접수와 서버 저장 화면까지 포함된 커밋을 넣는다. `git archive`는 지정한 커밋에 기록된 파일만 압축한다.

```powershell
git archive --format=zip -o MiniFeed-MP3.zip <제출 커밋 SHA> -- app README.md GUIDELINES.md .env.example screenshots firestore.rules
Get-FileHash -Algorithm SHA256 -LiteralPath MiniFeed-MP3.zip
```

## #31에 남길 결과

| 단계 | 담당자가 기록할 값 | 현재 상태 |
| --- | --- | --- |
| 산출물 점검 | 제출 커밋, ZIP의 SHA-256, 필수 파일과 실제 캡처 규격, 민감정보 점검 결과 | #119 캡처 반영 대기 |
| 다른 팀원 재현 | 새 폴더에 ZIP을 푼 담당자, USB 기기 모델·Android 버전, README에서 실행한 명령, 첫 피드 표시 여부와 실패·수정 내용 | 최종 ZIP 실기기 실행 대기 |
| AI-ANT 제출 | 실제 공지의 형식·마감, 재현한 ZIP과 업로드 파일의 일치 여부, 제출 시각과 접수 결과 | 공지·업로드 확인 대기 |
