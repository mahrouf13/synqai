# Private demonstration checklist and video outline

Tick each box **only** after you personally did it and saw the result. Do not claim anything you did not run.

## Setup (before the call)
- [ ] `docker compose up -d db` (or local PostgreSQL), `export` your env vars, `alembic upgrade head`
- [ ] `python scripts/db_check.py` shows all OK
- [ ] `uvicorn app.main:app --port 8000` and open `http://localhost:8000/docs`

## Demo steps
| # | Step | What to run / show | Expected |
|---|---|---|---|
| 1 | Startup | `/readyz` | `{"status":"ready"}` |
| 2 | Ingest | POST upsert (Alder feed key) | `applied` |
| 3 | Duplicate retry | send the same JSON again, then with keys reordered | `retry`, only 1 row in `events` |
| 4 | Conflict | same `event_id`, different excerpt | HTTP 409 |
| 5 | Stale | send revision 2, then revision 1 (new event id) | second is `stale`, answer unchanged |
| 6 | Duplicate revision | same doc+revision, new event id, same fields | `duplicate_revision` |
| 7 | Withdrawal | withdraw at revision 3, ask question; then send old upsert (rev 2) | `insufficient_evidence`; old upsert is `stale` |
| 8 | Access restrictions | finance-only doc: ask with finance key, then operations key | operations gets same response as unknown supplier |
| 9 | Reader cannot ingest | POST /events with a reader key | 403; bad key → 401 |
| 10 | Correct answer | ask with finance key | `answered` + citation |
| 11 | Conflicting evidence | two docs with net 30 / net 60 | `conflicting_evidence`, no value, both citations |
| 12 | Company isolation | ask Birch reader for an Alder supplier | `insufficient_evidence` |
| 13 | Database check | `psql`: `SELECT event_id, revision, outcome FROM events;` and `SELECT document_id, revision, withdrawn FROM documents;` | matches steps above |
| 14 | Tests | `pytest -m unit`, `pytest -m concurrency`, `pytest` | all green (note the counts you see) |

## Video outline (about 5 minutes)
1. **What it does (30s):** supplier-document events in, trustworthy payment-terms answers out.
2. **Architecture (60s):** draw: client → FastAPI → PostgreSQL; auth, events, answers modules; events + documents tables.
3. **Technologies (30s):** FastAPI, PostgreSQL/Neon, SQLAlchemy, Alembic, Pydantic, Pytest, Docker; why no LLM.
4. **Key engineering decisions (90s):** canonical JSON for duplicates; tombstones; advisory lock + unique constraints; company-scoped uniqueness; the answers query only reads *latest* documents so no fallback leaks.
5. **Live demo (90s):** steps 2, 3, 5, 7, 8, 11 above.
6. **Tests I personally verified (30s):** list only what you actually ran, e.g. "I ran ____ and saw ____".
7. **How AI coding assistance was used (30s):** "An AI assistant generated the first implementation and tests from my specification. I read the code, ran the suite myself, and I can explain/modify it." Say only what is true for you.
