#!/usr/bin/env python3
"""wtdu - ncdu-style browser for git worktrees.

Scans one or more directories for git repositories, asks each repo for its
worktrees (`git worktree list`), including worktrees that live OUTSIDE the
scanned directory, measures their disk usage and shows them in an ncdu-like UI.

    wtdu ~            interactive browser
    wtdu -o ~         plain text list (also used when stdout is not a tty)
"""
import argparse
import curses
import os
import re
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor

VERSION = "1.1"
HOME = os.path.expanduser("~")

# Directories never descended into while looking for repos (they are huge and
# practically never contain repos you care about).
DEFAULT_EXCLUDES = {
    ".git", "node_modules", ".cache", ".venv", "venv", "__pycache__",
    ".npm", ".cargo", ".rustup", ".gradle", ".m2", "site-packages",
    ".Trash", ".mozilla", ".steam", "proc", "sys",
}
GIT_ENV = dict(os.environ, GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")


class Cancelled(Exception):
    pass


class Progress:
    def __init__(self):
        self.phase = "Scanning"
        self.dirs = 0
        self.cands = 0
        self.done = 0
        self.total = 0
        self.cur = ""
        self.cancel = False

    def check(self):
        if self.cancel:
            raise Cancelled()


class Worktree:
    def __init__(self, path, repo, branch, head, flags, lock_reason=""):
        self.lock_reason = lock_reason
        self.path = path
        self.repo = repo          # path of the main worktree / bare repo
        self.branch = branch      # short branch name, or "(detached)"
        self.head = head
        self.main = path == repo
        self.bare = "bare" in flags
        self.locked = "locked" in flags
        self.missing = "prunable" in flags or not os.path.isdir(path)
        self.size = 0


def compile_pat(s):
    """Regex with vim-like smartcase; falls back to a literal on invalid regex."""
    flags = 0 if any(c.isupper() for c in s) else re.I
    try:
        return re.compile(s, flags)
    except re.error:
        return re.compile(re.escape(s), flags)


def matches(w, rx):
    return bool(rx.search(w.path) or rx.search(short(w.path)) or rx.search(w.branch))


class Filters:
    def __init__(self):
        self.no_bare = False
        self.missing = False
        self.locked = False
        self.linked = False      # hide main checkouts
        self.pats = []           # [(text, negated, regex)]

    @property
    def text(self):
        return " ".join(t for t, _, _ in self.pats)

    def add_pattern(self, text):
        neg = text.startswith("!")
        body = text[1:] if neg else text
        if body:
            self.pats.append((text, neg, compile_pat(body)))

    def set_pattern(self, text):
        self.pats = []
        self.add_pattern(text.strip())

    def clear(self):
        self.__init__()

    def labels(self):
        out = []
        if self.no_bare:
            out.append("no bare")
        if self.missing:
            out.append("missing only")
        if self.locked:
            out.append("locked only")
        if self.linked:
            out.append("linked only")
        out += ["path: " + t for t, _, _ in self.pats]
        return out

    def ok(self, w):
        if self.no_bare and w.bare:
            return False
        if self.missing and not w.missing:
            return False
        if self.locked and not w.locked:
            return False
        if self.linked and w.main:
            return False
        return all(matches(w, rx) != neg for _, neg, rx in self.pats)


# --------------------------------------------------------------------------
# scanning
# --------------------------------------------------------------------------
def find_candidates(roots, excludes, prog):
    """Directories that contain a `.git` entry (dir or file)."""
    found = []
    stack = list(roots)
    while stack:
        prog.check()
        d = stack.pop()
        prog.dirs += 1
        prog.cur = d
        try:
            with os.scandir(d) as it:
                entries = list(it)
        except OSError:
            continue
        names = {e.name for e in entries}
        if ".git" in names or {"HEAD", "objects", "refs"} <= names:   # checkout or bare repo
            found.append(d)
            prog.cands = len(found)
        if {"HEAD", "objects", "refs"} <= names:
            continue                                                   # nothing to find inside
        for e in entries:
            try:
                if e.name not in excludes and e.is_dir(follow_symlinks=False):
                    stack.append(e.path)
            except OSError:
                pass
    return found


def list_worktrees(d):
    try:
        out = subprocess.run(
            ["git", "-C", d, "worktree", "list", "--porcelain"],
            capture_output=True, text=True, timeout=30, env=GIT_ENV,
        )
    except (OSError, subprocess.TimeoutExpired):
        return []
    if out.returncode != 0:
        return []
    res, rec = [], None
    for line in out.stdout.splitlines() + [""]:
        if not line:
            if rec:
                res.append(rec)
            rec = None
            continue
        key, _, val = line.partition(" ")
        if key == "worktree":
            rec = {"path": val, "head": "", "branch": "(detached)", "flags": set(), "lock": ""}
        elif rec is not None:
            if key == "HEAD":
                rec["head"] = val[:8]
            elif key == "branch":
                rec["branch"] = val.replace("refs/heads/", "", 1)
            elif key in ("bare", "locked", "prunable"):
                rec["flags"].add(key)
                if key == "locked":
                    rec["lock"] = val
    return res


def disk_usage(path, excl, prog):
    """Allocated bytes under path (like du), skipping nested other worktrees."""
    total = 0
    seen = set()
    try:
        total += os.lstat(path).st_blocks * 512
    except OSError:
        return 0
    stack = [path]
    while stack:
        prog.check()
        d = stack.pop()
        try:
            with os.scandir(d) as it:
                for e in it:
                    try:
                        st = e.stat(follow_symlinks=False)
                        if e.is_dir(follow_symlinks=False):
                            if e.path in excl:
                                continue
                            total += st.st_blocks * 512
                            stack.append(e.path)
                        else:
                            if st.st_nlink > 1:
                                k = (st.st_dev, st.st_ino)
                                if k in seen:
                                    continue
                                seen.add(k)
                            total += st.st_blocks * 512
                    except OSError:
                        pass
        except OSError:
            pass
    return total


def collect(roots, excludes, prog):
    prog.phase = "Scanning"
    cands = find_candidates(roots, excludes, prog)

    prog.phase = "Querying git"
    prog.done, prog.total = 0, len(cands)
    wts = {}
    lock = threading.Lock()

    def q(d):
        prog.check()
        recs = list_worktrees(d)
        with lock:
            prog.done += 1
            prog.cur = d
            if recs:
                repo = recs[0]["path"]
                for r in recs:
                    if r["path"] not in wts:
                        wts[r["path"]] = Worktree(r["path"], repo, r["branch"], r["head"], r["flags"], r["lock"])

    with ThreadPoolExecutor(8) as ex:
        list(ex.map(q, cands))

    prog.phase = "Measuring"
    prog.done, prog.total = 0, len(wts)
    allpaths = set(wts)

    def m(w):
        prog.check()
        if not w.missing:
            w.size = disk_usage(w.path, allpaths - {w.path}, prog)
        with lock:
            prog.done += 1
            prog.cur = w.path

    with ThreadPoolExecutor(8) as ex:
        list(ex.map(m, wts.values()))
    return list(wts.values())


# --------------------------------------------------------------------------
# formatting
# --------------------------------------------------------------------------
def fmt_size(n):
    units = ["B", "KiB", "MiB", "GiB", "TiB"]
    f, i = float(n), 0
    while f >= 1024 and i < 4:
        f /= 1024
        i += 1
    return "%7.1f %-3s" % (f, units[i])


def short(p):
    if p == HOME:
        return "~"
    if p.startswith(HOME + os.sep):
        return "~" + p[len(HOME):]
    return p


def flag(w):
    if w.bare:
        return "B"
    if w.missing:
        return "!"
    if w.main:
        return "*"
    if w.locked:
        return "L"
    return " "


def run_git(args, cwd=None):
    r = subprocess.run(["git"] + args, cwd=cwd, capture_output=True, text=True, env=GIT_ENV)
    return r.returncode, (r.stdout + r.stderr).strip()


# --------------------------------------------------------------------------
# text mode
# --------------------------------------------------------------------------
def text_mode(wts, flt):
    wts = [w for w in wts if flt.ok(w)]
    for w in sorted(wts, key=lambda w: -w.size):
        print("%s %s %s  [%s]" % (fmt_size(w.size), flag(w), short(w.path), w.branch))
    total = sum(w.size for w in wts)
    print("Total: %s  worktrees: %d  repos: %d" % (fmt_size(total).strip(), len(wts), len({w.repo for w in wts})),
          file=sys.stderr)


# --------------------------------------------------------------------------
# curses UI
# --------------------------------------------------------------------------
def put(scr, y, x, s, attr=0):
    h, w = scr.getmaxyx()
    if 0 <= y < h and x < w:
        try:
            scr.addnstr(y, x, s, max(0, w - x - (1 if y == h - 1 else 0)), attr)
        except curses.error:
            pass


def popup(scr, lines, title="", wait=True):
    h, w = scr.getmaxyx()
    width = min(w - 4, max([len(title)] + [len(l) for l in lines]) + 4)
    height = min(h - 2, len(lines) + 4)
    win = curses.newwin(height, width, (h - height) // 2, (w - width) // 2)
    win.box()
    if title:
        win.addnstr(0, 2, " %s " % title, width - 4)
    for i, l in enumerate(lines[: height - 4]):
        win.addnstr(i + 2, 2, l, width - 4)
    win.refresh()
    if wait:
        scr.timeout(-1)
        k = scr.getch()
        scr.timeout(100)
        return k


def confirm(scr, lines, title="Confirm"):
    return popup(scr, lines + ["", "y = yes, any other key = no"], title) in (ord("y"), ord("Y"))


def loading_screen(scr, roots, excludes):
    prog = Progress()
    result = {}

    def work():
        try:
            result["wts"] = collect(roots, excludes, prog)
        except Cancelled:
            result["wts"] = None
        except Exception as e:  # noqa
            result["err"] = e

    t = threading.Thread(target=work, daemon=True)
    t.start()
    scr.timeout(100)
    while t.is_alive():
        scr.erase()
        h, w = scr.getmaxyx()
        put(scr, 0, 0, ("wtdu %s ~ Press q to quit" % VERSION).ljust(w), curses.A_REVERSE)
        put(scr, 2, 2, "%s..." % prog.phase, curses.A_BOLD)
        if prog.phase == "Scanning":
            put(scr, 4, 2, "Directories: %d   Repos found: %d" % (prog.dirs, prog.cands))
        else:
            put(scr, 4, 2, "Progress: %d / %d" % (prog.done, prog.total))
        put(scr, 5, 2, "Current: " + short(prog.cur))
        scr.refresh()
        k = scr.getch()
        if k in (ord("q"), 27):
            prog.cancel = True
            t.join()
            return None
    t.join()
    if "err" in result:
        raise result["err"]
    return result["wts"]


def sort_items(items, key, desc):
    if key == "size":
        items.sort(key=lambda w: (w.size, w.path), reverse=desc)
    elif key == "name":
        items.sort(key=lambda w: w.path.lower(), reverse=desc)
    else:  # repo
        items.sort(key=lambda w: (w.repo.lower(), not w.main, w.path.lower()), reverse=desc)


def info(scr, w):
    lines = [
        "Path:    " + short(w.path),
        "Repo:    " + short(w.repo) + ("  (this is the main checkout)" if w.main else ""),
        "Branch:  " + w.branch,
        "HEAD:    " + w.head,
        "Size:    " + fmt_size(w.size).strip(),
    ]
    if w.locked:
        lines.append("Locked:  yes" + (" (%s)" % w.lock_reason if w.lock_reason else ""))
    if w.missing:
        lines.append("Missing: directory does not exist (prunable)")
    else:
        rc, out = run_git(["status", "--porcelain"], w.path)
        lines.append("Changes: %s" % (("%d modified/untracked file(s)" % len(out.splitlines())) if out else "clean") if rc == 0 else "Changes: ?")
        rc, out = run_git(["log", "-1", "--format=%cr: %s"], w.path)
        if rc == 0 and out:
            lines.append("Last:    " + out)
    popup(scr, lines, "Worktree info")


def delete(scr, w):
    if w.main or w.bare:
        popup(scr, ["Refusing to remove the main checkout / bare repo."], "Delete")
        return False
    if not confirm(scr, ["Remove worktree?", short(w.path), "(git worktree remove)"], "Delete"):
        return False
    if not w.missing:
        # Fix stale links first (e.g. the main repo was moved), else removal fails
        # with "validation failed ... is not a .git file".
        run_git(["worktree", "repair", w.path], w.repo)
    # Escalate: plain -> -f (dirty/untracked files) -> -f -f (locked worktree).
    force = 0
    while True:
        rc, out = run_git(["worktree", "remove"] + ["-f"] * force + [w.path], w.repo)
        if rc == 0:
            return True
        first = out.splitlines()[0] if out else "unknown error"
        locked = w.locked or "locked" in out.lower()
        nxt = 2 if locked else 1
        if nxt <= force:
            popup(scr, out.splitlines() or ["failed"], "Error")
            return False
        if locked:
            q = ["git: " + first, "",
                 "Worktree is locked" + (": " + w.lock_reason if w.lock_reason else ""),
                 "Unlock and remove anyway (git worktree remove -f -f)?"]
        else:
            q = ["git: " + first, "", "Force removal (-f, discards changes)?"]
        if not confirm(scr, q, "Force delete"):
            return False
        force = nxt


HELP = [
    "up/down, j/k     move selection",
    "PgUp/PgDn        page          ^D / ^U  half page",
    "g / G            first / last",
    "enter, i         show details of selected worktree",
    "",
    "/  ?             search forward / backward (regex, smartcase)",
    "n  N             next / previous match",
    "f                filter by path/branch (regex, '!x' negates, empty clears)",
    "B                toggle: hide bare repos",
    "!                toggle: only missing worktrees",
    "L                toggle: only locked worktrees",
    "*                toggle: hide main checkouts (linked worktrees only)",
    "F                clear all filters",
    "",
    "s                sort by size (press again to reverse)",
    "o                sort by path (press again to reverse)",
    "p                group by repository",
    "b                spawn a shell in the selected worktree",
    "d                remove selected worktree (asks before -f / -f -f)",
    "r                rescan",
    "h, F1            this help",
    "q                quit",
    "",
    "Flags:  * main checkout   ! missing   L locked   B bare",
]


def prompt(scr, label, initial=""):
    """One-line input on the bottom row. Returns the text, or None if cancelled."""
    buf = list(initial)
    try:
        curses.curs_set(1)
    except curses.error:
        pass
    scr.timeout(-1)
    try:
        while True:
            h, w = scr.getmaxyx()
            text = label + "".join(buf)
            view = text[-(w - 1):] if w > 1 else text
            put(scr, h - 1, 0, view.ljust(w))
            try:
                scr.move(h - 1, min(len(view), w - 1))
            except curses.error:
                pass
            scr.refresh()
            try:
                k = scr.get_wch()
            except curses.error:
                continue
            if isinstance(k, str):
                if k in ("\n", "\r"):
                    return "".join(buf)
                if k == "\x1b":
                    return None
                if k in ("\x7f", "\b"):
                    if not buf:
                        return None
                    buf.pop()
                elif k == "\x15":      # ^U
                    buf.clear()
                elif k == "\x17":      # ^W
                    while buf and buf[-1] == " ":
                        buf.pop()
                    while buf and buf[-1] != " ":
                        buf.pop()
                elif k.isprintable():
                    buf.append(k)
            elif k == curses.KEY_BACKSPACE:
                if not buf:
                    return None
                buf.pop()
            elif k == curses.KEY_ENTER:
                return "".join(buf)
    finally:
        try:
            curses.curs_set(0)
        except curses.error:
            pass
        scr.timeout(100)


def find_match(items, rx, start, direction):
    """Index of the next item matching rx from `start` in `direction`, wrapping.
    Returns (index or None, wrapped)."""
    n = len(items)
    for step in range(1, n + 1):
        raw = start + direction * step
        i = raw % n
        if matches(items[i], rx):
            return i, raw < 0 or raw >= n
    return None, False


def browse(scr, roots, excludes, flt):
    try:
        curses.curs_set(0)
        curses.use_default_colors()
    except curses.error:
        pass
    allitems = loading_screen(scr, roots, excludes)
    if allitems is None:
        return
    key, desc = "size", True
    items = []
    sel = top = 0
    msg = ""
    srx, stext, sdir = None, "", 1
    scr.timeout(100)
    rootlabel = ", ".join(short(r) for r in roots)

    def refilter(keep=None):
        nonlocal items, sel, top
        items = [x for x in allitems if flt.ok(x)]
        sort_items(items, key, desc)
        if keep is not None and keep in items:
            sel = items.index(keep)
        else:
            sel = top = 0

    def jump(mult):
        nonlocal sel, msg
        if srx is None:
            msg = "No previous search pattern"
            return
        if not items:
            return
        d = sdir * mult
        i, wrapped = find_match(items, srx, sel, d)
        if i is None:
            msg = "Pattern not found: " + stext
            return
        sel = i
        if wrapped:
            msg = "search hit %s, continuing at %s" % (("BOTTOM", "TOP") if d > 0 else ("TOP", "BOTTOM"))

    refilter()

    while True:
        h, w = scr.getmaxyx()
        rows = max(1, h - 3)
        sel = max(0, min(sel, len(items) - 1)) if items else 0
        if sel < top:
            top = sel
        if sel >= top + rows:
            top = sel - rows + 1

        scr.erase()
        put(scr, 0, 0, ("wtdu %s ~ Press h for help" % VERSION).ljust(w), curses.A_REVERSE)
        head = "--- %s " % rootlabel
        for lab in flt.labels():
            head += "[%s] " % lab
        put(scr, 1, 0, head.ljust(w, "-"))
        mx = max([x.size for x in items] + [1])
        for i in range(rows):
            idx = top + i
            if idx >= len(items):
                break
            x = items[idx]
            bar = "#" * int(round(10.0 * x.size / mx))
            line = "%s [%-10s] %s %s  [%s]" % (fmt_size(x.size), bar, flag(x), short(x.path), x.branch)
            if idx == sel:
                attr = curses.A_REVERSE
            elif srx is not None and matches(x, srx):
                attr = curses.A_BOLD
            else:
                attr = 0
            put(scr, 2 + i, 0, line.ljust(w) if idx == sel else line, attr)
        if not items:
            if allitems:
                put(scr, 3, 2, "No worktrees match the filters (press F to clear them).")
            else:
                put(scr, 3, 2, "No git worktrees found.")
        total = sum(x.size for x in items)
        hidden = len(allitems) - len(items)
        foot = " Total disk usage: %s  Worktrees: %d%s  Repos: %d" % (
            fmt_size(total).strip(), len(items), " (%d hidden)" % hidden if hidden else "",
            len({x.repo for x in items}))
        put(scr, h - 1, 0, (" " + msg if msg else foot).ljust(w), curses.A_REVERSE)
        scr.refresh()

        k = scr.getch()
        if k == -1:
            continue
        msg = ""
        cur = items[sel] if items else None
        if k in (ord("q"), ord("Q")):
            return
        elif k in (curses.KEY_DOWN, ord("j")):
            sel += 1
        elif k in (curses.KEY_UP, ord("k")):
            sel -= 1
        elif k == curses.KEY_NPAGE:
            sel += rows
        elif k == curses.KEY_PPAGE:
            sel -= rows
        elif k == 4:                                   # ^D
            sel += max(1, rows // 2)
        elif k == 21:                                  # ^U
            sel -= max(1, rows // 2)
        elif k in (curses.KEY_HOME, ord("g")):
            sel = 0
        elif k in (curses.KEY_END, ord("G")):
            sel = len(items) - 1
        elif k in (ord("\n"), curses.KEY_ENTER, ord("i"), curses.KEY_RIGHT, ord("l")) and cur:
            info(scr, cur)
        elif k in (ord("/"), ord("?")):
            s = prompt(scr, "/" if k == ord("/") else "?")
            if s is not None:
                if s:
                    stext, srx = s, compile_pat(s)
                sdir = 1 if k == ord("/") else -1
                jump(1)
        elif k == ord("n"):
            jump(1)
        elif k == ord("N"):
            jump(-1)
        elif k == ord("f"):
            s = prompt(scr, "filter: ", flt.text)
            if s is not None:
                flt.set_pattern(s)
                refilter(cur)
        elif k == ord("F"):
            flt.clear()
            refilter(cur)
            msg = "filters cleared"
        elif k in (ord("B"), ord("!"), ord("L"), ord("*")):
            attr = {"B": "no_bare", "!": "missing", "L": "locked", "*": "linked"}[chr(k)]
            setattr(flt, attr, not getattr(flt, attr))
            refilter(cur)
        elif k in (ord("s"), ord("o"), ord("p")):
            nk = {"s": "size", "o": "name", "p": "repo"}[chr(k)]
            desc = (not desc) if nk == key else (nk == "size")
            key = nk
            sort_items(items, key, desc)
            if cur:
                sel = items.index(cur)
        elif k == ord("d") and cur:
            if delete(scr, cur):
                allitems.remove(cur)
                items.remove(cur)
        elif k == ord("b") and cur and not cur.missing:
            curses.def_prog_mode()
            curses.endwin()
            subprocess.run([os.environ.get("SHELL", "/bin/sh")], cwd=cur.path)
            curses.reset_prog_mode()
            scr.refresh()
        elif k == ord("r"):
            new = loading_screen(scr, roots, excludes)
            if new is not None:
                allitems = new
                refilter()
            scr.timeout(100)
        elif k in (ord("h"), curses.KEY_F1):
            popup(scr, HELP, "wtdu help")


def main():
    os.environ.setdefault("ESCDELAY", "25")
    ap = argparse.ArgumentParser(description="ncdu-like browser for the git worktrees of all repos under a directory.")
    ap.add_argument("dirs", nargs="*", default=["."], help="directories to scan (default: .)")
    ap.add_argument("-o", "--text", action="store_true", help="print a plain text list instead of the interactive UI")
    ap.add_argument("-e", "--exclude", action="append", default=[], metavar="NAME",
                    help="additional directory name to skip while scanning (repeatable)")
    ap.add_argument("--no-default-excludes", action="store_true",
                    help="also descend into node_modules, .cache, .venv, ...")
    g = ap.add_argument_group("filters (also toggleable in the UI)")
    g.add_argument("-f", "--filter", action="append", default=[], metavar="REGEX",
                   help="only show worktrees whose path/branch matches (repeatable, all must match; "
                        "prefix with ! to negate; smartcase)")
    g.add_argument("--no-bare", action="store_true", help="hide bare repositories")
    g.add_argument("--missing", action="store_true", help="only worktrees whose directory is missing")
    g.add_argument("--locked", action="store_true", help="only locked worktrees")
    g.add_argument("--linked", action="store_true", help="hide main checkouts (only linked worktrees)")
    a = ap.parse_args()
    flt = Filters()
    flt.no_bare, flt.missing, flt.locked, flt.linked = a.no_bare, a.missing, a.locked, a.linked
    for p in a.filter:
        flt.add_pattern(p)

    roots = []
    for d in a.dirs:
        d = os.path.abspath(os.path.expanduser(d))
        if not os.path.isdir(d):
            sys.exit("wtdu: not a directory: %s" % d)
        roots.append(d)
    excludes = set(a.exclude) | (set() if a.no_default_excludes else DEFAULT_EXCLUDES)
    if a.no_default_excludes:
        excludes.add(".git")

    if a.text or not sys.stdout.isatty():
        prog = Progress()
        try:
            print("Scanning %s ..." % ", ".join(roots), file=sys.stderr)
            text_mode(collect(roots, excludes, prog), flt)
        except KeyboardInterrupt:
            sys.exit(130)
        return
    try:
        curses.wrapper(browse, roots, excludes, flt)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
