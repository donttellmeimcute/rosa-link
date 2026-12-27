#!/usr/bin/env python3
"""Sign a verified Rosa Link Android build locally and optionally publish it to Releases."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
REPO = "donttellmeimcute/rosa-link"
APP = "com.donttellmeimcute.rosalink"
WORKFLOW = ".github/workflows/android.yml"
ABIS = ("armeabi-v7a", "arm64-v8a", "x86_64")


def require(value, message):
    if not value:
        raise SystemExit(message)


def command(*args, signing=False):
    env = os.environ.copy()
    if not signing:
        env.pop("ROSA_ANDROID_PASSWORD", None)
    if args[0] != "gh":
        env.pop("GH_TOKEN", None)
        env.pop("GITHUB_TOKEN", None)
    return subprocess.check_output(args, cwd=ROOT, env=env, text=True, encoding="utf-8",
                                   errors="replace").strip()


def gh(*args):
    return command("gh", *args)


def api(path):
    return json.loads(gh("api", "repos/" + REPO + "/" + path))


def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def version():
    text = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    found = re.search(r"^version: ([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)$", text, re.M)
    require(found, "pubspec.yaml must specify a version and build number")
    return found.groups()


def start_build():
    local = command("git", "rev-parse", "HEAD")
    require(api("commits/main")["sha"] == local and
            not command("git", "status", "--porcelain", "--untracked-files=no"),
            "Run from a clean checkout of the published main branch")
    message = gh("workflow", "run", "android.yml", "--repo", REPO, "--ref", "main")
    print(message, flush=True)
    found = re.search(r"/actions/runs/(\d+)", message)
    require(found, "No run URL returned. Re-run with the run number displayed in Actions.")
    number = int(found.group(1))
    gh("run", "watch", str(number), "--repo", REPO, "--interval", "20", "--exit-status")
    return number


def check_build(number):
    sha = command("git", "rev-parse", "HEAD")
    require(not command("git", "status", "--porcelain", "--untracked-files=no"),
            "Commit or revert tracked changes first")
    run = api(f"actions/runs/{number}")
    require(run["repository"]["full_name"] == REPO and run["head_branch"] == "main"
            and run["path"] == WORKFLOW and run["event"] == "workflow_dispatch"
            and run["conclusion"] == "success" and run["head_sha"] == sha
            and api("commits/main")["sha"] == sha,
            "Only a successful manual build of the current main commit can be signed")
    return sha


def fetch(number, sha, directory):
    gh("run", "download", str(number), "--repo", REPO, "--name", f"rosa-android-{number}",
       "--dir", str(directory))
    apk = directory / "RosaLink-unsigned.apk"
    require((directory / "revision.txt").read_text().strip() == sha, "Revision mismatch")
    expected = (directory / "RosaLink-unsigned.apk.sha256").read_text().strip()
    require(expected == digest(apk) + "  " + apk.name, "APK checksum mismatch")
    with ZipFile(apk) as archive:
        require(archive.testzip() is None, "Damaged APK")
        for abi in ABIS:
            for lib in ("libapp.so", "libflutter.so"):
                require(archive.getinfo(f"lib/{abi}/{lib}").file_size > 0, f"Missing {abi}/{lib}")
    return apk


def sign(unsigned, apk, ver, code):
    sdk = Path(os.environ["ANDROID_BUILD_TOOLS"]).resolve()
    suffix = ".exe" if os.name == "nt" else ""
    java = Path(os.environ["JAVA_HOME"]) / "bin" / ("java" + suffix)
    signer = (java, "-jar", sdk / "lib/apksigner.jar")
    key = Path(os.environ["ROSA_ANDROID_KEYSTORE"]).resolve(strict=True)
    require(ROOT not in key.parents and os.environ.get("ROSA_ANDROID_PASSWORD"),
            "Use an external keystore and set ROSA_ANDROID_PASSWORD")
    manifest = command(sdk / ("aapt" + suffix), "dump", "badging", unsigned)
    first = manifest.splitlines()[0]
    require(first.startswith(f"package: name='{APP}' versionCode='{code}' versionName='{ver}'")
            and "application-debuggable" not in manifest and "sdkVersion:'24'" in manifest,
            "Unexpected application, build, minimum SDK or debug flag")
    command(sdk / ("zipalign" + suffix), "-c", "-P", "16", "4", unsigned)
    command(*signer, "sign", "--ks", key, "--ks-key-alias", "rosa-link",
            "--ks-pass", "env:ROSA_ANDROID_PASSWORD", "--v4-signing-enabled", "false",
            "--out", apk, unsigned, signing=True)
    command(sdk / ("zipalign" + suffix), "-c", "-P", "16", "4", apk)
    report = command(*signer, "verify", "--verbose", "--print-certs", apk)
    certificate = (ROOT / "tool/android_cert.sha256").read_text().strip()
    require(re.fullmatch("[0-9a-f]{64}", certificate)
            and f"Signer #1 certificate SHA-256 digest: {certificate}" in report
            and "Number of signers: 1" in report and "Verified using v2 scheme (APK Signature Scheme v2): true" in report
            and "Verified using v3 scheme (APK Signature Scheme v3): true" in report,
            "Invalid signing certificate or signature schemes")
    print(report)


def publish(sha, tag, apk, checksum, notes):
    files = [apk, checksum]
    require(not command("git", "ls-remote", "--tags", "origin", "refs/tags/" + tag),
            "The tag already exists. Never replace a distributed build.")
    require(api("commits/main")["sha"] == sha, "main has changed")
    print(gh("release", "create", tag, "--repo", REPO, "--target", sha, "--draft",
             "--title", "Rosa Link " + tag.removeprefix("v") + " · Android",
             "--notes-file", str(notes), *map(str, files)))
    draft = json.loads(gh("release", "view", tag, "--repo", REPO, "--json",
                          "databaseId,isDraft,targetCommitish"))
    require(draft["isDraft"] and draft["targetCommitish"] == sha, "Unexpected draft target")
    release = api("releases/" + str(draft["databaseId"]))
    actual = {a["name"]: a["digest"] for a in release["assets"] if a["state"] == "uploaded"}
    expected = {f.name: "sha256:" + digest(f) for f in files}
    require(actual == expected, "Draft assets have not been verified. The draft is unpublished.")
    gh("release", "edit", tag, "--repo", REPO, "--draft=false", "--latest")
    public = api("releases/tags/" + tag)
    require(not public["draft"] and public["id"] == release["id"], "Release is not visible")
    print(public["html_url"])
    for asset in public["assets"]:
        print(asset["browser_download_url"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_id", nargs="?", type=int,
                        help="Use this completed build instead of starting a new one")
    parser.add_argument("--out", type=Path, default=ROOT / "build/release")
    parser.add_argument("--publish", type=Path, metavar="NOTES.md",
                        help="Upload to GitHub Releases using these release notes")
    args = parser.parse_args()
    if args.publish:
        require(args.publish.is_file(), "Release notes are missing")
    ver, code = version()
    run_id = args.run_id or start_build()
    sha = check_build(run_id)
    tag = f"v{ver}-{code}"
    folder = args.out.resolve()
    folder.mkdir(exist_ok=True, parents=True)
    apk = folder / f"RosaLink-{ver}-{code}.apk"
    checksum = apk.with_name(apk.name + ".sha256")
    with tempfile.TemporaryDirectory() as temp:
        source = fetch(run_id, sha, Path(temp))
        signed = Path(temp) / apk.name
        sign(source, signed, ver, code)
        require(not apk.exists() or digest(apk) == digest(signed),
                "A different APK already exists. Use a separate --out folder.")
        if not apk.exists():
            apk.write_bytes(signed.read_bytes())
        checksum.write_bytes(f"{digest(apk)}  {apk.name}\n".encode("ascii"))
    print(checksum.read_text().strip())
    if args.publish:
        publish(sha, tag, apk, checksum, args.publish.resolve())


if __name__ == "__main__":
    main()
