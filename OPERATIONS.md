# OPERATIONS

## 1. Readiness checks
- `GET /healthz` → 200 means the process is up. `GET /readyz` → 200 means the database answers (503 otherwise).
- `python scripts/db_check.py` → connection, SSL, tables, migration level == head, key constraints present.
- `alembic current` shows `0002 (head)`.
- Smoke: post one event with the feed key (expect `applied`), ask `/answers` with a reader key, then re-post the event (expect `retry`).
- Config: all six `*_KEY` variables are set (a missing key silently disables that credential → 401 for that user).

## 2. Diagnosing repeated errors after deployment
1. Read the status code: **401** → keys/headers; **403** → wrong role for endpoint; **409** → client sent conflicting data (not a server fault); **422** → payload invalid; **503** → database unreachable; **500** → bug or DB error.
2. Check `/readyz` and `db_check.py`. 503s right after idle on Neon/free hosts are usually cold starts: retry after a few seconds.
3. Logs show only company, document id, status and exception **types** (never keys, excerpts, or connection strings). Search for `database unavailable`, `integrity race`.
4. After a deploy, 500s that mention missing tables/columns mean migrations were not applied: run `alembic upgrade head` with the **direct** URL.
5. Many `integrity race, retrying` lines mean heavy simultaneous traffic on the same document: harmless (the retry resolves it) but worth watching.
6. Compare the failing request with the events table: `SELECT event_id, revision, outcome, received_at FROM events WHERE document_id = '...' ORDER BY id;`

## 3. How to verify a customer answer
1. Take the citations in the response (document_id, revision, excerpt).
2. In SQL, for that company: `SELECT document_id, revision, withdrawn, visibility, supplier, excerpt FROM documents WHERE company_id = (SELECT id FROM companies WHERE name='alder') AND supplier_norm = lower(trim('Acme Supplies'));`
3. Confirm: revision equals the cited one, `withdrawn` is false, visibility is allowed for the asker's role, and the cited line exists in `excerpt` exactly as `Payment terms: net N days.`
4. Confirm there is no other visible document for that supplier with a different N (that would be `conflicting_evidence`).
5. Use the `events` table to explain history (stale, withdrawn, duplicate revisions).

## 4. Known limitations and gaps
- Only one question is supported. Only the exact line format is recognised (by design).
- Written from the project brief, **not** from the original assignment text/fixture; status codes (200 vs 201) and feed names in the JSONL are assumptions to confirm.
- Neon, Docker and hosting were **not** tested by the author in the build sandbox.
- Supplier matching is trim + case-folding only (no accent or spelling normalisation).
- No rate limiting, key rotation, or audit log of rejected (409/422) requests.
- Withdrawn documents drop their supplier/excerpt from the current-state table (history keeps the original events).
- Excerpt max length is 20,000 characters (our choice).

## 5. Next engineering priority
Run the full suite and the replay against a **Neon branch** and a real deployment, then add structured request-ID logging plus metrics (409/422/503 counts) so production problems can be traced from one request to its database rows.

## 6. One important design decision
**Concurrency is controlled by a per-document PostgreSQL advisory lock *plus* database constraints.** The lock makes simultaneous events for the same document queue up, so decisions (retry, duplicate_revision, stale, applied) are clean and the highest revision wins regardless of arrival order. The unique constraints stay as the last line of defence: even if the lock were removed, the database would still refuse duplicate `(company_id, event_id)` or `(company_id, document_id)` rows. Transaction-scoped locks were chosen over session-level ones because they are released automatically and are safe behind Neon's pooler.

## 7. A mistake prevented by testing (honest account)
No real bug was found in the final code during the build. Instead, a **mutation check** was run: the advisory lock, the row lock and the integrity-race retry were deliberately removed. between 5 and 8 of the 9 concurrency tests failed (the number varies with timing; clients got `RuntimeError` race failures and wrong counts of `applied`/`duplicate_revision` results), and after restoring the code all 9 passed. This shows the concurrency tests can actually detect broken locking, and that the unique constraints alone keep the data consistent but not the responses.
