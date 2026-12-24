#!/usr/bin/python3
"""Stage, verify and upgrade the personal Tog installation. Never modify TCC."""

import argparse
import ctypes
import fcntl
import json
import os
import plistlib
import subprocess
import tempfile
import time
from pathlib import Path

APP = Path.home() / "Applications/Tog.app"
DATA = Path.home() / "Library/Application Support/Tog"
BUNDLE = "com.fiersity.Tog"
RUN = "Contents/MacOS/Tog"
BACKUPS = DATA / "Backups"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify(app, *, legacy=False):
    require(not app.is_symlink() and app.is_dir(), f"Expected a Tog bundle at {app}")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", app], check=True)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == BUNDLE and info["CFBundleExecutable"] == "Tog",
            "This bundle is not Tog")
    design = subprocess.check_output(["/usr/bin/codesign", "-d", "-r-", app],
                                     stderr=subprocess.STDOUT, text=True)
    if legacy:
        return design
    dr = next((line.split(" => ", 1)[1] for line in design.splitlines()
               if line.startswith("designated => ")), "")
    require('identifier "' + BUNDLE + '"' in dr and "cdhash " not in dr
            and ("certificate leaf" in dr or "anchor apple" in dr), "Missing stable Tog signature")
    return dr


def check_upgrade(current, candidate):
    old, new = verify(current), verify(candidate)
    require(old == new, "Signing identity changed. Keeping installed Tog.")
    subprocess.run(["/usr/bin/codesign", "--verify", "-R=" + old, candidate], check=True)


def instances():
    rows = subprocess.check_output(["/bin/ps", "-axww", "-o", "pid=,comm="], text=True)
    result = {}
    for row in rows.splitlines():
        fields = row.strip().split(maxsplit=1)
        if len(fields) == 2 and fields[1].endswith("/Tog.app/" + RUN):
            result[int(fields[0])] = Path(fields[1]).parents[2]
    return result


def stop(app):
    # Only terminate the verified, exact installation being replaced.
    for pid, path in instances().items():
        if path == app:
            os.kill(pid, 15)
            for _ in range(80):
                if instances().get(pid) != app:
                    break
                time.sleep(0.1)
            else:
                raise SystemExit(f"Tog {pid} has not quit")


def status():
    try:
        data = json.loads((DATA / "status.json").read_text())
        if instances() == {data["pid"]: APP}:
            return data
    except (FileNotFoundError, KeyError, ValueError):
        pass
    return {}


def launch(keep_access):
    subprocess.run(["/usr/bin/open", "-g", APP], check=True)
    for _ in range(60):
        data = status()
        if data.get("shortcut") and (not keep_access or data.get("accessibility")):
            time.sleep(1)
            if status() == data:
                print(f"Running {APP}: {data}", flush=True)
                return
        time.sleep(0.2)
    raise SystemExit("Startup, shortcut or access check failed")


def archive(app):
    name = BACKUPS / f"Tog-{time.time_ns()}.zip"
    with tempfile.TemporaryDirectory(dir=BACKUPS) as scratch:
        tmp = Path(scratch)
        subprocess.run(["/usr/bin/ditto", "-c", "-k", "--keepParent", app, tmp / "old.zip"], check=True)
        subprocess.run(["/usr/bin/ditto", "-x", "-k", tmp / "old.zip", tmp], check=True)
        verify(tmp / "Tog.app", legacy=True)
        os.replace(tmp / "old.zip", name)
    print(f"Verified backup: {name}", flush=True)


def exchange(a, b):
    # Both bundles are staged in ~/Applications. RENAME_SWAP preserves both on error.
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    if rename(os.fsencode(a), os.fsencode(b), 2):
        raise OSError(ctypes.get_errno(), "Cannot exchange Tog versions")


def install(candidate, migration):
    verify(candidate)
    old = APP if APP.exists() else migration
    if old == APP:
        check_upgrade(APP, candidate)
    elif old:
        require(old.name == "Tog.app", "Expected a Tog.app for migration")
        require("cdhash " in verify(old, legacy=True), "Migration only supports the old ad hoc build")
    running = instances()
    require(all(path == old for path in running.values()), "Another copy of Tog is running")
    keep_access = old == APP and status().get("accessibility", False)
    if old:
        archive(old)
    swapped = False
    try:
        if old:
            stop(old)
        if old == APP:
            exchange(candidate, APP)
        else:
            candidate.rename(APP)
        swapped = True
        launch(keep_access)
    except BaseException:
        if swapped:
            stop(APP)
            if old == APP:
                exchange(candidate, APP)
            else:
                APP.rename(candidate)
        if old and running and not instances():
            subprocess.run(["/usr/bin/open", "-g", old], check=True)
        raise
    if old and old != APP:
        # Only retire the old copy after a verified zip and a successful launch.
        with tempfile.TemporaryDirectory(dir=old.parent) as scratch:
            old.rename(Path(scratch) / "Tog.previous")
    if not status().get("accessibility"):
        print("Allow this Tog in System Settings. No permissions were changed by the installer.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--migrate", type=Path, help="Old ad hoc Tog.app, on first installation only")
    parser.add_argument("--rollback", type=Path, help="Verified backup zip from this installation")
    parser.add_argument("--status", action="store_true", help="Verify install and show latest running state")
    args = parser.parse_args()
    if args.status:
        require(not (args.rollback or args.migrate), "--status takes no build")
        verify(APP)
        info = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
        print(f"{APP} {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})")
        current = status()
        require(current, "No matching running instance with a status snapshot")
        print(json.dumps(current, sort_keys=True))
        return
    require(not APP.is_symlink(), "Refusing to replace a symlink")
    if args.migrate:
        require(not args.migrate.is_symlink() and not APP.exists() and not args.rollback, "Migration is for first install only")
    APP.parent.mkdir(exist_ok=True)
    BACKUPS.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (DATA / "install.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        require(not APP.is_symlink() and not (args.migrate and APP.exists()), "Installation changed")
        with tempfile.TemporaryDirectory(prefix=".tog-", dir=APP.parent) as tmp:
            candidate = Path(tmp) / "Tog.app"
            if args.rollback:
                require(APP.exists() and args.rollback.resolve().parent == BACKUPS
                        and not args.rollback.is_symlink(), "Choose a local Tog backup")
                subprocess.run(["/usr/bin/ditto", "-x", "-k", args.rollback, tmp], check=True)
            else:
                env = os.environ.copy()
                if APP.exists():
                    verify(APP)
                    previous = plistlib.loads((APP / "Contents/Info.plist").read_bytes())
                    env.setdefault("TOG_BUILD_NUMBER", str(int(previous["CFBundleVersion"]) + 1))
                subprocess.run([Path(__file__).with_name("package.zsh"), candidate],
                               check=True, env=env)
            install(candidate, args.migrate.resolve() if args.migrate else None)


if __name__ == "__main__":
    main()
