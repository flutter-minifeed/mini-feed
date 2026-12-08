# MP3 실기기 검증 및 제출물 점검

- 관련 이슈 [#25](https://github.com/flutter-minifeed/mini-feed/issues/25)
- 평가·제출 기준 [MP3 완료 기준](mp3.md)
- #25 테스트 케이스 T17~T30과 삭제 중 조작을 확인하고 MP3 평가 기준 6가지와 대조한다. 최종 ZIP 실행 재현과 LMS 업로드는 [#31](https://github.com/flutter-minifeed/mini-feed/issues/31)에서 확인한다.

> 작성 중: 팀 Firebase 실기기 검증 전이라 결과 칸은 비어 있다. 알려진 문제가 해결된 커밋에서 검증한 뒤 채운다.

## 실행 준비

- 검증 커밋의 앱을 두 기기에 `flutter run`으로 설치해 같은 팀 Firebase 프로젝트에 연결한다. 실행할 때는 [README](../README.md#실행-절차)를 따른다.
- A는 Galaxy A32 실기기, B는 Android 에뮬레이터 Pixel 6a를 쓴다. 서로 다른 익명 사용자로 연결하며, #18(PR #75)·#20(PR #97)의 두 기기 확인과 같은 구성이다.
- 시험 글·댓글·신고 입력에는 이전 기록과 구분되고 개인정보가 없는 문구를 쓴다. 예: `MP3-25-like-1`

| 기록 항목 | 값 |
| --- | --- |
| 실행 날짜·검증 담당 | |
| Flutter / Dart | Flutter 3.47.5 stable / Dart 3.13.4 |
| 기기 A | Galaxy A32(SM-A325N) · Android 버전 · 실기기 |
| 기기 B | Pixel 6a · Android 버전 · Android 에뮬레이터 |
| 검증 커밋 | |
| 시험 본문 | |

## 검증 환경

결과마다 어느 환경에서 확인했는지 구분한다. 제출 증거는 팀 Firebase 결과와 캡처이고, 로컬 결과는 팀 서버에서 만들 수 없는 조건을 보조한다.

| 구분 | 앱·서버 | 쓰는 조건 |
| --- | --- | --- |
| **팀** | `flutter run --dart-define-from-file=../.env`로 설치한 앱 · 팀 Firebase | 정상 흐름, 두 기기 동기화, 기기 연결 끊기, 콘솔 기록, 제출 캡처 |
| **로컬** | 검사용 디버그 앱(`flutter drive`) 또는 테스트 · npx로 켠 로컬 데모 에뮬레이터 | 서버 쓰기 거부, 10초 무응답, 다른 계정의 삭제처럼 팀 서버 규칙을 바꿔야 하는 조건 |

`flutter run`으로 설치한 앱은 로컬 에뮬레이터에 붙지 않는다. 로컬 결과를 팀 서버 결과로 옮겨 적지 않는다.

## T17~T30 실기기 검증

#25 검증 범위인 [테스트 케이스](https://app.notion.com/p/40a8d812628a8147ad06c29535a12b10) T16~T30 중 MP3 범위다. T16(작성 중 닫기)은 작성 화면 항목이라 이번 범위에서 뺀다. **평가** 열은 [MP3 평가 기준](mp3.md#평가-기준) 번호다.

| T | 점검 항목 | 환경 | 절차 및 예상 결과 | 평가 | 실제 결과 | 증거 |
| --- | --- | --- | --- | --- | --- | --- |
| T17 | 상세 진입과 키보드 | 팀 | 본문과 댓글 아이콘 두 경로로 상세에 들어간다. 댓글 아이콘으로 들어가면 입력칸에 포커스가 잡히고 키보드가 열린다. 두 경로 모두 카드 댓글 수, 목록 제목, 실제 댓글 수가 같다. | 2 | | |
| T18 | 좋아요 설정·취소 | 팀 | A에서 좋아요를 설정·취소한다. B에서 새로고침하면 피드·상세의 하트 수가 A와 같다. | 1 | | |
| T19 | 좋아요 중복·동시 요청 | 팀 | A에서 하트를 연타하면 마지막 상태만 남는다. A·B가 같은 글을 거의 동시에 누르면 `likeCount`가 2, `likes` 문서가 2건이다. | 1 | | |
| T20 | 오프라인 좋아요 복구 | 팀 · 로컬 | 팀: 연결을 끊고 하트를 누르면 누른 상태로 기다리고, 연결되면 마지막 상태만 저장된다. 로컬: 재연결 후 서버 거부·글 삭제를 만나면 하트와 개수가 누르기 전으로 돌아간다(`like_offline_device_test.dart`). | 1 | | |
| T21 | 댓글 200자 제한 | 팀 | 빈 값·공백·201자는 전송 버튼이 꺼지고 199·200자는 보낼 수 있다. | 2 | | |
| T22 | 댓글 등록·동기화 | 팀 | A에서 등록하면 입력이 비고 목록 맨 아래에 붙는다. B에서 새로고침 후 같은 순서·같은 개수다. `comments` 문서 수와 `commentCount`가 같다. | 2 | | |
| T23 | 댓글 전송 실패 | 팀 · 로컬 | 팀: 입력 중 연결이 끊기면 입력칸이 막히고 쓴 내용이 남는다. 로컬: 쓰기 거부와 10초 무응답에서 안내가 뜨고 입력이 남으며, 늦게 저장돼도 한 건이다(`comment_failure_device_test.dart`). | 2 | | |
| T24 | 피드·상세 오프라인 | 팀 | 연결을 끊으면 캐시한 본문이 보이고 상세에서 ‘연결되면 댓글을 쓸 수 있어요’가 보인다. 재연결 후 댓글 조회·입력이 돌아온다. | 2 | | |
| T25 | 본인·타인 글 메뉴 | 팀 | 본인 글 더보기에는 ‘내 글 삭제’, 타인 글에는 ‘이 글 신고하기’만 보인다. | 3 | | |
| T26 | 신고 사유 선택 | 팀 | 사유 5개가 보이고, 고르기 전에는 ‘신고하기’가 꺼져 있다. | 3 | | |
| T27 | 신고 기타 입력 경계 | 팀 | `기타` 0자는 `detail`이 `null`, 100자는 그대로 저장되고 101자는 입력이 100자에서 멈춘다. | 3 | | |
| T28 | 신고 저장·재신고 | 팀 | 저장 뒤에만 ‘신고가 접수됐어요’가 뜨고 `reports/{신고자 UID}` 한 건, `reason`이 고른 코드다. 같은 글을 다른 사유로 다시 신고하면 문서는 한 건이고 `reason`·`detail`만 바뀐다. | 3 | | |
| T29 | 신고 실패와 복귀 | 팀 · 로컬 | 팀: 연결을 끊고 신고하면 10초 뒤 ‘응답이 늦어 접수를 확인하지 못했어요. 고른 사유는 그대로예요.’가 뜬다. 시트를 열어 둔 채 연결을 복원하면 다시 누르지 않아도 기존 요청이 접수될 수 있다. 안내와 서버의 신고 문서 한 건을 확인한다. 로컬: 서버가 쓰기를 거부하면 ‘신고를 보내지 못했어요. 고른 사유는 그대로예요.’가 뜨고 사유가 남는다. | 3 | | |
| T30 | 상호작용 기록 노출 제한 | 팀 · 로컬 | 팀: 앱 화면에 개수와 댓글 외에 다른 사람의 좋아요 기록·신고자가 보이지 않는다. 로컬: 규칙 테스트에서 타인 좋아요 문서·신고 단건·목록 조회가 거부된다. | 4 | | |

### 삭제 중 조작

#21·#90·#101로 추가한 삭제 흐름이다. T 번호 밖이지만 #25 작업 기준(삭제 중 조작)에 포함된다.

| 점검 항목 | 환경 | 절차 및 예상 결과 | 실제 결과 | 증거 |
| --- | --- | --- | --- | --- |
| 삭제된 글 좋아요·댓글 | 팀 · 로컬 | B가 상세를 연 채 A가 글을 지운 뒤 B에서 좋아요·댓글을 보낸다. ‘삭제된 글이에요’가 뜨고 확인을 누르면 피드로 돌아간다. 서버 개수는 그대로다. 로컬은 `post_delete_device_test.dart`. | | |
| 삭제된 글 신고 (#101) | 팀 | B가 신고 시트를 연 채 A가 글을 지운 뒤 B가 사유를 골라 보낸다. 삭제 안내 뒤 피드로 돌아가고 `reports`에 문서가 생기지 않는다. `post_delete_device_test.dart`는 신고 시트를 열지 않아 이 조건의 근거가 아니다. | | |

## 로컬 검사 결과

npx 로컬 데모 에뮬레이터에서 기존 검사를 다시 실행한 결과다. 팀 서버 결과를 대신하지 않는다. 실행 절차는 [#25 댓글](https://github.com/flutter-minifeed/mini-feed/issues/25#issuecomment-7472469183)에 있다.

| 기록 항목 | 값 |
| --- | --- |
| 실행 날짜 | 2026-12-07 |
| 기기 | Galaxy A32(SM-A325N) · Android 버전 기록 필요 |
| 실행 커밋 | 기록 필요 |

| 검사 | 관련 T | 결과 |
| --- | --- | --- |
| 규칙 테스트 `likes` · `comments` · `post-delete` · `reports` · `interactions` (파일별) | T19·T27·T28·T30 | 모두 `fail 0` (`interactions` 10개 통과) |
| 저장소 테스트 `run-repository-tests.mjs` (Chrome) | T19·T22·T28·T29 | 통과 |
| `like_offline_device_test.dart` (adb 실기기) | T20 | 통과 |
| `comment_failure_device_test.dart` (adb 실기기) | T23 | 통과 |
| `post_delete_device_test.dart` (adb 실기기) | 삭제된 글 좋아요·댓글 | 통과 |

### 기능 PR의 실기기 기록

각 기능을 머지할 때 남긴 기록이다. 이번 검증의 결과를 대신하지 않으며, 표에서 인용할 때 출처로 표시한다.

| 기능 | 기기·환경 | 기록 |
| --- | --- | --- |
| 좋아요 저장·두 기기 일치 (#18) | Galaxy A32 · 에뮬레이터 Pixel 6a · 팀 Firebase | [PR #75](https://github.com/flutter-minifeed/mini-feed/pull/75) |
| 오프라인 좋아요 거부·삭제 (#19) | Galaxy A32 · 로컬 | [PR #82](https://github.com/flutter-minifeed/mini-feed/pull/82) |
| 댓글 등록·두 기기 일치·실패·10초 무응답 (#20) | Galaxy A32 · 에뮬레이터 Pixel 6a · 팀 Firebase · 로컬 | [PR #97](https://github.com/flutter-minifeed/mini-feed/pull/97) |
| 본인 글 삭제·삭제된 글 조작 (#21·#90) | Galaxy S23 Ultra · 두 계정 | [PR #71 기록](https://github.com/flutter-minifeed/mini-feed/pull/71#issuecomment-7122898560) · [PR #91](https://github.com/flutter-minifeed/mini-feed/pull/91) |
| 신고 접수·저장 오류·10초 무응답·재신고 (#22) | Galaxy S25 Ultra · 로컬 | [PR #93](https://github.com/flutter-minifeed/mini-feed/pull/93) |
| 삭제된 글 신고 (#101) | 위젯·저장소 테스트 | [PR #106](https://github.com/flutter-minifeed/mini-feed/pull/106) |
| 상호작용 규칙 종합 (#23) | Firestore 규칙 테스트 182개 | [PR #99](https://github.com/flutter-minifeed/mini-feed/pull/99) · [#24 대조](https://github.com/flutter-minifeed/mini-feed/issues/24#issuecomment-7472033888) |

### 알려진 문제

검증 중 재현된 문제다. 해결되면 해당 T 항목을 다시 확인해 이 표를 고친다.

| 문제 | 관련 T | 출처 | 상태 |
| --- | --- | --- | --- |
| 상세를 다시 여는 사이 첫 댓글이 등록되면 카드는 1, 목록은 0으로 표시된다. 본문으로 들어가면 11초 뒤에도 0이고, 댓글 아이콘으로 들어가면 처음엔 0이다가 복구된다 | T17·T22 | [#25 사전 QA](https://github.com/flutter-minifeed/mini-feed/issues/25#issuecomment-7454745868) · [PR #103 리뷰](https://github.com/flutter-minifeed/mini-feed/pull/103#discussion_r4821323513) | 열림 |
| 댓글 응답을 기다리는 동안 더보기 메뉴를 열면, 글 없음 응답에도 삭제 안내가 뜨지 않는다 | 삭제 중 조작 | [PR #103 리뷰](https://github.com/flutter-minifeed/mini-feed/pull/103#discussion_r4821323507) | 열림 |
| 10초 뒤 사유·설명을 고치는 중 첫 요청이 늦게 성공하면 새 초안이 사라지고 서버에는 이전 사유가 남는다 | T29 | [PR #103 리뷰](https://github.com/flutter-minifeed/mini-feed/pull/103#discussion_r4821323492) | 열림 |
| 피드에서 오프라인으로 누른 좋아요가 재전송 때 삭제를 확인해도 피드에 카드가 남는다 | T20 | [PR #103 리뷰](https://github.com/flutter-minifeed/mini-feed/pull/103#discussion_r4821323495) | 열림 |
| 신고 시트를 연 사이 글이 삭제되면 일반 실패와 다시 시도가 반복된다 | 삭제 중 조작 | [#101](https://github.com/flutter-minifeed/mini-feed/issues/101) | [PR #106](https://github.com/flutter-minifeed/mini-feed/pull/106)에서 해결, 팀 서버 재확인 필요 |

## ANT 제출용 MP3 평가 기준

[평가 기준 여섯 항목](mp3.md#평가-기준)을 실기기 기록, 앱 소스, 제출 파일과 대조한다.

- [ ] 좋아요 토글이 중복 없이 동작하고 기기 간 동기화된다.
- [ ] 댓글 작성과 목록이 동작한다.
- [ ] 신고 기능이 사유와 함께 서버에 기록된다.
- [ ] GUIDELINES.md에 금지 콘텐츠·신고 처리 원칙·상호작용 데이터 노출 범위가 기술되어 있고, 제출물에 민감정보가 없다.
- [ ] 앱에 입력한 데이터와 스크린샷에 실명·연락처 등 실제 개인정보가 없다.
- [ ] README에 실행 절차·확인 방법 절이 있다.

## 제출물 정리

| 제출 항목 | 확인 내용 | 결과 |
| --- | --- | --- |
| `README.md` | 전체 기능 목록(화면 구성), 상호작용 데이터 구조, 실행 절차, 확인 방법 | |
| `GUIDELINES.md` | 금지 콘텐츠, 신고 처리 원칙, 상호작용 데이터 노출 범위와 이유 ([#24](https://github.com/flutter-minifeed/mini-feed/issues/24)) | |
| `screenshots/` | 좋아요·댓글 동기화(두 기기), 신고 흐름, 서버 신고 기록 각 1장 이상. `01_` 번호, 최대 12장, 한 장 2MB 이하 | |

`screenshots/`는 아래 12장으로 바꾼다. README 확인 방법의 스크린샷 파일명과 같다.

| 파일 | 내용 |
| --- | --- |
| `01_A_like.png` | A에서 하트를 누른 피드 |
| `02_B_like_sync.png` | B에서 새로고침한 뒤 같은 글의 같은 개수 |
| `03_firestore_likes.png` | `likes` 문서와 `likeCount` |
| `04_A_comment.png` | A의 상세에 등록된 댓글 |
| `05_B_comment_sync.png` | B에서 새로고침한 뒤 같은 댓글과 개수 |
| `06_firestore_comments.png` | `comments` 문서와 `commentCount` |
| `07_report_reason.png` | 신고 사유 선택 시트 |
| `08_report_received.png` | 신고 접수 안내 |
| `09_firestore_report.png` | `reports/{UID}` 문서의 `reason` |
| `10_report_timeout.png` | 오프라인 신고 10초 응답 지연 안내와 유지된 사유 |
| `11_comment_failed.png` | 댓글 등록 실패 안내와 유지된 입력 (로컬 데모 에뮬레이터 검사 캡처) |
| `12_deleted_notice.png` | 삭제된 글 안내 |
