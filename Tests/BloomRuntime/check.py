"""Verify the real navigation entry and default isolation boundaries."""
from pathlib import Path
import ast
import hashlib

ui = Path("LiveContainerSwiftUI")
src = ui / "BloomRuntime"
entry = (ui / "Views/BloomBox/BloomBoxModulesAndJIT.swift").read_text()
section = entry.split("if module == .experimental {", 1)[1].split("Picker(", 1)[0]
assert "NavigationLink {" in section and "BloomRuntimeView()" in section
assert "bloombox.experiments.bloomruntime" in section
assert 'BloomRuntime/BRPython.h' in (ui / "LiveContainerSwiftUI-Bridging-Header.h").read_text()
project = Path("LiveContainer.xcodeproj/project.pbxproj").read_text()
assert "BLOOMRUNTIME_PY313" not in project and "PBXFileSystemSynchronizedRootGroup" in project
view = (src / "BloomRuntimeView.swift").read_text()
for term in (".nonPersistent()", "allowsContentJavaScript = false", "scenePhase",
             "session.stop()", "BRCatalog.load()", "BRPage.html", "navigation.decide",
             "session.follow(", "view.stopLoading()", "decisionHandler("):
    assert term in view, term
native = "\n".join(p.read_text() for p in src.iterdir() if p.suffix in (".swift", ".c", ".h"))
for term in ("evaluateJavaScript", "WKScriptMessage", "URLSession", "UserDefaults",
             "UIApplication.shared", "UIPasteboard", "dlopen(", "PyRun_", "PyEval_Eval",
             "Py_Compile", "system(", "popen(", "http://", "https://", "file://"):
    assert term not in native, term
assert 'PyImport_ImportModule("bloomruntime_catalog")' in native
assert "PyConfig_InitIsolatedConfig" in native
assert "config.module_search_paths_set = 1" in native
package = Path("Experimental/BloomRuntime/bloomruntime_catalog")
assert {p.name for p in package.iterdir()} == {"__init__.py", "public.json"}
raw = (package / "__init__.py").read_bytes()
assert hashlib.sha256(raw).hexdigest() == "a0a6ecdcb1de5298ca0cbd51b92546e9286a828631ee9a9051a1cfd816c0fb10"
assert hashlib.sha256((package / "public.json").read_bytes()).hexdigest() == "21b3cb650694ea7b80f4d21ac94137899ea28bac2e05caf2ba1930e985b87ea2"
tree = ast.parse(raw)
assert [n.name for n in ast.walk(tree) if isinstance(n, ast.alias)] == ["json", "sys"]
assert [n.name for n in tree.body if isinstance(n, ast.FunctionDef)] == ["catalog_v1"]
opens = [n for n in ast.walk(tree) if isinstance(n, ast.Call) and ast.unparse(n.func) == "open"]
assert len(opens) == 1 and ast.literal_eval(opens[0].args[1]) == "rb"
assert "BloomRuntimeView()" in (package.parent / "DemoApp.swift").read_text()
assert '#if BR_EXPERIMENT' in native and 'decoded.runtime == "3.13.18"' in native
print("PASS Experimental → BloomRuntime, fixed package and WebKit policy")

panel = (src / "BRCapabilitiesView.swift").read_text()
model = (src / "BRCapabilities.swift").read_text()
assert 'Button("Pruebas")' in view and 'BRCapabilitiesView(reader: session.phase)' in view
assert 'didFinish navigation' in view and 'page.finished()' in view
assert 'probe.finish(ticket)' in panel and 'probe.follow($0, ticket: ticket)' in panel
assert native.count("openURL(") == 1 and "openURL(request.url)" in panel
assert panel.index("handoff.confirm(host, active: scene == .active)") < panel.index("openURL(request.url)")
assert "URL(string: host.rawValue)" in model and "BRCatalog.decode(BRCatalog.fixture)" in model
for scheme in ("ashellplus://", "ashellmini://"):
    assert native.count(scheme) == 1 and scheme + 'baristore"' in model
for term in ("ashell://", "canOpenURL", "onOpenURL", "LSApplicationQueriesSchemes", "CFBundleURLTypes"):
    assert term not in native and term not in (package.parent / "package.py").read_text()
assert "BRHandoff" not in view and "openURL" not in view
assert "ashell" not in (src / "BRPage.swift").read_text()
print("PASS native-only handoff and no new queries, callback or WebKit bridge")
