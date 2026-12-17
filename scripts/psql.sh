#!/bin/bash
set -euo pipefail

exec psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" "$@"
