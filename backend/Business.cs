using System.ComponentModel.DataAnnotations;
using static Problem;

public record Supplier([Required] string Company, [Required] string Contact) : IInput;
public record Line(long MedicineId, int Packs);
public record Purchase(long SupplierId, [Required, MinLength(1), MaxLength(100)] Line[] Lines) : IInput;
public record Transition(string State);
public record Need(long MedicineId, int Packs, DateOnly Needed);
public record Issue([Required, StringLength(400)] string Description) : IInput;

public static class BusinessRoutesModule
{
    public static void BusinessRoutes(this RouteGroupBuilder api)
    {
        api.MapGet("/suppliers", (Store d, Access a) => d.Rows($"SELECT * FROM Suppliers WHERE TenantId={a.Me().Scope()}"));
        api.MapPost("/suppliers", (Supplier b, Store d, Access a) =>
        {
            var t = a.Me().Scope(true); var id = d.Next(); d.Write($"INSERT Suppliers VALUES({t},{id},{b.Company},{b.Contact})"); return new { id };
        });
        api.MapGet("/purchase-requests", (Store d, Access a) => d.Rows($"""
 SELECT p.Id,p.SupplierId,s.Company,p.CreatedUtc,p.State,l.MedicineId,m.ProductName,l.Requested,l.Received,o.Status AS Integration
 FROM Purchases p JOIN PurchaseLines l ON p.TenantId=l.TenantId AND l.PurchaseId=p.Id
 JOIN Suppliers s ON s.TenantId=p.TenantId AND s.SupplierId=p.SupplierId
 JOIN Medicines m ON l.MedicineId=m.MedicineId
 LEFT JOIN Outbox o ON p.TenantId=o.TenantId AND o.PurchaseId=p.Id
 WHERE p.TenantId={a.Me().Scope()} ORDER BY p.Id DESC
 """));
        api.MapPost("/purchase-requests", (Purchase b, Store d, Access a) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Scope(true); var id = d.Next();
            d.Write($"INSERT Purchases(TenantId,Id,SupplierId) VALUES({t},{id},{b.SupplierId})");
            foreach (var item in b.Lines)
            {
                if (item is null) throw new Problem(422, "Missing purchase line");
                d.Write($"INSERT PurchaseLines(TenantId,PurchaseId,MedicineId,Requested) VALUES({t},{id},{item.MedicineId},{item.Packs})");
            }
            d.Log(t, u.Id, "Purchase", id); return new { id };
        }));
        api.MapPatch("/purchase-requests/{id:long}/status", (long id, Transition b, Store d, Access a, IConfiguration cfg) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Scope(true);
            var from = b.State switch { "Submitted" => "Draft", "Confirmed" => "Submitted", "Closed" => "Received", _ => throw new Problem(422, "Invalid transition") };
            d.Change($"UPDATE Purchases SET State={b.State} WHERE TenantId={t} AND Id={id} AND State={from}");
            if (b.State == "Submitted" && cfg["SoapUrl"] is not null && t == cfg.GetValue<long>("SoapTenant"))
                d.Write($"INSERT Outbox(TenantId,PurchaseId) SELECT TenantId,Id FROM Purchases WHERE TenantId={t} AND Id={id} AND SupplierId={cfg.GetValue<long>("SoapSupplier")}");
            d.Log(t, u.Id, b.State, id); return Results.NoContent();
        }));
        api.MapGet("/requirements", (Store d, Access a) => d.Rows($"SELECT r.*,m.ProductName FROM Requirements r JOIN Medicines m ON r.MedicineId=m.MedicineId WHERE TenantId={a.Me().Scope(true)} ORDER BY r.Needed"));
        api.MapPost("/requirements", (Need b, Store d, Access a) =>
        {
            Require(b.Needed != default);
            d.Write($"INSERT Requirements(TenantId,MedicineId,Packs,Needed) VALUES({a.Me().Scope(true)},{b.MedicineId},{b.Packs},{b.Needed.ToDateTime(TimeOnly.MinValue)})"); return Results.NoContent();
        });
        api.MapPatch("/requirements/{id:long}", (long id, Store d, Access a) =>
        {
            d.Change($"UPDATE Requirements SET Done=1 WHERE Id={id} AND TenantId={a.Me().Scope(true)}"); return Results.NoContent();
        });
        api.MapGet("/offers", (Store d, Access a) => d.Rows($"SELECT o.*,m.ProductName FROM Offers o JOIN Medicines m ON o.MedicineId=m.MedicineId WHERE o.TenantId={a.Me().Scope(true)}"));
        api.MapPost("/suppliers/{id:long}/catalogue", async (long id, Store d, Access a, SupplierSoap soap, IConfiguration cfg) =>
        {
            var t = a.Me().Scope(true);
            Require(t == cfg.GetValue<long>("SoapTenant") && id == cfg.GetValue<long>("SoapSupplier") && cfg["SoapUrl"] != null, "No configured supplier connection", 409);
            var offers = await soap.Catalogue();
            return d.Atomic(() =>
            {
                d.Write($"DELETE Offers WHERE TenantId={t} AND SupplierId={id}");
                foreach (var o in offers)
                    d.Change($"INSERT Offers(TenantId,SupplierId,MedicineId,Packs,PriceINR) SELECT {t},{id},MedicineId,{o.Packs},{o.Price} FROM Medicines WHERE Barcode={o.Barcode}");
                return new { imported = offers.Count };
            });
        });
        api.MapPost("/issues", (Issue b, Store d, Access a) => { d.Write($"INSERT Issues(UserId,Description) VALUES({a.Me().Id},{b.Description})"); return Results.NoContent(); });
        api.MapPatch("/admin/issues/{id:long}", (long id, Store d, Access a) => { a.Me(true); d.Change($"UPDATE Issues SET Resolved=1 WHERE Id={id}"); return Results.NoContent(); });
    }
}
