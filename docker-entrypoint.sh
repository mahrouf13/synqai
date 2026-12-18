#!/bin/sh
set -e
# Optional: apply migrations at start (handy locally; in production prefer a separate release step).
if [ "$RUN_MIGRATIONS" = "true" ]; then
  alembic upgrade head
fi
# Hosts like Render/Koyeb pass $PORT; fall back to the CMD default otherwise.
if [ -n "$PORT" ] && [ "$1" = "uvicorn" ]; then
  exec uvicorn app.main:app --host 0.0.0.0 --port "$PORT"
fi
exec "$@"
