# Interview preparation (simple English)

## The 15 questions
1. **What problem does it solve?** Companies send messy document events (repeats, late, out of order). Employees need one trustworthy answer about payment terms, with proof, and without seeing things they should not.
2. **Why FastAPI?** Fast to write, automatic validation with Pydantic, automatic docs at `/docs`, easy dependency injection for auth.
3. **Why PostgreSQL?** Real transactions, unique constraints, row/advisory locks. These make duplicate and concurrency rules safe at the database level.
4. **How does authentication work?** Each request has `Authorization: Bearer <key>`. We hash the key (SHA-256), compare it in constant time with six known hashes, and get `(company, role)`. Unknown key → 401. Wrong role → 403.
5. **How does company isolation work?** Company comes only from the key, never from the body. Every query filters by `company_id`, and unique keys include `company_id`.
6. **How are duplicates detected?** Canonical JSON (sorted keys) → SHA-256. Same `event_id`: same hash = `retry`, different = 409. Different `event_id` but same document+revision: same business fields = `duplicate_revision`, different = 409.
7. **How does revision management work?** Higher revision replaces the state; lower is `stale` (recorded, ignored). Both are written to `events`.
8. **What is a tombstone?** A withdrawn marker (`withdrawn = true`) that stays in `documents`. Because it keeps the revision number, an older upsert cannot bring the document back; only a higher revision can.
9. **How do transactions work?** `with factory.begin()` wraps everything: event row + document row commit together or not at all (tested by `test_transaction_rolls_back_on_failure`).
10. **Simultaneous requests?** Advisory lock per `(company, document)` → requests for one document run in a queue. Unique constraints are a second safety. If two inserts still collide, we retry the whole transaction.
11. **How are payment terms extracted?** One strict regex per line: `Payment terms: net N days.` No AI, no guessing.
12. **Finance vs Operations?** Finance reads `finance` and `operations` documents; Operations only `operations`.
13. **How do citations work?** Each citation is `document_id`, `revision`, exact line, taken from the same rows we used for the answer. Only latest, visible, non-withdrawn rows are ever read.
14. **How does Docker help?** Same environment everywhere; config via env vars; one image runs locally and on a host.
15. **How would I debug a production failure?** Status code → `/readyz` → logs (types only) → `db_check.py` → `events` table history for the document → reproduce with a test.

## Trace one request (API → database)
`POST /events` → `authenticate` (key→principal) → `require_feed` → `EventIn` validation → `ingest_event` → open transaction → find/create company row → advisory lock → look up `event_id` → look up same doc+revision → read document row `FOR UPDATE` → insert into `events` → insert/update `documents` → commit → JSON `{"status": ...}`.

## Live-coding practice
- **Inspect a failing test:** run `pytest -x -q tests/test_events.py`; read the assertion; print the `events` and `documents` rows; find which branch of `_process` ran.
- **Typical changes to practise:** (a) change the pattern to allow `net 30 days` without the final dot (edit `PAYMENT_LINE`, update `test_unit.py`); (b) return 201 for `applied` (edit `post_events`); (c) add a new visibility; (d) make `stale` return 202.
- **Bug-hunt exercise:** in `_process`, swap the order of the "same revision" check and the "stale" check; run tests and see which fail (rule D). Remove `.with_for_update()` or the advisory lock and run `pytest -m concurrency` to see the failures.
- **Explain a fix** in three sentences: what was wrong, what changed, which test proves it.

## Honesty note
State only what you actually did: which tests you ran, whether you used Neon or Docker, and that an AI assistant helped generate the code.
