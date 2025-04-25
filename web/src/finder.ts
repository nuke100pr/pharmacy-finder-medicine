import { Component, inject, signal } from "@angular/core";
import {
  ReactiveFormsModule,
  FormGroup,
  FormControl,
  Validators,
} from "@angular/forms";
import { Api, Entry, Grid } from "./shared";

@Component({
  imports: [ReactiveFormsModule],
  template: `
    <section class="hero">
      <div>
        <span class="eyebrow">MEDICINE FINDER</span>
        <h1>Check stock<br />before you travel.</h1>
        <p>Search participating pharmacies by medicine or active ingredient.</p>
      </div>
      <div class="art" aria-hidden="true">
        <div class="bottle">✚</div>
        <div class="pill"></div>
      </div>
      <form class="search" [formGroup]="form" (ngSubmit)="search()">
        <label
          >Medicine or ingredient<input
            formControlName="q"
            placeholder="Enter a product name"
        /></label>
        <label>City<input formControlName="city" placeholder="City" /></label>
        <label
          >Area · optional<input formControlName="area" placeholder="All areas"
        /></label>
        <button [disabled]="form.invalid || pending()" class="primary">
          {{ pending() ? "Checking…" : "Search stock  →" }}
        </button>
      </form>
    </section>
    @if (api.demo()) {
      <p class="notice">
        Demonstration only · All listings are fictional.
        <button class="link" (click)="example()">Try the sample search</button>
      </p>
    }
    @if (rows() !== null) {
      <div class="line">
        <h2>{{ rows().length }} matching listings</h2>
        <span>Confirm directly before visiting</span>
      </div>
      @if (!rows().length) {
        <article>
          No matching listings. Check the spelling and city or clear the area.
        </article>
      }
      <div class="cards">
        @for (r of rows(); track $index) {
          <article>
            <span
              class="badge"
              [class.warn]="r.availability !== 'Reported available'"
              >{{ r.availability }}</span
            >
            <h2>{{ r.productName }} · {{ r.strength }}</h2>
            <p>{{ r.ingredient }} · {{ r.dosageForm }} · {{ r.packSize }}</p>
            <p>
              {{ r.manufacturer }} · {{ r.classification }}
              @if (r.priceINR != null) {
                · ₹{{ r.priceINR }}
              }
            </p>
            <hr />
            <h3>{{ r.businessName }}</h3>
            <p>{{ r.streetAddress }}, {{ r.area }}, {{ r.city }}</p>
            @if (!r.isDemo) {
              <p>Phone · {{ r.businessPhone }}</p>
            }
            <p>
              Last count ·
              {{
                r.lastConfirmedUtc
                  ? date(r.lastConfirmedUtc)
                  : "Awaiting verification"
              }}
            </p>
            <button (click)="ask(r)">
              {{
                api.session() ? "Request confirmation" : "Sign in to enquire"
              }}
            </button>
          </article>
        }
      </div>
    } @else {
      <div class="cards">
        <article>
          <small>01 / MATCH</small>
          <h3>Check the exact pack</h3>
          <p>Compare the name, strength and form against your prescription.</p>
        </article>
        <article>
          <small>02 / CHECK</small>
          <h3>Read the timestamp</h3>
          <p>
            A recent stock count can change. Older counts require confirmation.
          </p>
        </article>
        <article>
          <small>03 / ASK</small>
          <h3>Confirm with staff</h3>
          <p>
            Send an enquiry and follow the response in your account. No stock is
            reserved.
          </p>
        </article>
      </div>
    }
  `,
})
export class Finder {
  api = inject(Api);
  rows = signal<any>(null);
  pending = signal(false);
  form = new FormGroup({
    q: new FormControl("", Validators.required),
    city: new FormControl("", Validators.required),
    area: new FormControl(""),
  });
  date = (v: string) => new Date(v).toLocaleString();
  example() {
    this.form.setValue({ q: "Sample Relief", city: "Pune", area: "" });
    this.search();
  }
  async search() {
    this.pending.set(true);
    try {
      const r = await this.api.call(
        "medicines/search?" + new URLSearchParams(this.form.value as any),
      );
      this.api.demo.set(r.demo);
      this.rows.set(r.items);
    } finally {
      this.pending.set(false);
    }
  }
  async ask(r: any) {
    if (this.api.session())
      await this.api.call("stock-enquiries", {
        tenantId: r.tenantId,
        medicineId: r.medicineId,
      });
    this.api.router.navigateByUrl("/account");
  }
}

@Component({
  imports: [Entry, Grid],
  template: `
    @if (api.session(); as s) {
      <div class="line">
        <h1>My account</h1>
        <button (click)="logout()">Sign out</button>
      </div>
      <article>
        <h2>{{ s.user.login }}</h2>
        @for (m of s.memberships; track m.tenantId) {
          <p>
            <button (click)="switchTo(m.tenantId)">
              {{ m.businessName }} →
            </button>
            {{ m.roleCode }} · {{ m.verification }}
          </p>
        }
      </article>
      <article>
        <div class="line">
          <h2>My enquiries</h2>
          <button (click)="load()">Refresh</button>
        </div>
        <data-grid [rows]="requests()" />
      </article>
      <article>
        <details>
          <summary>Register a pharmacy or clinic</summary>
          <p>
            Use fictional details in demo mode. An administrator must approve
            public listings.
          </p>
          <entry-form
            [fields]="business"
            button="Submit for review"
            (save)="register($event)"
          />
        </details>
      </article>
      <article>
        <details>
          <summary>Report an issue</summary>
          <p>Do not include health records or prescription details.</p>
          <entry-form
            fields="description"
            button="Send report"
            (save)="report($event)"
          />
        </details>
      </article>
    } @else {
      <article class="login">
        <small>SECURE ACCOUNT</small>
        <h1>{{ signup ? "Create account" : "Welcome back" }}</h1>
        <p>
          Use 3–80 characters for your login and at least 10 for your password.
        </p>
        <entry-form
          fields="login password:password"
          [button]="signup ? 'Register' : 'Sign in'"
          (save)="auth($event)"
        />
        <button class="link" (click)="signup = !signup">
          {{ signup ? "Already registered? Sign in" : "Create a new account" }}
        </button>
      </article>
    }
  `,
})
export class Account {
  api = inject(Api);
  signup = false;
  business = business;
  requests = signal<any[]>([]);
  async ngOnInit() {
    if (await this.api.identify()) this.load();
  }
  async load() {
    this.requests.set(await this.api.call("stock-enquiries"));
  }
  async auth(v: any) {
    await this.api.call(this.signup ? "auth/register" : "auth/login", v);
    const s = await this.api.identify();
    if (s.user.tenant) this.api.router.navigateByUrl("/desk");
    else this.load();
  }
  async logout() {
    await this.api.call("auth/logout", {});
    this.api.session.set(null);
    this.requests.set([]);
  }
  async register(v: any) {
    const r = await this.api.call("pharmacies", v);
    await this.switchTo(r.tenantId);
  }
  async switchTo(id: number) {
    await this.api.call("auth/switch/" + id, {});
    await this.api.identify();
    this.api.router.navigateByUrl("/desk");
  }
  async report(v: any) {
    await this.api.call("issues", v);
    this.api.notify("Report sent");
  }
}
export const business =
  "businessName businessPhone city area streetAddress representative licenceReference kind:Pharmacy|Clinic";
