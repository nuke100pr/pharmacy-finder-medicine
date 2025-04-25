import { Component, inject, signal } from "@angular/core";
import { Api, Grid, Entry } from "./shared";
import { business } from "./finder";
@Component({
  imports: [Entry, Grid],
  template: ` @if (data(); as d) {
    <div class="line">
      <div>
        <small>{{ member.verification }} · {{ user.role }}</small>
        <h1>{{ member.businessName }}</h1>
      </div>
      <button (click)="load()">Refresh</button>
    </div>
    @if (notification()) {
      <p aria-live="polite">{{ notification() }}</p>
    }
    <div class="tabs">
      @for (tab of tabs; track tab) {
        <button [class.active]="page === tab" (click)="page = tab">
          {{ tab }}
        </button>
      }
    </div>
    @if (page === "Overview") {
      <div class="cards">
        <article>
          <small>ELIGIBLE PACKS</small>
          <h1>{{ d.total }}</h1>
        </article>
        <article>
          <small>KNOWN COST VALUE</small>
          <h1>₹{{ d.cost }}</h1>
          <p>{{ d.missing }} batches missing cost</p>
        </article>
        <article>
          <small>PENDING ENQUIRIES</small>
          <h1>{{ d.pending }}</h1>
        </article>
      </div>
      <article>
        <h2>Low or empty stock</h2>
        <data-grid
          [rows]="d.low"
          columns="productName physical eligible lowThreshold"
        />
      </article>
      <article>
        <h2>Expiry alerts</h2>
        <data-grid
          [rows]="d.expiring"
          columns="productName batchCode expiresOn expiryState quantity"
        />
      </article>
      <article>
        <h2>Adjustment frequency and usage</h2>
        <data-grid [rows]="d.analytics" />
      </article>
      <article>
        <h2>Stock history</h2>
        <data-grid
          [rows]="d.history"
          columns="movementId productName batchCode reason delta quantityAfter appliedUtc"
        />
        @if (d.history.length === 100) {
          <button (click)="older()">Older movements →</button>
        }
      </article>
    }
    @if (page === "Stock") {
      <article>
        <div class="line">
          <h2>Stock by medicine</h2>
          <input
            placeholder="Filter products"
            aria-label="Filter products"
            (input)="filter = $any($event.target).value"
          />
        </div>
        <data-grid
          [rows]="filtered(d.inventory)"
          [action]="owner ? 'Edit' : ''"
          (select)="listing = $event"
        />
        @if (owner) {
          <h3>List or update a medicine</h3>
          <entry-form
            fields="medicineId lowThreshold:number expiryWarningDays:number priceINR?:number publishPrice:checkbox published:checkbox"
            [values]="listing"
            [options]="d.catalogue"
            (save)="save('inventory', $event)"
          />
        }
      </article>
      <article>
        <h2>Create an empty batch</h2>
        <entry-form
          fields="medicineId batchCode expiresOn:date manufacturedOn?:date supplierId? costINR?:number"
          [options]="d.options"
          (save)="save('inventory/batches', $event)"
        />
      </article>
      <article>
        <h2>Batch counts</h2>
        <p>
          Record receipts as positive packs, usage and damage as negative packs.
          Verify with zero after a physical recount. Choose a purchase only for
          a linked receipt.
        </p>
        <data-grid
          [rows]="filtered(d.batches)"
          columns="productName strength batchCode quantity expiresOn expiryState confirmedUtc"
          action="Adjust"
          (select)="batch = $event"
        />
        @if (batch) {
          <h3>
            {{ batch.productName }} · {{ batch.batchCode }} ·
            {{ batch.quantity }} packs
          </h3>
          <entry-form
            fields="reason:Receipt|Usage|Damage|Disposal|Correction|Verify delta:number purchaseId?"
            [busy]="busy()"
            [options]="d.options"
            button="Record movement"
            (save)="adjust($event)"
          />
        }
      </article>
    }
    @if (page === "Enquiries") {
      <article>
        <h2>Stock enquiries</h2>
        <p>
          Verify a current batch in Stock before confirming. Confirmation does
          not reserve stock.
        </p>
        @for (r of d.inbox; track r.id) {
          <div class="line">
            <h3>{{ r.productName }} · {{ r.strength }} · {{ r.packSize }}</h3>
            <span>{{ r.state }}</span>
            @if (r.state === "Pending") {
              <button (click)="answer(r, 'Confirmed')">Confirm</button
              ><button (click)="answer(r, 'Declined')">Decline</button>
            }
          </div>
        } @empty {
          <p>No requests yet.</p>
        }
      </article>
    }
    @if (page === "Purchases") {
      <article>
        <h2>Purchase requests</h2>
        <p>
          Submit a draft, confirm supplier acceptance, then record delivery
          against a matching batch under Stock. Close the order after full
          receipt.
        </p>
        <data-grid
          [rows]="d.purchases"
          action="Next step"
          (select)="advance($event)"
        />
        @if (buyer) {
          <h3>Draft an order</h3>
          <entry-form
            fields="supplierId medicineId packs:number"
            [options]="d.options"
            (save)="purchase($event)"
            button="Create draft"
          />
        }
      </article>
      @if (buyer) {
        <article>
          <h2>Suppliers</h2>
          <data-grid
            [rows]="d.suppliers"
            action="Import SOAP offers"
            (select)="save('suppliers/' + $event.supplierId + '/catalogue', {})"
          /><entry-form
            fields="company contact"
            button="Add supplier"
            (save)="save('suppliers', $event)"
          />
        </article>
        <article>
          <h2>Supplier offers</h2>
          <data-grid [rows]="d.offers" />
        </article>
        <article>
          <h2>Supply requirements</h2>
          <data-grid
            [rows]="d.needs"
            action="Fulfil"
            (select)="save('requirements/' + $event.id, {}, 'PATCH')"
          /><entry-form
            fields="medicineId packs:number needed:date"
            [options]="d.options"
            (save)="save('requirements', $event)"
          />
        </article>
      }
    }
    @if (page === "Team" && owner) {
      <article>
        <h2>Team access</h2>
        <p>
          Ask staff to register their own login first. They can then select this
          business under Account.
        </p>
        <data-grid
          [rows]="d.team"
          action="Enable / revoke"
          (select)="
            save(
              'employees/' + $event.userId,
              { active: !$event.isActive },
              'PATCH'
            )
          "
        />
        <entry-form
          fields="login roleCode:Employee|ClinicStaff"
          button="Add member"
          (save)="save('employees', $event)"
        />
      </article>
      <article>
        <h2>Business settings</h2>
        <p>
          Changes require a new administrator review. Keep the business type
          unchanged.
        </p>
        <entry-form
          [fields]="business"
          [values]="d.settings"
          (save)="save('pharmacies/' + user.tenant, $event, 'PATCH')"
        />
      </article>
    }
  }`,
})
export class Desk {
  api = inject(Api);
  data = signal<any>(null);
  busy = signal(false);
  user: any;
  member: any;
  owner = false;
  buyer = false;
  tabs = ["Overview", "Stock", "Enquiries", "Purchases"];
  page = "Overview";
  filter = "";
  batch: any;
  business = business;
  listing: any = { lowThreshold: 5, expiryWarningDays: 30 };
  notification = signal("");
  private timer?: ReturnType<typeof setInterval>;
  private snapshot = "";
  private async checkActivity() {
    if (document.hidden) return;
    try {
      const next = await this.api.call("activity");
      if (this.snapshot && this.snapshot !== JSON.stringify(next)) {
        this.notification.set("New activity · Refresh to see changes.");
      }
      this.snapshot = JSON.stringify(next);
    } catch {
      if (!this.api.session()) {
        this.data.set(null);
        this.api.router.navigateByUrl("/account");
      }
    }
  }
  ngOnDestroy() {
    clearInterval(this.timer);
  }
  async ngOnInit() {
    const s = await this.api.identify();
    if (!s?.user.tenant) {
      this.api.router.navigateByUrl("/account");
      return;
    }
    this.user = s.user;
    this.member = s.memberships.find((x: any) => x.tenantId === s.user.tenant);
    this.owner = this.user.role === "Owner";
    this.buyer = this.owner || this.user.role === "ClinicStaff";
    if (this.owner) this.tabs.push("Team");
    this.timer = setInterval(() => this.checkActivity(), 30000);
    await this.load();
  }
  async load() {
    this.notification.set("");
    this.snapshot = "";
    await this.checkActivity();
    const get = (p: string) => this.api.call(p);
    const [
      inventory,
      batches,
      medicines,
      suppliers,
      purchases,
      inbox,
      analytics,
      history,
      team,
      settings,
      needs,
      offers,
    ] = await Promise.all(
      [
        "inventory",
        "inventory/batches",
        "medicines",
        "suppliers",
        "purchase-requests",
        "inbox",
        "inventory/analytics",
        "inventory/history",
        ...(this.owner ? ["employees", "settings"] : ["", ""]),
        ...(this.buyer ? ["requirements", "offers"] : ["", ""]),
      ].map((p) => (p ? get(p) : [])),
    );
    const med = medicines.map((m: any) => ({
      value: m.medicineId,
      text: [m.productName, m.strength, m.packSize].join(" · "),
    }));
    const options = {
      medicineId: med.filter((x: any) =>
        inventory.some((i: any) => i.medicineId === x.value),
      ),
      supplierId: suppliers.map((x: any) => ({
        value: x.supplierId,
        text: x.company,
      })),
      purchaseId: purchases
        .filter((x: any) => x.state === "Confirmed")
        .map((x: any) => ({
          value: x.id,
          text: "#" + x.id + " " + x.productName + " · " + x.company,
        })),
    };
    const sum = (k: string) =>
      inventory.reduce((s: number, i: any) => s + i[k], 0);
    this.data.set({
      inventory,
      batches,
      suppliers,
      purchases,
      inbox,
      analytics,
      history,
      team,
      settings,
      needs,
      offers,
      options,
      catalogue: { medicineId: med },
      low: inventory.filter((x: any) => x.eligible <= x.lowThreshold),
      expiring: batches.filter(
        (x: any) => x.quantity && x.expiryState !== "Current",
      ),
      total: sum("eligible"),
      cost: sum("knownValue").toFixed(2),
      missing: sum("missingCosts"),
      pending: inbox.filter((x: any) => x.state === "Pending").length,
    });
    this.batch = null;
  }
  filtered(rows: any[]) {
    return rows.filter((x) =>
      x.productName.toLowerCase().includes(this.filter.toLowerCase()),
    );
  }
  async older() {
    const d = this.data();
    this.data.set({
      ...d,
      history: await this.api.call(
        "inventory/history?before=" + d.history.at(-1).movementId,
      ),
    });
  }
  async save(p: string, v: any, method = "POST") {
    await this.api.call(p, v, method);
    this.api.notify("Saved");
    await this.load();
  }
  async adjust(v: any) {
    this.busy.set(true);
    try {
      await this.save("inventory/adjustments", {
        ...v,
        batchId: this.batch.batchId,
        expectedVersion: this.batch.version,
        operationId: crypto.randomUUID(),
      });
    } finally {
      this.busy.set(false);
    }
  }
  answer(r: any, state: string) {
    this.save("stock-enquiries/" + r.id + "/status", { state }, "PATCH");
  }
  purchase(v: any) {
    this.save("purchase-requests", {
      supplierId: v.supplierId,
      lines: [{ medicineId: v.medicineId, packs: v.packs }],
    });
  }
  advance(r: any) {
    const state = (
      { Draft: "Submitted", Submitted: "Confirmed", Received: "Closed" } as any
    )[r.state];
    if (!this.buyer || !state)
      return this.api.notify("No manual transition available");
    this.save("purchase-requests/" + r.id + "/status", { state }, "PATCH");
  }
}
