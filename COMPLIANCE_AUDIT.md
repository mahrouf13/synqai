# Final compliance audit

Run in the build sandbox against **real PostgreSQL 16 (local)**: `pytest` → **126 passed** (39 unit, 87 integration incl. 9 concurrency).
Audit is against the project brief you supplied. The original assignment text was not available, so compare it yourself.

Legend: ✅ implemented and verified here · ⚠️ implemented, not verified in this environment · ❌ not done

| # | Requirement | Where | Test(s) | Result | Gaps |
|---|---|---|---|---|---|
| 5 | Six credentials; company/role from key; company never from body | `config.py`, `auth.py` | `test_auth.py` (all), `test_unit::test_credentials_hashed_and_unique` | ✅ | — |
| 5 | Keys/confidential data not logged | `main.py` handlers, `events.py` logging | `test_keys_never_appear_in_logs_or_errors`, `test_validation_error_does_not_echo_body` | ✅ | no log-review of a hosted environment |
| 5 | Company-scoped event_id/document_id | `models.py`, migration 0001 | `test_same_ids_allowed_in_different_companies`, `test_company_scoped_uniqueness_under_race`, `test_database_rejects_duplicates...` | ✅ | — |
| 6 | `POST /events` validation (all listed rules, unknown fields, bool revision, withdraw fields) | `schemas.py`, `main.py` | `test_events.py::test_invalid_events_rejected_and_change_nothing` (17 cases), `test_unit.py` | ✅ | — |
| 7 | Revision rules, tombstone, restore, history | `events.py` | `test_higher_revision_replaces`, `test_lower_revision_is_stale_and_recorded`, `test_stale_upsert_cannot_restore_withdrawn`, `test_higher_upsert_restores_withdrawn`, `test_history_records_every_accepted_event_only` | ✅ | — |
| 8 | Duplicate rules A–F, statuses | `events.py` | `test_identical_event_is_retry...`, `..._changed_content_is_409`, `test_key_order_does_not_matter`, `test_duplicate_revision`, `test_conflicting_revision_is_409`, `test_duplicate_revision_detected_even_when_stale` | ✅ | HTTP codes (200/409) are my choice |
| 9 | Real PostgreSQL, constraints, atomic transactions, locking | `models.py`, migrations, `events.py` | `test_database_rejects_duplicates_and_bad_rows_directly`, `test_transaction_rolls_back_on_failure`, `test_concurrency.py` | ✅ local PostgreSQL | not run on Neon |
| 10 | `POST /answers` rules 1–9, three outcomes, exact pattern | `answers.py` | `test_answers.py` (19 tests), `test_unit.py` extraction tests | ✅ | — |
| 11 | Citation security/accuracy | `answers.py` | `test_citations_match_database_records`, `test_only_latest_revision_is_cited`, `test_operations_gets_same_response...`, `test_no_fallback...`, `test_error_responses_do_not_leak_excerpts` | ✅ | — |
| 12 | Alembic migrations, rehearsal | `migrations/`, `docs/migration_rehearsal.log` | rehearsal log (upgrade, downgrade with data, full rollback, re-upgrade); suite builds schema via Alembic every run | ✅ local disposable DB | not rehearsed on a Neon branch |
| 13 | Sample data, repeatable seed | `scripts/seed_data.py`, `sample_data.py` | `test_scripts.py::test_seed_*` | ✅ | — |
| 14 | Pytest coverage list (ingestion, duplicates, revisions, auth, answers) | `tests/` | 126 tests | ✅ | — |
| 14 | Concurrency on real PostgreSQL (dedup, highest revision, atomicity, company scope) | `tests/test_concurrency.py` | 9 tests incl. HTTP-level via live uvicorn; mutation check (5–8 of 9 fail without locking) | ✅ local PostgreSQL | Neon not used |
| 15 | Neon configuration & verification | `.env.example`, `scripts/db_check.py`, README | `db_check.py` run on local PostgreSQL only | ⚠️ | **Not verified on Neon** (no access from build sandbox) |
| 16 | Dockerfile, compose, requirements, ignore files, env example | repo root | none runnable here | ⚠️ | **Docker build/compose not run** (Docker unavailable in sandbox). Deployment not performed |
| 17 | `replay_fixtures.py` | `scripts/` | `test_replay_script_against_live_server`, `test_replay_reports_unexpected_errors` | ✅ | feed-name format assumed |
| 18 | CLI commands documented | README | commands run in sandbox: pytest, alembic, seed, db_check, uvicorn+curl | ✅ | docker commands untested |
| 19 | Offline mode | README | `pytest -m unit` passes with an unreachable DB URL | ✅ | offline ≠ concurrency proof (stated in README) |
| 20 | README, OPERATIONS | repo root | — | ✅ | Neon/hosting text is documentation only |
| 21 | Demo checklist & video outline | `DEMO_AND_VIDEO.md` | — | ✅ | you must tick items yourself |
| 23/24 | Interview preparation | `INTERVIEW_PREP.md` | — | ✅ | — |
