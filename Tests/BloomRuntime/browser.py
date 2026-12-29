"""Optional offline HTML layout smoke test with a preinstalled Chromium."""
from pathlib import Path
import sys
import shutil
import os
from playwright.sync_api import sync_playwright

directory = Path(sys.argv[1])
cards = ("garden", "orbit", "tempo")
if directory.name == "python":
    cards = ("public1", "public2", "public3", *cards)
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("BR_CHROMIUM") or shutil.which("chromium"))
    for width, theme in ((320, "light"), (390, "dark"), (768, "light")):
        context = browser.new_context(viewport={"width": width, "height": 700},
                                      color_scheme=theme, java_script_enabled=False, offline=True)
        requests = []
        context.on("request", lambda r: requests.append(r.url))
        page = context.new_page()
        for file in ("catalog", *cards):
            page.set_content((directory / (file + ".html")).read_text())
            links = page.get_by_role("link").all()
            targets = [a.get_attribute("href") for a in links]
            if file == "catalog":
                assert targets == ["bloomruntime://card/" + i for i in cards]
            else:
                assert targets == ["bloomruntime://catalog"]
            assert all(a.is_visible() and a.bounding_box()["height"] >= 44 for a in links)
            for a in links:
                a.click(trial=True, timeout=3000)
            assert page.locator("button, script, iframe, input, img, form").count() == 0
            assert page.locator("body").evaluate("b => b.scrollWidth <= innerWidth")
        assert not requests, requests
        context.close()
    browser.close()
print(f"PASS {3*(1+len(cards))} offline Chromium pages, readable links, no overflow or external requests")
