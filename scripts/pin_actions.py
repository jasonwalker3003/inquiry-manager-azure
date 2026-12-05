"""Pin every GitHub Action in .github/workflows to the full commit SHA its tag points to today.

Tags can be moved: in March 2026 attackers re-pointed almost every tag of aquasecurity/trivy-action
to malicious code. A commit SHA can't be moved. Run from the repo root on your laptop:

    python3 scripts/pin_actions.py           # rewrite the workflow files
    python3 scripts/pin_actions.py --check   # exit 1 if any action is still on a tag (for CI)

Each line becomes:  uses: owner/repo@<40-character SHA> # <original tag>
"""

import re
import subprocess
import sys
from pathlib import Path

USES = re.compile(r"^(\s*-?\s*uses:\s*)([\w.-]+/[\w.-]+)((?:/[\w./-]+)?)@([^\s#]+)(\s*#.*)?$")
SHA = re.compile(r"^[0-9a-f]{40}$")


def resolve(repo: str, tag: str) -> str | None:
    """The commit a tag points to (following annotated tags), trying 'v1.2.3' and '1.2.3'."""
    candidates = [tag, tag[1:]] if tag.startswith("v") else [tag, "v" + tag]
    for name in candidates:
        refs = [f"refs/tags/{name}", f"refs/tags/{name}^{{}}"]
        out = subprocess.run(
            ["git", "ls-remote", f"https://github.com/{repo}.git", *refs],
            capture_output=True,
            text=True,
            check=False,
        ).stdout.split("\n")
        found = dict(reversed(line.split("\t")) for line in out if "\t" in line)
        sha = found.get(refs[1]) or found.get(refs[0])  # the ^{} line is the commit of an annotated tag
        if sha:
            return sha
    return None


def pin(path: Path, check: bool) -> int:
    unpinned = 0
    lines = path.read_text().splitlines(keepends=True)
    for i, line in enumerate(lines):
        m = USES.match(line.rstrip("\n"))
        if not m or SHA.match(m.group(4)):
            continue
        prefix, repo, subpath, tag, _ = m.groups()
        unpinned += 1
        if check:
            print(f"{path}:{i + 1}: {repo}{subpath}@{tag} is not pinned to a SHA")
            continue
        sha = resolve(repo, tag)
        if not sha:
            sys.exit(f"{path}:{i + 1}: can't find tag {tag} in {repo}")
        lines[i] = f"{prefix}{repo}{subpath}@{sha} # {tag}\n"
        print(f"{repo}@{tag} -> {sha}")
    if not check:
        path.write_text("".join(lines))
    return unpinned


def main() -> None:
    check = "--check" in sys.argv
    total = sum(pin(p, check) for p in sorted(Path(".github/workflows").glob("*.y*ml")))
    if check and total:
        sys.exit(1)
    print("All actions pinned." if check else "Done. Review with: git diff .github/workflows")


if __name__ == "__main__":
    main()
