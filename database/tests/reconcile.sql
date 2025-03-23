IF (SELECT Quantity FROM dbo.Batches WHERE TenantId=1 AND BatchId=3)<>1
    THROW 52100,'Concurrent adjustment failed.',1;
IF EXISTS (
    SELECT 1 FROM dbo.Batches b LEFT JOIN dbo.Movements m
      ON b.TenantId=m.TenantId AND b.BatchId=m.BatchId
    GROUP BY b.TenantId,b.BatchId,b.Quantity
    HAVING COALESCE(SUM(CONVERT(bigint,m.Delta)),0)<>b.Quantity
) THROW 52101,'Stock does not reconcile.',1;
IF EXISTS (
    SELECT 1 FROM dbo.Movements m
    LEFT JOIN dbo.SyncReceipts r ON r.TenantId=m.TenantId AND r.MovementId=m.MovementId
    LEFT JOIN dbo.AuditLogs a ON a.TenantId=m.TenantId AND a.TargetId=m.MovementId
        AND a.ActorId=m.ActorId AND a.EventType='Movement'
    WHERE r.OperationId IS NULL OR a.AuditId IS NULL
) THROW 52102,'Missing audit or receipt.',1;
PRINT 'PASS: two writers, one accepted, one stale. All batches reconcile.';
