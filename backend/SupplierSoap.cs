using System.Text;
using System.Xml;
using System.Xml.Linq;

public record Offer(string Barcode, int Packs, decimal Price);
public sealed class SupplierSoap(HttpClient client, IConfiguration config, IHostEnvironment env)
{
    static readonly XNamespace Soap = "http://schemas.xmlsoap.org/soap/envelope/";
    static readonly XNamespace Partner = "urn:shelfcheck:supplier:v1";
    async Task<XElement> Send(string method, params object[] data)
    {
        var uri = new Uri(config["SoapUrl"]!);
        if (uri.Scheme != "https" && !(env.IsDevelopment() && uri.IsLoopback)) throw new Problem(503, "HTTPS supplier endpoint required");
        var envelope = new XElement(Soap + "Envelope", new XElement(Soap + "Body", new XElement(Partner + method, data)));
        using var request = new HttpRequestMessage(HttpMethod.Post, uri) { Content = new StringContent(envelope.ToString(), Encoding.UTF8, "text/xml") };
        request.Headers.Add("SOAPAction", $"\"{Partner}/{method}\"");
        try
        {
            client.Timeout = TimeSpan.FromSeconds(12); client.MaxResponseContentBufferSize = 1000000;
            using var response = await client.SendAsync(request);
            response.EnsureSuccessStatusCode();
            using var reader = XmlReader.Create(await response.Content.ReadAsStreamAsync(), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null, MaxCharactersInDocument = 1000000 });
            var body = XElement.Load(reader).Element(Soap + "Body");
            if (body == null || body.Element(Soap + "Fault") != null) throw new XmlException();
            return body.Element(Partner + (method + "Response")) ?? throw new XmlException();
        }
        catch (Exception) { throw new Problem(502, "Supplier communication failed. Review before resending."); }
    }
    public async Task<List<Offer>> Catalogue()
    {
        var result = await Send("Catalogue");
        try { return result.Elements(Partner + "Offer").Select(x => new Offer(x.Attribute("barcode")!.Value, (int)x.Attribute("packs")!, (decimal)x.Attribute("price")!)).ToList(); }
        catch (Exception) { throw new Problem(502, "Invalid supplier catalogue"); }
    }
    public async Task Order(long id, List<Dictionary<string, object?>> lines)
    {
        var response = await Send("Order", new XElement(Partner + "Reference", id), lines.Select(x => new XElement(Partner + "Line", new XAttribute("barcode", x["barcode"]!), new XAttribute("packs", x["requested"]!))));
        if (response.Attribute("accepted")?.Value != "true") throw new Problem(502, "Order not acknowledged");
    }
}
public class Jobs(IServiceScopeFactory scopes, ILogger<Jobs> log, IConfiguration config) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            try
            {
                using var scope = scopes.CreateScope(); var d = scope.ServiceProvider.GetRequiredService<Store>();
                d.Write($"""
 DELETE Sessions WHERE ExpiresUtc<=SYSUTCDATETIME();
 UPDATE Enquiries SET State='Expired',AnsweredUtc=SYSUTCDATETIME() WHERE State='Pending' AND CreatedUtc<DATEADD(hour,-24,SYSUTCDATETIME());
 DELETE Enquiries WHERE AnsweredUtc<DATEADD(day,-30,SYSUTCDATETIME());
 DELETE Issues WHERE Resolved=1 AND CreatedUtc<DATEADD(day,-90,SYSUTCDATETIME());
 UPDATE Outbox SET Status='Review' WHERE Status='Sending' AND UpdatedUtc<DATEADD(minute,-5,SYSUTCDATETIME());
 """);
                if (config["SoapUrl"] != null)
                {
                    var t = config.GetValue<long>("SoapTenant");
                    var row = d.Rows($"UPDATE TOP(1) Outbox SET Status='Sending',UpdatedUtc=SYSUTCDATETIME() OUTPUT inserted.PurchaseId WHERE Status='Queued' AND TenantId={t} AND EXISTS(SELECT 1 FROM Purchases p WHERE p.TenantId={t} AND p.Id=Outbox.PurchaseId AND p.SupplierId={config.GetValue<long>("SoapSupplier")})").FirstOrDefault();
                    if (row != null)
                    {
                        var id = (long)row["purchaseId"]!;
                        var status = "Review";
                        try
                        {
                            var lines = d.Rows($"SELECT m.Barcode,l.Requested FROM PurchaseLines l JOIN Medicines m ON l.MedicineId=m.MedicineId WHERE TenantId={t} AND PurchaseId={id}");
                            await scope.ServiceProvider.GetRequiredService<SupplierSoap>().Order(id, lines); status = "Sent";
                        }
                        catch (Exception) { log.LogWarning("Supplier delivery requires review: {Id}", id); }
                        d.Write($"UPDATE Outbox SET Status={status},UpdatedUtc=SYSUTCDATETIME() WHERE TenantId={t} AND PurchaseId={id}");
                    }
                }
            }
            catch (Exception e) { log.LogWarning("Job failed: {Error}", e.GetType().Name); }
            await Task.Delay(TimeSpan.FromSeconds(15), token);
        }
    }
}
