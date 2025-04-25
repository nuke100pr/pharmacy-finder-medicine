import {
  Component,
  EventEmitter,
  Input,
  Output,
  Injectable,
  signal,
  inject,
} from "@angular/core";
import {
  FormControl,
  FormGroup,
  ReactiveFormsModule,
  Validators,
} from "@angular/forms";
import { Router } from "@angular/router";

@Injectable({ providedIn: "root" })
export class Api {
  router = inject(Router);
  session = signal<any>(null);
  message = signal("");
  demo = signal(true);
  timer: any;
  notify(text: string) {
    this.message.set(text);
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.message.set(""), 5000);
  }
  async call(
    path: string,
    data?: any,
    method = data ? "POST" : "GET",
    quiet = false,
  ) {
    const r = await fetch("/api/v1/" + path, {
      method,
      headers: { "Content-Type": "application/json", "X-Shelf": "1" },
      body: data ? JSON.stringify(data) : undefined,
    });
    const result = await r.json().catch(() => null);
    if (!r.ok) {
      if (r.status === 401) this.session.set(null);
      const msg =
        result?.title ||
        (r.status === 429
          ? "Please wait a minute and try again"
          : "Unable to process request");
      if (!quiet) this.notify(msg);
      throw Error(msg);
    }
    return result;
  }
  async identify() {
    const s = await this.call("auth/me", undefined, "GET", true).catch(
      () => null,
    );
    this.session.set(s);
    if (s) this.demo.set(s.demo);
    return s;
  }
}
export function label(k: string) {
  return k
    .replace(/([a-z])([A-Z])/g, "$1 $2")
    .replace(/^./, (c) => c.toUpperCase());
}
@Component({
  selector: "data-grid",
  template: ` @if (rows.length) {
      <div class="scroll">
        <table>
          <thead>
            <tr>
              @for (k of keys; track k) {
                <th>{{ label(k) }}</th>
              }
              @if (action) {
                <th>Action</th>
              }
            </tr>
          </thead>
          <tbody>
            @for (row of rows; track $index) {
              <tr>
                @for (k of keys; track k) {
                  <td>{{ cell(row, k) }}</td>
                }
                @if (action) {
                  <td>
                    <button class="link" (click)="select.emit(row)">
                      {{ action }}
                    </button>
                  </td>
                }
              </tr>
            }
          </tbody>
        </table>
      </div>
    } @else {
      <p class="muted">No records yet.</p>
    }`,
})
export class Grid {
  @Input() rows: any[] = [];
  @Input() columns = "";
  @Input() action = "";
  @Output() select = new EventEmitter<any>();
  label = label;
  get keys() {
    return this.columns
      ? this.columns.split(" ")
      : Object.keys(this.rows[0] || {}).filter(
          (k) => !["version", "tenantId"].includes(k),
        );
  }
  cell(r: any, k: string) {
    const v = r[k];
    return v == null
      ? "—"
      : typeof v === "boolean"
        ? v
          ? "Yes"
          : "No"
        : k.endsWith("Utc")
          ? new Date(v).toLocaleString()
          : typeof v === "string" && v.includes("T00:00:00")
            ? v.slice(0, 10)
            : v;
  }
}
@Component({
  selector: "entry-form",
  imports: [ReactiveFormsModule],
  template: ` <form
    [formGroup]="form"
    (ngSubmit)="form.valid && save.emit(form.value)"
  >
    @for (f of list; track f.key) {
      <label
        >{{ label(f.key) }}{{ f.optional ? " (optional)" : "" }}
        @if (f.items) {
          <select [formControlName]="f.key">
            <option [ngValue]="null">Choose…</option>
            @for (v of f.items; track $index) {
              <option [ngValue]="v.value">{{ v.text }}</option>
            }
          </select>
        } @else {
          <input
            [type]="f.type"
            [formControlName]="f.key"
            [attr.step]="f.type === 'number' ? 'any' : null"
          />
        }
      </label>
    }
    <button class="primary" [disabled]="!form.valid || busy">
      {{ button }}
    </button>
  </form>`,
})
export class Entry {
  @Input() fields = "";
  @Input() button = "Save";
  @Input() values: any = {};
  @Input() options: any = {};
  @Input() busy = false;
  @Output() save = new EventEmitter<any>();
  list: any[] = [];
  form = new FormGroup<any>({});
  label = label;
  ngOnChanges(changes: any) {
    if (!changes.fields && !changes.values && !changes.options) return;
    const controls: any = {};
    this.list = this.fields
      .split(" ")
      .filter(Boolean)
      .map((spec) => {
        let [key, type = "text"] = spec.split(":");
        const optional = key.endsWith("?");
        key = key.replace("?", "");
        const items =
          this.options[key] ||
          (type.includes("|")
            ? type.split("|").map((value) => ({ text: value, value }))
            : null);
        controls[key] = new FormControl(
          this.values[key] ?? (type === "checkbox" ? false : null),
          optional || type === "checkbox" ? [] : [Validators.required],
        );
        return { key, type, items, optional };
      });
    this.form = new FormGroup(controls);
  }
}
