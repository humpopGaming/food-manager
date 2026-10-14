#!/usr/bin/env python3
"""Render the deployment-status drift report.

Reads the JSON fragments produced by the collect-* jobs (one dir, passed as argv[1]),
queries the Play Developer API for track state, works out the git baseline, and writes
a Markdown report (table + Mermaid topology) to argv[2] and to $GITHUB_STEP_SUMMARY.

Read-only. Never raises on a missing/failed data source — it renders what it has and
marks the rest "unknown", so the report is always produced.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import pathlib
import subprocess
import sys

PUBSPEC = pathlib.Path("src/FoodManager.Flutter/pubspec.yaml")


def load_fragments(d: pathlib.Path) -> dict:
    out: dict[str, dict] = {}
    for f in sorted(d.glob("*.json")):
        try:
            data = json.loads(f.read_text())
        except Exception as e:  # noqa: BLE001
            print(f"WARN: could not parse {f}: {e}", file=sys.stderr)
            continue
        out[f.stem] = data  # aws-dev, aws-prod, alexa-dev, alexa-prod
    return out


def git_baseline() -> dict:
    def run(*args: str) -> str:
        try:
            return subprocess.check_output(args, text=True, stderr=subprocess.DEVNULL).strip()
        except Exception:  # noqa: BLE001
            return ""

    version = ""
    if PUBSPEC.exists():
        for line in PUBSPEC.read_text().splitlines():
            if line.strip().startswith("version:"):
                version = line.split(":", 1)[1].strip()
                break
    return {
        "pubspecVersion": version,
        "latestTag": run("git", "describe", "--tags", "--abbrev=0", "--match", "v*"),
        "headSha": run("git", "rev-parse", "--short", "HEAD"),
        "headSubject": run("git", "log", "-1", "--pretty=%s"),
    }


def play_tracks() -> dict:
    raw = os.environ.get("PLAY_SA_JSON", "").strip()
    pkg = os.environ.get("PLAY_PACKAGE", "").strip()
    if not raw or not pkg:
        return {"ok": False, "error": "PLAY_SA_JSON or PLAY_PACKAGE not set"}
    try:
        import google.auth.transport.requests
        import requests
        from google.oauth2 import service_account
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": f"import failed: {e}"}

    try:
        creds = service_account.Credentials.from_service_account_info(
            json.loads(raw), scopes=["https://www.googleapis.com/auth/androidpublisher"]
        )
        creds.refresh(google.auth.transport.requests.Request())
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": f"auth failed: {e}"}

    h = {"Authorization": f"Bearer {creds.token}"}
    base = f"https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{pkg}"
    try:
        r = requests.post(f"{base}/edits", headers=h, timeout=30)
        r.raise_for_status()
        edit_id = r.json()["id"]
    except Exception as e:  # noqa: BLE001
        return {"ok": False, "error": f"create edit failed: {e}"}

    tracks: dict[str, dict] = {}
    try:
        for track in ("internal", "production"):
            tr = requests.get(f"{base}/edits/{edit_id}/tracks/{track}", headers=h, timeout=30)
            if tr.status_code == 404:
                tracks[track] = {"empty": True}
                continue
            tr.raise_for_status()
            releases = tr.json().get("releases", [])
            best, best_vc = None, -1
            for x in releases:
                vcs = [int(c) for c in x.get("versionCodes", []) if str(c).isdigit()]
                if vcs and max(vcs) > best_vc:
                    best, best_vc = x, max(vcs)
            if best:
                tracks[track] = {
                    "versionCodes": [int(c) for c in best.get("versionCodes", [])],
                    "status": best.get("status", "?"),
                    "name": best.get("name", ""),
                }
            else:
                tracks[track] = {"empty": True}
    except Exception as e:  # noqa: BLE001
        tracks["_error"] = str(e)
    finally:
        try:
            requests.delete(f"{base}/edits/{edit_id}", headers=h, timeout=30)
        except Exception:  # noqa: BLE001
            pass

    return {"ok": "_error" not in tracks, "tracks": tracks}


# Row levels. Red is reserved for FAIL (something is broken or could not be read);
# DRIFT (prod behind dev, an unpromoted build) is expected between promotions and is amber.
OK, DRIFT, FAIL = 0, 1, 2


def _fn(frag: dict | None, key: str) -> dict:
    if not frag or not frag.get("functions"):
        return {}
    return frag["functions"].get(key, {})


def build_rows(frags: dict, play: dict, git: dict) -> list[dict]:
    rows: list[dict] = []

    # --- API Lambdas ---
    for key, label in (("api", "API · Api"), ("alexa", "API · AlexaLambda"), ("smoke", "API · SmokeTest")):
        d = _fn(frags.get("aws-dev"), key)
        p = _fn(frags.get("aws-prod"), key)
        dv = d.get("error") and "error" or (f"v{d['version']}" if d.get("version") else "?")
        pv = p.get("error") and "error" or (f"v{p['version']}" if p.get("version") else "?")
        if key == "api":
            dcell = f"{dv}  ·  {(d.get('lastModified') or '')[:10]}"
            pcell = f"{pv}  ·  {(p.get('lastModified') or '')[:10]}"
            status, level = "OK", OK
            if d.get("version") and p.get("version") and d["version"] != p["version"]:
                status, level = f"prod v{p['version']} vs dev v{d['version']}", DRIFT
        else:
            dcell = (d.get("lastModified") or d.get("error") or "?")[:19]
            pcell = (p.get("lastModified") or p.get("error") or "?")[:19]
            status, level = "OK", OK
        if d.get("error") or p.get("error"):
            status, level = "query failed", FAIL
        rows.append({"component": label, "dev": dcell, "prod": pcell, "baseline": "—", "status": status, "level": level})

    # --- Alexa skill ---
    ad, ap = frags.get("alexa-dev", {}), frags.get("alexa-prod", {})

    def alexa_cell(x: dict) -> str:
        if not x:
            return "?"
        if not x.get("ok"):
            return f"error: {(x.get('error') or '')[:40]}"
        return x.get("manifestStatus", "UNKNOWN")

    astatus, alevel = "OK", OK
    for x in (ad, ap):
        if x.get("ok") and x.get("manifestStatus") not in ("SUCCEEDED", "UNKNOWN"):
            # FAILED is a broken skill build; anything else (IN_PROGRESS) is just not finished yet.
            failed = x.get("manifestStatus") == "FAILED"
            astatus = f"{x.get('env')}: {x.get('manifestStatus')}"
            alevel = max(alevel, FAIL if failed else DRIFT)
        if x and not x.get("ok"):
            astatus, alevel = "query failed", FAIL
    rows.append(
        {
            "component": "Alexa skill",
            "dev": alexa_cell(ad),
            "prod": alexa_cell(ap),
            "baseline": "—",
            "status": astatus,
            "level": alevel,
        }
    )

    # --- Android / Play ---
    tracks = (play.get("tracks") or {}) if play.get("ok") else {}

    def track_cell(t: dict | None) -> str:
        if not t:
            return "?"
        if t.get("empty"):
            return "(no release)"
        vc = ",".join(str(c) for c in t.get("versionCodes", []))
        return f"{t.get('name') or vc} ({t.get('status')})"

    internal = tracks.get("internal")
    production = tracks.get("production")
    pstatus, plevel = "OK", OK
    if not play.get("ok"):
        pstatus, plevel = f"query failed: {(play.get('error') or '')[:50]}", FAIL
    elif internal and production and internal.get("versionCodes") and production.get("versionCodes"):
        hi_i = max(internal["versionCodes"])
        hi_p = max(production["versionCodes"])
        if hi_i > hi_p:
            pstatus, plevel = f"build {hi_i} on internal not yet promoted (prod {hi_p})", DRIFT
    rows.append(
        {
            "component": "Android app",
            "dev": track_cell(internal) + "  ·  internal",
            "prod": track_cell(production) + "  ·  production",
            "baseline": git.get("pubspecVersion", "—"),
            "status": pstatus,
            "level": plevel,
        }
    )

    return rows


def render(rows: list[dict], git: dict, play: dict) -> str:
    def badge(level: int) -> str:
        return {OK: "✅", DRIFT: "⚠️", FAIL: "❌"}[level]

    lines = [
        "# Deployment status",
        "",
        "_Regenerated on every run of [`deployment-status.yml`](../.github/workflows/deployment-status.yml)"
        " (daily + on demand); this file changes only when live state changes._",
        "",
        f"**pubspec version:** `{git.get('pubspecVersion') or '?'}`  ·  **latest tag:** `{git.get('latestTag') or '?'}`",
        "",
        "| Component | dev | prod | baseline | |",
        "|---|---|---|---|---|",
    ]
    for r in rows:
        lines.append(
            f"| {r['component']} | {r['dev']} | {r['prod']} | {r['baseline']} | {badge(r['level'])} {r['status'] if r['status'] != 'OK' else ''} |"
        )

    # Mermaid topology — amber for drift, red for failure
    def level_of(name: str) -> int:
        r = next((x for x in rows if x["component"] == name), None)
        return r["level"] if r else OK

    node_map = {
        "APIL": "API · Api",
        "ALX": "API · AlexaLambda",
        "SMK": "API · SmokeTest",
        "ALEXA": "Alexa skill",
        "APP": "Android app",
    }
    drift_nodes = [nid for nid, comp in node_map.items() if level_of(comp) == DRIFT]
    fail_nodes = [nid for nid, comp in node_map.items() if level_of(comp) == FAIL]

    lines += [
        "",
        "## Topology",
        "",
        "```mermaid",
        "flowchart LR",
        '  subgraph AWS["AWS · eu-west-1"]',
        '    APIGW["API Gateway"] --> APIL["lambda-foodmgr-api · live"]',
        '    APIL --> DDB[("DynamoDB · ddb-foodmgr-core")]',
        '    ALX["lambda-foodmgr-alexa"] --> DDB',
        '    EVB["EventBridge"] --> SMK["lambda-foodmgr-smoke"]',
        "  end",
        '  ALEXA(["Alexa skill"]) --> ALX',
        '  PLAY(["Play Store"]) --> APP["Android app"]',
        "  APP --> APIGW",
        "  classDef drift fill:#fff4cc,stroke:#b58105,stroke-width:2px;",
        "  classDef fail fill:#fdd,stroke:#c00,stroke-width:2px;",
    ]
    if drift_nodes:
        lines.append(f"  class {','.join(drift_nodes)} drift")
    if fail_nodes:
        lines.append(f"  class {','.join(fail_nodes)} fail")
    lines += [
        "```",
        "",
        "<sub>Cells show what is live now. ⚠️ / amber marks drift (prod behind dev, an unpromoted "
        "build, a skill build still in progress) — expected until the next Promote to Prod. "
        "❌ / red marks a failure (a failed skill build, or a query that could not run). "
        "This file is regenerated daily — do not edit by hand.</sub>",
        "",
    ]
    return "\n".join(lines)


def main() -> int:
    src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "status-artifacts")
    dest = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "docs/DEPLOYMENTS.md")

    frags = load_fragments(src)
    print("fragments:", list(frags), file=sys.stderr)
    git = git_baseline()
    play = play_tracks()
    print("play:", json.dumps(play)[:400], file=sys.stderr)

    rows = build_rows(frags, play, git)
    md = render(rows, git, play)

    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(md + "\n", encoding="utf-8")

    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        now = dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
        header = f"_Generated {now} · baseline `{git.get('headSha')}` — {git.get('headSubject')}_\n\n"
        with open(summary, "a", encoding="utf-8") as fh:
            fh.write(header + md + "\n")

    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    print(md)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
