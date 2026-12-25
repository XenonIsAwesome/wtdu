#!/usr/bin/env python3
"""Times tests/reference/wtdu.py against a wtdu binary on generated repositories.

Usage: tests/bench.py PATH_TO_WTDU   (Linux or macOS; needs git)
"""
import os
import statistics
import subprocess
import sys
import tempfile
import time

RUNS = 15
# name, repositories, linked worktrees per repository, files per checkout
CASES = [
    ("small", 1, 3, 100),
    ("medium", 10, 4, 500),
    ("large", 20, 5, 2000),
]


def git(cwd, *args, env):
    subprocess.run(["git", *args], cwd=cwd, env=env, check=True, capture_output=True)


def build(root, repos, worktrees, files, env):
    for r in range(repos):
        repo = os.path.join(root, "repo%d" % r)
        git(root, "init", "-q", "-b", "main", repo, env=env)
        for f in range(files):
            sub = os.path.join(repo, "d%02d" % (f % 40))
            os.makedirs(sub, exist_ok=True)
            with open(os.path.join(sub, "f%d" % f), "w") as out:
                out.write("x" * 500)
        git(repo, "add", "-A", env=env)
        git(repo, "commit", "-qm", "one", env=env)
        for w in range(worktrees):
            git(repo, "worktree", "add", "-q", "-b", "w%d" % w, os.path.join(root, "wt", "%d-%d" % (r, w)), env=env)


def timed(cmd, env):
    times = []
    for i in range(RUNS + 1):
        start = time.perf_counter()
        subprocess.run(cmd, env=env, check=True, capture_output=True)
        if i:  # the first run warms the disk cache
            times.append((time.perf_counter() - start) * 1000)
    return statistics.median(times)


def main():
    wtdu = os.path.abspath(sys.argv[1])
    script = os.path.join(os.path.dirname(os.path.abspath(__file__)), "reference", "wtdu.py")
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(os.environ, HOME=tmp, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                   GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid",
                   GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@example.invalid")
        print("| Run (median of %d) | Python | wtdu | Speed-up |" % RUNS)
        print("|---|---|---|---|")

        def row(label, args):
            py = timed([sys.executable, script, *args], env)
            bl = timed([wtdu, *args], env)
            print("| %s | %.0f ms | %.0f ms | %.1fx |" % (label, py, bl, py / bl) if bl >= 10 else
                  "| %s | %.0f ms | %.1f ms | %.0fx |" % (label, py, bl, py / bl), flush=True)

        row("Startup (`--help`)", ["--help"])
        for name, repos, worktrees, files in CASES:
            root = os.path.join(tmp, name)
            os.makedirs(root)
            build(root, repos, worktrees, files, env)
            total = repos * (worktrees + 1)
            row("`-o`, %d worktrees, %s files" % (total, format(total * files, ",")), ["-o", root])


if __name__ == "__main__":
    main()
