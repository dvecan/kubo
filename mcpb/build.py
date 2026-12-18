"""Builds Kubo.mcpb, the Claude Desktop extension: a zip with manifest.json, an icon and a launcher.

Usage: python3 mcpb/build.py <kubo-mcp binary> <Info.plist> <icon.png> <out.mcpb>
Tools and prompts come from the server itself, so the manifest never falls behind it.
"""
import json, plistlib, subprocess, sys, zipfile

binary, plist, icon, out = sys.argv[1:5]

def ask(*requests):
    lines = "\n".join(json.dumps({"jsonrpc": "2.0", "id": i, **r}) for i, r in enumerate(requests)) + "\n"
    answers = subprocess.run([binary], input=lines, capture_output=True, text=True, check=True).stdout.splitlines()
    return [json.loads(a)["result"] for a in answers]

tools, prompts = ask({"method": "tools/list"}, {"method": "prompts/list"})
texts = ask(*({"method": "prompts/get", "params": {"name": p["name"]}} for p in prompts["prompts"]))

manifest = {
    "manifest_version": "0.3",
    "name": "kubo",
    "display_name": "Kubo",
    "version": plistlib.load(open(plist, "rb"))["CFBundleShortVersionString"],
    "description": "Read, add, plan and complete your Kubo tasks. Needs the Kubo app installed.",
    "long_description": "Claude only gets Kubo's own tools: nothing else on your Mac. Changes go through Kubo itself, so nothing is lost while you use the app.",
    "author": {"name": "David Velasco", "url": "https://github.com/dvecan"},
    "repository": {"type": "git", "url": "https://github.com/dvecan/kubo"},
    "homepage": "https://github.com/dvecan/kubo",
    "license": "PolyForm-Noncommercial-1.0.0",
    "icon": "icon.png",
    "server": {
        "type": "binary",
        "entry_point": "server/kubo-mcp.sh",
        "mcp_config": {"command": "/bin/sh", "args": ["${__dirname}/server/kubo-mcp.sh"], "env": {}},
    },
    "tools": [{"name": t["name"], "description": t["description"]} for t in tools["tools"]],
    "prompts": [
        {"name": p["name"], "description": p["description"], "text": t["messages"][0]["content"]["text"]}
        for p, t in zip(prompts["prompts"], texts)
    ],
    "compatibility": {"platforms": ["darwin"]},
}

assert manifest["tools"] and manifest["prompts"], "the server listed no tools or prompts"
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("manifest.json", json.dumps(manifest, indent=2, ensure_ascii=False))
    z.write(icon, "icon.png")
    info = zipfile.ZipInfo("server/kubo-mcp.sh")
    info.external_attr = 0o100755 << 16  # executable
    z.writestr(info, open("mcpb/kubo-mcp.sh").read())
print(f"Built {out}: {len(manifest['tools'])} tools, {len(manifest['prompts'])} prompts")
