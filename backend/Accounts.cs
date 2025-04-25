using System.ComponentModel.DataAnnotations;
using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Identity;
using static Problem;

public record Credentials([Required, RegularExpression("^[a-zA-Z0-9_.@-]{3,80}$")] string Login, [Required, StringLength(128, MinimumLength = 10)] string Password) : IInput;
public record Business([Required] string BusinessName, [Required] string BusinessPhone, [Required] string City, [Required] string Area, [Required] string StreetAddress, [Required] string Representative, [Required] string LicenceReference, [RegularExpression("Pharmacy|Clinic"), Required] string Kind) : IInput;
public record Review([Required, RegularExpression("Verified|Rejected|Suspended")] string Decision, [Required] string Reason) : IInput;
public record Employee([Required] string Login, [Required, RegularExpression("Employee|ClinicStaff")] string RoleCode) : IInput;
public record Toggle(bool Active);
public record Actor(long Id, long? Tenant, string? Role, bool Admin, string Login)
{
    public long Scope(bool buyer = false)
    {
        Require(Tenant != null && Role != null && (!buyer || Role is "Owner" or "ClinicStaff"), "Staff access required", 403);
        return Tenant!.Value;
    }
    public long Owner() { Require(Role == "Owner", "Owner access required", 403); return Scope(); }
}
public sealed class Access(Store db, IHttpContextAccessor http, IConfiguration config)
{
    public bool Demo => config.GetValue("Demo", true);
    static string Hash(string raw) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(raw)));
    HttpContext Context => http.HttpContext!;
    public string Digest
    {
        get
        {
            var h = Context.Request.Headers.Authorization.ToString();
            return Hash(h.StartsWith("Bearer ") ? h[7..] : Context.Request.Cookies["sid"] ?? "");
        }
    }
    public Actor Me(bool admin = false)
    {
        var r = db.Rows($"""
 SELECT s.UserId,s.TenantId,m.RoleCode,u.IsAdmin,u.NormalizedLogin FROM Sessions s
 JOIN Users u ON u.UserId=s.UserId AND u.IsActive=1
 LEFT JOIN Memberships m ON m.UserId=u.UserId AND m.TenantId=s.TenantId AND m.IsActive=1
 LEFT JOIN Tenants t ON t.TenantId=m.TenantId
 WHERE s.TokenHash={Digest} AND s.ExpiresUtc>SYSUTCDATETIME()
 AND (s.TenantId IS NULL OR (m.UserId IS NOT NULL AND t.Verification NOT IN ('Rejected','Suspended')))
 """).SingleOrDefault() ?? throw new Problem(401, "Sign in again");
        var a = new Actor((long)r["userId"]!, (long?)r["tenantId"], (string?)r["roleCode"], (bool)r["isAdmin"]!, (string)r["normalizedLogin"]!);
        Require(!admin || a.Admin, "Administrator required", 403); return a;
    }
    public static Principal Create(Store db, string login, string password, bool admin = false)
    {
        Require(admin || !login.Equals("Administrator",StringComparison.OrdinalIgnoreCase),"Reserved name");
        Require(password.Length >= 10, "Password too short");
        var user = new Principal { UserId = db.Next(), NormalizedLogin = login.ToUpperInvariant(), PasswordHash = "", IsAdmin = admin };
        user.PasswordHash = new PasswordHasher<Principal>().HashPassword(user, password); db.Users.Add(user); db.SaveChanges(); return user;
    }
    public object Start(Principal user)
    {
        var secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
        var id = user.UserId;
        db.Write($"DELETE FROM Sessions WHERE TokenHash={Digest}");
        db.Write($"""
 INSERT Sessions SELECT {Hash(secret)},{id},(SELECT TOP 1 m.TenantId FROM Memberships m JOIN Tenants t ON m.TenantId=t.TenantId
 WHERE m.UserId={id} AND m.IsActive=1 AND t.Verification NOT IN ('Suspended','Rejected') ORDER BY m.TenantId),DATEADD(hour,12,SYSUTCDATETIME())
 """);
        if (Context.Request.Headers["X-Client"] == "mobile") return new { token = secret };
        Context.Response.Cookies.Append("sid", secret, new CookieOptions { HttpOnly = true, Secure = !Context.RequestServices.GetRequiredService<IHostEnvironment>().IsDevelopment(), SameSite = SameSiteMode.Strict, Path = "/", MaxAge = TimeSpan.FromHours(12) });
        return new { ok = true };
    }
}
public static class Accounts
{
    public static void AccountRoutes(this RouteGroupBuilder api)
    {
        api.MapPost("/auth/register", (Credentials b, Store d, Access a) => a.Start(Access.Create(d, b.Login, b.Password)));
        api.MapPost("/auth/login", (Credentials b, Store d, Access a) =>
        {
            var u = d.Users.SingleOrDefault(x => x.NormalizedLogin == b.Login.ToUpperInvariant() && x.IsActive);
            if (u == null || string.IsNullOrEmpty(u.PasswordHash) || new PasswordHasher<Principal>().VerifyHashedPassword(u, u.PasswordHash, b.Password) == PasswordVerificationResult.Failed) throw new Problem(401, "Invalid credentials");
            return a.Start(u);
        });
        api.MapPost("/auth/logout", (HttpContext c, Store d, Access a) => { d.Write($"DELETE Sessions WHERE TokenHash={a.Digest}"); c.Response.Cookies.Delete("sid"); return Results.NoContent(); });
        api.MapGet("/auth/me", (Access a, Store d) =>
        {
            var user = a.Me();
            return new { user, a.Demo, memberships = d.Rows($"SELECT t.TenantId,t.BusinessName,t.Verification,t.Kind,m.RoleCode FROM Memberships m JOIN Tenants t ON t.TenantId=m.TenantId WHERE m.UserId={user.Id} AND m.IsActive=1") };
        });
        api.MapPost("/auth/switch/{id:long}", (long id, Access a, Store d) =>
        {
            var u = a.Me(); d.Change($"UPDATE Sessions SET TenantId={id} WHERE TokenHash={a.Digest} AND EXISTS(SELECT 1 FROM Memberships m JOIN Tenants t ON m.TenantId=t.TenantId WHERE m.UserId={u.Id} AND m.TenantId={id} AND m.IsActive=1 AND t.Verification NOT IN ('Suspended','Rejected'))");
            return Results.NoContent();
        });
        api.MapPost("/pharmacies", (Business b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(); var id = d.Next();
            d.Write($"""
 INSERT Tenants(TenantId,Kind,BusinessName,BusinessPhone,City,Area,StreetAddress,Representative,LicenceReference,IsDemo)
 VALUES({id},{b.Kind},{b.BusinessName},{b.BusinessPhone},{b.City},{b.Area},{b.StreetAddress},{b.Representative},{b.LicenceReference},{a.Demo});
 INSERT Memberships VALUES({id},{u.Id},'Owner',1);
 UPDATE Sessions SET TenantId={id} WHERE TokenHash={a.Digest}
 """);
            d.Log(id, u.Id, "Registration", id); return new { tenantId = id };
        }));
        api.MapGet("/pharmacies", (Access a, Store d) => d.Rows($"SELECT TenantId,BusinessName,City,Area,BusinessPhone,StreetAddress,IsDemo FROM Tenants WHERE Verification='Verified' AND Kind='Pharmacy' AND IsDemo={a.Demo}"));
        api.MapGet("/pharmacies/{id:long}", (long id, Access a, Store d) => d.One($"SELECT TenantId,BusinessName,City,Area,BusinessPhone,StreetAddress,IsDemo FROM Tenants WHERE TenantId={id} AND Verification='Verified' AND Kind='Pharmacy' AND IsDemo={a.Demo}"));
        api.MapGet("/settings", (Access a, Store d) => d.One($"SELECT * FROM Tenants WHERE TenantId={a.Me().Owner()}"));
        api.MapPatch("/pharmacies/{id:long}", (long id, Business b, Access a, Store d) =>
        {
            var u = a.Me(); Require(u.Owner() == id, "Unavailable", 404);
            d.Change($"UPDATE Tenants SET BusinessName={b.BusinessName},BusinessPhone={b.BusinessPhone},City={b.City},Area={b.Area},StreetAddress={b.StreetAddress},Representative={b.Representative},LicenceReference={b.LicenceReference},Verification='Pending' WHERE TenantId={id} AND Kind={b.Kind} AND Verification IN ('Verified','Pending')");
            return Results.NoContent();
        });
        api.MapGet("/employees", (Access a, Store d) => d.Rows($"SELECT m.UserId,u.NormalizedLogin,m.RoleCode,m.IsActive FROM Memberships m JOIN Users u ON u.UserId=m.UserId WHERE TenantId={a.Me().Owner()}"));
        api.MapPost("/employees", (Employee b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Owner();
            var id = (long)d.One($"SELECT UserId FROM Users WHERE NormalizedLogin={b.Login.ToUpperInvariant()} AND IsActive=1 AND IsAdmin=0")["userId"]!;
            d.Change($"INSERT Memberships SELECT TenantId,{id},{b.RoleCode},1 FROM Tenants WHERE TenantId={t} AND (Kind='Clinic' OR {b.RoleCode}='Employee')");
            d.Log(t, u.Id, "Membership", id); return new { id };
        }));
        api.MapPatch("/employees/{id:long}", (long id, Toggle b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(); var t = u.Owner();
            d.Change($"UPDATE Memberships SET IsActive={b.Active} WHERE TenantId={t} AND UserId={id} AND RoleCode<>'Owner'");
            d.Write($"DELETE Sessions WHERE UserId={id} AND TenantId={t}"); d.Log(t, u.Id, b.Active ? "Enable" : "Revoke", id); return Results.NoContent();
        }));
        api.MapGet("/admin", (Access a, Store d) =>
        {
            a.Me(true); return new
            {
                tenants = d.Rows($"SELECT * FROM Tenants ORDER BY TenantId DESC"),
                users = d.Rows($"SELECT UserId,NormalizedLogin,IsActive FROM Users WHERE IsAdmin=0"),
                issues = d.Rows($"SELECT * FROM Issues WHERE Resolved=0"),
                audit = d.Rows($"SELECT TOP 100 * FROM AuditLogs ORDER BY AuditId DESC")
            };
        });
        api.MapPatch("/admin/users/{id:long}", (long id, Toggle b, Access a, Store d) =>
        {
            a.Me(true); d.Change($"UPDATE Users SET IsActive={b.Active} WHERE UserId={id} AND IsAdmin=0"); d.Write($"DELETE Sessions WHERE UserId={id}"); return Results.NoContent();
        });
        api.MapPatch("/admin/pharmacies/{id:long}/review", (long id, Review b, Access a, Store d) => d.Atomic(() =>
        {
            var u = a.Me(true);
            d.Change($"UPDATE Tenants SET Verification={b.Decision} WHERE TenantId={id} AND NOT EXISTS(SELECT 1 FROM Memberships WHERE UserId={u.Id} AND TenantId={id})");
            d.Write($"INSERT Reviews(TenantId,Reviewer,Decision,Reason) VALUES({id},{u.Id},{b.Decision},{b.Reason})");
            d.Log(id, u.Id, b.Decision, id); return Results.NoContent();
        }));
    }
}
