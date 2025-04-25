"""Run with database/demo.sql loaded and the server in demo mode."""

from playwright.sync_api import sync_playwright, expect
import os, secrets

with sync_playwright() as pw:
    b = pw.chromium.launch(
        executable_path=os.getenv("CHROMIUM", "/usr/bin/chromium"),
        args=["--no-sandbox"],
    )
    p = b.new_page(viewport={"width": 1400, "height": 960})
    p.set_default_timeout(10000)
    p.on("pageerror", lambda e: print(e))
    p.goto(os.getenv("BASE_URL", "http://127.0.0.1:5180") + "/account")
    p.get_by_text("Create a new account").click()

    def fill(k, v):
        p.get_by_label(k, exact=True).fill(v)

    def button(name):
        p.get_by_role("button", name=name, exact=True).click()

    fill("Login", "owner" + secrets.token_hex(4))
    fill("Password", secrets.token_hex(12))
    button("Register")
    p.get_by_text("Register a pharmacy or clinic").click()
    for field in [
        "Business Name",
        "Business Phone",
        "City",
        "Area",
        "Street Address",
        "Representative",
        "Licence Reference",
    ]:
        fill(field, "Fictional")
    p.get_by_label("Kind").select_option(label="Pharmacy")
    button("Submit for review")
    button("Stock")
    p.locator("entry-form").first.locator("select").first.select_option(
        label="Sample Relief · 100 mg · 10 tablets"
    )
    p.locator("entry-form").first.get_by_role("button").click()
    form = p.locator("entry-form").nth(1)
    form.locator("select").first.select_option(
        label="Sample Relief · 100 mg · 10 tablets"
    )
    fill("Batch Code", "AB123")
    fill("Expires On", "2032-03-15")
    form.get_by_role("button").click()
    button("Adjust")
    p.get_by_label("Reason").select_option(label="Receipt")
    fill("Delta", "14")
    button("Record movement")
    expect(p.get_by_role("cell", name="14").first).to_be_visible()
    button("Overview")
    expect(p.get_by_role("heading", name="14")).to_be_visible()
    print("PASS: Angular registration, tenant, listing, batch, movement, report")
    b.close()
