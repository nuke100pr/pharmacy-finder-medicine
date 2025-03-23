#!/usr/bin/env bash
# Creates a disposable database, never points at an existing application schema.
set -euo pipefail
cd "$(dirname "$0")/.."
db="ShelfTest_${RANDOM}_$$"
tmp=$(mktemp -d)
./sql -Q "CREATE DATABASE [$db]"
cleanup() {
  ./sql -Q "DROP DATABASE [$db]"
  rm -f "$tmp/one" "$tmp/two"
  rmdir "$tmp"
}
trap cleanup EXIT
for file in migrations/*.sql; do
  ./sql -d "$db" < "$file"
done
./sql -d "$db" < tests/inventory.sql
# Two independent sessions present the same observed version.
version=$(./sql -d "$db" -h -1 -W -Q 'SET NOCOUNT ON; SELECT CONVERT(varchar(18),CONVERT(binary(8),Version),1) FROM dbo.Batches WHERE TenantId=1 AND BatchId=3' | tr -d '[:space:]')
[[ "$version" =~ ^0x[0-9A-Fa-f]{16}$ ]]
writer() {
  ./sql -d "$db" -Q "
    DECLARE @op uniqueidentifier=NEWID();
    BEGIN TRY
      EXEC dbo.ApplyMovement 1,1,@op,3,$version,-4,'Usage';
      PRINT 'APPLIED';
    END TRY
    BEGIN CATCH
      IF ERROR_NUMBER()<>51005 THROW;
      PRINT 'CONFLICT';
    END CATCH;"
}
writer > "$tmp/one" & first=$!
writer > "$tmp/two" & second=$!
wait "$first"
wait "$second"
cat "$tmp/one" "$tmp/two"
[[ $(grep -h -c APPLIED "$tmp/one" "$tmp/two" | sort | tr -d '\n') == 01 ]]
[[ $(grep -h -c CONFLICT "$tmp/one" "$tmp/two" | sort | tr -d '\n') == 01 ]]
./sql -d "$db" < tests/reconcile.sql
