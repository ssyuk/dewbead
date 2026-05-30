# dewbead v2 마이그레이션 설계 (0.2.0)

> 대상: `dewbead-v2.md` 스펙을 Dart 파서/리졸버에 구현. v1(0.1.0)은 폐기하고 코드 전체를 v2로 교체.
> 기존 2단계 아키텍처(NOW 격리: `parse` → `resolve`)는 유지하고 내부 문법을 v2로 바꾼다.
> v1 레거시 호환은 제공하지 않는다(v1이 필요하면 0.1.0 패키지를 쓴다).

---

## 1. 범위

**구현(v2 스펙 전체):**
- datetime 재설계: `date_part` + 선택적 `/time_part` 분리
- 앵커=단위: `t`(일) / `w`(주, 요일 필수) / `mo`(달, 일 필수) / 절대(ISO)
- `n`을 상대 시각 time_part로 격하(date_part는 `t` offset 0 고정)
- endpoint 통일: `duration | datetime` (clock-only 상속·자정 보정 폐지)
- `mo` 월 산술 + 말일 클램프
- 다중 레코드 `;;` (문서 단위)
- 코드 전용 review 플래그 3종

**비-코드 변경:**
- `pubspec.yaml` 0.1.0 → 0.2.0
- `CHANGELOG.md`, `README.md`, `example/dewbead_example.dart` v2로 갱신
- `dewbead-v1.md`는 참조용으로 **보존**(수정 안 함)

**범위 밖:** 의미론 플래그(`vague_time` 등, v2 §10), v1 호환 레이어.

---

## 2. 아키텍처

```
parseDewbead(document, now, {sourceText})  →  ParseResult
  └─ parse(document)        →  ({List<DewbeadAst> asts, List<RecordError> errors})   (NOW-free)
       └─ _parseRecord(seg) →  DewbeadAst | RecordError                              (레코드 1개)
  └─ resolve(ast, now, ...) →  ParsedEvent                                           (레코드 단위, NOW 적용)
```

- `parse`가 `;;`로 먼저 분리 후 레코드별 파싱. 제목·location은 `;;` 불포함(§2)이라 전역 분리 안전.
- 각 세그먼트는 trim 후 파싱(레코드 사이 공백 및 모델 선행 공백 흡수, §10.4 권장과 일치).
- `resolve`만 NOW를 만진다. AST에는 절대 날짜·시각 계산 결과가 없다.

---

## 3. 공개 타입 (`types.dart`)

### 변경/제거
- `Result<T>` / `Ok<T>` / `Err<T>` sealed class **제거** → `ParseResult` + `RecordError`로 대체.
- `typedef ParseResult = Result<ParsedEvent>` 제거 → 아래 클래스로 재정의.
- `typedef AstResult = Result<DewbeadAst>` 제거(stage1은 Dart record 반환).
- `DewbeadType`: `none` **제거** → `event | todo`. (`N` → `events:[]`이므로 none ParsedEvent 발생 불가)
- `ReviewFlag`: `vagueTime` / `unclearContext` / `multipleCandidates` **제거** → `partialInfo | inferredDate | inferredTitle`.

### 신규
```dart
/// 레코드별 부분 실패를 담는 최상위 파싱 결과.
class ParseResult {
  final List<ParsedEvent> events;
  final List<RecordError> errors;
}

/// 실패한 레코드 1개의 사유.
class RecordError {
  final ParseError reason;
  final String rawInput;   // 실패한 세그먼트 원문
}
```
- `==`/`hashCode`/`toString`은 기존 클래스들과 동일 스타일로 제공.
- `RecordError`는 `package:collection` 없이 직접 비교.

### 유지
- `ParsedEvent` 필드 동일(type, title, isAllDay, start, end, location, review).
- `ParseError` enum 그대로 재사용:
  `empty, notADewbead, missingTitleMarker, malformedDatetime, malformedEndpoint, invalidClock, invalidDate, multipleEndpoints, todoWithEndpoint`.
  신규 제약 위반(요일 누락·일 누락·`t+3/n+1h`·`w.17`·`mo.fri`)은 `malformedDatetime`로 흡수.

---

## 4. AST (`ast.dart`)

```dart
// ── 단위/요일 (Delta·TimeUnit·Weekday 유지) ──
enum TimeUnit { day, hour, minute }            // Delta 단위
enum Weekday { mon, tue, wed, thu, fri, sat, sun }  // index 0..6 → ISO 1..7
class Delta { int signedValue; TimeUnit unit; }

// ── date_part (앵커=단위, offset 0은 생략→0) ──
sealed class DatePart {}
final class TodayDate    extends DatePart { int offset; }                 // t, t+1, t-2
final class WeekDate     extends DatePart { int offset; Weekday weekday; } // w.fri, w+1.mon
final class MonthDate    extends DatePart { int offset; int dom; }        // mo.17, mo+1.5
final class AbsoluteDate extends DatePart { int? year; int month; int day; } // 2026-03-15, 03-15

// ── time_part (선택, "/" 뒤. 없으면 종일) ──
sealed class TimePart {}
final class ClockTime    extends TimePart { int hour; int minute; }       // 15:00
final class RelativeTime extends TimePart { List<Delta> deltas; }         // n+1h, n+1d1h

// ── datetime = date_part + time_part? ──
class Datetime { DatePart date; TimePart? time; }   // time==null → 종일

// ── endpoint (~ 뒤, E 전용) ──
sealed class EndpointSpec {}
final class DurationEndpoint extends EndpointSpec { List<Delta> deltas; }  // +90m (첫 글자 +/-)
final class DatetimeEndpoint extends EndpointSpec { Datetime datetime; }   // t+2/02:00 등

// ── record ──
final class DewbeadAst {
  DewbeadType type;        // event | todo
  Datetime when;           // 항상 non-null
  EndpointSpec? endpoint;  // E만, 선택
  String? location;
  String? title;
}
```

**제거(v1):** `TodayAnchor`(unit d/w·inline clock), `NowAnchor`, `ClockEndpoint`, `AbsoluteEndpoint`,
`DateUnit{day,week}` enum, 독립 `Clock` 클래스(→`ClockTime`로 흡수).

---

## 5. 파서 (`parser.dart`)

### 문서 단위
```
parse(document):
  s = document.trim()
  if s.isEmpty            → (asts: [], errors: [RecordError(empty, document)])
  if s == "N"            → (asts: [], errors: [])
  for seg in s.split(";;"):
     _parseRecord(seg.trim()) → asts.add(ast) 또는 errors.add(RecordError(reason, seg))
```
- 세그먼트 `"N"`(예: `E…;;N`)은 레코드로서 무효 → `notADewbead`(N은 문서 전용, §2).

### 레코드 단위 (`_parseRecord`)
1. 첫 글자 → type (`E`/`T`, 그 외 `notADewbead`)
2. 첫 `>` → title(이후 전부), 없으면 `missingTitleMarker`
3. `@` → location(있으면), 빈 location(`@>`)은 `null`로 정규화(§10.5)
4. 남은 when을 `~`로 분리: 2개 초과 `multipleEndpoints`, T인데 endpoint 있으면 `todoWithEndpoint`
5. when → `_parseDatetime`, endpoint → `_parseEndpoint`

### datetime (`_parseDatetime`)
- 첫 `/`로 date_part·time_part 분리(`/` 2개 이상 → `malformedDatetime`).
- date_part 첫 토큰 분기:
  - `t…`  → `TodayDate` (`t`, `t±N`)
  - `w…`  → `WeekDate` (`w[±N].WD`, **요일 정규식 필수**)
  - `mo…` → `MonthDate` (`mo[±N].D`, **일 정규식 필수**, 1..31)
  - 그 외 → `AbsoluteDate` (`(yyyy-)mm-dd`)
  - `w.17`/`mo.fri` 교차는 정규식 불일치 → `malformedDatetime`.
- time_part 있으면:
  - `n…` → `RelativeTime`. **date_part가 `TodayDate(offset 0)`가 아니면 `malformedDatetime`** (`t+3/n+1h` 금지, §4).
  - 그 외 → `ClockTime` (HH:MM, 범위 위반 `invalidClock`).

### endpoint (`_parseEndpoint`)
- 첫 글자 `+`/`-` → `DurationEndpoint`(delta 연쇄).
- 그 외 → `DatetimeEndpoint` (`_parseDatetime` 재사용 → 날짜 명시 강제).

---

## 6. 절대화 (`resolver.dart`, §7)

`resolve(DewbeadAst, now, {sourceText}) → ParsedEvent`

### date_part
| 토큰 | 계산 |
|---|---|
| `TodayDate(o)` | today(00:00) + o일 |
| `WeekDate(o, wd)` | (today + o·7일)가 속한 주(월요일 시작)의 wd요일 |
| `MonthDate(o, d)` | now.month±o → (12 모듈로 + 연도 carry)한 달의 d일. **d > 말일이면 말일 클램프 → `inferredDate`** |
| `AbsoluteDate` | year 있으면 그대로 / 없으면 기준보다 과거면 +1년 → `inferredDate` |

- 말일 계산: `DateTime(y, m+1, 0).day`.
- **과거 보정 없음(§10):** `w`/`mo`가 NOW보다 과거여도 그대로. (절대 `MM-DD`만 연도추론으로 +1년 — 이는 보정이 아니라 연도 결정)

### time_part
| 토큰 | 계산 |
|---|---|
| `ClockTime` | date_part가 잡은 날에 HH:MM 합성, `isAllDay=false` |
| `RelativeTime` | `now.add(Σdelta)` (date_part 무시; 파서가 `t` offset 0 보장), `isAllDay=false` |
| 없음 | date 00:00, `isAllDay=true` |

### endpoint
| 형태 | 계산 |
|---|---|
| `DurationEndpoint` | `start + Σdelta` |
| `DatetimeEndpoint` | datetime을 위 규칙으로 절대화. **단, AbsoluteDate 연도 생략 추론 기준 = start**(§7). endpoint 쪽 연도추론/mo클램프도 `inferredDate`에 합산 |

- 통일 헬퍼 `_resolveDatetime(dt, now, {absRef})`: `absRef`는 AbsoluteDate 연도추론 기준(기본 today, endpoint는 start). 완성된 후보를 `absRef`와 비교해 과거면 +1년.
- **Todo:** datetime → `end`(마감), `start=null`.
- **타임존:** 결과는 항상 now와 동일 오프셋(naive local DateTime, `Z` 없음).

---

## 7. review 플래그 (§8, 레코드 단위)
- `partialInfo`: `title`이 null/빈 문자열일 때
- `inferredDate`: `MM-DD` 연도 채움 **또는** `mo` 말일 클램프(start/endpoint 어디서든)
- `inferredTitle`: `sourceText` 주어지고, 정규화한 `title`이 정규화한 `sourceText`의 substring이 아닐 때.
  정규화 = 공백·유니코드 구두점/기호 제거 + 소문자(v1 로직 유지). `sourceText` 생략 시 판정 보류.

---

## 8. 예제 (자기검증용, NOW=`2026-03-10T09:00:00+09:00`, 화)

| dewbead | events 결과 |
|---|---|
| `Et+1/15:00>회의` | 03-11 15:00 (event) |
| `Et+1/15:00~+1h>회의` | 03-11 15:00–16:00 |
| `Et/n+1h>콜` | 03-10 10:00 |
| `Et/n+1d1h>픽업` | 03-11 10:00 |
| `Ew.fri/19:00~+85m@소극장>공연` | 03-13 19:00–20:25 @소극장 |
| `Ew+3.thu>워크숍` | 04-02 종일 |
| `Ew+1.mon>` | 03-16 종일, title 없음 → `partialInfo` |
| `Et+3>정산` | 03-13 종일 |
| `Tmo+1.17>정기검진` | 마감 04-17 종일 (todo, start=null) |
| `Tmo.5>회비` | 마감 03-05 종일 (과거 보정 없음) |
| `T03-15>제출` | 마감 03-15 (연도추론 → `inferredDate`) |
| `Et+1/22:00~t+2/02:00>마감조` | 03-11 22:00 – 03-12 02:00 (종료 날짜 명시) |
| `Et+1/15:00>회의;;Tw.fri>보고서` | events 2개 (03-11 회의 + 03-13 보고서 마감) |
| `N` | `events:[], errors:[]` |

부분 실패: `E…;;쓰레기` → `events:[E…], errors:[RecordError(_, "쓰레기")]`.

---

## 9. 테스트 전략 (TDD)

`test/`의 6개 파일을 v2로 갱신:
- `types_test.dart` — `ParseResult`/`RecordError` 동등성, 플래그/타입 enum
- `ast_test.dart` — 새 AST 노드 동등성
- `parser_test.dart` — 앵커 4종, time_part 2종, endpoint 2종, 제약 거부(요일/일 누락·`t+3/n+1h`·`w.17`·`mo.fri`·`multipleEndpoints`·`todoWithEndpoint`), `;;` 분리·부분실패, `N`, 빈 입력
- `resolver_test.dart` — date_part/time_part/endpoint 절대화, mo 클램프, 연도추론, 플래그 부착, Todo 라우팅, 과거 비보정
- `facade_test.dart` — `parseDewbead`가 `ParseResult{events,errors}`로 매핑, sourceText→inferredTitle
- `golden_test.dart` — **v2 §9 예제표**(NOW=2026-03-10T09:00+09:00 화)를 골든 케이스로

검증: `dart analyze` clean + `dart test` 전부 통과.

---

## 10. 결정 요약
- 최상위 반환 = `ParseResult { List<ParsedEvent> events; List<RecordError> errors; }` (partition 스타일, `Result/Ok/Err` 제거)
- `N` → `events:[], errors:[]`
- `DewbeadType.none` 제거(N→[]의 귀결)
- 모델 플래그 3종 제거(v2 §8)
- `RecordError`에 `index` **미포함**(rawInput으로 식별 충분, YAGNI)
- endpoint 연도추론/mo클램프도 `inferredDate`에 합산
