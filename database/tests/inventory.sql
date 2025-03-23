SET NOCOUNT ON;
INSERT dbo.Users(UserId,NormalizedLogin) VALUES(1,'FIRST'),(2,'OTHER');
INSERT dbo.Tenants(TenantId,Kind,BusinessName,BusinessPhone,City,Area,StreetAddress,
    Representative,LicenceReference,Verification)
VALUES(1,'Pharmacy','Fictional A','demo','Sample City','East','Test block','Example','TEST-1','Verified'),
      (2,'Pharmacy','Fictional B','demo','Sample City','East','Test block','Example','TEST-2','Pending');
INSERT dbo.Memberships VALUES(1,1,'Employee',1),(2,2,'Owner',1);
INSERT dbo.Manufacturers VALUES(1,'Example Labs');
INSERT dbo.Medicines(MedicineId,ManufacturerId,ProductName,Ingredient,Strength,DosageForm,PackSize)
VALUES(1,1,'Fixture A','Example ingredient','Sample','Sample','One pack');
INSERT dbo.Inventory(TenantId,MedicineId,Published,PriceINR) VALUES(1,1,1,200),(2,1,1,300);
INSERT dbo.Suppliers VALUES(2,99,'Private supplier','Private contact');

DECLARE @today date=CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'India Standard Time');
INSERT dbo.Batches(TenantId,BatchId,MedicineId,BatchCode,ExpiresOn)
VALUES(1,1,1,'A',DATEADD(day,-1,@today)),(1,2,1,'B',DATEADD(day,60,@today)),
      (1,3,1,'C',DATEADD(day,30,@today)),(2,3,1,'C',DATEADD(day,30,@today));

BEGIN TRY
    UPDATE dbo.Batches SET SupplierId=99 WHERE TenantId=1 AND BatchId=1;
    THROW 52000,'Foreign supplier accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>547 THROW;
END CATCH;

DECLARE @v binary(8), @id uniqueidentifier, @i int=1, @packs int;
WHILE @i<=3
BEGIN
    SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=@i;
    SELECT @id=NEWID(), @packs=CASE @i WHEN 1 THEN 8 WHEN 2 THEN 5 ELSE 3 END;
    EXEC dbo.ApplyMovement 1,1,@id,@i,@v,@packs,'Receipt';
    SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=@i;
    SET @id=NEWID();
    EXEC dbo.ApplyMovement 1,1,@id,@i,@v,0,'Verify';
    SET @i+=1;
END;
-- Simulate two days passing on B without changing the system clock.
UPDATE dbo.Batches SET ConfirmedUtc=DATEADD(day,-2,SYSUTCDATETIME()) WHERE TenantId=1 AND BatchId=2;

IF (SELECT COUNT(*) FROM dbo.FindMedicine('ingredient','Sample City',NULL,1))<>1
    THROW 52001,'Pending tenant visible or verified tenant missing.',1;
IF NOT EXISTS (SELECT 1 FROM dbo.FindMedicine('Fixture','Sample City','East',1)
    WHERE TenantId=1 AND Availability='Reported available' AND PriceINR IS NULL)
    THROW 52002,'Availability or price privacy failed.',1;
IF EXISTS (SELECT 1 FROM dbo.FindMedicine('Fixture','Sample City',NULL,0))
    THROW 52003,'Demo records escaped to the public profile.',1;
IF EXISTS (SELECT 1 FROM dbo.FindMedicine('Fixture','Sample City','West',1))
    THROW 52004,'Area filtering failed.',1;

-- A retry uses the original version, even though the prior command changed it.
EXEC dbo.ApplyMovement 1,1,@id,3,@v,0,'Verify';
IF (SELECT COUNT(*) FROM dbo.Movements)<>6 THROW 52005,'Duplicate movement.',1;
BEGIN TRY
    EXEC dbo.ApplyMovement 1,1,@id,3,@v,-1,'Usage';
    THROW 52006,'UUID reuse accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51003 THROW;
END CATCH;
SET @id=NEWID();
BEGIN TRY
    EXEC dbo.ApplyMovement 1,1,@id,3,@v,-1,'Usage';
    THROW 52007,'Stale version accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51005 THROW;
END CATCH;
BEGIN TRY
    EXEC dbo.ApplyMovement 2,1,@id,3,@v,-1,'Usage';
    THROW 52008,'Foreign actor accepted.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51002 THROW;
END CATCH;
SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=1;
BEGIN TRY
    EXEC dbo.ApplyMovement 1,1,@id,1,@v,-1,'Usage';
    THROW 52009,'Expired usage allowed.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51007 THROW;
END CATCH;
SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=3;
BEGIN TRY
    EXEC dbo.ApplyMovement 1,1,@id,3,@v,-4,'Damage';
    THROW 52010,'Negative count allowed.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>51006 THROW;
END CATCH;
-- Invalid sign violates the movement constraint after the balance update.
BEGIN TRY
    EXEC dbo.ApplyMovement 1,1,@id,3,@v,2,'Damage';
    THROW 52011,'Invalid sign allowed.',1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER()<>547 THROW;
END CATCH;
IF NOT EXISTS (SELECT 1 FROM dbo.Batches WHERE TenantId=1 AND BatchId=3 AND Version=@v AND Quantity=3)
    THROW 52012,'Rollback failed.',1;
EXEC dbo.ApplyMovement 1,1,@id,3,@v,-3,'Usage';
IF NOT EXISTS (SELECT 1 FROM dbo.FindMedicine('Fixture','Sample City',NULL,1)
    WHERE Availability='Confirm with pharmacy') THROW 52013,'Stale or expired evidence counted.',1;

-- Confirm every eligible batch at zero.
SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=2;
SET @id=NEWID();
EXEC dbo.ApplyMovement 1,1,@id,2,@v,-5,'Usage';
SET @i=2;
WHILE @i<=3
BEGIN
    SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=@i;
    SET @id=NEWID();
    EXEC dbo.ApplyMovement 1,1,@id,@i,@v,0,'Verify';
    SET @i+=1;
END;
IF NOT EXISTS (SELECT 1 FROM dbo.FindMedicine('Fixture','Sample City',NULL,1)
    WHERE Availability='Reported out of stock') THROW 52014,'Recent zero evidence failed.',1;
SELECT @v=Version FROM dbo.Batches WHERE TenantId=1 AND BatchId=3;
SET @id=NEWID();
EXEC dbo.ApplyMovement 1,1,@id,3,@v,5,'Receipt';
PRINT 'PASS: visibility, isolation, expiry, negative stock, rollback and retry checks';
