SET QUOTED_IDENTIFIER ON;
GO
CREATE OR ALTER PROCEDURE dbo.ApplyMovement
    @TenantId bigint,
    @ActorId bigint,
    @OperationId uniqueidentifier,
    @BatchId bigint,
    @ExpectedVersion binary(8),
    @Delta int,
    @Reason varchar(20)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    -- An outer procurement transaction may own the durable commit.
    IF @OperationId IS NULL OR @ExpectedVersion IS NULL OR @BatchId IS NULL
        OR @Delta IS NULL OR @Reason IS NULL
        THROW 51001,'Incomplete movement.',1;

    DECLARE @movement bigint, @quantity bigint, @version binary(8), @expiry date,
            @zone sysname, @kind varchar(12), @role varchar(20);
    BEGIN TRY
        BEGIN TRANSACTION;
        -- Hold authorisation stable through commit. The API supplies authenticated IDs.
        SELECT @zone=t.ZoneName, @kind=t.Kind, @role=m.RoleCode
        FROM dbo.Memberships m WITH (HOLDLOCK)
        JOIN dbo.Users u WITH (HOLDLOCK) ON u.UserId=m.UserId
        JOIN dbo.Tenants t WITH (HOLDLOCK) ON t.TenantId=m.TenantId
        WHERE m.TenantId=@TenantId AND m.UserId=@ActorId AND m.IsActive=1
          AND u.IsActive=1 AND t.Verification NOT IN ('Suspended','Rejected');
        IF @role IS NULL OR (@role='ClinicStaff' AND @kind<>'Clinic')
            THROW 51002,'Stock access denied.',1;

        -- Serialise the UUID even when its receipt does not exist yet.
        SELECT @movement=MovementId FROM dbo.SyncReceipts WITH (UPDLOCK,HOLDLOCK)
        WHERE TenantId=@TenantId AND OperationId=@OperationId;

        IF @movement IS NOT NULL
        BEGIN
            IF NOT EXISTS (
                SELECT 1 FROM dbo.Movements m JOIN dbo.SyncReceipts r
                  ON r.TenantId=m.TenantId AND r.MovementId=m.MovementId
                WHERE m.TenantId=@TenantId AND m.MovementId=@movement
                  AND m.ActorId=@ActorId AND m.BatchId=@BatchId AND m.Delta=@Delta
                  AND m.Reason=@Reason AND r.ExpectedVersion=@ExpectedVersion)
                THROW 51003,'Operation ID reused with different input.',1;
        END
        ELSE
        BEGIN
            SELECT @quantity=Quantity,@version=Version,@expiry=ExpiresOn
            FROM dbo.Batches WITH (UPDLOCK,HOLDLOCK)
            WHERE TenantId=@TenantId AND BatchId=@BatchId;
            IF @quantity IS NULL THROW 51004,'Batch unavailable.',1;
            IF @version<>@ExpectedVersion THROW 51005,'Review current batch before retrying.',1;
            IF @quantity+@Delta NOT BETWEEN 0 AND 2147483647
                THROW 51006,'Pack count outside bounds.',1;

            DECLARE @now datetime2=SYSUTCDATETIME();
            IF @Reason='Usage' AND @expiry<CONVERT(date,@now AT TIME ZONE 'UTC' AT TIME ZONE @zone)
                THROW 51007,'Expired batch cannot be used.',1;

            UPDATE dbo.Batches SET Quantity=Quantity+@Delta,
                ConfirmedUtc=CASE WHEN @Reason='Verify' THEN @now END
            WHERE TenantId=@TenantId AND BatchId=@BatchId;

            INSERT dbo.Movements(TenantId,BatchId,ActorId,Reason,Delta,QuantityAfter)
            VALUES(@TenantId,@BatchId,@ActorId,@Reason,@Delta,@quantity+@Delta);
            SET @movement=SCOPE_IDENTITY();

            INSERT dbo.SyncReceipts(TenantId,OperationId,MovementId,ExpectedVersion,AppliedVersion)
            SELECT @TenantId,@OperationId,@movement,@ExpectedVersion,Version
            FROM dbo.Batches WHERE TenantId=@TenantId AND BatchId=@BatchId;

            INSERT dbo.AuditLogs(TenantId,ActorId,EventType,TargetId)
            VALUES(@TenantId,@ActorId,'Movement',@movement);
        END;
        COMMIT;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        THROW;
    END CATCH;

    SELECT r.OperationId,m.MovementId,m.QuantityAfter,r.AppliedVersion AS Version
    FROM dbo.SyncReceipts r JOIN dbo.Movements m
      ON m.TenantId=r.TenantId AND m.MovementId=r.MovementId
    WHERE r.TenantId=@TenantId AND r.OperationId=@OperationId;
END;
GO
