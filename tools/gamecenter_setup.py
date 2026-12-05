"""Make the game's achievements (scripts/ach.gd LIST) in App Store Connect's Game Center for the iPhone app.
Run by .github/workflows/ios.yml (before signing) with the App Store Connect key from the repo's secrets. Safe to run again:
achievements already there are left as they are (only missing ones, and missing English text, are added).
Game Center ids are "crustrush.<the game's id>" (ios_native/CRGame.m)."""
import os, re, sys, time, json
import jwt, requests

BUNDLE = "com.samgoldsteinm.crustrush"
API = "https://api.appstoreconnect.apple.com"
# points (Game Center allows 1000 in all, 100 at most each): harder goals are worth more
POINTS = {"first_win": 10, "podium10": 30, "drift50": 30, "loops25": 30, "items100": 30, "glide60": 30, "shield10": 30,
          "routes15": 40, "comeback": 60, "tour16": 60, "cup": 50, "cup200": 80, "races50": 50, "wins10": 50, "rev1": 50,
          "loops100": 60, "drivers4": 40, "drift200": 60, "perfect": 90, "cups4": 100}


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      os.environ["ASC_KEY_P8"], algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


S = requests.Session()


def call(method, path, body=None, ok=(200, 201)):
    S.headers["Authorization"] = "Bearer " + token()
    r = S.request(method, API + path, json=body)
    if r.status_code not in ok:
        print(f"{method} {path} -> {r.status_code}\n{r.text[:2000]}")
        return None
    return r.json() if r.text else {}


def achievements():
    src = open(os.path.join(os.path.dirname(__file__), "..", "scripts", "ach.gd"), encoding="utf-8").read()
    rows = re.findall(r'^\t\["(\w+)", "([^"]+)", "([^"]+)", "\w+", \d+, "\w+", "\w*"\],$', src, re.M)
    assert len(rows) == len(POINTS), f"found {len(rows)} achievements in ach.gd, POINTS has {len(POINTS)}"
    assert sum(POINTS.values()) <= 1000
    return rows


def main():
    rows = achievements()
    app = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE}")
    if not app or not app["data"]:
        sys.exit("app record not found")
    app_id = app["data"][0]["id"]
    print("app", app_id)
    gcd = call("GET", f"/v1/apps/{app_id}/gameCenterDetail", ok=(200, 404))
    gcd_id = (gcd or {}).get("data", {}) and gcd["data"]["id"]
    if not gcd_id:
        made = call("POST", "/v1/gameCenterDetails", {"data": {"type": "gameCenterDetails",
                    "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})
        if not made:
            sys.exit("could not switch Game Center on for the app")
        gcd_id = made["data"]["id"]
        print("Game Center switched on for the app")
    print("game center detail", gcd_id)
    have = {}
    got = call("GET", f"/v1/gameCenterDetails/{gcd_id}/gameCenterAchievements?limit=200")
    for a in (got or {}).get("data", []):
        have[a["attributes"]["vendorIdentifier"]] = a["id"]
    bad = 0
    for gid, name, desc in rows:
        vid = "crustrush." + gid
        aid = have.get(vid)
        if not aid:
            made = call("POST", "/v1/gameCenterAchievements", {"data": {"type": "gameCenterAchievements",
                        "attributes": {"referenceName": name, "vendorIdentifier": vid, "points": POINTS[gid],
                                       "showBeforeEarned": True, "repeatable": False},
                        "relationships": {"gameCenterDetail": {"data": {"type": "gameCenterDetails", "id": gcd_id}}}}})
            if not made:
                bad += 1
                continue
            aid = made["data"]["id"]
            print("made", vid)
        locs = call("GET", f"/v1/gameCenterAchievements/{aid}/localizations")
        if not any(l["attributes"]["locale"] == "en-US" for l in (locs or {}).get("data", [])):
            done = call("POST", "/v1/gameCenterAchievementLocalizations", {"data": {"type": "gameCenterAchievementLocalizations",
                        "attributes": {"locale": "en-US", "name": name, "beforeEarnedDescription": desc,
                                       "afterEarnedDescription": desc},
                        "relationships": {"gameCenterAchievement": {"data": {"type": "gameCenterAchievements", "id": aid}}}}})
            if not done:
                bad += 1
                continue
        print("ok", vid, POINTS[gid], "points:", name)
    print(f"{len(rows) - bad} of {len(rows)} achievements ready")
    sys.exit(1 if bad else 0)


main()
