#!/usr/bin/env python3
"""Descarga y procesa datos de OpenStreetMap para Buñuel City: Enhanced Edition.

© OpenStreetMap contributors, ODbL 1.0 — https://www.openstreetmap.org/copyright

Uso:  python3 tools/osm_to_world.py
Genera data/calanda.json, data/alcaniz.json y data/andorra.json con coordenadas
convertidas a metros locales (x = este, z = sur, como espera Godot).
Calanda se pide a Overpass API; Alcañiz y Andorra a la API 0.6 de OSM
(Overpass devolvía 502 para esas zonas el 2026-12-16).
"""
import collections
import json
import math
import os
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

OUT = os.path.join(os.path.dirname(__file__), "..", "data")
KEEP = ("name", "building", "building:levels", "height", "highway", "ref",
        "waterway", "natural", "landuse", "leisure", "amenity", "tourism",
        "historic", "surface", "oneway", "bridge", "tunnel", "place",
        "addr:street")
UA = {"User-Agent": "BunuelCityEnhanced/0.1 educational game OSM attribution"}


def proj(lat, lon, clat, clon):
    return [round((lon - clon) * 111320 * math.cos(math.radians(clat)), 1),
            round(-(lat - clat) * 110540, 1)]  # Godot: -Z es el norte


def clean(tags):
    return {k: v for k, v in tags.items() if k in KEEP}


def relevant(t):
    return (any(k in t for k in ("building", "highway", "waterway", "landuse", "leisure"))
            or t.get("natural") in ("water", "wood", "scrub", "grassland")
            or ("name" in t and any(k in t for k in ("amenity", "tourism", "historic", "place"))))


def save(name, center, elements, bbox, source):
    os.makedirs(OUT, exist_ok=True)
    data = {"name": name, "center": center, "bbox": bbox, "source": source,
            "attribution": "© OpenStreetMap contributors, ODbL 1.0",
            "elements": elements}
    path = os.path.join(OUT, name + ".json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    counts = collections.Counter()
    for el in elements:
        for k in ("building", "highway", "waterway", "natural", "landuse", "leisure"):
            if k in el["tags"]:
                counts[k] += 1
    print(name, os.path.getsize(path), len(elements), dict(counts))


def fetch_calanda():
    s, w, n, e = 40.916, -0.264, 40.964, -0.198
    clat, clon = 40.9403014, -0.2314866
    q = f"""[out:json][timeout:120];
(way["building"]({s},{w},{n},{e});way["highway"]({s},{w},{n},{e});
way["waterway"]({s},{w},{n},{e});way["natural"~"water|wood|scrub|grassland"]({s},{w},{n},{e});
way["landuse"]({s},{w},{n},{e});way["leisure"]({s},{w},{n},{e});
way["amenity"]({s},{w},{n},{e});node["name"]["amenity"]({s},{w},{n},{e});
node["name"]["tourism"]({s},{w},{n},{e});node["name"]["historic"]({s},{w},{n},{e});
node["name"]["place"]({s},{w},{n},{e}););out body geom;"""
    req = urllib.request.Request("https://overpass-api.de/api/interpreter",
                                 data=urllib.parse.urlencode({"data": q}).encode(), headers=UA)
    with urllib.request.urlopen(req, timeout=180) as r:
        d = json.loads(r.read())
    els = []
    for el in d["elements"]:
        t = clean(el.get("tags", {}))
        if el["type"] == "way" and el.get("geometry"):
            els.append({"id": el["id"], "tags": t,
                        "pts": [proj(g["lat"], g["lon"], clat, clon) for g in el["geometry"]]})
        elif el["type"] == "node" and relevant(t):
            els.append({"id": el["id"], "tags": t,
                        "pts": [proj(el["lat"], el["lon"], clat, clon)]})
    save("calanda", [clat, clon], els, [s, w, n, e], "Overpass API")


def fetch_xml_town(name, center, bbox):
    w, s, e, n = bbox
    url = f"https://api.openstreetmap.org/api/0.6/map?bbox={w},{s},{e},{n}"
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=180) as r:
        root = ET.fromstring(r.read())
    nodes, els = {}, []
    for node in root.findall("node"):
        nodes[node.get("id")] = (float(node.get("lat")), float(node.get("lon")))
        t = clean({tag.get("k"): tag.get("v") for tag in node.findall("tag")})
        if relevant(t) and "name" in t:
            els.append({"id": int(node.get("id")), "tags": t,
                        "pts": [proj(float(node.get("lat")), float(node.get("lon")), *center)]})
    for way in root.findall("way"):
        t = clean({tag.get("k"): tag.get("v") for tag in way.findall("tag")})
        if not relevant(t):
            continue
        pts = [proj(*nodes[nd.get("ref")], *center)
               for nd in way.findall("nd") if nd.get("ref") in nodes]
        if len(pts) >= 2:
            els.append({"id": int(way.get("id")), "tags": t, "pts": pts})
    save(name, center, els, [s, w, e, n], "OpenStreetMap API 0.6 map")


if __name__ == "__main__":
    fetch_calanda()
    time.sleep(2)
    fetch_xml_town("alcaniz", [41.0510, -0.1290], (-0.140, 41.044, -0.118, 41.058))
    time.sleep(2)
    fetch_xml_town("andorra", [40.9765, -0.4400], (-0.455, 40.967, -0.425, 40.986))
