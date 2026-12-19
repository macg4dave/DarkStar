"""Local-first search. Remote metadata is advisory only."""
import hashlib
import json
from pathlib import Path
import time
from urllib.parse import quote_plus, urlencode
from urllib.request import Request, urlopen

CACHE = Path(".local/discovery")
AGENT = "DarkStar/1.0 (local Godot asset discovery)"
SOURCES = ("polyhaven", "ambientcg", "github", "godot", "links")


def metadata(url):
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / (hashlib.sha256(url.encode()).hexdigest() + ".json")
    if path.exists() and time.time() - path.stat().st_mtime < 604800:
        return json.loads(path.read_bytes())
    with urlopen(Request(url, headers={"User-Agent": AGENT}), timeout=20) as response:
        data = json.load(response)
    path.write_text(json.dumps(data), encoding="utf8")
    return data


def matches(query, *fields):
    text = " ".join(fields).casefold()
    return all(word in text for word in query.casefold().split())


def search(query, provider, catalogue):
    if provider == "local":
        for row in catalogue:
            if matches(query, row["id"], row["path"], *row["tags"]):
                yield row["path"], row["license"], row["source"]
        return
    q = quote_plus(query)
    if provider == "links":
        for name, url in {
            "Kenney": f"https://kenney.nl/assets?q={q}",
            "Quaternius": f"https://www.google.com/search?q=site%3Aquaternius.com%2Fpacks+{q}",
            "OpenGameArt": f"https://opengameart.org/art-search-advanced?keys={q}",
            "Sketchfab": f"https://sketchfab.com/search?type=models&features=downloadable&q={q}",
            "Freesound": f"https://freesound.org/search/?q={q}",
            "Blend Swap": f"https://www.google.com/search?q=site%3Ablendswap.com%2Fblend+{q}",
            "Poly Pizza": f"https://poly.pizza/search/{quote_plus(query).replace('+', '%20')}",
        }.items():
            yield name, "check item", url
    elif provider == "polyhaven":
        data = metadata("https://api.polyhaven.com/assets")
        for key, item in data.items():
            if matches(query, key, item["name"], *item.get("tags", []), *item.get("categories", [])):
                yield "Poly Haven / " + item["name"], "CC0", "https://polyhaven.com/a/" + key
    elif provider == "ambientcg":
        for item in metadata(f"https://ambientcg.com/api/v3/assets?q={q}&limit=10")["assets"]:
            yield item["id"], "check item", "https://ambientcg.com/view?id=" + item["id"]
    elif provider == "github":
        for repo in metadata(f"https://api.github.com/search/repositories?q={q}&per_page=10")["items"]:
            yield repo["full_name"], (repo["license"] or {}).get("spdx_id"), repo["html_url"]
    elif provider == "godot":
        params = urlencode(dict(filter=query, godot_version="4.8", max_results=10))
        for item in metadata("https://godotengine.org/asset-library/api/asset?" + params)["result"]:
            yield item["title"], item["cost"], "https://godotengine.org/asset-library/asset/" + str(item["asset_id"])
