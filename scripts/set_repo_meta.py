"""Set the repo description and topics, and create the v1.0 release, using the credential
already stored for git. Never prints the token.

GitHub cannot store the description / topics in the repo itself, so this is the only way to
set them without clicking through the web UI.
"""
import json
import os
import subprocess
import sys

ROOT = r"F:\系统\Redmi Note 11T Pro+ GPU"
OWNER, NAME = "18150452555q", "mali-g610-panvk"
API = "https://api.github.com/repos/%s/%s" % (OWNER, NAME)

DESC = ("Make Mesa PanVK actually work on Mali-G610 (MT6895 / kbase UAPI 1.5) via a KernelSU "
        "module, plus a fix for iDroid's leaking session processes")

TOPICS = ["mali", "panvk", "mesa", "vulkan", "kernelsu", "mediatek", "mt6895",
          "dimensity-8100", "mali-g610", "idroid", "r32p1", "kbase",
          "android-13", "kernel-module", "gpu-driver"]


def cred():
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    out = subprocess.run(["git", "-C", ROOT, "credential", "fill"],
                         input="protocol=https\nhost=github.com\n\n",
                         capture_output=True, text=True, env=env).stdout
    for line in out.splitlines():
        if line.startswith("password="):
            return line[len("password="):]
    return None


def call(method, url, token, payload=None):
    cmd = ["curl.exe", "--ssl-no-revoke", "-sS", "-X", method,
           "-H", "Authorization: Bearer " + token,
           "-H", "Accept: application/vnd.github+json",
           "-w", "\nHTTP:%{http_code}", url]
    if payload is not None:
        cmd += ["-d", json.dumps(payload, ensure_ascii=False)]
    out = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8")
    body, _, code = out.stdout.rpartition("HTTP:")
    return code.strip(), body.strip()


def main():
    tok = cred()
    if not tok:
        print("no stored credential -- set description/topics by hand (docs/09)")
        return 1

    print("=== description ===")
    code, body = call("PATCH", API, tok, {"description": DESC})
    print("HTTP %s" % code)
    if code != "200":
        print(body[:400])

    print("=== topics ===")
    code, body = call("PUT", API + "/topics", tok, {"names": TOPICS})
    print("HTTP %s" % code)
    if code != "200":
        print(body[:400])
    else:
        print("now:", ", ".join(json.loads(body).get("names", [])))

    print("=== release v1.0 ===")
    notes = open(os.path.join(ROOT, "docs", "08-发布说明-v1.0.md"), encoding="utf-8").read()
    code, body = call("POST", API + "/releases", tok, {
        "tag_name": "v1.0",
        "target_commitish": "main",
        "name": "v1.0 · PanVK on Mali-G610 + iDroid leak fix",
        "body": notes,
        "draft": False,
        "prerelease": False,
    })
    print("HTTP %s" % code)
    if code not in ("200", "201"):
        print(body[:400])
        return 1
    rel = json.loads(body)
    upload = rel["upload_url"].split("{")[0]
    rid = rel["id"]
    print("release id %s  %s" % (rid, rel["html_url"]))

    # attach the three installables
    assets = [
        ("驱动模块/panvk_g610_kernelsu_module.zip", "application/zip"),
        ("修复内存泄露/idroid_reap_kernelsu_module.zip", "application/zip"),
        ("一键部署/PanVK_G610_一键部署包.zip", "application/zip"),
    ]
    for rel_path, ctype in assets:
        path = os.path.join(ROOT, rel_path.replace("/", os.sep))
        name = os.path.basename(path)
        url = "%s?name=%s" % (upload, name)
        out = subprocess.run(
            ["curl.exe", "--ssl-no-revoke", "-sS", "-X", "POST",
             "-H", "Authorization: Bearer " + tok,
             "-H", "Content-Type: " + ctype,
             "-H", "Accept: application/vnd.github+json",
             "-w", "\nHTTP:%{http_code}",
             "--data-binary", "@" + path, url],
            capture_output=True, text=True, encoding="utf-8")
        code = out.stdout.rsplit("HTTP:", 1)[-1].strip()
        print("  %-46s HTTP %s" % (name, code))

    return 0


if __name__ == "__main__":
    sys.exit(main())
