# MP3 실기기 검증 및 제출물 점검

- 관련 이슈 [#25](https://github.com/flutter-minifeed/mini-feed/issues/25)
- 평가·제출 기준 [MP3 완료 기준](mp3.md)
- 좋아요·댓글 두 기기 동기화, 신고 서버 기록, 오프라인·서버 거부·10초 지연·삭제 중 조작을 확인하고 MP3 평가 기준 6가지와 대조한다. 최종 ZIP 실행 재현과 LMS 업로드는 [#31](https://github.com/flutter-minifeed/mini-feed/issues/31)에서 확인한다.

> 작성 중: 실기기 검증 전이라 결과 칸은 비어 있다. 검증 후 채운다.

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

## 실기기 검증

### 정상 흐름

| 점검 항목 | 절차 및 예상 결과 | 실제 결과 | 증거 |
| --- | --- | --- | --- |
| 좋아요 토글·중복 방지 | A에서 하트를 빠르게 여러 번 누른다. 하트가 바로 채워지고 응답 전 추가 입력은 무시된다. `likes`에 A 문서 한 건, `likeCount`가 문서 수와 같다. | | |
| 좋아요 두 기기 동기화 | B에서 새로고침한 뒤 피드·상세의 개수가 A와 같다. B에서 눌러 취소·추가해도 A 새로고침 뒤 같다. | | |
| 댓글 작성·목록 | A에서 댓글을 보내면 입력이 비고 목록 맨 아래에 붙으며 피드 댓글 수가 바뀐다. 공백·201자는 전송 버튼이 꺼진다. | | |
| 댓글 두 기기 동기화 | B에서 새로고침 후 같은 글을 열면 같은 댓글이 같은 순서로 보인다. `comments` 문서 수와 `commentCount`가 같다. | | |
| 신고 접수·서버 기록 | B에서 A의 글을 사유를 골라 신고한다. 저장 후에만 ‘신고가 접수됐어요’가 뜨고 `reports/{B의 UID}`에 한 건, `reason`이 고른 코드다. | | |
| 재신고 | B에서 같은 글을 다른 사유로 다시 신고한다. 신고 문서가 한 건으로 유지되고 `reason`·`detail`만 바뀐다. | | |
| 본인 글 메뉴 | A에서 자기 글의 더보기에 ‘내 글 삭제’만 보이고 신고 메뉴가 없다. | | |

### 실패 흐름

| 점검 항목 | 절차 및 예상 결과 | 실제 결과 | 증거 |
| --- | --- | --- | --- |
| 오프라인 좋아요 | 연결을 끊고 하트를 누른다. 누른 상태가 보이고, 연결되면 마지막 상태만 서버에 반영된다. | | |
| 오프라인 댓글 | 연결을 끊고 상세를 연다. 입력칸이 막히고 ‘연결되면 댓글을 쓸 수 있어요’가 보인다. | | |
| 오프라인 신고 | 연결을 끊고 신고한다. ‘신고를 보내지 못했어요. 고른 사유는 그대로예요.’가 뜨고 사유가 남는다. 연결 후 다시 시도하면 한 건만 저장된다. | | |
| 서버 거부·10초 지연 | 팀 서버 규칙을 바꿀 수 없어 로컬 데모 에뮬레이터 실기기 검사로 확인한다. 검증 커밋에서 `like_offline_device_test.dart`, `comment_failure_device_test.dart`를 다시 실행한다. 좋아요는 원래 상태로 돌아가고, 댓글은 입력이 남는다. | | |
| 삭제 중 조작 | A가 글을 지운 뒤 B가 열어 둔 상세에서 좋아요·댓글을 보낸다. ‘삭제된 글이에요’가 뜨고 확인을 누르면 피드로 돌아간다. 서버 개수는 바뀌지 않는다. | | |

### 기능 PR의 실기기 기록

각 기능을 머지할 때 남긴 실기기 기록이다. 이번 검증의 결과를 대신하지 않으며, 위 표를 채울 때 같은 절차와 기대 결과를 쓰는 근거로 삼는다.

| 기능 | 기기·환경 | 기록 |
| --- | --- | --- |
| 좋아요 저장·두 기기 일치 (#18) | Galaxy A32 · 에뮬레이터 Pixel 6a · 팀 Firebase | [PR #75](https://github.com/flutter-minifeed/mini-feed/pull/75) |
| 오프라인 좋아요 거부·삭제 (#19) | Galaxy A32 · 로컬 데모 에뮬레이터 `like_offline_device_test.dart` | [PR #82](https://github.com/flutter-minifeed/mini-feed/pull/82) |
| 댓글 등록·두 기기 일치·실패·10초 무응답 (#20) | Galaxy A32 · 에뮬레이터 Pixel 6a · 로컬 데모 에뮬레이터 `comment_failure_device_test.dart` | [PR #97](https://github.com/flutter-minifeed/mini-feed/pull/97) |
| 본인 글 삭제·삭제된 글 조작 (#21·#90) | Galaxy S23 Ultra · 두 계정 | [PR #71 기록](https://github.com/flutter-minifeed/mini-feed/pull/71#issuecomment-7122898560) · [PR #91](https://github.com/flutter-minifeed/mini-feed/pull/91) |
| 신고 접수·저장 오류·10초 무응답·재신고 (#22) | Galaxy S25 Ultra · 로컬 데모 에뮬레이터 | [PR #93](https://github.com/flutter-minifeed/mini-feed/pull/93) |
| 상호작용 규칙 종합 (#23) | Firestore 규칙 테스트 182개 | [PR #99](https://github.com/flutter-minifeed/mini-feed/pull/99) · [#24 대조](https://github.com/flutter-minifeed/mini-feed/issues/24#issuecomment-7472033888) |

### 알려진 문제

검증 시점에 열려 있는 문제다. 해결되면 결과를 다시 확인해 이 표를 고친다.

| 문제 | 영향 | 상태 |
| --- | --- | --- |
| 상세를 다시 여는 사이 첫 댓글이 등록되면 카드는 1개, 목록은 `댓글 0`으로 표시된다 | 평가 2번(댓글 목록). 두 조회 사이의 짧은 순간에만 생긴다 | [#25 사전 QA](https://github.com/flutter-minifeed/mini-feed/issues/25#issuecomment-7454745868) |
| 신고 창을 연 사이 글이 삭제되면 삭제 안내 대신 일반 실패와 다시 시도가 반복된다 | 평가 3번 실패 흐름. 서버에는 저장되지 않는다 | [#101](https://github.com/flutter-minifeed/mini-feed/issues/101) |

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
| `10_report_failed.png` | 오프라인 신고 실패 안내와 유지된 사유 |
| `11_comment_failed.png` | 댓글 등록 실패 안내와 유지된 입력 (로컬 데모 에뮬레이터 검사 캡처) |
| `12_deleted_notice.png` | 삭제된 글 안내 |
