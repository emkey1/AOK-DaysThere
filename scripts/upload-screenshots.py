#!/usr/bin/env python3
"""Adds dist/screenshots/*.png to the app's draft Mac version in App Store Connect.

  upload-screenshots.py check     show the draft and the pictures it has, changing nothing
  upload-screenshots.py upload    add the pictures, if the draft has none yet

Uses the App Store Connect API key in ~/.appstoreconnect. It never submits anything for review.
"""
import base64, hashlib, json, pathlib, subprocess, sys, time, urllib.error, urllib.request

BUNDLE = "com.oneopa.AOK-DaysThere"
API = "https://api.appstoreconnect.apple.com/v1/"
home = pathlib.Path.home() / ".appstoreconnect"
key = next((home / "private_keys").glob("AuthKey_*.p8"))


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def token():
    now = int(time.time())
    head = {"alg": "ES256", "kid": key.stem.removeprefix("AuthKey_"), "typ": "JWT"}
    body = {"iss": (home / "issuer_id").read_text().strip(), "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
    text = b64(json.dumps(head).encode()) + b"." + b64(json.dumps(body).encode())
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(key)], input=text, capture_output=True, check=True).stdout
    # openssl wraps the two halves of the signature in DER; the token wants them bare.
    size = der[3]
    r, s = der[4:4 + size], der[6 + size:]
    return (text + b"." + b64(r[-32:].rjust(32, b"\0") + s[-32:].rjust(32, b"\0"))).decode()


TOKEN = token()


def call(method, path, data=None):
    request = urllib.request.Request(API + path, method=method, data=json.dumps({"data": data}).encode() if data else None,
                                     headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(request, timeout=30) as answer:
            return json.loads(answer.read() or b"{}").get("data")
    except urllib.error.HTTPError as error:
        sys.exit(f"{method} {path.split('?')[0]}: {error.code} {error.read().decode()[:600]}")


def link(kind, id):
    return {"data": {"type": kind, "id": id}}


app = call("GET", f"apps?filter[bundleId]={BUNDLE}")[0]
print("App:", app["attributes"]["name"], "|", app["attributes"]["primaryLocale"])
drafts = [v for v in call("GET", f"apps/{app['id']}/appStoreVersions?filter[platform]=MAC_OS")
          if v["attributes"]["appStoreState"] == "PREPARE_FOR_SUBMISSION"]
if len(drafts) != 1:
    sys.exit(f"Expected one draft Mac version, found {len(drafts)}.")
print("Draft version:", drafts[0]["attributes"]["versionString"])
pages = call("GET", f"appStoreVersions/{drafts[0]['id']}/appStoreVersionLocalizations")
page = next(p for p in pages if p["attributes"]["locale"] == app["attributes"]["primaryLocale"])
print("Languages:", ", ".join(p["attributes"]["locale"] for p in pages))
sets = call("GET", f"appStoreVersionLocalizations/{page['id']}/appScreenshotSets")
mac = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == "APP_DESKTOP"), None)


def show():
    shots = call("GET", f"appScreenshotSets/{mac['id']}/appScreenshots") if mac else []
    for shot in shots:
        a = shot["attributes"]
        state = a["assetDeliveryState"]
        print("  ", a["fileName"], state["state"], *(e.get("description", "") for e in state.get("errors") or []))
    print(len(shots), "pictures")
    return shots


have = show()
if sys.argv[1:] == ["upload"]:
    if have:
        sys.exit("The draft already has pictures. Remove them in App Store Connect first.")
    files = sorted(pathlib.Path(__file__).parent.parent.glob("dist/screenshots/*.png"))
    if not files:
        sys.exit("No pictures yet. Run scripts/screenshots.sh first.")
    mac = mac or call("POST", "appScreenshotSets", {
        "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": "APP_DESKTOP"},
        "relationships": {"appStoreVersionLocalization": link("appStoreVersionLocalizations", page["id"])}})
    for file in files:
        data = file.read_bytes()
        shot = call("POST", "appScreenshots", {
            "type": "appScreenshots", "attributes": {"fileName": file.name, "fileSize": len(data)},
            "relationships": {"appScreenshotSet": link("appScreenshotSets", mac["id"])}})
        for part in shot["attributes"]["uploadOperations"]:
            piece = data[part["offset"]:part["offset"] + part["length"]]
            urllib.request.urlopen(urllib.request.Request(
                part["url"], method=part["method"], data=piece,
                headers={h["name"]: h["value"] for h in part["requestHeaders"]}), timeout=120).close()
        call("PATCH", f"appScreenshots/{shot['id']}", {
            "type": "appScreenshots", "id": shot["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}})
        print("Sent", file.name)
    show()
