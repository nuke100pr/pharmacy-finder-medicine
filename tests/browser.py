import os, secrets
from playwright.sync_api import sync_playwright, expect

base = os.getenv("BASE_URL", "http://127.0.0.1:5180")
with sync_playwright() as pw:
    b = pw.chromium.launch(
        executable_path=os.getenv("CHROMIUM", "/usr/bin/chromium"),
        args=["--no-sandbox"],
    )
    for width in [1440, 390]:
        p = b.new_page(viewport={"width": width, "height": 980})
        p.set_default_timeout(8000)
        p.on("pageerror", lambda e: print("error", e))
        p.on("console", lambda e: print(e.text[:240]) if e.type == "error" else None)
        p.goto(base)
        p.get_by_text("Try the sample search").click()
        expect(p.get_by_text("Cedar Pharmacy")).to_be_visible()
        assert p.evaluate("document.documentElement.scrollWidth<=innerWidth")
        if width == 1440 and os.getenv("CAPTURE"):
            p.screenshot(path="docs/finder.png", full_page=True)
        p.get_by_text("Sign in to enquire").first.click()
        p.get_by_text("Create a new account").click()
        p.get_by_label("Login").fill("test" + secrets.token_hex(6))
        p.get_by_label("Password").fill(secrets.token_hex(10))
        p.get_by_text("Register", exact=True).click()
        expect(p.get_by_text("My enquiries")).to_be_visible()
        p.get_by_text("Find medicine").click()
        p.get_by_text("Try the sample search").click()
        p.get_by_text("Request confirmation").first.click()
        expect(p.get_by_text("Pending")).to_be_visible()
        p.get_by_text("Sign out").click()
        expect(p.get_by_text("Welcome back")).to_be_visible()
        print(width, "OK")
        p.close()
    b.close()
