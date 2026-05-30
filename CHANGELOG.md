## 0.2.0

- Rewrite to the dewbead v2 format. **Breaking.**
  - datetime split into `date_part` + optional `/time_part`.
  - Anchors carry their unit: `t` (day), `w` (week, weekday required),
    `mo` (month, day required); ISO absolute dates unchanged.
  - `n` is now a relative `/time_part` (from-now), valid only on `t` at offset 0.
  - Endpoints unified to `duration | datetime`; clock-only inheritance and the
    midnight-rollover correction are removed (end dates are always explicit).
  - Multi-record documents via `;;`.
  - `parseDewbead` now returns a partitioned `ParseResult { events, errors }`;
    `Result`/`Ok`/`Err` are removed in favor of `RecordError`.
  - `DewbeadType.none` and the unused model-owned `ReviewFlag`s
    (`vague_time`, `unclear_context`, `multiple_candidates`) are removed.
  - No past-time correction for `w`/`mo` anchors.

## 0.1.0

- Initial dewbead v1 parser
