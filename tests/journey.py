"""Integration journey. Only run against a dedicated development database."""

import httpx
import os, secrets, uuid, time, statistics

base = os.getenv("BASE_URL", "http://127.0.0.1:5180") + "/api/v1/"
tag = secrets.token_hex(4)
pw = secrets.token_hex(12)
owner, admin, customer, staff, other = [httpx.Client() for _ in range(5)]


def call(s, path, b=None, status=200, method=None):
    r = s.request(
        method or ("POST" if b is not None else "GET"),
        base + path,
        json=b,
        headers={"X-Shelf": "1"},
        timeout=15,
    )
    assert r.status_code == status, (path, r.status_code, r.text[:300])
    if r.content:
        return r.json()


def patch(s, p, b):
    return call(s, p, b, 204, "PATCH")


call(
    admin,
    "auth/login",
    dict(login="Administrator", password=os.environ["BootstrapPassword"]),
)
for s, name in [
    (owner, "shop"),
    (staff, "clerk"),
    (customer, "visitor"),
    (other, "other"),
]:
    call(s, "auth/register", dict(login=name + tag, password=pw))
business = dict(
    businessName="Harbour Pharmacy",
    city="Pune",
    area="Aundh",
    businessPhone="DEMO ONLY",
    streetAddress="Example Road",
    representative="Fictional",
    licenceReference="TEST",
    kind="Pharmacy",
)
t = call(owner, "pharmacies", business)["tenantId"]
call(other, "pharmacies", business | {"businessName": "Unverified"})
m = call(
    admin,
    "medicines",
    dict(
        productName="Sample " + tag,
        ingredient="Demo compound",
        strength="100 mg",
        dosageForm="Tablet",
        manufacturer="Fictional Labs",
        packSize="10 tablets",
        barcode=tag,
        classification="Review",
    ),
)["id"]
call(
    owner,
    "inventory",
    dict(
        medicineId=m,
        lowThreshold=8,
        expiryWarningDays=60,
        published=True,
        publishPrice=False,
        priceINR=20,
    ),
    204,
)
sup = call(owner, "suppliers", dict(company="Supply demo", contact="Example"))["id"]
batch = call(
    owner,
    "inventory/batches",
    dict(
        medicineId=m,
        batchCode="LOT-A",
        expiresOn="2032-04-10",
        supplierId=sup,
        costINR=10,
    ),
)
bid = batch["batchId"]
search = "medicines/search?q=" + tag + "&city=Pune"
assert not call(customer, search)["items"]
patch(
    admin,
    f"admin/pharmacies/{t}/review",
    dict(decision="Verified", reason="Integration fixture"),
)
sid = call(owner, "employees", dict(login="clerk" + tag, roleCode="Employee"))["id"]
call(staff, "auth/switch/" + str(t), {}, 204)


def move(reason, delta, version, **extra):
    return dict(
        operationId=str(uuid.uuid4()),
        batchId=bid,
        expectedVersion=version,
        reason=reason,
        delta=delta,
        **extra,
    )


sync = "sync/stock-movements"
cmd = move("Receipt", 7, batch["version"])
call(other, sync, cmd, 404)
r = call(staff, sync, cmd)
assert call(staff, sync, cmd) == r
call(staff, sync, move("Usage", -1, batch["version"]), 409)
call(staff, sync, move("Damage", -8, r["version"]), 422)
v = call(staff, sync, move("Verify", 0, r["version"]))
result = call(customer, search)["items"][0]
assert (
    result["availability"] == "Reported available"
    and result["priceINR"] is None
    and "quantity" not in result
)
qid = call(customer, "stock-enquiries", dict(tenantId=t, medicineId=m))["id"]
call(other, f"stock-enquiries/{qid}", status=404)
patch(staff, f"stock-enquiries/{qid}/status", dict(state="Confirmed"))
assert call(customer, f"stock-enquiries/{qid}")["state"] == "Confirmed"
p = call(
    owner,
    "purchase-requests",
    dict(supplierId=sup, lines=[dict(medicineId=m, packs=5)]),
)["id"]
for state in ("Submitted", "Confirmed"):
    patch(owner, f"purchase-requests/{p}/status", dict(state=state))
cmd = move("Receipt", 2, v["version"], purchaseId=p)
x = call(staff, sync, cmd)
assert call(staff, sync, cmd) == x
call(staff, sync, move("Receipt", 4, x["version"], purchaseId=p), 409)
call(staff, sync, move("Receipt", 3, x["version"], purchaseId=p))
patch(owner, f"purchase-requests/{p}/status", dict(state="Closed"))
assert call(owner, "inventory")[0]["physical"] == 12
assert not call(other, "inventory")
for route in [
    "activity", "inventory/analytics",
    "inventory/batches",
    "inventory/expiring",
    "inventory/history",
    "inventory/low-stock",
    "requirements",
    "offers",
    "purchase-requests",
    "inbox",
    "settings",
    "employees",
]:
    call(owner, route)
patch(owner, f"employees/{sid}", dict(active=False))
call(staff, "inventory", status=401)
print(
    "PASS: review, identity, tenant isolation, replay, conflict, enquiry, purchase, over-delivery, revocation"
)
print("Demo search", tag, "tenant", t, "supplier", sup)
if os.getenv("MEASURE"):

    def measure(name, action):
        for _ in range(5):
            action()
        durations = []
        for _ in range(40):
            start = time.perf_counter()
            action()
            durations.append((time.perf_counter() - start) * 1000)
        print(
            name,
            "median",
            round(statistics.median(durations), 2),
            "p95",
            round(sorted(durations)[37], 2),
            "ms",
        )

    versions = [call(owner, "inventory/batches")[0]["version"]]

    def adjust():
        ticket = move("Verify", 0, versions[-1])
        versions.append(call(owner, sync, ticket)["version"])

    measure("public search", lambda: call(customer, search))
    measure("adjustment", adjust)
    retry = move("Verify", 0, versions[-1])
    call(owner, sync, retry)
    measure("repeated operation", lambda: call(owner, sync, retry))
if os.getenv("SOAP_TEST"):
    print("Configure the API with SoapTenant and SoapSupplier above, then press Enter")
    input()
    call(owner, f"suppliers/{sup}/catalogue", {})
    assert call(owner, "offers")[0]["packs"] == 30
    po = call(
        owner,
        "purchase-requests",
        dict(supplierId=sup, lines=[dict(medicineId=m, packs=2)]),
    )["id"]
    patch(owner, f"purchase-requests/{po}/status", dict(state="Submitted"))
    for _ in range(25):
        if call(owner, "purchase-requests")[0]["integration"] == "Sent":
            break
        time.sleep(1)
    else:
        raise AssertionError("Order not sent")
    print("PASS: catalogue and order exchange")
