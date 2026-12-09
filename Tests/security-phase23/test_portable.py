"""Portable checks of packaged contracts and real JS bridge with harmless mocks.

Does not execute Swift/ObjC; run run-macos.sh for native policy tests.
"""
from pathlib import Path
import hashlib
import json
import plistlib
import re
import subprocess
import textwrap

root = Path(__file__).resolve().parents[2]
safety = (root / "ShareExtension/BloomBoxJITScriptSafety.swift").read_text()
raw = re.findall(r'#"""\n(.*?)\n\s*"""#', safety, re.S)
bridge, registers, arguments, replacement = map(textwrap.dedent, raw)
# Swift multiline literals keep the newline preceding an empty final line.
expected = re.search(r'universalSHA256 = "([a-f0-9]{64})"', safety)[1]
for path in ["Resources/universal.js", "ShareExtension/universal.js"]:
    script = (root / path).read_text()
    body = "\n".join(script.split("\n")[1:])
    assert hashlib.sha256(body.encode()).hexdigest() == expected, path
# Match Swift's closing-delimiter indentation, rather than dedenting content.
registers = "\n".join(line[8:] if line.startswith(" " * 8) else line for line in raw[1].split("\n"))
arguments = "\n".join(line[8:] if line.startswith(" " * 8) else line for line in raw[2].split("\n"))
assert script.count(registers) == 1, "Register patch must match exactly once"
assert script.count(arguments) == 1, "Argument patch must match exactly once"
rule = plistlib.loads((root / "ShareExtension/Info.plist").read_bytes())["NSExtension"]["NSExtensionAttributes"]["NSExtensionActivationRule"]
assert rule["NSExtensionActivationSupportsWebURLWithMaxCount"] == 1
assert rule["NSExtensionActivationSupportsFileWithMaxCount"] == 1
assert rule["NSExtensionActivationSupportsAttachmentsWithMaxCount"] == 1

js = r'''
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = JSON.parse(process.argv[1]);
let calls = 0, reply = 'OK';
const context = vm.createContext({
  __bloombox_send_command: () => { calls++; return reply; },
  __bloombox_prepare_memory_region: () => reply,
  __bloombox_last_error: () => 'fixture connection closed'
});
vm.runInContext(source, context);
assert.equal(context.send_command('qC'), 'OK');
assert.throws(() => context.send_command('a'.repeat(16385)), /Invalid debugger command/);
assert.equal(calls, 1);
reply = null;
assert.throws(() => context.send_command('qC'), /fixture connection closed/);
assert.throws(() => context.prepare_memory_region(0, 0), /fixture connection closed/);
reply = 'E96;6e6f';
assert.throws(() => context.send_command('vAttach;7b'), /Debugger rejected/);
reply = 'W00';
assert.throws(() => context.send_command('c'), /Guest exited/);
const before = calls;
assert.equal(context.bloomBoxReadRegister('T05;20:0010000000000000;', '20', '2a'), '0010000000000000');
assert.equal(calls, before);
reply = '0000000000000000';
assert.equal(context.bloomBoxReadRegister('T05;', '20', '2a'), reply);
reply = 'invalid-register';
assert.throws(() => context.bloomBoxReadRegister('T05;', '20', '2a'), /did not return register/);
console.log('PASS: real JS bridge bounds, error propagation and register fallback (mock transport).');
'''
subprocess.run(["node", "-e", js, json.dumps(bridge)], check=True)
print("PASS: packaged universal hashes/patch anchors and Share activation limits.")
