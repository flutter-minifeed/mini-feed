# MP3 검증 결과와 최종 제출 상태

2026-12-11 기준으로 [MP3 평가 기준](mp3.md) 여섯 항목을 기기 실행 기록과 저장소의 제출 파일에 대조했다. 기준 소스는 최종 검증표가 병합된 `main`의 `1790440`이다. 아래 결과는 각 회차에 명시한 커밋에서 관찰한 값이다.

## 평가 기준별 결과

| 평가 항목 | 확인 결과 | 근거 |
| --- | --- | --- |
| 1. 좋아요 토글·중복 방지·기기 간 동기화 | 팀 서버의 같은 글에 두 기기가 하트를 한 번씩 누른 뒤 상세를 다시 열었다. 양쪽 좋아요 2개, 서버 개수 2와 좋아요 문서 2건이 일치했다. | [S23](../screenshots/01_like_s23.png) · [에뮬레이터](../screenshots/02_like_emulator.png) · [토글 취소·연타 검증](https://github.com/flutter-minifeed/mini-feed/pull/75) |
| 2. 댓글 작성·목록 | S23에서 보낸 `MP3-comment-01`이 두 기기의 같은 글에 한 행씩 보였고, 서버의 댓글 개수와 문서 수는 각각 1이었다. | [S23](../screenshots/03_comment_s23.png) · [에뮬레이터](../screenshots/04_comment_emulator.png) |
| 3. 신고 사유의 서버 저장 | **팀 서버 미충족.** S23에서 스팸을 선택한 뒤 전송하자 권한 거부 안내와 선택한 사유가 남았고, 같은 글의 서버 신고는 0건이었다. 12월 10일 로컬 Firebase에서는 접수 안내와 `reason=spam` 한 건을 확인했다. | [팀 서버 실패](../screenshots/06_report_denied_team.png) · [로컬 접수](../screenshots/07_report_received_local.png) · [조회 원본](screenshots/issue-30/2026-12-10/pair/server.json) |
| 4. 가이드라인·제출물 민감정보 | 가이드라인에 금지 콘텐츠, 신고 접수·처리, 좋아요·댓글·신고 기록의 공개 범위와 이유가 있다. 실제 ZIP에서 키·토큰·서명 파일 제외 여부를 확인하는 단계가 남았다. | [GUIDELINES.md](../GUIDELINES.md) · [ZIP 점검 이슈](https://github.com/flutter-minifeed/mini-feed/issues/31) |
| 5. 입력·캡처의 개인정보 | 선정한 PNG 8장을 열어 시험 문구와 익명 닉네임을 확인했다. 실명·연락처·실제 인물 사진은 보이지 않았다. | [제출 캡처](../screenshots/) |
| 6. README 실행 절차·확인 방법 | Flutter 버전, Firebase 설정, 기기별 실행 명령과 좋아요·댓글·신고 확인 절차가 있다. 다른 팀원이 ZIP을 풀어 실행하는 절차는 #31에서 확인한다. | [실행 절차](../README.md#실행-절차) · [확인 방법](../README.md#확인-방법) |

## 실행 환경과 실패 조건

2026-12-11에 `8f2d8e3`의 기본 진입점으로 빌드한 `com.minifeed` 디버그 APK를 S23 Ultra(Android 16, 무선 ADB)와 Android 15 에뮬레이터에 설치했다. 두 기기는 팀 Firebase의 서로 다른 익명 계정으로 접속했다. 두 기기 모두 Wi-Fi 켬·비행기 모드 꺼짐이었고 S23에서는 인터넷·네트워크 상태 권한이 허용돼 있었다.

```text
09:44:49.609 [DEBUG] comment.send start
09:44:49.807 [INFO] comment.send result=sent
09:45:14.617 [DEBUG] report.send start
09:45:14.759 [ERROR] report.send result=failed cause=permissionDenied
```

신고 오류는 같은 시각에 두 줄 출력됐다. 기본 Firestore의 활성 규칙 배포 시각은 11월 30일이고 저장소 신고 규칙은 12월 6일에 병합됐다. 검증 계정에는 배포된 규칙 원문 조회와 배포 권한이 없어 구체적인 규칙 차이는 확인하지 못했다.

### 이전 회차의 기기별 조건

- **Galaxy S23 Ultra**(Android 16, 무선 ADB)와 **Android 15 에뮬레이터**는 `5036255` 기반 디버그 앱 `com.minifeed.pr117qa`와 로컬 Auth·Firestore를 사용했다. Wi-Fi 켜짐, 비행기 모드 꺼짐, 앱의 인터넷·네트워크 상태 권한 허용을 확인했다. 연결 실패는 Firestore 연결 차단으로, 댓글 실패는 저장 12초 지연과 쓰기 거부 규칙으로 재현했다. 10초에 경고가 뜬 뒤 늦은 저장은 한 건이었고, 새 초안과 거부된 입력이 각각 남았다. [재현 순서·화면·로그](issue-30-final-verification.md)
- **Galaxy A32**(Android 13, USB ADB)는 `2b5aa96` 기반 검증 앱을 사용했다. 로컬 Firestore의 ADB 포트 연결을 해제한 뒤 앱을 다시 열자 캐시 20건과 오프라인 안내가 표시됐다. 연결을 복원하고 당기자 서버 피드로 돌아왔다. **Galaxy Note10 5G**(Android 12, USB ADB)에서도 같은 기준 소스로 피드·상세 복구, 좋아요 쓰기 거부, 댓글 지연·거부를 확인했다. [A32 캡처·로그](https://github.com/flutter-minifeed/mini-feed/pull/117#issuecomment-7586797749) · [Note10 기록](issue-30-device-a-verification.md)
- **Galaxy S25 Ultra**(Android 17)는 `90f2e73` 기반 디버그 앱과 로컬 Firebase에서 댓글 입력 경계, 신고 사유·재신고를 확인했다. T17~T30의 개별 판정과 삭제 중 조작 결과는 [최종 검증표](issue-30-final-verification.md#t01t34-결과-대조)에 있다. [S25 실행 기록](issue-30-device-d-verification.md)

### 사전 검증에서 발견한 문제

| 재현 조건 | 수정 후 확인 결과 |
| --- | --- |
| 상세를 여는 도중 첫 댓글 등록 또는 추가 조회 거부 | S23에서 추가 조회 거부 직후 카드·목록 각 1건, 정상 재진입 후 각 2건이었다. [T22 기록](screenshots/issue-30/s23-comment-regression.txt) |
| 댓글 응답 대기 중 메뉴를 열거나 신고 중 원글 삭제 | S23에서 댓글·신고 응답이 차례로 도착해도 삭제 안내는 한 번 떴고, 피드로 복귀했다. 서버 신고는 0건이었다. [T32 기록](screenshots/issue-30/s23-comment-regression.txt) |
| 첫 신고의 늦은 성공 전에 신고 초안 편집 | S23에서 새 초안이 남았다. 다시 보내자 같은 신고 문서의 사유와 설명이 갱신됐다. [#115 실기기 결과](https://github.com/flutter-minifeed/mini-feed/pull/115) |
| 오프라인 좋아요를 재전송할 때 원글 삭제 또는 쓰기 거부 | S23에서 삭제된 카드는 사라졌다. 별도 글에서 쓰기만 거부하자 카드는 남고 하트와 개수가 복구됐다. [#116 실기기 결과](https://github.com/flutter-minifeed/mini-feed/pull/116) |

## 최종 제출 대조

| 항목 | 현재 상태 |
| --- | --- |
| ZIP 루트와 앱 소스 | 저장소에 `app/`, `README.md`, `GUIDELINES.md`, `.env.example`이 있다. ZIP에서는 이 항목과 `screenshots/`가 첫 단계에 보여야 한다. 실제 설정·서명 파일, 캐시·빌드 결과, `docs/`, 선택 제출인 `prompts_log.md`는 제외한다. |
| 제출 캡처 | 루트에 번호순 PNG 8장, 장당 2MB 이하. 01~04는 팀 서버 두 기기 동기화, 05~06은 팀 서버 신고 선택·거부다. 07~08은 로컬 접수와 당시 Firestore 조회 원본을 연 화면이다. 팀 서버 신고 재검증 후 성공 화면과 저장 기록을 제출본에 반영해야 한다. |
| 재현·LMS | [#31](https://github.com/flutter-minifeed/mini-feed/issues/31)에 다른 팀원이 새 폴더에서 같은 ZIP을 풀어 README대로 USB 실기기에서 실행한 기록, 파일·민감정보 점검, LMS 공지와 실제 업로드 결과를 남긴다. 현재 이 세 항목의 완료 기록은 없다. |
