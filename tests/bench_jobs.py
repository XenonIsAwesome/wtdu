#!/usr/bin/env python3
"""Times wtdu's directory search with different --jobs on generated trees.

Usage: tests/bench_jobs.py PATH_TO_WTDU [--cold]
--cold drops the disk cache before each run (Linux, needs root).
"""
import json
import os
import statistics
import subprocess
import sys
import tempfile

RUNS = 9
COLD_RUNS = 3
# name, directories
TREES = [("small", 100), ("medium", 5_000), ("large", 50_000), ("huge", 300_000)]
JOBS = [1, 2, 4, 8, 16, None]  # None: wtdu chooses


def build(root, directories):
    # Ten subdirectories to a directory, so there is something to share out.
    queue, made = [root], 0
    while made < directories:
        parent = queue.pop(0)
        for i in range(10):
            child = os.path.join(parent, "d%d" % i)
            os.mkdir(child)
            queue.append(child)
            made += 1
            if made >= directories:
                break
    for repo in range(3):
        subprocess.run(["git", "init", "-q", os.path.join(queue[-1 - repo], "r%d" % repo)], check=True)


def run(wtdu, root, jobs, cold):
    args = [wtdu, "--bench", "--json"] + ([] if jobs is None else ["-j", str(jobs)]) + [root]
    results = []
    for i in range(COLD_RUNS if cold else RUNS + 1):
        if cold:
            os.sync()
            with open("/proc/sys/vm/drop_caches", "w") as f:
                f.write("3\n")
        out = subprocess.run(args, check=True, capture_output=True).stdout
        if cold or i:  # warm: the first run fills the cache
            results.append(json.loads(out))
    return results


def main():
    wtdu = os.path.abspath(sys.argv[1])
    cold = "--cold" in sys.argv
    print("| Directories | " + " | ".join("auto" if j is None else "%d job%s" % (j, "" if j == 1 else "s") for j in JOBS) + " |")
    print("|---" * (len(JOBS) + 1) + "|")
    for _, directories in TREES:
        with tempfile.TemporaryDirectory(dir=os.environ.get("BENCH_DIR")) as root:
            build(root, directories)
            cells = []
            for jobs in JOBS:
                results = run(wtdu, root, jobs, cold)
                ms = statistics.median(r["discovery_us"] for r in results) / 1000
                cell = "%.1f ms" % ms if ms < 100 else "%.0f ms" % ms
                if jobs is None:
                    cell += " (%d)" % results[0]["jobs"]
                cells.append(cell)
            print("| {:,} | {} |".format(directories, " | ".join(cells)), flush=True)


if __name__ == "__main__":
    main()
