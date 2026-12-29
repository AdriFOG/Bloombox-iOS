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
assert {p.name for p in package.iterdir()} == {"__init__.py"}
raw = (package / "__init__.py").read_bytes()
# A reviewed change to the release resource requires updating this pin.
assert hashlib.sha256(raw).hexdigest() == "1f0696a4697dc09886702b25f1ec07e02f00a617fe9a26ee30ed0a45b06a6174"
tree = ast.parse(raw)
assert [n.name for n in ast.walk(tree) if isinstance(n, ast.alias)] == ["json"]
assert [n.name for n in tree.body if isinstance(n, ast.FunctionDef)] == ["catalog_v1"]
assert {ast.unparse(n.func) for n in ast.walk(tree) if isinstance(n, ast.Call)} == {"json.dumps", "dict"}
print("PASS Experimental → BloomRuntime, fixed package and WebKit policy")
