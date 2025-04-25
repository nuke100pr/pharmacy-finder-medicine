using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Threading.RateLimiting;
using System.ComponentModel.DataAnnotations;

var builder = WebApplication.CreateBuilder(args);
var config = builder.Configuration;
builder.Logging.AddFilter("Microsoft.AspNetCore.Hosting.Diagnostics", LogLevel.Warning);
builder.WebHost.ConfigureKestrel(k => k.Limits.MaxRequestBodySize = 65536);
builder.Services.AddDbContext<Store>(o => o.UseSqlServer(config.GetConnectionString("Shelf") ?? throw new Exception("Set ConnectionStrings__Shelf")));
builder.Services.AddScoped<Access>();
builder.Services.AddHttpContextAccessor();
builder.Services.AddHttpClient<SupplierSoap>().ConfigurePrimaryHttpMessageHandler(() => new HttpClientHandler { AllowAutoRedirect = false });
builder.Services.AddHostedService<Jobs>();
builder.Services.AddOpenApi();
builder.Services.AddRateLimiter(opt =>
{
    opt.RejectionStatusCode = 429;
    opt.GlobalLimiter = PartitionedRateLimiter.Create<HttpContext, string>(ctx =>
    {
        var login = ctx.Request.Path.StartsWithSegments("/api/v1/auth") && ctx.Request.Method == "POST";
        return RateLimitPartition.GetFixedWindowLimiter($"{ctx.Connection.RemoteIpAddress}/{login}", _ => new FixedWindowRateLimiterOptions { PermitLimit = login ? 20 : 300, Window = TimeSpan.FromMinutes(1) });
    });
});
var app = builder.Build();
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<Store>();
    if (config["BootstrapPassword"] is string pass && !db.Users.Any(u => u.IsAdmin))
        Access.Create(db, "Administrator", pass, true);
}
if (!app.Environment.IsDevelopment()) app.UseHsts();
app.Use(async (ctx, next) =>
{
    ctx.Response.Headers.CacheControl = "no-store";
    ctx.Response.Headers["X-Content-Type-Options"] = "nosniff";
    ctx.Response.Headers["Content-Security-Policy"] = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'self'";
    try
    {
        if (ctx.Request.Method is not ("GET" or "HEAD") && ctx.Request.Headers["X-Shelf"] != "1") throw new Problem(403, "Missing X-Shelf header");
        await next();
    }
    catch (Exception ex) when (!ctx.Response.HasStarted)
    {
        var (code, msg) = ex switch
        {
            Problem e => (e.Status, e.Message),
            SqlException { Number: 51002 } => (403, "Membership denied"),
            SqlException { Number: 51004 } => (404, "Batch unavailable"),
            SqlException { Number: 51005 } => (409, "Batch changed. Review the current count."),
            SqlException { Number: 51003 or 2601 or 2627 } => (409, "Duplicate identifier or operation"),
            SqlException { Number: 51007 } => (422, "Expired stock cannot be used"),
            SqlException { Number: 51006 or 51001 or 547 or 2628 or 515 or 8115 or 8152 } => (422, "Check quantity, dates and field limits"),
            SqlException { Number: 1205 or -2 } => (503, "Retry with the same operation ID"),
            BadHttpRequestException => (400, "Malformed request"),
            _ => (500, "Unexpected error")
        };
        if (code >= 500) app.Logger.LogError("Request {Trace} failed: {Type} {Number}", ctx.TraceIdentifier, ex.GetType().Name, (ex as SqlException)?.Number);
        await Results.Problem(statusCode: code, title: msg, extensions: new Dictionary<string, object?> { { "traceId", ctx.TraceIdentifier } }).ExecuteAsync(ctx);
    }
});
app.UseRateLimiter();
app.UseDefaultFiles();
app.UseStaticFiles();
app.MapOpenApi();
var api = app.MapGroup("/api/v1");
api.AddEndpointFilter(async (ctx, next) =>
{
    foreach (var input in ctx.Arguments.OfType<IInput>())
    {
        var errors = new List<ValidationResult>();
        if (!Validator.TryValidateObject(input, new ValidationContext(input), errors, true)) throw new Problem(422, errors[0].ErrorMessage!);
    }
    return await next(ctx);
});
api.MapGet("/mode", (Access a) => new { a.Demo });
api.AccountRoutes(); api.InventoryRoutes(); api.BusinessRoutes();
app.MapFallback("/api/{**path}", () => Results.NotFound());
app.MapFallbackToFile("index.html");
app.Run();
public interface IInput { }
