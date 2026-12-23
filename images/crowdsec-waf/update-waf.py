#!/opt/tools/bin/python3 -B
"""Resolve the CrowdSec revision, print a snapshot or propose a GitHub PR."""

import argparse
import base64
import json
import os
import pathlib
import urllib.error
import urllib.parse
import urllib.request

import signatures


def latest_revision(hub: str) -> str:
    """Resolve the public Hub without mounting a GitHub write token."""
    request = urllib.request.Request(
        f"https://api.github.com/repos/{hub}/commits/HEAD",
        headers={
            "Accept": "application/vnd.github.sha",
            "User-Agent": "H8s-WAF",
        },
    )

    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read().decode().strip()


def api(path: str, data: dict | None = None, method: str = "GET"):
    """Call the GitHub API for the target repository only."""
    repository = os.environ["GITHUB_REPOSITORY"]
    token = pathlib.Path(os.environ["GITHUB_TOKEN_FILE"]).read_text().strip()

    request = urllib.request.Request(
        f"https://api.github.com/repos/{repository}/{path}",
        method=method,
        data=json.dumps(data).encode() if data is not None else None,
        headers={
            "Authorization": f"Bearer {token}",
            "Accept": "application/vnd.github+json",
            "Content-Type": "application/json",
            "User-Agent": "H8s-WAF",
        },
    )

    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def read_snapshot(file_path: str, revision: str) -> dict:
    """Read the WAF inputs at a specific repository commit."""
    path = urllib.parse.quote(file_path)
    file = api(f"contents/{path}?ref={revision}")
    return json.loads(base64.b64decode(file["content"]))


def description(hub: str, revision: str, original: dict, updated: dict) -> str:
    """Summarise feed changes and link to the exact Hub revision."""
    source = f"https://github.com/{hub}/tree/{revision}"
    lines = [
        f"[CrowdSec Hub `{revision[:12]}`]({source})",
        "",
        "CrowdSec publishes the sensitive and admin paths separately from Git.",
        "",
    ]

    for name, entries in updated.items():
        previous = original[name]
        added = len(set(entries) - set(previous))
        removed = len(set(previous) - set(entries))
        summary = f"- `{name}`: {added} added, {removed} removed"

        if name == "virtual_patches":
            common = previous.keys() & entries.keys()
            changed = sum(previous[key] != entries[key] for key in common)
            summary += f", {changed} modified"

        lines.append(summary)

    return "\n".join(lines)


def commit_snapshot(
    branch: str,
    base: str,
    head: str | None,
    file_path: str,
    title: str,
    text: str,
) -> None:
    """Build the proposed tree from main, even after a previous squash merge."""
    base_tree = api(f"git/commits/{base}")["tree"]["sha"]
    entry = {
        "path": file_path,
        "mode": "100644",
        "type": "blob",
        "content": text,
    }
    tree = api("git/trees", {"base_tree": base_tree, "tree": [entry]}, "POST")

    parents = [base]
    if head and head != base:
        parents.append(head)

    commit = api(
        "git/commits",
        {"message": title, "tree": tree["sha"], "parents": parents},
        "POST",
    )

    if api("git/ref/heads/main")["object"]["sha"] != base:
        raise RuntimeError("main changed. Retry the workflow.")

    if head:
        api(f"git/refs/heads/{branch}", {"sha": commit["sha"]}, "PATCH")
    else:
        ref = {"ref": f"refs/heads/{branch}", "sha": commit["sha"]}
        api("git/refs", ref, "POST")


def propose(
    hub: str,
    revision: str,
    updated: dict,
    text: str,
    file_path: str,
    title: str,
) -> None:
    """Maintain one PR and close it when the proposed changes disappear."""
    branch = os.environ["GITHUB_BRANCH"]
    if not branch.startswith("automation/") or ".." in branch:
        raise ValueError("Use a dedicated automation branch")

    base = api("git/ref/heads/main")["object"]["sha"]
    original = read_snapshot(file_path, base)

    owner = os.environ["GITHUB_REPOSITORY"].split("/")[0]
    query = {"state": "open", "head": f"{owner}:{branch}", "base": "main"}
    pulls = api("pulls?" + urllib.parse.urlencode(query))

    if original == updated:
        if pulls:
            api(f"pulls/{pulls[0]['number']}", {"state": "closed"}, "PATCH")

        print("WAF signatures already match main.")
        return

    try:
        head = api(f"git/ref/heads/{branch}")["object"]["sha"]
    except urllib.error.HTTPError as error:
        if error.code != 404:
            raise
        head = None

    if head and pulls and read_snapshot(file_path, head) == updated:
        if pulls[0]["title"] != title:
            api(f"pulls/{pulls[0]['number']}", {"title": title}, "PATCH")

        print(pulls[0]["html_url"])
        return

    body = description(hub, revision, original, updated)
    commit_snapshot(branch, base, head, file_path, title, text)

    if pulls:
        changes = {"title": title, "body": body}
        pull = api(f"pulls/{pulls[0]['number']}", changes, "PATCH")
    else:
        request = {
            "title": title,
            "head": branch,
            "base": "main",
            "body": body,
        }
        pull = api("pulls", request, "POST")

    print(pull["html_url"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["resolve", "generate", "propose"])
    args = parser.parse_args()

    hub = os.environ.get("CROWDSEC_HUB_REPOSITORY", "crowdsecurity/hub")

    if args.action == "resolve":
        print(latest_revision(hub))
        return

    revision = os.environ["CROWDSEC_HUB_REVISION"]
    updated = signatures.generate(hub, revision)
    text = json.dumps(updated, indent=2, sort_keys=True) + "\n"

    if args.action == "generate":
        print(text, end="")
        return

    file_path = os.environ["GITHUB_FILE"]
    title = os.environ["GITHUB_PR_TITLE"]

    propose(hub, revision, updated, text, file_path, title)


if __name__ == "__main__":
    main()
