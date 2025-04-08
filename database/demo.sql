-- Optional fixture for a new local demo database. IDs below 10001 are reserved.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF EXISTS(SELECT 1 FROM dbo.Users WHERE UserId=101) THROW 52000,'Use an empty database for this fixture.',1;
INSERT Users(UserId,NormalizedLogin) VALUES(101,'DEMO_SYSTEM');
INSERT Manufacturers VALUES(101,'Example Labs');
INSERT Medicines VALUES(101,101,'Sample Relief','Example ingredient','100 mg','Tablet','10 tablets','DEMO101','Review');
DECLARE @i int=101,@op uniqueidentifier,@version binary(8),@n int;
WHILE @i<=103
BEGIN
 INSERT Tenants(TenantId,Kind,BusinessName,BusinessPhone,City,Area,StreetAddress,Representative,LicenceReference,Verification,IsDemo)
 VALUES(@i,'Pharmacy',CHOOSE(@i-100,'Cedar Pharmacy','Orchard Health','Willow Medical'),'Demo','Pune',
 CHOOSE(@i-100,'Aundh','Baner','Kothrud'),'Example Street','Fictional','DEMO','Verified',1);
 INSERT Memberships VALUES(@i,101,'Owner',1);
 INSERT Inventory(TenantId,MedicineId,Published,PriceINR,PublishPrice) VALUES(@i,101,1,25+@i-101,1);
 INSERT Batches(TenantId,BatchId,MedicineId,BatchCode,ExpiresOn)
 VALUES(@i,1,101,'DEMO-A',DATEADD(day,180,SYSUTCDATETIME()));
 SELECT @version=Version FROM Batches WHERE TenantId=@i AND BatchId=1;
 SELECT @op=NEWID(),@n=@i-96;
 EXEC dbo.ApplyMovement @i,101,@op,1,@version,@n,'Receipt';
 IF @i<>102
 BEGIN
 SELECT @version=Version FROM Batches WHERE TenantId=@i AND BatchId=1;
 SET @op=NEWID();
 EXEC dbo.ApplyMovement @i,101,@op,1,@version,0,'Verify';
 END;
 SET @i+=1;
END;
UPDATE Users SET IsActive=0 WHERE UserId=101;
