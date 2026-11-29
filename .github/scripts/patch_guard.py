#!/usr/bin/env python3
"""Says whether a core/ change can ship to phones as a Shorebird patch.

A patch must match its release in native code and bundled assets. This compares the PR head with
a base commit and lists what breaks that:
  - any file under core/assets (git blob hashes, so byte for byte);
  - the `flutter:` section of core/pubspec.yaml (fonts, asset folders);
  - Flutter plugins in core/pubspec.lock (added, removed or at another version).
Run after `flutter pub get` in core/, so the head's packages are in the pub cache.

Usage: patch_guard.py <base-ref>. Prints one reason per line; exit 0 always (it never fails a PR).
"""
import os
import re
import subprocess
import sys


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def blobs(ref):
    out = git("ls-tree", "-r", ref, "--", "core/assets")
    return dict((line.split("\t")[1], line.split()[2]) for line in out.splitlines())


def flutter_section(text):
    m = re.search(r"^flutter:\n((?:[ #].*\n|\n)*)", text, re.M)
    return m.group(1).strip() if m else ""


def lock_packages(text):
    pkgs, name = {}, None
    for line in text.splitlines():
        m = re.match(r"^  ([a-z0-9_]+):$", line)
        if m:
            name = m.group(1)
        if name and line.strip() == "source: sdk":
            name = None  # flutter, flutter_test, sky_engine...: they move with the Flutter version
        m = re.match(r'^    version: "(.*)"$', line)
        if m and name:
            pkgs[name] = m.group(1)
    return pkgs


def is_plugin(name, version):
    """True if the package at that version is a Flutter plugin, or unknown (not in the cache)."""
    cache = os.environ.get("PUB_CACHE") or os.path.expanduser("~/.pub-cache")
    path = os.path.join(cache, "hosted", "pub.dev", f"{name}-{version}", "pubspec.yaml")
    if not os.path.exists(path):
        return True
    return re.search(r"^  plugin:", open(path).read(), re.M) is not None


def main(base):
    reasons = []
    old, new = blobs(base), blobs("HEAD")
    for path in sorted(set(old) | set(new)):
        if old.get(path) != new.get(path):
            what = "added" if path not in old else "removed" if path not in new else "changed"
            reasons.append(f"asset {what}: {path}")
    show = lambda ref, p: git("show", f"{ref}:{p}") if git("ls-tree", ref, "--", p) else ""
    if flutter_section(show(base, "core/pubspec.yaml")) != flutter_section(show("HEAD", "core/pubspec.yaml")):
        reasons.append("the flutter: section of core/pubspec.yaml changed (fonts or asset folders)")
    a, b = lock_packages(show(base, "core/pubspec.lock")), lock_packages(show("HEAD", "core/pubspec.lock"))
    for name in sorted(set(a) | set(b)):
        if a.get(name) == b.get(name):
            continue
        if (name in b and is_plugin(name, b[name])) or (name not in b and is_plugin(name, a[name])):
            reasons.append(f"plugin {name}: {a.get(name, 'none')} -> {b.get(name, 'none')}")
    print("\n".join(reasons))


if __name__ == "__main__":
    main(sys.argv[1])
