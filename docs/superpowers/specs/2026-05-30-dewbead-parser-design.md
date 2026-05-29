# dewbead 파서 설계 (v1)

> 대상: `dewbead-v1.md`(single source of truth)를 기준으로 dewbead 문자열을 파싱하는 순수 Dart 라이브러리.
> 소비자: Flutter 앱 Dew. pub 스타일 패키지.
> 작성일: 2026-05-30.

---

## 1. 목표와 비목표

**목표**
- dewbead 한 줄 문자열을 구조화된 `ParsedEvent`로 변환.
- 스펙 §1·§7의 "모델은 NOW를 모른다"를 **코드 구조로 강제**(2단계 분리).
- 깨진 모델 출력에 graceful — throw 대신 `Result` 타입.
- 외부 의존성 0 (dart:core only), null-safety, dartdoc.

**비목표 (v1 범위 밖)**
- 모델 review 플래그(`vague_time`/`unclear_context`/`multiple_candidates`)의 라인 표현 — §11 미해결. 확장 hook만 비워둠.
- 임의 타임존/IANA 존 처리 — Dew는 로컬 일관이라 불필요(§7 해석 참조).
- 라인 끝 `#flag` 접미사 파싱 — 확장 지점만 예약.

---

## 2. 아키텍처: 2단계 분리

NOW 격리를 타입과 함수 경계로 강제한다.

```
parse(String)               → AstResult        // 1단계: NOW 절대 안 만짐 (순수 구문)
resolve(DewbeadAst, now, …) → ParsedEvent      // 2단계: 여기서만 NOW 사용
parseDewbead(String, now,…) → ParseResult      // 합본 편의 (parse» resolve)
```

- **1단계 `parse`**: 상대 토큰(`t`, `n+1d1h`, `t+3w.thu`, `+85m` 등)을 그대로 AST에 담는다. NOW가 없어도 단독 단위 테스트 가능 — 이것이 분리의 검증 기준.
- **2단계 `resolve`**: 요일 계산·주 점프·carry·연도 추론·종료시각 계산·review 플래그 조립을 전부 여기에 격리. `now`는 필수, `sourceText`는 선택.
- `resolve`는 **총 함수**(throw/실패 없음). 모든 구문 오류는 1단계에서 `Err`로 걸러지므로, 유효한 AST에 대한 resolve는 항상 성공한다.

---

## 3. 공개 타입

```dart
enum DewbeadType { event, todo, none }

enum ReviewFlag {
  // 모델 생성(§8) — v1에선 미구현, enum 자리만 보존(확장 hook).
  vagueTime, unclearContext, multipleCandidates,
  // 코드 생성 — v1 구현 대상.
  partialInfo,    // 빈 제목 (type != none && title.isEmpty). §11 결정으로 코드 플래그 승격.
  inferredDate,   // MM-DD에 연도를 채웠을 때 (항상 부착, §8)
  inferredTitle,  // 정규화 title이 정규화 sourceText의 substring이 아닐 때 (sourceText 제공 시만)
}

final class ParsedEvent {
  final DewbeadType type;
  final String? title;        // none이면 null. 빈 문자열 가능(→ partialInfo).
  final bool isAllDay;
  final DateTime? start;      // local 벽시계. todo/none이면 null.
  final DateTime? end;        // event 종료 or todo 마감. 없으면 null.
  final String? location;
  final Set<ReviewFlag> review;
}
```

### Result (generic, DRY)

```dart
sealed class Result<T> { const Result(); }
final class Ok<T>  extends Result<T> { final T value; const Ok(this.value); }
final class Err<T> extends Result<T> {
  final ParseError reason;
  final String rawInput;
  const Err(this.reason, this.rawInput);
}

typedef AstResult   = Result<DewbeadAst>;
typedef ParseResult = Result<ParsedEvent>;
```

패턴 매칭 사용 예:
```dart
switch (parseDewbead(line, now, sourceText: src)) {
  case Ok(:final value): /* value: ParsedEvent */
  case Err(:final reason, :final rawInput): /* graceful fallback */
}
```

### ParseError

```dart
enum ParseError {
  empty,               // 공백/빈 입력
  notADewbead,         // E/T/N로 시작 안 함, 또는 'N' 뒤 잡문자
  missingTitleMarker,  // E/T인데 '>' 없음
  malformedDatetime,   // start 토큰 파싱 불가
  malformedEndpoint,   // end 토큰 파싱 불가
  invalidClock,        // hh:mm 범위 초과 (시 0–23, 분 0–59)
  invalidDate,         // 월/일 범위 초과 (월 1–12, 일 1–31)
  multipleEndpoints,   // '~' 2개 이상
  todoWithEndpoint,    // T에 '~' 등장 (스펙상 E 전용)
}
```

---

## 4. 1단계 AST (상대 토큰 보존, NOW 없음)

```dart
final class DewbeadAst {
  final DewbeadType type;        // event | todo | none
  final DateSpec? when;          // none이면 null
  final EndpointSpec? endpoint;  // event + '~' 있을 때만
  final String? location;        // '@' 있을 때만
  final String? title;           // 첫 '>' 뒤 원문(빈 문자열 가능). none이면 null.
}

sealed class DateSpec {}

final class TodayAnchor extends DateSpec {   // t [±Nd|±Nw] [.WD] [clock]
  final int? offset;          // null이면 오프셋 없음
  final DateUnit? offsetUnit; // day | week (offset과 동반)
  final Weekday? weekday;     // null이면 없음
  final Clock? clock;         // null이면 종일
}

final class NowAnchor extends DateSpec {     // n {±N(d|h|m)}
  final List<Delta> deltas;   // 1개 이상
}

final class AbsoluteDate extends DateSpec {  // (yyyy-)mm-dd [clock]
  final int? year;            // null → resolve에서 추론
  final int month;
  final int day;
  final Clock? clock;
}

sealed class EndpointSpec {}
final class DurationEndpoint extends EndpointSpec { final List<Delta> deltas; }  // ~+85m
final class ClockEndpoint    extends EndpointSpec { final Clock clock; }         // ~16:00 (날짜 start 상속)
final class AbsoluteEndpoint extends EndpointSpec { final AbsoluteDate date; }   // ~2026-03-15 18:00

final class Delta { final int signedValue; final TimeUnit unit; }  // 예: (-3, day)
final class Clock { final int hour; final int minute; }

enum DateUnit { day, week }
enum TimeUnit { day, hour, minute }
enum Weekday  { mon, tue, wed, thu, fri, sat, sun }  // index 0..6, ISO 월=1 매핑은 resolve에서
```

AST는 **review 플래그를 갖지 않는다**(순수 구조). 모든 플래그는 2단계에서 조립.

---

## 5. 1단계 파싱 규칙 (`parse`)

입력 전처리: 양끝 공백 trim. trim 결과가 빈 문자열 → `Err(empty)`.

**파싱 순서**(스펙 §3 그대로):
1. **type**: 첫 글자. `E`→event, `T`→todo. 입력이 정확히 `N`이면 `none`(AST: type=none, 나머지 null). `N` 뒤에 문자가 더 있으면 `Err(notADewbead)`. E/T/N 아니면 `Err(notADewbead)`.
2. **title**: 최초 `>`의 인덱스 `gt`. 없으면 `Err(missingTitleMarker)`. `title = s.substring(gt+1)`(빈 문자열 허용). `meta = s.substring(1, gt)`.
3. **location**: `meta`에서 최초 `@`. 있으면 `location = meta.substring(at+1)`, `meta = meta.substring(0, at)`. (location은 `@`/`>` 불포함 — 스펙 제약.)
4. **when / endpoint**: `meta`를 `~`로 split.
   - 2개 초과 토막 → `Err(multipleEndpoints)`.
   - todo인데 `~` 존재 → `Err(todoWithEndpoint)`.
   - `seg[0]` → datetime 토큰 파싱(아래). 실패 → `Err(malformedDatetime)`.
   - `seg[1]` 있으면 → endpoint 토큰 파싱. 실패 → `Err(malformedEndpoint)`.

**datetime 토큰 파싱**:
- `t`로 시작 → TodayAnchor. `t` 뒤: 선택적 `(+|-)\d+(d|w)` 오프셋, 선택적 `.WD`, 선택적 `clock`(`hh:mm`). `t`에 `h`/`m`은 불가(스펙 §4) — 나오면 `Err(malformedDatetime)`.
- `n`으로 시작 → NowAnchor. `n` 뒤: `(+|-)\d+(d|h|m)` 1개 이상 연쇄. clock 불가(§4).
- 그 외 → AbsoluteDate. `\d{4}-\d{2}-\d{2}` 또는 `\d{2}-\d{2}`, 뒤에 **선택적 공백** + 선택적 `clock`. (스펙 §5의 `2026-03-15 18:00` 형태 수용.)

**endpoint 토큰 파싱**:
- `+`/`-`로 시작 → DurationEndpoint(`(+|-)\d+(d|h|m)` 연쇄).
- `hh:mm`만 → ClockEndpoint.
- 그 외 → AbsoluteEndpoint(AbsoluteDate + 선택 clock).

**범위 검증(1단계)**: 시 0–23, 분 0–59 → 벗어나면 `Err(invalidClock)`. 월 1–12, 일 1–31 → `Err(invalidDate)`. (월별 일수/윤년 검증은 연도 추론이 2단계라 1단계에서 불가 — §9 알려진 한계 참조.)

---

## 6. 2단계 절대화 시맨틱스 (`resolve`)

`now`는 local-kind `DateTime` 기대. 날짜 앵커 결과는 `DateTime(...)`(local 생성자)로, now 앵커 결과는 `now.add(...)`로 만든다. **절대 `.toUtc()` 호출 안 함** → `Z` 안 나옴, NOW 오프셋 보존(§7).

### TodayAnchor
1. `base = DateTime(now.year, now.month, now.day)` (오늘 00:00, local).
2. offset 적용: `day`→`base + offset일`, `week`→`base + offset×7일` (스펙 §11 결정: `w`는 ×7. `+3w` ≡ `+21d`).
3. weekday 있으면: `base`가 속한 주(월요일 시작, ISO)의 해당 요일로 이동.
   - `weekStartMon = base - (base.weekday - 1)일` (Dart `DateTime.weekday`: 월=1..일=7).
   - `result = weekStartMon + (targetIso - 1)일`.
   - 스펙 명시 케이스 `t.WD`(offset 없음)·`t+Nw.WD`를 한 식으로 처리. `t+Nd.WD`(스펙 미정의)도 같은 식으로 일반화: "offset 적용 후 그 날이 속한 주의 요일".
   - **과거 요일**(NOW=화인데 `t.mon`): 그대로 계산(이번 주 월=과거일). `// TODO(§11)` 주석으로 표시.
4. clock 있으면 `DateTime(y,m,d, hh, mm)`로 합성, `isAllDay=false`. 없으면 그날 00:00, `isAllDay=true`.

### NowAnchor
- `start = now.add(Σ deltas)` (deltas를 `Duration`으로 합산; `DateTime.add`가 carry 처리, 예: `n+1d1h`=+25h).
- `isAllDay=false` 고정(§6 — n 계열은 종일 불가).

### AbsoluteDate
- year 있으면 그대로. null이면:
  1. `y = now.year`로 채움.
  2. `candidate = DateTime(y, month, day)`가 `DateTime(now.year, now.month, now.day)`보다 **과거면 `y += 1`**.
  3. **연도를 채운 경우 항상 `inferredDate` 부착**(§8 — 예제 11처럼 +1년이 아니어도 부착).
- clock 있으면 합성, `isAllDay=false`. 없으면 00:00, `isAllDay=true`.

### Endpoint (event 전용)
- **DurationEndpoint**: `end = start.add(Σ deltas)`. 가산이라 항상 미래 → 자정 보정 없음.
- **ClockEndpoint**: `end = DateTime(start.year, start.month, start.day, clock.hh, clock.mm)` (날짜 start 상속). **자정 넘김 보정(spec §5)**: 상속 결과가 start보다 이르면 +1일.
  ```dart
  if (end.isBefore(start)) end = end.add(const Duration(days: 1));
  ```
  예: `Et+1d22:00~02:00` → start 03-11 22:00, end **03-12** 02:00.
- **AbsoluteEndpoint**: 절대 해석. **연도 생략(`MM-DD`) 시 추론 기준은 NOW가 아니라 `start`(spec §5)** — `year = start.year`로 채우고, 결과가 start보다 과거면 +1년. 연도 명시면 그대로. clock 없으면 00:00. (날짜가 명시이므로 자정 보정 대상 아님.)
  예: `E2026-12-30 09:00~01-02 18:00` → end **2027**-01-02 18:00.
- `~` 없으면 `end=null`.

### Todo 라우팅
- 해석된 시점을 **`end`(마감)** 로, `start=null`(스펙 §5·§9). `isAllDay`는 clock 유무로.

### none
- 전 필드 null/false, `review` 빈 셋.

### review 플래그 조립 (2단계 중앙화)
- `partialInfo`: `type != none && (title == null || title.isEmpty)`.
- `inferredDate`: AbsoluteDate에서 연도를 채웠을 때.
- `inferredTitle`: `sourceText != null`이고, **정규화** title이 비어있지 않으며, 정규화 title이 정규화 sourceText의 substring이 **아닐** 때.

---

## 7. `isAllDay` 판정 요약 (§6)

| 케이스 | isAllDay |
|---|---|
| start/마감에 clock 있음 | false |
| clock 없음 (`t+3d`, `t.fri`, `2026-03-15`, `T03-15`) | true |
| NowAnchor (`n…`) | 항상 false |

event의 `isAllDay`는 **start의 clock 유무**로만 결정(endpoint 무관). todo는 마감 시점의 clock 유무로.

---

## 8. 타임존 처리 결정

- 스펙 §7의 "+09:00 보존 / `Z` 금지"의 운영적 의도 = **UTC로 정규화하지 말 것(벽시계 보존) + `Z` 미부착**.
- Dew가 로컬 일관(요청·처리·수신 전부 기기 로컬)이므로 오프셋을 인코딩할 필요 없음. `start`/`end`는 **local `DateTime`**.
- local `DateTime.toIso8601String()`은 `Z`를 붙이지 않음 → "Z 금지" 충족. 존이 필요하면 Dew의 `timezone` 패키지가 경계에서 입힘. 라이브러리는 순수 유지.
- 골든 테스트 이식성: NOW와 기대값을 둘 다 `DateTime(...)` local 생성자로 만들어 `==` 비교 → 머신 존 무관(동일 벽시계 = 동일 instant in that zone). `toIso8601String()`의 오프셋 문자열은 단언하지 않음.

---

## 9. 스펙 대비 결정·정정 사항

1. **예제 5 정정**: `En+1d1h>픽업` = NOW(09:00)+25h = **03-11 10:00**. 스펙 표의 `11:00`은 오타(예제 3·4·§7과 모순). 골든 기대값 = 10:00. (스펙 doc은 작성자가 별도 수정.)
2. **`partialInfo` 코드 승격**: 빈 제목은 순수 구문 판정(`title.isEmpty`)이라 결정론적 → 파서가 직접 `partialInfo` 부착. §8의 "모델 생성" 귀속과 트리거가 다름을 명시. `Err`이 아니라 정상 `ParsedEvent` 반환.
3. **`inferredTitle` + `sourceText`**: 판정에는 원본 자연어가 필요(title은 항상 dewbead 라인의 substring이라 라인 기준 비교 무의미). `resolve`/`parseDewbead`에 선택적 `sourceText`. 생략 시 판정 보류(미부착이 올바른 동작). 비교는 **정규화 후 substring**(양쪽 공백·구두점·기호 제거 + 소문자화 baseline)으로 오탐 감소.
4. **`t+Nd.WD` 일반화**: 스펙은 `t.WD`·`t+Nw.WD`만 정의. 코드는 "offset 적용 후 그 날이 속한 주의 요일"로 일반화.
5. **알려진 한계**: 월별 일수/윤년 미검증(연도 추론이 2단계). `02-30` 같은 입력은 `DateTime` 정규화로 롤오버(02-30→03-02). v1에선 허용, README 명시.
6. **ClockEndpoint 자정 넘김(spec §5 반영)**: `clock`만으로 날짜를 start 상속한 결과가 start보다 이르면 +1일. duration(가산이라 항상 미래)·absolute(날짜 명시)는 보정 안 함. resolver(2단계) 안에서만 처리, parser 무관.
7. **AbsoluteEndpoint 연도 추론 기준 = start(spec §5 반영)**: end의 `MM-DD` 연도 생략 시 NOW가 아니라 **start** 기준 추론(start보다 과거면 +1년). start datetime의 연도 추론은 여전히 NOW 기준(§7)이라 위치별로 기준이 다름에 유의. resolver(2단계) 안에서만 처리.

---

## 10. §11로 이월하는 미해결 항목

- 모델 review 플래그(`vague_time` 등) 라인 표현 — 라인 끝 `#flag` 접미사 파싱 hook만 예약(미구현).
- `inferredTitle` 정규화 공격성(한글 자모 분해, 대소문자, 유사문자) — 합성 데이터로 오탐/미탐 튜닝.
- 과거 요일(`t.mon`@화) 처리 — 현재 그대로 계산. `partial_info` 부착 여부 추후.

---

## 11. 파일 레이아웃

```
lib/dewbead.dart            // 배럴: 공개 API export (+ library dartdoc)
lib/src/types.dart          // DewbeadType, ReviewFlag, ParsedEvent, Result/Ok/Err, ParseError
lib/src/ast.dart            // DewbeadAst + DateSpec/EndpointSpec/Clock/Delta + DateUnit/TimeUnit/Weekday
lib/src/parser.dart         // parse() — stage 1, NOW 없음
lib/src/resolver.dart       // resolve() — stage 2 (+ 내부 정규화 헬퍼)
lib/src/facade.dart         // parseDewbead() 합본
```
- `lib/src/` 분리. 공개 API는 `lib/dewbead.dart`에서만 export. AST 타입도 export(1단계 단독 사용·검사 가능하도록).
- 기존 보일러플레이트(`dewbead_base.dart`의 `Awesome`)는 삭제.

---

## 12. 테스트 계획 (TDD, NOW = `DateTime(2026, 3, 10, 9, 0)` local, 화요일)

- **`test/golden_test.dart`** — 스펙 §9의 13개 예제(예제5=10:00 보정) 테이블 드리븐. 전부 통과 필수.
- **`test/parser_test.dart`** — 1단계 단독(**NOW 인자 없이** `parse()`만): 3앵커·엔드포인트 3종·마커 분리·제목에 `> @ ~ :` 포함·범위 검증·malformed→`Err` 각 분류. AST 구조 단언.
- **`test/resolver_test.dart`** — 2단계 엣지: `~` 3종(duration/clock/absolute), `n+1d1h` 날짜 carry(자정 넘김), `MM-DD` +1년 추론(start datetime, NOW 기준), 종일 판정 매트릭스, 빈 제목→`partialInfo`, `inferredDate`, `inferredTitle`(sourceText 제공/생략). 엔드포인트 보정(spec §5) 회귀:
  - (a) **ClockEndpoint 자정 넘김** `Et+1d22:00~02:00` → end 다음날 03-12 02:00.
  - (b) **ClockEndpoint 비-자정** `Et+1d14:00~16:00` (end>start) → +1일 **안 함**(회귀 방지).
  - (c) **AbsoluteEndpoint start 기준 연도추론** `E2026-12-30 09:00~01-02 18:00` → end 2027-01-02 (start보다 과거 → +1년).
- **`test/facade_test.dart`** — 합본 `parseDewbead` happy/err 경로.

### §9 골든 테이블

| dewbead | type | start | end | allDay | location | title | review |
|---|---|---|---|---|---|---|---|
| `Et+1d15:00>회의` | event | 03-11 15:00 | — | F | — | 회의 | — |
| `Et+1d15:00~+1h>회의` | event | 03-11 15:00 | 03-11 16:00 | F | — | 회의 | — |
| `En+1h>콜` | event | 03-10 10:00 | — | F | — | 콜 | — |
| `En+30m>도착` | event | 03-10 09:30 | — | F | — | 도착 | — |
| `En+1d1h>픽업` | event | 03-11 10:00 | — | F | — | 픽업 | — |
| `Et+1d14:00~16:00>미팅` | event | 03-11 14:00 | 03-11 16:00 | F | — | 미팅 | — |
| `Et.fri19:00~+85m@소극장>공연` | event | 03-13 19:00 | 03-13 20:25 | F | 소극장 | 공연 | — |
| `Et+3w.thu>워크숍` | event | 04-02 00:00 | — | T | — | 워크숍 | — |
| `Et+1w.mon>` | event | 03-16 00:00 | — | T | — | (빈) | partialInfo |
| `Et+3d>정산` | event | 03-13 00:00 | — | T | — | 정산 | — |
| `T03-15>제출` | todo | — | 2026-03-15 00:00 | T | — | 제출 | inferredDate |
| `T2026-03-15>제출` | todo | — | 2026-03-15 00:00 | T | — | 제출 | — |
| `N` | none | — | — | F | — | null | — |
| `Et+1d22:00~02:00>마감조` †| event | 03-11 22:00 | 03-12 02:00 | F | — | 마감조 | — |

† §9 외 추가 골든 — ClockEndpoint 자정 넘김 회귀(spec §5).

---

## 13. 비기능

- 순수 Dart, null-safety, 외부 의존성 0(dart:core only). dev_dependencies: `lints`, `test`.
- 공개 API dartdoc. README(문법 요약 + 사용 예). CHANGELOG.
- `dart analyze` 무경고, `dart test` 통과, `dart format` 적용.
