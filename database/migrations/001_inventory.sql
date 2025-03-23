SET QUOTED_IDENTIFIER ON;
GO
-- SQL Server 2022. Apply once to an empty application database.
SET XACT_ABORT ON;
BEGIN TRANSACTION;

CREATE TABLE dbo.Users (
    UserId bigint PRIMARY KEY,
    NormalizedLogin nvarchar(256) NOT NULL UNIQUE,
    IsActive bit NOT NULL DEFAULT 1
);
CREATE TABLE dbo.Roles (RoleCode varchar(20) PRIMARY KEY);
INSERT dbo.Roles VALUES ('Owner'), ('Employee'), ('ClinicStaff');

CREATE TABLE dbo.Tenants (
    TenantId bigint PRIMARY KEY,
    Kind varchar(12) NOT NULL CHECK (Kind IN ('Pharmacy','Clinic')),
    BusinessName nvarchar(150) NOT NULL,
    BusinessPhone nvarchar(32) NOT NULL,
    City nvarchar(80) NOT NULL,
    Area nvarchar(80) NOT NULL,
    StreetAddress nvarchar(200) NOT NULL,
    Representative nvarchar(120) NOT NULL,
    LicenceReference nvarchar(100) NOT NULL,
    ZoneName sysname NOT NULL DEFAULT 'India Standard Time',
    Verification varchar(12) NOT NULL DEFAULT 'Pending'
        CHECK (Verification IN ('Pending','Verified','Rejected','Suspended')),
    IsDemo bit NOT NULL DEFAULT 1,
    Version rowversion
);
CREATE INDEX IX_Tenant_Search ON dbo.Tenants (IsDemo, Verification, Kind, City, Area);
CREATE TABLE dbo.Memberships (
    TenantId bigint NOT NULL REFERENCES dbo.Tenants,
    UserId bigint NOT NULL REFERENCES dbo.Users,
    RoleCode varchar(20) NOT NULL REFERENCES dbo.Roles,
    IsActive bit NOT NULL DEFAULT 1,
    PRIMARY KEY (TenantId, UserId)
);
CREATE TABLE dbo.Manufacturers (
    ManufacturerId bigint PRIMARY KEY,
    Name nvarchar(150) NOT NULL UNIQUE
);
CREATE TABLE dbo.Medicines (
    MedicineId bigint PRIMARY KEY,
    ManufacturerId bigint NOT NULL REFERENCES dbo.Manufacturers,
    ProductName nvarchar(120) NOT NULL,
    Ingredient nvarchar(160) NOT NULL,
    Strength nvarchar(60) NOT NULL,
    DosageForm nvarchar(50) NOT NULL,
    PackSize nvarchar(50) NOT NULL,
    Barcode varchar(64) NULL,
    Classification varchar(12) NOT NULL DEFAULT 'Review'
        CHECK (Classification IN ('Review','Prescription','OTC')),
    UNIQUE (ManufacturerId,ProductName,Ingredient,Strength,DosageForm,PackSize)
);
CREATE UNIQUE INDEX UX_Medicine_Barcode ON dbo.Medicines (Barcode) WHERE Barcode IS NOT NULL;
CREATE INDEX IX_Medicine_Ingredient ON dbo.Medicines (Ingredient);
CREATE INDEX IX_Medicine_ProductName ON dbo.Medicines (ProductName);
CREATE TABLE dbo.Inventory (
    TenantId bigint NOT NULL REFERENCES dbo.Tenants,
    MedicineId bigint NOT NULL REFERENCES dbo.Medicines,
    LowThreshold int NOT NULL DEFAULT 5 CHECK (LowThreshold>=0),
    ExpiryWarningDays int NOT NULL DEFAULT 30 CHECK (ExpiryWarningDays BETWEEN 0 AND 3650),
    PriceINR decimal(14,2) NULL CHECK (PriceINR>=0),
    PublishPrice bit NOT NULL DEFAULT 0,
    Published bit NOT NULL DEFAULT 0,
    PRIMARY KEY (TenantId, MedicineId)
);
CREATE TABLE dbo.Suppliers (
    TenantId bigint NOT NULL REFERENCES dbo.Tenants,
    SupplierId bigint NOT NULL,
    Company nvarchar(150) NOT NULL,
    Contact nvarchar(150) NOT NULL,
    PRIMARY KEY (TenantId,SupplierId)
);
CREATE TABLE dbo.Batches (
    TenantId bigint NOT NULL,
    BatchId bigint NOT NULL,
    MedicineId bigint NOT NULL,
    BatchCode nvarchar(64) NOT NULL,
    SupplierId bigint NULL,
    ManufacturedOn date NULL,
    ExpiresOn date NOT NULL,
    ReceivedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
    CostINR decimal(14,2) NULL CHECK (CostINR>=0),
    Quantity int NOT NULL DEFAULT 0 CHECK (Quantity>=0),
    ConfirmedUtc datetime2 NULL,
    Version rowversion,
    PRIMARY KEY (TenantId,BatchId),
    UNIQUE (TenantId,MedicineId,BatchCode),
    FOREIGN KEY (TenantId,MedicineId) REFERENCES dbo.Inventory,
    FOREIGN KEY (TenantId,SupplierId) REFERENCES dbo.Suppliers,
    CHECK (ManufacturedOn IS NULL OR ManufacturedOn<=ExpiresOn)
);
CREATE INDEX IX_Batch_Availability ON dbo.Batches (TenantId,MedicineId,ExpiresOn)
    INCLUDE (Quantity,ConfirmedUtc);

CREATE TABLE dbo.Movements (
    TenantId bigint NOT NULL,
    MovementId bigint IDENTITY(1,1) NOT NULL,
    BatchId bigint NOT NULL,
    ActorId bigint NOT NULL,
    Reason varchar(20) NOT NULL,
    Delta int NOT NULL,
    QuantityAfter int NOT NULL CHECK (QuantityAfter>=0),
    AppliedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME(),
    PRIMARY KEY (TenantId,MovementId),
    FOREIGN KEY (TenantId,BatchId) REFERENCES dbo.Batches,
    FOREIGN KEY (TenantId,ActorId) REFERENCES dbo.Memberships(TenantId,UserId),
    CHECK ((Reason='Receipt' AND Delta>0)
        OR (Reason IN ('Damage','Usage','Disposal') AND Delta<0)
        OR (Reason='Correction' AND Delta<>0)
        OR (Reason='Verify' AND Delta=0))
);
CREATE INDEX IX_Movements_History ON dbo.Movements (TenantId,BatchId,MovementId DESC);
CREATE TABLE dbo.SyncReceipts (
    TenantId bigint NOT NULL,
    OperationId uniqueidentifier NOT NULL,
    MovementId bigint NOT NULL,
    ExpectedVersion binary(8) NOT NULL,
    AppliedVersion binary(8) NOT NULL,
    PRIMARY KEY (TenantId,OperationId),
    UNIQUE (TenantId,MovementId),
    FOREIGN KEY (TenantId,MovementId) REFERENCES dbo.Movements
);
CREATE TABLE dbo.AuditLogs (
    AuditId bigint IDENTITY PRIMARY KEY,
    TenantId bigint NOT NULL REFERENCES dbo.Tenants,
    ActorId bigint NOT NULL REFERENCES dbo.Users,
    EventType varchar(40) NOT NULL,
    TargetId bigint NOT NULL,
    CreatedUtc datetime2 NOT NULL DEFAULT SYSUTCDATETIME()
);
CREATE INDEX IX_Audit_History ON dbo.AuditLogs(TenantId,CreatedUtc DESC);
COMMIT;
GO
