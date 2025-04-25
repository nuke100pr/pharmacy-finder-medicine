using System.ComponentModel.DataAnnotations;
using static Problem;

public record Product([Required] string ProductName, [Required] string Ingredient, [Required] string Strength, [Required] string DosageForm, [Required] string PackSize, [Required] string Manufacturer, string? Barcode, [Required, RegularExpression("OTC|Prescription|Review")] string Classification) : IInput;
public record Listing(long MedicineId, int LowThreshold, int ExpiryWarningDays, decimal? PriceINR, bool PublishPrice, bool Published);
public record Batch(long MedicineId, [Required] string BatchCode, DateOnly ExpiresOn, DateOnly? ManufacturedOn, long? SupplierId, decimal? CostINR) : IInput;
public record Adjustment(Guid OperationId, long BatchId, [Required] byte[] ExpectedVersion, int Delta, [Required, RegularExpression("Receipt|Usage|Damage|Correction|Disposal|Verify")] string Reason, long? PurchaseId) : IInput;
public record Question(long TenantId, long MedicineId);
public record Answer([Required, RegularExpression("Confirmed|Declined")] string State) : IInput;
public static class Inventory
{
    public static object Apply(Adjustment b, Access a, Store d)
    {
        var u = a.Me(); var t = u.Scope();
        Require(b.OperationId != Guid.Empty && b.ExpectedVersion.Length == 8);
        object Post() => d.One($"EXEC dbo.ApplyMovement {t},{u.Id},{b.OperationId},{b.BatchId},{b.ExpectedVersion},{b.Delta},{b.Reason}");
        if (b.PurchaseId == null) return Post();
        Require(b.Reason == "Receipt" && b.Delta > 0);
        return d.Atomic(() =>
        {
            var p = b.PurchaseId.Value;
            var old = d.Rows($"SELECT PurchaseId FROM Deliveries WITH(UPDLOCK,HOLDLOCK) WHERE TenantId={t} AND OperationId={b.OperationId}");
            if (old.Count > 0) { Require((long)old[0]["purchaseId"]! == p, "Delivery mismatch", 409); return Post(); }
            Require(d.Rows($"SELECT OperationId FROM SyncReceipts WITH(UPDLOCK,HOLDLOCK) WHERE TenantId={t} AND OperationId={b.OperationId}").Count == 0, "Operation already applied", 409);
            var med = (long)d.One($"""
    SELECT b.MedicineId FROM Batches b JOIN Purchases p ON p.TenantId=b.TenantId AND p.SupplierId=b.SupplierId
    WHERE b.TenantId={t} AND b.BatchId={b.BatchId} AND p.Id={p} AND p.State='Confirmed'
    """)["medicineId"]!;
            d.Change($"UPDATE PurchaseLines SET Received=Received+{b.Delta} WHERE TenantId={t} AND PurchaseId={p} AND MedicineId={med} AND Requested-Received>={b.Delta}");
            var receipt = Post();
            d.Write($"INSERT Deliveries VALUES({t},{b.OperationId},{p},{med})");
            d.Write($"UPDATE Purchases SET State='Received' WHERE TenantId={t} AND Id={p} AND NOT EXISTS(SELECT 1 FROM PurchaseLines WHERE TenantId={t} AND PurchaseId={p} AND Requested<>Received)");
            return receipt;
        });
    }
    public static void InventoryRoutes(this RouteGroupBuilder api)
    {
        api.MapGet("/activity", (Store d, Access a) =>
        {
            var t = a.Me().Scope();
            return d.One($"""
                SELECT
                  (SELECT MAX(AuditId) FROM AuditLogs WHERE TenantId={t}) LatestChange,
                  (SELECT COUNT(*) FROM Enquiries WHERE TenantId={t} AND State='Pending') Pending,
                  (SELECT MAX(Id) FROM Enquiries WHERE TenantId={t}) LatestRequest,
                  (SELECT MAX(UpdatedUtc) FROM Outbox WHERE TenantId={t}) SupplierUtc,
                  (SELECT COUNT(*) FROM StockReport WHERE TenantId={t} AND Eligible<=LowThreshold) LowItems
                """);
        });
        api.MapGet("/medicines/search", (string q, string city, string? area, Access a, Store d) =>
        {
            Require(q.Trim().Length is > 0 and <= 160 && city.Trim().Length is > 0 and <= 80);
            return new { a.Demo, items = d.Rows($"SELECT TOP 100 * FROM dbo.FindMedicine({q.Trim()},{city.Trim()},{(string.IsNullOrWhiteSpace(area) ? null : area.Trim())},{a.Demo}) ORDER BY ProductName,BusinessName,TenantId") };
        });
        api.MapGet("/medicines", (Store d) => d.Rows($"SELECT m.*,f.Name Manufacturer FROM Medicines m JOIN Manufacturers f ON m.ManufacturerId=f.ManufacturerId ORDER BY ProductName"));
        api.MapGet("/medicines/{id:long}", (long id, Store d) => d.One($"SELECT * FROM Medicines WHERE MedicineId={id}"));
        api.MapPost("/medicines", (Product b, Access a, Store d) => d.Atomic(() =>
        {
            a.Me(true); var id = d.Next();
            d.Write($"IF NOT EXISTS(SELECT 1 FROM Manufacturers WHERE Name={b.Manufacturer}) INSERT Manufacturers VALUES({d.Next()},{b.Manufacturer})");
            d.Write($"INSERT Medicines SELECT {id},ManufacturerId,{b.ProductName},{b.Ingredient},{b.Strength},{b.DosageForm},{b.PackSize},{(string.IsNullOrWhiteSpace(b.Barcode) ? null : b.Barcode.Trim())},{b.Classification} FROM Manufacturers WHERE Name={b.Manufacturer}");
            return new { id };
        }));
        api.MapPost("/inventory", (Listing b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Owner();
            d.Write($"""
 IF NOT EXISTS(SELECT 1 FROM Inventory WHERE TenantId={t} AND MedicineId={b.MedicineId})
 INSERT Inventory(TenantId,MedicineId) VALUES({t},{b.MedicineId});
 UPDATE Inventory SET LowThreshold={b.LowThreshold},ExpiryWarningDays={b.ExpiryWarningDays},PriceINR={b.PriceINR},PublishPrice={b.PublishPrice},Published={b.Published}
 WHERE TenantId={t} AND MedicineId={b.MedicineId}
 """);
            d.Log(t, u.Id, "Listing", b.MedicineId); return Results.NoContent();
        }));
        api.MapGet("/inventory", (Access a, Store d) => d.Rows($"SELECT * FROM StockReport WHERE TenantId={a.Me().Scope()}"));
        api.MapGet("/inventory/low-stock", (Access a, Store d) => d.Rows($"SELECT * FROM StockReport WHERE TenantId={a.Me().Scope()} AND Eligible<=LowThreshold"));
        api.MapPost("/inventory/batches", (Batch b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Scope(); var id = d.Next();
            Require(b.ExpiresOn != default);
            d.Write($"INSERT Batches(TenantId,BatchId,MedicineId,BatchCode,ExpiresOn,ManufacturedOn,SupplierId,CostINR) VALUES({t},{id},{b.MedicineId},{b.BatchCode},{b.ExpiresOn.ToDateTime(TimeOnly.MinValue)},{b.ManufacturedOn?.ToDateTime(TimeOnly.MinValue)},{b.SupplierId},{b.CostINR})");
            d.Log(t, u.Id, "Batch", id); return d.One($"SELECT BatchId,Version FROM Batches WHERE TenantId={t} AND BatchId={id}");
        }));
        foreach (var path in new[] { "/inventory/batches", "/inventory/expiring" })
        {
            api.MapGet(path, (Access a, Store d) => d.Rows($"""
 SELECT b.*,m.ProductName,m.Strength,m.PackSize,m.Barcode,
 CASE WHEN b.ExpiresOn<day.Today THEN 'Expired' WHEN DATEDIFF(day,day.Today,b.ExpiresOn)<=i.ExpiryWarningDays THEN 'Expiring' ELSE 'Current' END AS ExpiryState
 FROM Batches b JOIN Inventory i ON i.TenantId=b.TenantId AND i.MedicineId=b.MedicineId
 JOIN Medicines m ON m.MedicineId=b.MedicineId JOIN Tenants t ON t.TenantId=b.TenantId
 CROSS APPLY(SELECT CONVERT(date,SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE t.ZoneName) Today) day
 WHERE b.TenantId={a.Me().Scope()} AND ({path.EndsWith("batches")}=1 OR (b.Quantity>0 AND DATEDIFF(day,day.Today,b.ExpiresOn)<=i.ExpiryWarningDays))
 ORDER BY b.ExpiresOn,b.BatchId
 """));
        }
        api.MapPost("/inventory/adjustments", Apply);
        api.MapPost("/sync/stock-movements", Apply);
        api.MapGet("/sync/status", (Guid operationId, Access a, Store d) =>
        {
            var u = a.Me();
            return d.One($"SELECT r.OperationId,r.MovementId,r.AppliedVersion Version,m.QuantityAfter FROM SyncReceipts r JOIN Movements m ON r.TenantId=m.TenantId AND r.MovementId=m.MovementId WHERE r.TenantId={u.Scope()} AND m.ActorId={u.Id} AND r.OperationId={operationId}");
        });
        api.MapGet("/inventory/history", (long? before, Access a, Store d) => d.Rows($"SELECT TOP 100 v.*,b.BatchCode,m.ProductName FROM Movements v JOIN Batches b ON b.TenantId=v.TenantId AND b.BatchId=v.BatchId JOIN Medicines m ON b.MedicineId=m.MedicineId WHERE v.TenantId={a.Me().Scope()} AND MovementId<{before ?? long.MaxValue} ORDER BY MovementId DESC"));
        api.MapGet("/inventory/analytics", (Access a, Store d) => d.Rows($"SELECT m.ProductName,b.MedicineId,COUNT(*) Adjustments,SUM(CASE WHEN v.Reason='Usage' THEN -CONVERT(bigint,v.Delta) ELSE 0 END) Used FROM Movements v JOIN Batches b ON b.TenantId=v.TenantId AND b.BatchId=v.BatchId JOIN Medicines m ON b.MedicineId=m.MedicineId WHERE v.TenantId={a.Me().Scope()} AND v.Reason<>'Verify' GROUP BY m.ProductName,b.MedicineId ORDER BY Adjustments DESC"));
        api.MapPost("/stock-enquiries", (Question b, Access a, Store d) =>
        {
            var u = a.Me();
            d.Change($"INSERT Enquiries(UserId,TenantId,MedicineId) SELECT {u.Id},i.TenantId,i.MedicineId FROM Inventory i JOIN Tenants t ON i.TenantId=t.TenantId WHERE i.TenantId={b.TenantId} AND i.MedicineId={b.MedicineId} AND i.Published=1 AND t.IsDemo={a.Demo} AND t.Kind='Pharmacy' AND t.Verification='Verified'");
            return d.One($"SELECT Id,State FROM Enquiries WHERE UserId={u.Id} AND TenantId={b.TenantId} AND MedicineId={b.MedicineId} ORDER BY Id DESC");
        });
        api.MapGet("/stock-enquiries", (Access a, Store d) => d.Rows($"SELECT e.Id,e.State,e.CreatedUtc,e.AnsweredUtc,t.BusinessName,m.ProductName,m.Strength FROM Enquiries e JOIN Tenants t ON t.TenantId=e.TenantId JOIN Medicines m ON m.MedicineId=e.MedicineId WHERE e.UserId={a.Me().Id} ORDER BY Id DESC"));
        api.MapGet("/stock-enquiries/{id:long}", (long id, Access a, Store d) => d.One($"SELECT * FROM Enquiries WHERE Id={id} AND UserId={a.Me().Id}"));
        api.MapGet("/inbox", (Access a, Store d) => d.Rows($"SELECT e.Id,e.State,e.CreatedUtc,m.ProductName,m.Strength,m.PackSize,e.MedicineId FROM Enquiries e JOIN Medicines m ON m.MedicineId=e.MedicineId WHERE e.TenantId={a.Me().Scope()} ORDER BY e.Id DESC"));
        api.MapPatch("/stock-enquiries/{id:long}/status", (long id, Answer b, Access a, Store d) =>
        {
            var t = a.Me().Scope();
            d.Change($"""
 UPDATE e SET State={b.State},AnsweredUtc=SYSUTCDATETIME() FROM Enquiries e
 JOIN Tenants t ON e.TenantId=t.TenantId WHERE e.Id={id} AND e.TenantId={t} AND e.State='Pending' AND t.Verification='Verified'
 AND ({b.State}='Declined' OR EXISTS(SELECT 1 FROM dbo.FindMedicine((SELECT ProductName FROM Medicines WHERE MedicineId=e.MedicineId),t.City,t.Area,t.IsDemo) f WHERE f.MedicineId=e.MedicineId AND f.TenantId=e.TenantId AND f.Availability='Reported available'))
 """);
            return Results.NoContent();
        });
    }
}
