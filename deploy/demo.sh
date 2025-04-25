#!/usr/bin/env bash
# Local developer demo. Never use the administrator connection on a public host.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${ACCEPT_EULA:?Read the SQL Server Developer terms and set ACCEPT_EULA=Y to accept}"
[[ "$ACCEPT_EULA" == Y ]] || exit 1
for tool in docker node npm dotnet openssl; do command -v "$tool" >/dev/null || { echo "Missing $tool"; exit 1; }; done
export SQL_CONTAINER=shelfcheck-local
if ! docker container inspect "$SQL_CONTAINER" >/dev/null 2>&1; then
  MSSQL_SA_PASSWORD="Sc9!$(openssl rand -hex 20)"
  export MSSQL_SA_PASSWORD
  docker run -d --name "$SQL_CONTAINER" -p 127.0.0.1:14333:1433 \
    -e ACCEPT_EULA -e MSSQL_PID=Developer -e MSSQL_SA_PASSWORD \
    mcr.microsoft.com/mssql/server:2022-latest
else
  docker start "$SQL_CONTAINER" >/dev/null
fi
for _ in {1..60}; do
  if database/sql -l 2 -Q 'SELECT 1' >/dev/null 2>&1; then break; fi
  sleep 2
done
database/sql -Q 'SELECT @@VERSION'
if database/sql -h -1 -W -Q "SET NOCOUNT ON; SELECT COUNT(*) FROM sys.databases WHERE name='ShelfCheck'" | grep -qx '0'; then
  database/sql -Q 'CREATE DATABASE ShelfCheck'
  for file in database/migrations/*.sql; do database/sql -d ShelfCheck < "$file"; done
  database/sql -d ShelfCheck < database/demo.sql
fi
database/sql -d ShelfCheck -Q 'SELECT TOP 0 * FROM StockReport'
if [[ -z "${BootstrapPassword:-}" ]]; then
  read -rs -p 'Administrator password (10+ characters, first launch only): ' BootstrapPassword
  echo
fi
export BootstrapPassword
password=$(docker exec "$SQL_CONTAINER" printenv MSSQL_SA_PASSWORD)
export ConnectionStrings__Shelf="Server=127.0.0.1,14333;Database=ShelfCheck;User Id=sa;Password=$password;TrustServerCertificate=true"
export ASPNETCORE_ENVIRONMENT=Development Demo=true
(cd web && npm ci && npm run build)
dotnet run --project backend --no-launch-profile --urls http://127.0.0.1:5180
