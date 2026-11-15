#!/bin/bash
set -e

# Run only if app user/pass are provided
if [ -n "$DB_APP_USER" ] && [ -n "$DB_APP_PASS" ]; then
  echo "Creating application user $DB_APP_USER..."

  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
    -v app_user="$DB_APP_USER" \
    -v app_pass="$DB_APP_PASS" \
    -v pg_user="$POSTGRES_USER" <<'EOSQL'
    SELECT CASE
      WHEN NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'app_user')
        THEN format('CREATE USER %I WITH PASSWORD %L', :'app_user', :'app_pass')
    END \gexec

    -- Grant connection to the app database
    SELECT format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), :'app_user') \gexec

    -- Allow schema usage
    SELECT format('GRANT USAGE ON SCHEMA public TO %I', :'app_user') \gexec

    -- Allow DML on tables
    SELECT format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO %I', :'app_user') \gexec

    -- Ensure future tables also get rights
    SELECT format('ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO %I', :'app_user') \gexec

    -- Allow DDL on schema (table ownership for Liquibase migrations)
    SELECT format('GRANT CREATE ON SCHEMA public TO %I', :'app_user') \gexec

    -- Allow privileges on tables created by superuser
    SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT ALL ON TABLES TO %I', :'pg_user', :'app_user') \gexec

    -- Grant sequence privileges (needed for auto-increment IDs)
    SELECT format('GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO %I', :'app_user') \gexec

    -- Ensure future sequences also get rights
    SELECT format('ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO %I', :'app_user') \gexec
EOSQL
else
  echo "Skipping app user creation — DB_APP_USER or DB_APP_PASS not set"
fi

# Optional confined tenant role for PostgreSQL Row-Level Security (roadmap R14):
# NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS, never owns tables or creates objects in public,
# so ENABLE ROW LEVEL SECURITY policies strictly govern every query on its connections.
if [ -n "$DB_TENANT_USER" ] && [ -n "$DB_TENANT_PASS" ]; then
  echo "Creating confined RLS tenant user $DB_TENANT_USER..."

  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
    -v tenant_user="$DB_TENANT_USER" \
    -v tenant_pass="$DB_TENANT_PASS" \
    -v app_user="${DB_APP_USER:-$POSTGRES_USER}" <<'EOSQL'
    SELECT CASE
      WHEN EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'tenant_user')
        THEN format('ALTER ROLE %I WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS PASSWORD %L', :'tenant_user', :'tenant_pass')
      ELSE format('CREATE ROLE %I WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS PASSWORD %L', :'tenant_user', :'tenant_pass')
    END \gexec

    SELECT format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), :'tenant_user') \gexec
    SELECT format('GRANT USAGE ON SCHEMA public TO %I', :'tenant_user') \gexec
    SELECT format('REVOKE CREATE ON SCHEMA public FROM %I', :'tenant_user') \gexec
    SELECT format('GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO %I', :'tenant_user') \gexec
    SELECT format('GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA public TO %I', :'tenant_user') \gexec
    SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO %I', :'app_user', :'tenant_user') \gexec
    SELECT format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA public GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO %I', :'app_user', :'tenant_user') \gexec
EOSQL
fi
