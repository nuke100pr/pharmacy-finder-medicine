SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
BEGIN TRANSACTION;
CREATE SEQUENCE dbo.Ids AS bigint START WITH 10001;
ALTER TABLE dbo.Users ADD PasswordHash nvarchar(512) NULL, IsAdmin bit NOT NULL DEFAULT 0;
CREATE TABLE dbo.Sessions(
 TokenHash char(64) PRIMARY KEY, UserId bigint NOT NULL REFERENCES dbo.Users,
 TenantId bigint NULL, ExpiresUtc datetime2 NOT NULL,
 FOREIGN KEY(TenantId,UserId) REFERENCES dbo.Memberships
);
CREATE INDEX IX_SessionExpiry ON dbo.Sessions(ExpiresUtc);
CREATE TABLE dbo.Enquiries(
 Id bigint IDENTITY PRIMARY KEY, UserId bigint NOT NULL REFERENCES dbo.Users,
 TenantId bigint NOT NULL, MedicineId bigint NOT NULL,
 State varchar(16) NOT NULL DEFAULT 'Pending' CHECK(State IN ('Pending','Confirmed','Declined','Expired')),
 CreatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(), AnsweredUtc datetime2,
 FOREIGN KEY(TenantId,MedicineId) REFERENCES dbo.Inventory
);
CREATE INDEX IX_Inbox ON dbo.Enquiries(TenantId,State,CreatedUtc);
CREATE UNIQUE INDEX UX_Pending ON dbo.Enquiries(UserId,TenantId,MedicineId) WHERE State='Pending';
CREATE TABLE dbo.Purchases(
 TenantId bigint NOT NULL, Id bigint NOT NULL, SupplierId bigint NOT NULL,
 State varchar(16) NOT NULL DEFAULT 'Draft' CHECK(State IN ('Draft','Submitted','Confirmed','Received','Closed')),
 CreatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY(TenantId,Id), FOREIGN KEY(TenantId,SupplierId) REFERENCES dbo.Suppliers
);
CREATE TABLE dbo.PurchaseLines(
 TenantId bigint NOT NULL, PurchaseId bigint NOT NULL, MedicineId bigint NOT NULL,
 Requested int NOT NULL CHECK(Requested>0), Received int NOT NULL DEFAULT 0, CHECK(Received BETWEEN 0 AND Requested),
 PRIMARY KEY(TenantId,PurchaseId,MedicineId),
 FOREIGN KEY(TenantId,PurchaseId) REFERENCES dbo.Purchases,
 FOREIGN KEY(TenantId,MedicineId) REFERENCES dbo.Inventory
);
CREATE TABLE dbo.Deliveries(
 TenantId bigint NOT NULL, OperationId uniqueidentifier NOT NULL, PurchaseId bigint NOT NULL, MedicineId bigint NOT NULL,
 PRIMARY KEY(TenantId,OperationId),
 FOREIGN KEY(TenantId,OperationId) REFERENCES dbo.SyncReceipts,
 FOREIGN KEY(TenantId,PurchaseId,MedicineId) REFERENCES dbo.PurchaseLines
);
CREATE TABLE dbo.Requirements(
 Id bigint IDENTITY PRIMARY KEY,TenantId bigint NOT NULL,MedicineId bigint NOT NULL,
 Packs int NOT NULL CHECK(Packs>0),Needed date NOT NULL, Done bit DEFAULT 0 NOT NULL,
 FOREIGN KEY(TenantId,MedicineId) REFERENCES dbo.Inventory
);
CREATE TABLE dbo.Offers(
 TenantId bigint NOT NULL, SupplierId bigint NOT NULL, MedicineId bigint NOT NULL REFERENCES dbo.Medicines,
 Packs int NOT NULL CHECK(Packs>=0), PriceINR decimal(14,2) NOT NULL CHECK(PriceINR>=0),
 UpdatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY(TenantId,SupplierId,MedicineId), FOREIGN KEY(TenantId,SupplierId) REFERENCES dbo.Suppliers
);
CREATE TABLE dbo.Outbox(
 TenantId bigint NOT NULL, PurchaseId bigint NOT NULL,
 Status varchar(12) NOT NULL DEFAULT 'Queued', UpdatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
 PRIMARY KEY(TenantId,PurchaseId), FOREIGN KEY(TenantId,PurchaseId) REFERENCES dbo.Purchases
);
CREATE TABLE dbo.Issues(Id bigint IDENTITY PRIMARY KEY,UserId bigint NOT NULL REFERENCES dbo.Users,
 Description nvarchar(400) NOT NULL,Resolved bit NOT NULL DEFAULT 0, CreatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
CREATE TABLE dbo.Reviews(Id bigint IDENTITY PRIMARY KEY, TenantId bigint NOT NULL REFERENCES dbo.Tenants,
 Reviewer bigint NOT NULL REFERENCES dbo.Users, Decision varchar(12) NOT NULL,Reason nvarchar(200) NOT NULL,
 CreatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME());
COMMIT;
GO
CREATE VIEW dbo.StockReport AS
WITH Eligible AS (
 SELECT b.*, CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE t.ZoneName) Today
 FROM dbo.Batches b JOIN dbo.Tenants t ON b.TenantId=t.TenantId
)
SELECT i.TenantId,i.MedicineId,m.ProductName,i.LowThreshold,i.ExpiryWarningDays,i.PriceINR,i.PublishPrice,i.Published,
 SUM(CONVERT(bigint,COALESCE(b.Quantity,0))) Physical,
 SUM(CASE WHEN b.ExpiresOn>=b.Today THEN CONVERT(bigint,b.Quantity) ELSE 0 END) Eligible,
 SUM(CASE WHEN b.CostINR IS NOT NULL THEN b.Quantity*b.CostINR ELSE 0 END) KnownValue,
 COUNT(CASE WHEN b.CostINR IS NULL AND b.Quantity>0 THEN 1 END) MissingCosts
FROM dbo.Inventory i JOIN dbo.Medicines m ON m.MedicineId=i.MedicineId
LEFT JOIN Eligible b ON b.TenantId=i.TenantId AND b.MedicineId=i.MedicineId
GROUP BY i.TenantId,i.MedicineId,m.ProductName,i.LowThreshold,i.ExpiryWarningDays,i.PriceINR,i.PublishPrice,i.Published;
GO
