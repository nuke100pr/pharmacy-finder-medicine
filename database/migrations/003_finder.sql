SET QUOTED_IDENTIFIER ON;
GO
-- The deployment selects a demo or genuine database. Never bind IsDemo to a visitor input.
CREATE OR ALTER FUNCTION dbo.FindMedicine(
    @Query nvarchar(160), @City nvarchar(80), @Area nvarchar(80), @IsDemo bit)
RETURNS TABLE AS RETURN
(
    SELECT t.TenantId, t.BusinessName, t.BusinessPhone, t.City, t.Area, t.StreetAddress,
           t.IsDemo, m.MedicineId, m.ProductName, m.Ingredient, m.Strength,
           m.DosageForm, m.PackSize, m.Classification, f.Name AS Manufacturer,
           CASE WHEN i.PublishPrice=1 THEN i.PriceINR END AS PriceINR,
           CASE WHEN evidence.LastPositive IS NOT NULL THEN 'Reported available'
                WHEN evidence.Total>0 AND evidence.RecentZeros=evidence.Total
                    THEN 'Reported out of stock'
                ELSE 'Confirm with pharmacy' END AS Availability,
           CASE WHEN evidence.LastPositive IS NOT NULL THEN evidence.LastPositive
                WHEN evidence.RecentZeros=evidence.Total THEN evidence.OldestZero
                ELSE evidence.LastObservation END AS LastConfirmedUtc
    FROM dbo.Tenants t
    JOIN dbo.Inventory i ON i.TenantId=t.TenantId
    JOIN dbo.Medicines m ON m.MedicineId=i.MedicineId
    JOIN dbo.Manufacturers f ON f.ManufacturerId=m.ManufacturerId
    CROSS APPLY (SELECT SYSUTCDATETIME() AS UtcNow) clock
    CROSS APPLY (
        SELECT COUNT_BIG(*) AS Total,
               MAX(b.ConfirmedUtc) AS LastObservation,
               MAX(CASE WHEN b.Quantity>0 AND b.ConfirmedUtc BETWEEN DATEADD(hour,-24,SYSUTCDATETIME())
                     AND SYSUTCDATETIME() THEN b.ConfirmedUtc END) AS LastPositive,
               COUNT_BIG(CASE WHEN b.Quantity=0 AND b.ConfirmedUtc BETWEEN DATEADD(hour,-24,SYSUTCDATETIME())
                     AND SYSUTCDATETIME() THEN 1 END) AS RecentZeros,
               MIN(CASE WHEN b.Quantity=0 THEN b.ConfirmedUtc END) AS OldestZero
        FROM dbo.Batches b
        WHERE b.TenantId=t.TenantId AND b.MedicineId=i.MedicineId
          AND b.ExpiresOn>=CONVERT(date,clock.UtcNow AT TIME ZONE 'UTC' AT TIME ZONE t.ZoneName)
    ) evidence
    WHERE t.Verification='Verified' AND t.Kind='Pharmacy' AND t.IsDemo=@IsDemo
      AND i.Published=1 AND t.City=@City AND (@Area IS NULL OR t.Area=@Area)
      AND LEN(TRIM(@Query))>0 AND
          (CHARINDEX(@Query,m.ProductName)>0 OR CHARINDEX(@Query,m.Ingredient)>0)
);
GO
