import "zone.js";
import { Component, inject, signal } from "@angular/core";
import { bootstrapApplication } from "@angular/platform-browser";
import {
  provideRouter,
  RouterOutlet,
  RouterLink,
  RouterLinkActive,
} from "@angular/router";
import { Account, Finder } from "./finder";
import { Desk } from "./desk";
import { Api, Entry, Grid } from "./shared";

@Component({
  imports: [Entry, Grid],
  template: `
    @if (data(); as d) {
      <h1>Platform review</h1>
      <article>
        <h2>Business verification</h2>
        <data-grid [rows]="d.tenants" action="Review" (select)="row = $event" />
        @if (row) {
          <h3>{{ row.businessName }}</h3>
          <entry-form
            fields="decision:Verified|Rejected|Suspended reason"
            button="Record decision"
            (save)="
              save('admin/pharmacies/' + row.tenantId + '/review', $event)
            "
          />
        }
      </article>
      <article>
        <h2>Catalogue</h2>
        <data-grid [rows]="medicines" /><entry-form
          fields="productName ingredient strength dosageForm packSize manufacturer barcode? classification:Review|Prescription|OTC"
          button="Add product"
          (save)="save('medicines', $event, 'POST')"
        />
      </article>
      <article>
        <h2>Accounts</h2>
        <data-grid
          [rows]="d.users"
          action="Toggle access"
          (select)="
            save('admin/users/' + $event.userId, { active: !$event.isActive })
          "
        />
      </article>
      <article>
        <h2>Issue reports</h2>
        <data-grid
          [rows]="d.issues"
          action="Resolve"
          (select)="save('admin/issues/' + $event.id, {})"
        />
      </article>
      <article>
        <h2>Audit history</h2>
        <data-grid [rows]="d.audit" />
      </article>
    }
  `,
})
class Admin {
  api = inject(Api);
  data = signal<any>(null);
  medicines = [];
  row: any;
  async ngOnInit() {
    this.medicines = await this.api.call("medicines");
    this.data.set(await this.api.call("admin"));
  }
  async save(path: string, v: any, m = "PATCH") {
    await this.api.call(path, v, m);
    this.row = null;
    this.api.notify("Saved");
    this.ngOnInit();
  }
}
@Component({
  selector: "shelf-app",
  imports: [RouterOutlet, RouterLink, RouterLinkActive],
  template: ` <header>
      <a class="brand" routerLink="/"><b>✚</b> ShelfCheck</a>
      <nav>
        <a
          routerLink="/"
          routerLinkActive="active"
          [routerLinkActiveOptions]="{ exact: true }"
          >Find medicine</a
        >
        @if (api.session()?.user.tenant) {
          <a routerLink="/desk" routerLinkActive="active">Workspace</a>
        }
        @if (api.session()?.user.admin) {
          <a routerLink="/admin" routerLinkActive="active">Admin</a>
        }
        <a routerLink="/account" routerLinkActive="active">{{
          api.session() ? "Account" : "Sign in"
        }}</a>
      </nav>
    </header>
    <main>
      @if (api.demo()) {
        <small class="demo">DEMO · FICTIONAL DATA</small>
      }
      <router-outlet />
    </main>
    <footer>
      Stock information only · No medical advice, dispensing or online
      reservations
    </footer>
    @if (api.message()) {
      <div role="status">{{ api.message() }}</div>
    }`,
})
class App {
  api = inject(Api);
  async ngOnInit() {
    await this.api.identify();
    if (!this.api.session())
      this.api.demo.set((await this.api.call("mode")).demo);
  }
}
bootstrapApplication(App, {
  providers: [
    provideRouter([
      { path: "", component: Finder },
      { path: "account", component: Account },
      { path: "desk", component: Desk },
      { path: "admin", component: Admin },
      { path: "**", redirectTo: "" },
    ]),
  ],
});
