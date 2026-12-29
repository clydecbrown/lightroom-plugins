#!/usr/bin/env python3
"""Workspace tasks for lightroom-plugins (what `cargo xtask` is in chromaforge-plugins). Standard library only.

    lrp.py plugins                 JSON list of plug-in names (CI's matrix)
    lrp.py check [<name>...]       layout, Lua 5.1 syntax, luacheck and the Lua tests of every (or the named) plug-in
    lrp.py plugin <name>           check one plug-in and build dist/<name>-<version>.zip
    lrp.py release <tag>           check that the tag matches the plug-in's version and changelog, then build the
                                   release files into --out (zip, .sha256, notes.md)

A plug-in lives in plugins/<name>/: README.md, CHANGELOG.md, tests/, and <name>.lrdevplugin/ (what ships, renamed
to <name>.lrplugin inside the zip). Its version is VERSION in Info.lua, and nowhere else.

Lightroom Classic runs Lua 5.1. The syntax check needs a 5.1 `luac` (LUAC51, or luac5.1 on PATH), and the tests a 5.1
`lua` (LUA51, or lua5.1). Locally a missing tool is a warning; in CI (CI=true) it is an error.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile

NAME = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")
TAG = re.compile(r"^(?P<name>[a-z0-9]([a-z0-9-]*[a-z0-9])?)-v(?P<version>\d+\.\d+\.\d+)$")
SECTION = re.compile(r"^## \[(?P<version>[^\]]+)\](?: - (?P<date>\d{4}-\d{2}-\d{2}))?\s*$", re.M)
DISPLAY_PREFIX = "ccb "
ZIP_TIME = (1980, 1, 1, 0, 0, 0)
HERE = os.path.dirname(os.path.abspath(__file__))
LUA_DIR = os.path.join(HERE, "lua")


class Fail(Exception):
    pass


def ci():
    return os.environ.get("CI", "").lower() == "true"


def find_tool(env, *names):
    if os.environ.get(env):
        p = shutil.which(os.environ[env])
        if not p:
            raise Fail(f"{env}={os.environ[env]} isn't an executable")
        return p
    for n in names:
        p = shutil.which(n)
        if p:
            return p
    return None


def missing(what, hint):
    if ci():
        raise Fail(f"{what} not found ({hint})")
    print(f"warning: {what} not found, skipped ({hint})", file=sys.stderr)


# --- plug-ins ------------------------------------------------------------------------------------


ITEM = re.compile(r"^\s*(?:[-*+]|\d+[.)])\s")


def unwrap_list_items(text):
    """Join the lines of each bulleted or numbered item into one: a release page shows a hard line break inside an
    item as a break, so the changelog's wrapped lines would come out ragged. Paragraphs and fenced code stay as written."""
    out = []
    fenced = False
    item = False  # the last line written belongs to a list item that a following line could continue
    for line in text.split("\n"):
        if line.lstrip().startswith("```"):
            fenced = not fenced
            item = False
            out.append(line)
        elif fenced:
            out.append(line)
        elif ITEM.match(line):
            item = True
            out.append(line)
        elif item and line.strip():
            out[-1] = out[-1].rstrip() + " " + line.strip()
        else:
            item = False
            out.append(line)
    return "\n".join(out)


class Plugin:
    def __init__(self, root, name):
        self.root, self.name = root, name
        self.dir = os.path.join(root, "plugins", name)
        self.src = os.path.join(self.dir, f"{name}.lrdevplugin")
        self._info = None

    def info(self):
        """Info.lua's keys, read by running it under Lua with LrC's globals stubbed."""
        if self._info is None:
            lua = find_tool("LUA51", "lua5.1", "lua")
            if not lua:
                raise Fail("no `lua` to read Info.lua with (install lua5.1)")
            r = subprocess.run([lua, os.path.join(LUA_DIR, "info.lua"), os.path.join(self.src, "Info.lua")],
                               capture_output=True, text=True)
            if r.returncode != 0:
                raise Fail(f"{self.name}: Info.lua: {r.stderr.strip()}")
            self._info = dict(line.split("\t", 1) for line in r.stdout.splitlines() if "\t" in line)
        return self._info

    def version(self):
        i = self.info()
        parts = [i.get(k) for k in ("major", "minor", "revision")]
        if not all(p is not None and re.fullmatch(r"\d+", p) for p in parts):
            raise Fail(f"{self.name}: Info.lua needs VERSION = {{ major = …, minor = …, revision = …, "
                       f"display = \"x.y.z\" }} with whole numbers (got {parts})")
        version = ".".join(parts)
        if i.get("build") not in (None, "0"):
            raise Fail(f"{self.name}: VERSION has no `build`: versions are three numbers (got build = {i.get('build')})")
        # LrC shows major.minor.revision.build and leaves off zeros at the end, so 0.1.0 would read "0.1"
        if i.get("display") != version:
            raise Fail(f"{self.name}: VERSION needs display = \"{version}\" so the Plug-in Manager shows three numbers "
                       f"(got {i.get('display')!r})")
        return version

    def display_name(self):
        return self.info().get("LrPluginName", "")

    def changelog_section(self, version):
        path = os.path.join(self.dir, "CHANGELOG.md")
        with open(path, encoding="utf-8") as f:
            text = f.read()
        heads = list(SECTION.finditer(text))
        for i, m in enumerate(heads):
            if m.group("version") == version:
                if not m.group("date"):
                    raise Fail(f"{self.name}: CHANGELOG.md section [{version}] has no date (`## [{version}] - YYYY-MM-DD`)")
                end = heads[i + 1].start() if i + 1 < len(heads) else len(text)
                body = text[m.end():end].strip()
                body = re.split(r"^\[[^\]]+\]:\s", body, flags=re.M)[0].strip()  # drop trailing link refs
                if not body:
                    raise Fail(f"{self.name}: CHANGELOG.md section [{version}] is empty")
                return unwrap_list_items(body)
        raise Fail(f"{self.name}: CHANGELOG.md has no `## [{version}] - YYYY-MM-DD` section")

    def lua_files(self, *dirs):
        out = []
        for d in dirs or (self.src, os.path.join(self.dir, "tests")):
            for base, subdirs, files in os.walk(d):
                subdirs[:] = sorted(s for s in subdirs if not s.startswith("."))
                out += [os.path.join(base, f) for f in sorted(files) if f.endswith(".lua")]
        return out


def plugin_names(root):
    pdir = os.path.join(root, "plugins")
    if not os.path.isdir(pdir):
        return []
    return sorted(d for d in os.listdir(pdir) if os.path.isdir(os.path.join(pdir, d)) and not d.startswith("."))


def get_plugin(root, name):
    if not NAME.match(name) or name not in plugin_names(root):
        raise Fail(f"no plug-in `{name}` in plugins/ (names: lowercase letters, digits and -)")
    return Plugin(root, name)


# --- checks --------------------------------------------------------------------------------------


def check_layout(p):
    errors = []
    if not NAME.match(p.name):
        errors.append("folder name must be lowercase letters, digits and -, not starting or ending with -")
    for f in ("README.md", "CHANGELOG.md", os.path.join(f"{p.name}.lrdevplugin", "Info.lua")):
        if not os.path.isfile(os.path.join(p.dir, f)):
            errors.append(f"missing {f}")
    if errors:
        raise Fail(f"{p.name}: " + "; ".join(errors))
    i = p.info()
    if not i.get("LrToolkitIdentifier"):
        errors.append("Info.lua has no LrToolkitIdentifier")
    if not i.get("LrPluginName", "").startswith(DISPLAY_PREFIX):
        errors.append(f"LrPluginName must start with `{DISPLAY_PREFIX}` (got {i.get('LrPluginName')!r})")
    if not i.get("LrSdkVersion"):
        errors.append("Info.lua has no LrSdkVersion")
    with open(os.path.join(p.dir, "README.md"), encoding="utf-8") as f:
        if not re.search(r"^## What the plug-in changes", f.read(), re.M | re.I):
            errors.append("README.md needs a `## What the plug-in changes` section (what it reads and writes)")
    for base, _, files in os.walk(p.src):
        for f in files:
            if f == ".DS_Store":
                continue
            if re.search(r"\.(lrcat|dng|nef|cr[23]|arw|raf|jpe?g|tiff?|heic)$", f, re.I):
                errors.append(f"{os.path.relpath(os.path.join(base, f), p.dir)}: no photos or catalogs in a plug-in")
    p.version()
    if errors:
        raise Fail(f"{p.name}: " + "; ".join(errors))


def check_syntax(root, files):
    luac = find_tool("LUAC51", "luac5.1")
    if not luac:
        if ci():
            raise Fail("a Lua 5.1 luac not found (set LUAC51 or put luac5.1 on PATH)")
        # luacheck (std lua51) catches 5.2+ library calls but not 5.2+ syntax, which a newer luac accepts.
        print("note: no Lua 5.1 luac here, so 5.2+ syntax (goto, //, bitwise ops, <const>) is caught by CI only",
              file=sys.stderr)
        return
    for f in files:
        r = subprocess.run([luac, "-p", f], capture_output=True, text=True)
        if r.returncode != 0:
            raise Fail(f"syntax (Lua 5.1): {r.stderr.strip()}")


def check_luacheck(root, files):
    """luacheck from `root`, so .luacheckrc's files[] patterns match the relative paths given."""
    luacheck = find_tool("LUACHECK", "luacheck")
    if not luacheck:
        return missing("luacheck", "brew install luacheck, or apt install lua-check")
    config = os.path.join(root, ".luacheckrc")
    if not os.path.isfile(config):
        config = os.path.join(os.path.dirname(HERE), ".luacheckrc")
    rel = [os.path.relpath(f, root) for f in files]
    r = subprocess.run([luacheck, "--config", config, "--formatter", "plain", "--no-color", *rel],
                       capture_output=True, text=True, cwd=root)
    if r.returncode != 0:
        raise Fail("luacheck:\n" + (r.stdout + r.stderr).strip())


def run_tests(root, p):
    tests = [f for f in p.lua_files(os.path.join(p.dir, "tests")) if f.endswith("_test.lua")]
    if not tests:
        return 0
    lua = find_tool("LUA51", "lua5.1")
    if not lua:
        if ci():
            raise Fail("a Lua 5.1 lua not found (set LUA51 or put lua5.1 on PATH)")
        # A newer Lua runs the tests locally; CI runs them under 5.1 (number formatting differs: 6/2 is "3.0").
        lua = find_tool("LUA", "lua")
        if not lua:
            raise Fail("no lua to run the tests")
    env = dict(os.environ, LUA_PATH=f"{p.src}/?.lua;{LUA_DIR}/?.lua;;")
    for t in tests:
        r = subprocess.run([lua, t], capture_output=True, text=True, cwd=p.dir, env=env)
        sys.stdout.write(r.stdout)
        if r.returncode != 0:
            raise Fail(f"{p.name}: {os.path.relpath(t, p.dir)} failed\n{r.stderr.strip()}")
    return len(tests)


def check(root, names):
    names = names or plugin_names(root)
    plugins = [get_plugin(root, n) for n in names]
    ids = {}
    for p in plugins:
        check_layout(p)
        ident = p.info()["LrToolkitIdentifier"]
        if ident in ids:
            raise Fail(f"{p.name} and {ids[ident]} share LrToolkitIdentifier {ident}")
        ids[ident] = p.name
    files = [f for p in plugins for f in p.lua_files()]
    tools = [os.path.join(LUA_DIR, f) for f in sorted(os.listdir(LUA_DIR)) if f.endswith(".lua")]
    check_syntax(root, files + tools)
    if files:
        check_luacheck(root, files)
    check_luacheck(os.path.dirname(HERE), tools)  # the harness itself, against this repo's .luacheckrc
    n = sum(run_tests(root, p) for p in plugins)
    print(f"checked {len(plugins)} plug-in(s), {len(files)} Lua file(s), {n} test file(s)")
    return plugins


# --- builds --------------------------------------------------------------------------------------


def build_zip(p, out):
    """<name>-<version>.zip holding <name>.lrplugin/… and its LICENSE and README.md: sorted, stored, fixed times and
    modes, no dotfiles. Reproducible."""
    version = p.version()
    os.makedirs(out, exist_ok=True)
    path = os.path.join(out, f"{p.name}-{version}.zip")
    entries = []
    for base, subdirs, files in os.walk(p.src):
        subdirs[:] = sorted(s for s in subdirs if not s.startswith("."))
        for f in sorted(files):
            if not f.startswith("."):
                full = os.path.join(base, f)
                entries.append((os.path.relpath(full, p.src).replace(os.sep, "/"), full))
    # The licence and readme travel with the plug-in: the plug-in's own LICENSE if it has one, else the repository's.
    for name, places in (("LICENSE", (p.dir, p.root)), ("README.md", (p.dir,))):
        for place in places:
            full = os.path.join(place, name)
            if os.path.isfile(full):
                entries.append((name, full))
                break
    # Stored, not deflated: deflate's bytes depend on the zlib build, and plug-ins are small text anyway.
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as z:
        for rel, full in sorted(entries):
            zi = zipfile.ZipInfo(f"{p.name}.lrplugin/{rel}", ZIP_TIME)
            zi.external_attr = 0o644 << 16
            zi.compress_type = zipfile.ZIP_STORED
            zi.create_system = 3
            with open(full, "rb") as f:
                z.writestr(zi, f.read())
    return path


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def release(root, tag, out):
    m = TAG.match(tag)
    if not m:
        raise Fail(f"`{tag}` isn't <plug-in>-v<major>.<minor>.<revision>")
    p = get_plugin(root, m.group("name"))
    check(root, [p.name])
    version = p.version()
    if version != m.group("version"):
        raise Fail(f"{tag}: Info.lua VERSION is {version}, not {m.group('version')}")
    notes = p.changelog_section(version)
    zpath = build_zip(p, out)
    digest = sha256(zpath)
    zname = os.path.basename(zpath)
    with open(zpath + ".sha256", "w") as f:
        f.write(f"{digest}  {zname}\n")
    with open(os.path.join(out, "notes.md"), "w", encoding="utf-8") as f:
        f.write(notes + "\n")
    title = f"{p.display_name()} {version}"
    result = {"tag": tag, "name": p.name, "version": version, "file": zname, "sha256": digest, "title": title}
    with open(os.path.join(out, "release.json"), "w") as f:
        json.dump(result, f, indent=2)
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as f:
            f.write(f"file={zname}\ntitle={title}\n")
    print(f"{title}: {out}/{zname} ({digest})")
    return result


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=os.path.dirname(HERE), help="repository root (default: this checkout)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("plugins")
    c = sub.add_parser("check")
    c.add_argument("names", nargs="*")
    b = sub.add_parser("plugin")
    b.add_argument("name")
    b.add_argument("--out", default=None)
    r = sub.add_parser("release")
    r.add_argument("tag")
    r.add_argument("--out", default=None)
    a = ap.parse_args(argv)
    root = os.path.realpath(a.root)
    try:
        if a.cmd == "plugins":
            print(json.dumps(plugin_names(root)))
        elif a.cmd == "check":
            check(root, a.names)
        elif a.cmd == "plugin":
            p = check(root, [a.name])[0]
            print(build_zip(p, a.out or os.path.join(root, "dist")))
        elif a.cmd == "release":
            release(root, a.tag, a.out or os.path.join(root, "dist"))
    except Fail as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
