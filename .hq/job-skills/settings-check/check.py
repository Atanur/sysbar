#!/usr/bin/env python3
"""Checks the settings pages of a Sysbar beta build (Atanur/sysbar#66). Code decides; no model is used.

  check.py run [--app PATH] [--runs N] [--fault PAGE=OTHER] [--out FILE]
  check.py capture [--app PATH] --out FILE     text of each page, to update pages.json

pages.json maps a page (the --settings-page name) to strings that only that page shows.
"""
import argparse
import contextlib
import fcntl
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
APP = "build/Sysbar Beta.app"
INSTALLED = "/Applications/Sysbar.app"


def cua(tool, args):
    done = subprocess.run(["cua-driver", "call", tool, json.dumps(args)], capture_output=True, text=True, timeout=60)
    if done.returncode:
        raise RuntimeError("%s: %s" % (tool, (done.stderr or done.stdout).strip()[:200]))
    return json.loads(done.stdout)


def texts(tree):
    """The strings that a window shows: labels, static texts and titles, without the menu bar."""
    found = []
    for line in tree.split("\n"):
        if "AXMenuBar" in line.split('"')[0]:
            break
        found += [m for m in re.findall(r'"((?:[^"\\]|\\.)*)"', line) if m.strip()]
    return found


def pids():
    done = subprocess.run(["pgrep", "-f", "Sysbar Beta.app/Contents/MacOS/Sysbar$|Sysbar Beta.app/Contents/MacOS/Sysbar "],
                          capture_output=True, text=True)
    return [int(p) for p in done.stdout.split()]


def stop():
    for _ in range(50):
        found = pids()
        if not found:
            return
        for pid in found:
            try:
                os.kill(pid, 15)
            except OSError:
                pass
        time.sleep(0.2)
    raise RuntimeError("the beta app does not stop")


def installed_running():
    return subprocess.run(["pgrep", "-f", "^" + INSTALLED + "/Contents/MacOS/Sysbar"],
                          capture_output=True).returncode == 0


@contextlib.contextmanager
def installed_quit():
    """The two editions do not run together. Quit the installed app and always start it again."""
    was = installed_running()
    try:
        if was:
            subprocess.run(["osascript", "-e", 'quit app id "com.atanur.sysbar"'], check=True)
            for _ in range(50):
                if not installed_running():
                    break
                time.sleep(0.2)
            else:
                raise RuntimeError("the installed Sysbar does not quit")
        yield
    finally:
        stop()
        if was:
            subprocess.run(["open", "-g", "-a", INSTALLED], check=True)


def window_texts(app, page, markers=None, wait=12.0):
    """Start the beta on PAGE and return the texts of its settings window; [] when no window opens.

    With MARKERS it returns when they all show. Else it waits for two equal reads."""
    stop()
    subprocess.run(["open", "-n", "-g", "-a", str(app), "--args", "--settings-page", page,
                    "-AppleLanguages", "(en)"], check=True)
    end, previous = time.time() + wait, None
    try:
        time.sleep(3)  # the page opens 1 s after the start; its content renders after the sidebar
        while time.time() < end:
            time.sleep(1)
            for pid in pids():
                for window in cua("list_windows", {"pid": pid}).get("windows", []):
                    if window["bounds"]["height"] < 300 or window.get("layer") != 0:
                        continue
                    state = cua("get_window_state", {"pid": pid, "window_id": window["window_id"],
                                                     "include_screenshot": False, "tree_format": "both",
                                                     "max_elements": 2000, "timeout_ms": 10000})
                    now = texts(state.get("tree_markdown", ""))
                    if now and (not missing(now, markers) if markers else now == previous):
                        return now
                    previous = now
        return previous or []
    finally:
        stop()


def missing(found, markers):
    return [m for m in markers if not any(m in text for text in found)]


def check(pages, seen):
    """Failures of one run. SEEN maps a page name to the texts its window showed."""
    failed = []
    for page, markers in pages.items():
        lost = missing(seen.get(page, []), markers)
        if lost:
            failed.append("%s: missing %s" % (page, ", ".join(lost)))
    return failed


def ambiguous(pages, seen):
    """Pages whose markers also match another page: such a check could pass on the wrong page."""
    return ["%s also matches %s" % (page, other) for page, markers in pages.items() for other in seen
            if other != page and not missing(seen[other], markers)]


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("mode", choices=("run", "capture"))
    parser.add_argument("--app", default=APP, type=Path)
    parser.add_argument("--runs", default=1, type=int)
    parser.add_argument("--fault", help="PAGE=OTHER: open OTHER where PAGE is expected; the run must fail")
    parser.add_argument("--out", type=Path)
    options = parser.parse_args(argv)
    if not options.app.is_dir():
        print("no beta build at %s" % options.app, file=sys.stderr)
        return 1
    pages = json.loads((HERE / "pages.json").read_text()) if options.mode == "run" else {}
    fault = dict([options.fault.split("=", 1)]) if options.fault else {}
    lock = Path.home() / ".local/state/hq/cua-driver.lock"
    lock.parent.mkdir(parents=True, exist_ok=True)
    with open(os.open(str(lock), os.O_CREAT | os.O_WRONLY, 0o600), "w") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        with installed_quit():
            return drive(options, pages, fault)


def drive(options, pages, fault):
    if options.mode == "capture":
        names = list(json.loads((HERE / "pages.json").read_text()))
        options.out.write_text(json.dumps({n: window_texts(options.app.resolve(), n) for n in names}, indent=1))
        return 0
    results = []
    for number in range(1, options.runs + 1):
        start = time.time()
        seen = {page: window_texts(options.app.resolve(), fault.get(page, page), pages[page]) for page in pages}
        failed = check(pages, seen) + ambiguous(pages, seen)
        results.append({"run": number, "seconds": round(time.time() - start, 1), "failed": failed})
        print("run %d: %s, %.0f s%s" % (number, "FAIL" if failed else "pass", time.time() - start,
                                        "".join("\n  " + f for f in failed)), flush=True)
    bad = sum(1 for r in results if r["failed"])
    print("%d of %d runs passed, %d pages" % (len(results) - bad, len(results), len(pages)))
    if options.out:
        options.out.write_text(json.dumps({"fault": fault, "pages": len(pages), "runs": results}, indent=1) + "\n")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
