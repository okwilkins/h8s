"""Generate Cloudflare Free path matches from CrowdSec's public feeds."""

import base64
import json
import re
import urllib.request

import yaml


_WEB = "https://hub-data.crowdsec.net/web"
_PATH = "lower(http.request.uri.path)"
_EXPRESSION_LIMIT = 4096


def download(url: str) -> str:
    """Read a public source without sending the workflow's GitHub token."""
    request = urllib.request.Request(url, headers={"User-Agent": "H8s-WAF/1"})

    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read().decode("utf-8")


def paths(feed: str) -> list[str]:
    """Select exact root dotfiles or admin path fragments from a web feed."""
    contents = download(f"{_WEB}/{feed}.txt")
    selected_paths = set()

    for line in contents.splitlines():
        entry = line.strip().lower()
        if not entry or entry.startswith("#"):
            continue

        if not re.fullmatch(r"/?[a-z0-9._~+-][a-z0-9./_~+-]*", entry):
            raise ValueError(f"Invalid {feed} path: {entry!r}")
        if not entry.strip("/."):
            raise ValueError(f"Overly broad {feed} path: {entry!r}")

        if feed == "sensitive_data":
            entry = "/" + entry.removeprefix("/")
            if not entry.startswith("/."):
                continue
        elif not entry.startswith("/"):
            raise ValueError(f"Expected absolute admin path: {entry!r}")

        selected_paths.add(entry)

    if not selected_paths:
        raise ValueError(f"No paths in {feed}")

    return sorted(selected_paths)


def expression(rule: dict) -> str | None:
    """Reject the entire patch if any part needs more than a path match."""
    if rule.keys() in ({"and"}, {"or"}):
        operator, children = next(iter(rule.items()))
        if not isinstance(children, list) or not children:
            raise ValueError(f"Invalid {operator} group")

        terms = []
        for child in children:
            term = expression(child)
            if term is None:
                return None
            terms.append(term)

        if len(terms) == 1:
            return terms[0]

        combined = f" {operator} ".join(terms)
        return f"({combined})"

    if rule.keys() != {"zones", "transform", "match"}:
        return None
    if rule["zones"] != ["URI"] or rule["transform"] != ["lowercase"]:
        return None

    match = rule["match"]
    if match.keys() != {"type", "value"}:
        return None

    value = match["value"]
    if not isinstance(value, str) or not value.strip("/"):
        return None
    if not re.fullmatch(r"[a-z0-9./_~+;%-]+", value):
        return None

    literal = json.dumps(value)
    return {
        "contains": f"{_PATH} contains {literal}",
        "equals": f"{_PATH} eq {literal}",
        "endsWith": f"ends_with({_PATH}, {literal})",
    }.get(match["type"])


def virtual_patches(repository: str, revision: str) -> dict[str, str]:
    """Translate complete path-only patches at one immutable Hub revision."""
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("Expected a full CrowdSec Hub commit SHA")

    url = f"https://raw.githubusercontent.com/{repository}/{revision}"
    index = json.loads(download(f"{url}/.index.json"))
    patches = {}

    for name, item in index["appsec-rules"].items():
        if not name.startswith("crowdsecurity/vpatch-"):
            continue

        source = base64.b64decode(item["content"], validate=True)
        document = yaml.safe_load(source)
        if document["name"] != name:
            raise ValueError(f"Unexpected Hub document for {name}")
        if document.keys() != {"name", "description", "rules", "labels"}:
            continue

        condition = expression({"or": document["rules"]})
        if condition is None:
            continue

        # Cloudflare removes dot segments from normalised paths.
        if "../" in condition:
            raw_path = "lower(raw.http.request.uri.path)"
            condition = condition.replace(_PATH, raw_path)

        patches[name] = condition

    if not patches:
        raise ValueError("No compatible Hub patches")

    return patches


def generate(repository: str, revision: str) -> dict:
    """Refresh all sources, including the two feeds outside Git."""
    sensitive = paths("sensitive_data")
    admin = paths("admin_interfaces")
    patches = virtual_patches(repository, revision)

    sensitive_set = " ".join(map(json.dumps, sensitive))
    admin_matches = " or ".join(
        f"{_PATH} contains {json.dumps(path)}" for path in admin
    )

    # Reserve space for the website hosts and .env fallback in cloudflare.tf.
    lengths = {
        "sensitive_paths": len(f"{_PATH} in {{{sensitive_set}}}"),
        "admin_paths": len(admin_matches) + 256,
        "virtual_patches": len(" or ".join(patches.values())),
    }
    for name, length in lengths.items():
        if length > _EXPRESSION_LIMIT:
            raise ValueError(f"{name} exceeds the Cloudflare expression budget")

    return {
        "sensitive_paths": sensitive,
        "admin_paths": admin,
        "virtual_patches": patches,
    }
