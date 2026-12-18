# Supplier Document Management and Payment Terms Search API

A backend service that receives supplier-document events, keeps the latest revision of each document,
handles withdrawals, enforces who may see what, and answers **"What are the payment terms?"** with
evidence-based, deterministic answers (no LLM, no guessing).

## Problem statement
Two companies (Alder, Birch) send events about supplier documents. Events can arrive twice, late, or out of order.
Employees (Finance or Operations) ask about a supplier's payment terms. The answer must come from the **latest
visible, non-withdrawn** documents, must cite exact lines, and must never leak another company's or a restricted
document's information.

## Architecture
```
client ──HTTP──> FastAPI (app/main.py)
                   ├─ auth.py      API key -> (company, role)       401 / 403
                   ├─ schemas.py   strict validation (Pydantic)      422
                   ├─ events.py    ONE transaction per event:
                   │                 advisory lock(company, document)
                   │                 -> duplicate rules -> revision rules -> write event + document
                   └─ answers.py   latest docs -> visibility filter -> strict regex -> answer + citations
                         │
                  PostgreSQL (SQLAlchemy 2 + psycopg 3, Alembic migrations)
                  companies | events (history) | documents (current state / tombstones)
```

## Technology stack
Python 3.12 · FastAPI · PostgreSQL (Neon) · SQLAlchemy 2 · psycopg 3 · Alembic · Pydantic v2 · Pytest · Docker.
No external AI APIs. No paid services required.

## Folder structure
```
app/            main.py database.py models.py schemas.py auth.py events.py answers.py config.py
migrations/     env.py, versions/0001_initial_schema.py, 0002_constraints_and_companies.py
tests/          test_unit.py test_events.py test_answers.py test_auth.py test_concurrency.py test_scripts.py
scripts/        seed_data.py sample_data.py replay_fixtures.py db_check.py
docs/           migration_rehearsal.log
Dockerfile docker-compose.yml docker-entrypoint.sh requirements.txt alembic.ini .env.example
README.md OPERATIONS.md DEMO_AND_VIDEO.md INTERVIEW_PREP.md COMPLIANCE_AUDIT.md
```

## Database design
| Table | Purpose | Key constraints |
|---|---|---|
| `companies` | `alder`, `birch` | `UNIQUE(name)` |
| `events` | append-only history of every accepted event, full JSON + SHA-256 of canonical JSON + outcome | `UNIQUE(company_id, event_id)`, index `(company_id, document_id, revision)`, CHECKs (revision > 0, operation, visibility, upsert/withdraw field shape, outcome) |
| `documents` | current state, one row per document; `withdrawn=true` is the **tombstone** | `UNIQUE(company_id, document_id)`, index `(company_id, supplier_norm)`, FK to `events` |

event_id and document_id are unique **per company**, so Alder and Birch can reuse the same ids.

### How an event is decided (`app/events.py`)
1. Lock `(company, document)` with a PostgreSQL advisory transaction lock.
2. Same `event_id`: identical canonical content → `retry` (nothing changes); different → **409**.
3. Same document + revision, different `event_id`: same business fields → `duplicate_revision` (recorded); different → **409** (checked before the stale test, so it also applies to stale revisions).
4. Lower revision than current → `stale` (recorded, state untouched). Higher → `applied` (also restores a withdrawn document). Withdraw → tombstone.
5. Event row and document row are written in the same transaction. Unique constraints are the safety net; a lost race is retried and then answered correctly.

## Installation
```bash
python3.12 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env     # then edit; generate keys with: python -c "import secrets; print(secrets.token_urlsafe(32))"
set -a; source .env; set +a      # load .env into your shell
```

## Environment configuration
See `.env.example`. `DATABASE_URL` = what the app uses. `MIGRATION_DATABASE_URL` = what Alembic uses (falls back to `DATABASE_URL`).
`TEST_DATABASE_URL` = a database the tests are allowed to **wipe** (name must contain `test`).
Six API keys: `{ALDER,BIRCH}_{FEED,FINANCE,OPERATIONS}_KEY`. Keys are kept in memory only as SHA-256 digests and compared in constant time.

## Database migrations (Alembic)
```bash
alembic upgrade head          # fresh setup or upgrade
alembic current               # show level
alembic downgrade -1          # roll back one step (rehearse on a disposable DB / Neon branch only!)
alembic history
```
A rehearsal (upgrade, downgrade with data present, full rollback, re-upgrade) is recorded in `docs/migration_rehearsal.log`.
Never experiment on production data: create a Neon **branch** or a local throw-away database first.

## Running the application
```bash
alembic upgrade head
uvicorn app.main:app --reload --port 8000        # docs at http://localhost:8000/docs
```
Docker (needs Docker; **not tested in the authoring sandbox** – see COMPLIANCE_AUDIT.md):
```bash
docker compose up --build       # PostgreSQL + API, migrations run at start
```

## API
Auth header on every call: `Authorization: Bearer <key>`. The key decides company and role.

| Endpoint | Who | Success | Errors |
|---|---|---|---|
| `POST /events` | feed keys only | 200 `{"status": applied\|stale\|retry\|duplicate_revision, event_id, document_id, revision}` | 401 bad key · 403 reader key · 409 conflict · 422 invalid |
| `POST /answers` | finance / operations keys only | 200 `{status, payment_terms_days, answer, citations[]}` | 401 · 403 feed key · 422 invalid or unsupported question |
| `GET /healthz` `GET /readyz` | anyone | liveness / DB readiness (503 if DB down) | |

```bash
curl -X POST localhost:8000/events -H "Authorization: Bearer $ALDER_FEED_KEY" -H "Content-Type: application/json" -d '{
  "event_id":"evt-1","document_id":"doc-1","revision":1,"operation":"upsert",
  "supplier":"Acme Supplies","visibility":"finance","excerpt":"Payment terms: net 30 days."}'
# {"status":"applied","event_id":"evt-1","document_id":"doc-1","revision":1}

curl -X POST localhost:8000/answers -H "Authorization: Bearer $ALDER_FINANCE_KEY" -H "Content-Type: application/json" \
  -d '{"supplier":" acme supplies ","question":"What are the payment terms?"}'
# {"status":"answered","payment_terms_days":30,"answer":"Net 30 days",
#  "citations":[{"document_id":"doc-1","revision":1,"excerpt":"Payment terms: net 30 days."}]}
```
Other answers: `{"status":"insufficient_evidence","payment_terms_days":null,"answer":null,"citations":[]}` and
`{"status":"conflicting_evidence","payment_terms_days":null,"answer":null,"citations":[...all visible lines...]}`.
A conflict looks like `409 {"status":"conflict","error":"event_id_conflict"|"revision_conflict","detail":"..."}`.

Only lines that are **exactly** `Payment terms: net N days.` (N a positive integer) count.
HTTP status choice (assumption): every non-conflict outcome (including `stale`, `retry`, `duplicate_revision`) is 200, because the event was handled correctly; the machine-readable `status` field tells them apart.

## Testing
All commands assume `export TEST_DATABASE_URL=postgresql://synq:synq@localhost:5432/synq_test` for anything beyond unit tests.
```bash
pytest -m unit                 # 39 tests, NO database, works offline
pytest -m integration          # DB tests (includes the concurrency ones)
pytest -m concurrency          # simultaneous requests against real PostgreSQL
pytest                         # everything
```
Local setup of PostgreSQL for tests: `docker compose up -d db` (creates `synq_dev` and `synq_test`) or install PostgreSQL 16.
The suite drops and rebuilds the test schema using the real Alembic migrations, so migrations are exercised on every run.

**Local vs real:** unit tests prove logic only. Concurrency is proven **only** by tests that use real PostgreSQL connections
(`tests/test_concurrency.py`). SQLAlchemy-on-SQLite or mocks are never used and would not replace them.

## Neon PostgreSQL setup
1. Create a free project at neon.tech; copy the connection strings from the dashboard.
2. **Direct** host (`ep-xxx.region.aws.neon.tech`): one real PostgreSQL connection per client. Use it for **migrations** (`MIGRATION_DATABASE_URL`) and for any session-level feature.
3. **Pooled** host (`ep-xxx-pooler...`): goes through PgBouncer in transaction mode; many clients share few connections. Use it for the **running app** (`DATABASE_URL`).
4. Session-state caution: with transaction pooling, session settings (`SET`, session advisory locks, `LISTEN`, temp tables) and server-side prepared statements may not survive between transactions. This app only uses **transaction-scoped** advisory locks (`pg_advisory_xact_lock`) and sets `prepare_threshold=None`, so it is safe on the pooler. Alembic needs the direct host.
5. Always include `?sslmode=require`.
6. Test with a **Neon branch** (Console → Branches → Create) and point `TEST_DATABASE_URL` at it (the database name must contain `test`; create `synq_test` in the branch).
7. Smoke test: `python scripts/db_check.py` (prints the target with the password hidden, checks connection, SSL, tables, migration level, key constraints).

> Status: the Neon steps above were written from documentation and **have not been run** against a real Neon project by the author of this code. Run `db_check.py`, `alembic upgrade head` and `pytest` against your own Neon branch and record the results yourself.

## Seed data and fixture replay
```bash
python scripts/seed_data.py                                   # repeatable; prints each outcome and row counts
python scripts/seed_data.py --write-jsonl /tmp/sample.jsonl   # our own sample in the replay format
ALDER_FEED_KEY=... BIRCH_FEED_KEY=... python scripts/replay_fixtures.py /tmp/sample.jsonl --base-url http://localhost:8000
```
`replay_fixtures.py` reads one line at a time (`{"feed": ..., "event": {...}}`), sends only `event` with that feed's key,
continues after expected 409s, prints a summary, never prints keys, and exits 1 on unexpected errors.
Assumption: feed names are `alder` / `birch` (also accepts `alder-feed`, case-insensitive). If the real fixture names feeds differently, change `feed_name()`.

## Deployment
The container reads `$PORT` and all config from environment variables. Any host that runs a Docker image and gives you env vars works
(for example Render or Koyeb free tiers; limits change often, so check current terms). Typical free-tier limits: the service sleeps when idle
(first request is slow), small CPU/RAM, limited hours. Neon's free tier also suspends idle compute (first query after idle is slower).
Run `alembic upgrade head` as a release step (or set `RUN_MIGRATIONS=true`). **No deployment has been performed or verified.**

## Troubleshooting
| Symptom | Likely cause / fix |
|---|---|
| All requests 401 | Key env vars not exported in the shell/container that runs the API |
| `RuntimeError: DATABASE_URL is not set` | Load `.env` (`set -a; source .env; set +a`) |
| 503 `Database temporarily unavailable` | DB down, Neon waking up, wrong URL; check `/readyz`, `scripts/db_check.py` |
| `prepared statement ... does not exist` | Using a pooler without `prepare_threshold=None` (already set in `app/database.py`) |
| Migration hangs/fails on Neon | You used the pooled host; use the direct host in `MIGRATION_DATABASE_URL` |
| Tests: "Refusing to wipe database" | `TEST_DATABASE_URL` name must contain `test` |
| 422 on `/events` | Unknown field, withdraw with supplier/visibility/excerpt, revision not a positive integer |

## CLI cheat-sheet
```bash
pip install -r requirements.txt            # install
uvicorn app.main:app --port 8000           # start API
docker compose up --build                  # Docker
alembic upgrade head                       # migrate
python scripts/seed_data.py                # seed
pytest -m unit                             # unit tests
pytest -m integration                      # integration tests
pytest -m concurrency                      # PostgreSQL concurrency tests
python scripts/db_check.py                 # connectivity / migration check
python scripts/replay_fixtures.py FILE.jsonl --base-url URL   # replay a fixture
```
