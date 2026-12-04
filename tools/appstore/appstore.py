#!/usr/bin/env python3
"""Fills in the App Store entry of Puzzleknecht through the App Store Connect API, from
docs/appstore/metadata.md and the screenshots of tools/appstore/screenshots.sh.

Uses a team API key. The key never goes into the repository: the file ~/.appstoreconnect/puzzleknecht.json
or, if it does not exist, ~/.appstoreconnect/creepsmash.json (the same team key works for every app) with
{"issuer_id": "…", "key_id": "…", "key_file": "~/…/AuthKey_….p8"}.
Only the standard library and the openssl command are used. Every step can be repeated: existing entries
are updated, not duplicated.

Usage (from the repository root):
  python3 tools/appstore/appstore.py                   check: what is set, what is missing
  python3 tools/appstore/appstore.py --apply           texts, URLs, categories, age rating, review contact
                                                       and notes, content rights, price (free), all countries
  python3 tools/appstore/appstore.py --screenshots     upload build/appstore/<en|de>/iphone/*.png (6.9")
  python3 tools/appstore/appstore.py --build 261201.1530   (or --build last: the last upload of release.sh)
                                                       wait until the build is processed, choose it for the
                                                       App Store version (internal testers get it in TestFlight
                                                       at once); with --family also to the external TestFlight
                                                       group "Familie" (needs Apple's beta review)
  python3 tools/appstore/appstore.py --submit          submit the version for App Review
Options can be combined, e.g. --apply --screenshots --build 261201.1530.
Not possible through the API: App Privacy ("Data not collected"), which must be entered once on the web.
"""
import base64, hashlib, json, os, pathlib, re, ssl, subprocess, sys, time, urllib.error, urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import check  # noqa: E402  (texts from docs/appstore/metadata.md)

# Python from python.org brings no root certificates; macOS has them in /etc/ssl/cert.pem.
if os.path.exists("/etc/ssl/cert.pem"):
    urllib.request.install_opener(urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=ssl.create_default_context(cafile="/etc/ssl/cert.pem"))))

ROOT = pathlib.Path(__file__).resolve().parents[2]
BUNDLE_ID = "de.wanner-it.puzzleknecht"
# The version (e.g. 1.0.1) comes from the Xcode project (MARKETING_VERSION), so it is set in one place only
VERSION = re.search(r"MARKETING_VERSION = ([\d.]+);",
                    (ROOT / "Puzzleknecht.xcodeproj/project.pbxproj").read_text()).group(1)
API = "https://api.appstoreconnect.apple.com"
NAME = "Puzzleknecht"
PRIVACY_URL = "https://diavolezza.github.io/puzzleknecht/privacy.html"
SUPPORT_URL = "https://diavolezza.github.io/puzzleknecht/support.html"
MARKETING_URL = "https://github.com/Diavolezza/Puzzleknecht"
COPYRIGHT = "2026 Gerhard Wanner"
CONTACT = {"contactFirstName": "Gerhard", "contactLastName": "Wanner", "contactEmail": "info@wanner-it.de"}
CATEGORIES = ("ENTERTAINMENT", "UTILITIES")
SCREENSHOT_TYPE = "APP_IPHONE_67"      # the 6.9" and 6.7" iPhones (1320 × 2868, 1290 × 2796)
TESTFLIGHT_GROUP = "Familie"
LOCALES = {"en": "en-US", "de": "de-DE"}
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}

# Age rating: every question "none" / "no" (expected result 4+). Only keys the API returns are sent.
AGE_NONE = ["alcoholTobaccoOrDrugUseOrReferences", "contests", "gamblingSimulated", "gunsOrOtherWeapons",
            "horrorOrFearThemes", "matureOrSuggestiveThemes", "medicalOrTreatmentInformation",
            "profanityOrCrudeHumor", "sexualContentGraphicAndNudity", "sexualContentOrNudity",
            "violenceCartoonOrFantasy", "violenceRealistic", "violenceRealisticProlongedGraphicOrSadistic"]
AGE_NO = ["gambling", "unrestrictedWebAccess", "lootBox", "messagingAndChat", "parentalControls", "ageAssurance",
          "userGeneratedContent", "advertising", "healthOrWellnessTopics", "socialMedia", "socialMediaAgeRestricted",
          "datingAndRelationships", "sharedLocation"]
AGE_SKIP = ("kidsAgeBand", "gracRatingClassificationNumber")   # no kids category; Korean game rating

for name in ("puzzleknecht.json", "creepsmash.json"):
    cfg_file = pathlib.Path("~/.appstoreconnect").expanduser() / name
    if cfg_file.exists():
        break
else:
    sys.exit("** no API key: ~/.appstoreconnect/puzzleknecht.json (or creepsmash.json) is missing")
cfg = json.loads(cfg_file.read_text())
KEY_FILE = pathlib.Path(os.path.expanduser(cfg["key_file"]))


# ---- API access (as in the CreepSmash tools) ------------------------------------------------------------
def b64(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(sig: bytes) -> bytes:
    """ECDSA signature from openssl (DER) to the raw r||s form JWT expects."""
    assert sig[0] == 0x30
    i = 2 if sig[1] < 0x80 else 3
    out = b""
    for _ in range(2):
        assert sig[i] == 0x02
        n = sig[i + 1]
        out += sig[i + 2:i + 2 + n].lstrip(b"\0").rjust(32, b"\0")
        i += 2 + n
    return out


_token = (None, 0)


def token() -> str:
    global _token
    if _token[0] and time.time() < _token[1] - 60:
        return _token[0]
    now = int(time.time())
    header = b64(json.dumps({"alg": "ES256", "kid": cfg["key_id"], "typ": "JWT"}).encode())
    claims = b64(json.dumps({"iss": cfg["issuer_id"], "iat": now, "exp": now + 1100,
                             "aud": "appstoreconnect-v1"}).encode())
    msg = f"{header}.{claims}".encode()
    sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(KEY_FILE)], input=msg,
                         capture_output=True, check=True).stdout
    _token = (f"{header}.{claims}.{b64(der_to_raw(sig))}", now + 1100)
    return _token[0]


class ApiError(Exception):
    pass


def request(method, path, body=None, attempt=1):
    req = urllib.request.Request(API + path if path.startswith("/") else path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            raw = r.read()
            return json.loads(raw) if raw else {}
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        if e.code >= 500 and attempt < 4:          # App Store Connect answers 500 now and then: try again
            time.sleep(3 * attempt)
            return request(method, path, body, attempt + 1)
        try:
            errors = json.loads(detail).get("errors", [])
            lines = []
            for x in errors:
                lines.append(f"{x.get('title', '')}: {x.get('detail', '')}")
                # Apple lists the actual reasons (e.g. a missing entry) under meta.associatedErrors
                for where, subs in (x.get("meta", {}).get("associatedErrors") or {}).items():
                    for sub in subs:
                        lines.append(f"    – {sub.get('detail') or sub.get('title') or sub.get('code')}")
            detail = "\n".join(lines) or detail
        except ValueError:
            pass
        raise ApiError(f"{method} {path.split('?')[0]}: HTTP {e.code} – {detail[:3000]}")


def call(method, path, body=None):
    """Stops the script on an error."""
    try:
        return request(method, path, body)
    except ApiError as e:
        sys.exit(f"** {e}")


def soft(method, path, body=None, what=""):
    """Reports an error and goes on (for steps that can also be done on the web)."""
    try:
        return request(method, path, body)
    except ApiError as e:
        print(f"  ! {what or path}: {e}")
        return None


def get_or_none(path):
    try:
        return request("GET", path)
    except ApiError:
        return None


def patch(kind, ident, attributes=None, relationships=None):
    data = {"type": kind, "id": ident}
    if attributes:
        data["attributes"] = attributes
    if relationships:
        data["relationships"] = relationships
    return call("PATCH", f"/v1/{kind}/{ident}", {"data": data})


def rel(kind, ident):
    return {"data": {"type": kind, "id": ident}}


# ---- what should be there ----------------------------------------------------------------------------
def texts():
    """{'en-US': {'subtitle': …, 'promotionalText': …, 'keywords': …, 'description': …}, 'de-DE': …, 'notes': …}"""
    keys = {"Subtitle": ("en-US", "subtitle"), "Promotional text": ("en-US", "promotionalText"),
            "Keywords": ("en-US", "keywords"), "Description": ("en-US", "description"),
            "Untertitel": ("de-DE", "subtitle"), "Werbetext": ("de-DE", "promotionalText"),
            "Schlüsselwörter": ("de-DE", "keywords"), "Beschreibung": ("de-DE", "description"),
            "What's new": ("en-US", "whatsNew"), "Neu in dieser Version": ("de-DE", "whatsNew")}
    out = {"en-US": {}, "de-DE": {}}
    for name, value in check.texts():
        if name == "Review notes":
            out["notes"] = value
        else:
            locale, key = keys[name]
            out[locale][key] = value
    return out


# ---- the app's parts in App Store Connect -------------------------------------------------------------
def find_app():
    apps = call("GET", f"/v1/apps?filter[bundleId]={BUNDLE_ID}")["data"]
    if not apps:
        sys.exit(f"** no app with bundle ID {BUNDLE_ID} in App Store Connect")
    return apps[0]


def state(version):
    return version["attributes"].get("appVersionState") or version["attributes"].get("appStoreState")


def find_version(aid, create=False):
    versions = call("GET", f"/v1/apps/{aid}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
    editable = [v for v in versions if state(v) in EDITABLE]
    if editable:
        v = editable[0]
        if v["attributes"]["versionString"] != VERSION and create:
            v = patch("appStoreVersions", v["id"], {"versionString": VERSION})["data"]
        return v
    if not create:
        return None
    return call("POST", "/v1/appStoreVersions", {"data": {
        "type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": VERSION},
        "relationships": {"app": rel("apps", aid)}}})["data"]


def find_app_info(aid):
    infos = call("GET", f"/v1/apps/{aid}/appInfos")["data"]
    for info in infos:
        state = info["attributes"].get("state") or info["attributes"].get("appStoreState")
        if state not in ("READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_INFO"):
            return info
    return infos[0]


def upsert_localization(collection, kind, parent_rel, locale, attributes):
    existing = {x["attributes"]["locale"]: x for x in call("GET", collection)["data"]}
    if locale in existing:
        changed = {k: v for k, v in attributes.items() if existing[locale]["attributes"].get(k) != v}
        if changed:
            patch(kind, existing[locale]["id"], changed)
        return existing[locale]["id"], bool(changed)
    r = call("POST", f"/v1/{kind}", {"data": {"type": kind, "attributes": {"locale": locale, **attributes},
                                              "relationships": parent_rel}})
    return r["data"]["id"], True


# ---- steps -------------------------------------------------------------------------------------------
def apply(app):
    aid = app["id"]
    t = texts()
    version = find_version(aid, create=True)
    vid = version["id"]
    print(f"▸ version {version['attributes']['versionString']} ({state(version)})")

    # app information: name, subtitle, privacy URL per language; categories
    info = find_app_info(aid)
    for locale in LOCALES.values():
        _, changed = upsert_localization(f"/v1/appInfos/{info['id']}/appInfoLocalizations", "appInfoLocalizations",
                                         {"appInfo": rel("appInfos", info["id"])}, locale,
                                         {"name": NAME, "subtitle": t[locale]["subtitle"],
                                          "privacyPolicyUrl": PRIVACY_URL})
        print(f"  {locale}: name, subtitle, privacy URL {'set' if changed else 'unchanged'}")
    patch("appInfos", info["id"], relationships={"primaryCategory": rel("appCategories", CATEGORIES[0]),
                                                 "secondaryCategory": rel("appCategories", CATEGORIES[1])})
    print(f"▸ categories {CATEGORIES[0].title()} / {CATEGORIES[1].title()}")

    # version texts per language
    for locale in LOCALES.values():
        _, changed = upsert_localization(
            f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations", "appStoreVersionLocalizations",
            {"appStoreVersion": rel("appStoreVersions", vid)}, locale,
            {"description": t[locale]["description"], "keywords": t[locale]["keywords"],
             "promotionalText": t[locale]["promotionalText"], "supportUrl": SUPPORT_URL,
             "marketingUrl": MARKETING_URL,
             # "What's new" is refused for the very first version of an app
             **({"whatsNew": t[locale]["whatsNew"]} if VERSION != "1.0" else {})})
        print(f"  {locale}: description, keywords, promotional text, what's new, URLs {'set' if changed else 'unchanged'}")
    if version["attributes"].get("copyright") != COPYRIGHT:
        patch("appStoreVersions", vid, {"copyright": COPYRIGHT})
    print(f"▸ copyright {COPYRIGHT}")

    # age rating
    decl = get_or_none(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    if decl and decl.get("data"):
        present = decl["data"]["attributes"]
        wanted = {k: "NONE" for k in AGE_NONE if k in present}
        wanted.update({k: False for k in AGE_NO if k in present})
        # Apple adds questions now and then: whatever the API asks for is answered with no / none
        for _ in range(8):
            try:
                request("PATCH", f"/v1/ageRatingDeclarations/{decl['data']['id']}",
                        {"data": {"type": "ageRatingDeclarations", "id": decl["data"]["id"], "attributes": wanted}})
                print(f"▸ age rating: {len(wanted)} answers none/no")
                break
            except ApiError as e:
                text = str(e)
                missing = re.search(r"attribute '(\w+)'", text)
                if missing and "must provide a value" in text and missing.group(1) not in wanted:
                    wanted[missing.group(1)] = False
                elif missing and missing.group(1) in wanted and wanted[missing.group(1)] is False:
                    wanted[missing.group(1)] = "NONE"     # an enum, not a yes/no question
                else:
                    print(f"  ! age rating: {e}")
                    break
        open_questions = [k for k, v in present.items() if v is None and k not in wanted and k not in AGE_SKIP
                          and not k.lower().endswith(("override", "overridev2", "url"))]
        if open_questions:
            print(f"  ! age rating questions not answered by the script (answer on the web): {', '.join(open_questions)}")
    else:
        print("  ! age rating: not found – answer the questionnaire on the web (everything none/no)")

    # review contact and notes; the phone number comes from TestFlight or another app of the team
    detail = get_or_none(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")
    detail = detail.get("data") if detail else None
    attrs = {**CONTACT, "demoAccountRequired": False, "notes": t["notes"]}
    phone = (detail or {}).get("attributes", {}).get("contactPhone") if detail else None
    if not phone:
        beta = get_or_none(f"/v1/apps/{aid}/betaAppReviewDetail")
        phone = beta and beta.get("data", {}).get("attributes", {}).get("contactPhone")
    if not phone:
        for other in call("GET", "/v1/apps?limit=20")["data"]:
            if other["id"] == aid:
                continue
            for v in call("GET", f"/v1/apps/{other['id']}/appStoreVersions?limit=1")["data"]:
                d = get_or_none(f"/v1/appStoreVersions/{v['id']}/appStoreReviewDetail")
                phone = d and d.get("data") and d["data"]["attributes"].get("contactPhone")
                if phone:
                    break
            if phone:
                break
    if phone:
        attrs["contactPhone"] = phone
    else:
        print("  ! no phone number found for the review contact – enter it on the web")
    if detail:
        patch("appStoreReviewDetails", detail["id"], attrs)
    else:
        call("POST", "/v1/appStoreReviewDetails", {"data": {"type": "appStoreReviewDetails", "attributes": attrs,
                                                            "relationships": {"appStoreVersion": rel("appStoreVersions", vid)}}})
    print("▸ review contact and notes set")

    # content rights: the sample motif is a public-domain painting (third-party content, rights cleared)
    if app["attributes"].get("contentRightsDeclaration") != "USES_THIRD_PARTY_CONTENT":
        soft("PATCH", f"/v1/apps/{aid}", {"data": {"type": "apps", "id": aid, "attributes": {
            "contentRightsDeclaration": "USES_THIRD_PARTY_CONTENT"}}}, "content rights")
    print("▸ content rights declared (public-domain sample motif)")

    set_price_free(aid)
    set_availability(aid)


def set_price_free(aid):
    schedule = get_or_none(f"/v1/apps/{aid}/appPriceSchedule?include=manualPrices")
    if schedule and schedule.get("included"):
        print("▸ price: already set (unchanged)")
        return
    points = call("GET", f"/v1/apps/{aid}/appPricePoints?filter[territory]=USA&limit=200")["data"]
    free = next((p for p in points if float(p["attributes"]["customerPrice"]) == 0), None)
    if not free:
        print("  ! price: no free price point found – set \"Free\" on the web")
        return
    r = soft("POST", "/v1/appPriceSchedules", {
        "data": {"type": "appPriceSchedules", "relationships": {
            "app": rel("apps", aid), "baseTerritory": rel("territories", "USA"),
            "manualPrices": {"data": [{"type": "appPrices", "id": "${free}"}]}}},
        "included": [{"type": "appPrices", "id": "${free}", "attributes": {"startDate": None},
                      "relationships": {"appPricePoint": rel("appPricePoints", free["id"])}}]}, "price")
    if r is not None:
        print("▸ price: free")


def set_availability(aid):
    existing = get_or_none(f"/v1/apps/{aid}/appAvailabilityV2")
    if existing and existing.get("data"):
        print("▸ availability: already set (unchanged)")
        return
    territories = call("GET", "/v1/territories?limit=200")["data"]
    refs = [{"type": "territoryAvailabilities", "id": f"${{{t['id']}}}"} for t in territories]
    included = [{"type": "territoryAvailabilities", "id": f"${{{t['id']}}}",
                 "attributes": {"available": True, "releaseDate": None, "preOrderEnabled": False},
                 "relationships": {"territory": rel("territories", t["id"])}} for t in territories]
    r = soft("POST", "/v2/appAvailabilities", {
        "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": True},
                 "relationships": {"app": rel("apps", aid), "territoryAvailabilities": {"data": refs}}},
        "included": included}, "availability")
    if r is not None:
        print(f"▸ availability: all {len(territories)} countries and regions")


def upload_screenshots(app):
    version = find_version(app["id"], create=True)
    locs = {x["attributes"]["locale"]: x["id"] for x in
            call("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]}
    for lang, locale in LOCALES.items():
        files = sorted((ROOT / "build/appstore" / lang / "iphone").glob("*.png"))
        if not files:
            print(f"  ! {locale}: no screenshots in build/appstore/{lang}/iphone – run tools/appstore/screenshots.sh")
            continue
        if locale not in locs:
            print(f"  ! {locale}: no version texts yet – run --apply first")
            continue
        sets = call("GET", f"/v1/appStoreVersionLocalizations/{locs[locale]}/appScreenshotSets")["data"]
        sset = next((s for s in sets if s["attributes"]["screenshotDisplayType"] == SCREENSHOT_TYPE), None)
        if sset is None:
            sset = call("POST", "/v1/appScreenshotSets", {"data": {
                "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": SCREENSHOT_TYPE},
                "relationships": {"appStoreVersionLocalization": rel("appStoreVersionLocalizations", locs[locale])}}})["data"]
        for old in call("GET", f"/v1/appScreenshotSets/{sset['id']}/appScreenshots")["data"]:
            call("DELETE", f"/v1/appScreenshots/{old['id']}")
        for f in files:
            data = f.read_bytes()
            shot = call("POST", "/v1/appScreenshots", {"data": {
                "type": "appScreenshots", "attributes": {"fileName": f.name, "fileSize": len(data)},
                "relationships": {"appScreenshotSet": rel("appScreenshotSets", sset["id"])}}})["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = data[op["offset"]:op["offset"] + op["length"]]
                req = urllib.request.Request(op["url"], method=op["method"], data=part,
                                             headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
                urllib.request.urlopen(req, timeout=120).read()
            patch("appScreenshots", shot["id"], {"uploaded": True,
                                                 "sourceFileChecksum": hashlib.md5(data).hexdigest()})
        print(f"▸ {locale}: {len(files)} screenshots uploaded")


def choose_build(app, number, family=False):
    aid = app["id"]
    # Apple stores each part of the build number as a number: "261203.0907" becomes "261203.907"
    number = ".".join(str(int(part)) for part in number.split("."))
    for _ in range(60):
        recent = call("GET", f"/v1/builds?filter[app]={aid}&sort=-uploadedDate&limit=20"
                             f"&include=preReleaseVersion")
        versions = {x["id"]: x["attributes"]["version"] for x in recent.get("included", [])
                    if x["type"] == "preReleaseVersions"}
        builds = [b for b in recent["data"] if b["attributes"]["version"] == number]
        if builds:
            train = versions.get(builds[0]["relationships"]["preReleaseVersion"]["data"]["id"])
            if train != VERSION:
                sys.exit(f"** build {number} belongs to version {train}, not {VERSION}")
        state = builds[0]["attributes"]["processingState"] if builds else "not there yet"
        print(f"▸ build {number}: {state}", flush=True)
        if state == "VALID":
            break
        if state in ("FAILED", "INVALID"):
            sys.exit("** the build cannot be used")
        time.sleep(30)
    else:
        sys.exit("** the build is still not processed – run the script again later")
    bid = builds[0]["id"]
    if builds[0]["attributes"].get("usesNonExemptEncryption") is None:
        patch("builds", bid, {"usesNonExemptEncryption": False})
    version = find_version(aid, create=True)
    call("PATCH", f"/v1/appStoreVersions/{version['id']}/relationships/build", rel("builds", bid))
    print(f"▸ build {number} chosen for version {version['attributes']['versionString']}")
    # TestFlight: to the family only on request (the family uses the App Store version)
    if not family:
        return
    group = next((g for g in call("GET", f"/v1/apps/{aid}/betaGroups")["data"]
                  if g["attributes"]["name"] == TESTFLIGHT_GROUP), None)
    if group and not group["attributes"].get("isInternalGroup"):
        soft("POST", f"/v1/betaGroups/{group['id']}/relationships/builds",
             {"data": [{"type": "builds", "id": bid}]}, "TestFlight group")
        submitted = get_or_none(f"/v1/builds/{bid}/betaAppReviewSubmission")
        if not (submitted and submitted.get("data")):
            soft("POST", "/v1/betaAppReviewSubmissions", {"data": {
                "type": "betaAppReviewSubmissions", "relationships": {"build": rel("builds", bid)}}}, "beta review")
        print(f"▸ build {number} also in the TestFlight group {TESTFLIGHT_GROUP}")


def status(app):
    """Prints what is set and what is missing; returns the list of missing items."""
    aid = app["id"]
    missing = []
    print(f"▸ app {app['attributes']['name']} ({app['attributes']['bundleId']}), "
          f"primary language {app['attributes'].get('primaryLocale')}")
    version = find_version(aid)
    if not version:
        print("  no editable App Store version (already submitted?)")
        return ["version"]
    vid = version["id"]
    print(f"▸ version {version['attributes']['versionString']}: {state(version)}")
    locs = {x["attributes"]["locale"]: x for x in
            call("GET", f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations")["data"]}
    for locale in LOCALES.values():
        loc = locs.get(locale)
        if not loc or not loc["attributes"].get("description"):
            print(f"  {locale}: texts missing"); missing.append(f"texts {locale}")
            continue
        sets = call("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]
        n = 0
        for s in sets:
            if s["attributes"]["screenshotDisplayType"] == SCREENSHOT_TYPE:
                n = len(call("GET", f"/v1/appScreenshotSets/{s['id']}/appScreenshots")["data"])
        print(f"  {locale}: texts ok (\"{loc['attributes']['description'][:45]}…\"), {n} screenshots (6.9\")")
        if n == 0:
            missing.append(f"screenshots {locale}")
    build = get_or_none(f"/v1/appStoreVersions/{vid}/build")
    if build and build.get("data"):
        print(f"▸ build {build['data']['attributes']['version']} chosen")
    else:
        print("▸ no build chosen"); missing.append("build")
    detail = get_or_none(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail")
    phone = detail and detail.get("data") and detail["data"]["attributes"].get("contactPhone")
    print(f"▸ review contact: {'ok' if phone else 'missing'}")
    if not phone:
        missing.append("review contact")
    schedule = get_or_none(f"/v1/apps/{aid}/appPriceSchedule?include=manualPrices")
    has_price = bool(schedule and schedule.get("included"))
    price = ""
    if has_price:
        sid = schedule["data"]["id"]
        prices = get_or_none(f"/v1/appPriceSchedules/{sid}/manualPrices?include=appPricePoint&filter[territory]=USA")
        points = [x for x in (prices or {}).get("included", []) if x["type"] == "appPricePoints"]
        if points:
            value = float(points[0]["attributes"]["customerPrice"])
            price = " (free)" if value == 0 else f" (US$ {value:.2f} – not free!)"
    print(f"▸ price: {'set' + price if has_price else 'missing'}")
    info = find_app_info(aid)
    decl = get_or_none(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")
    unanswered = [k for k, v in (decl or {}).get("data", {}).get("attributes", {}).items()
                  if v is None and k not in AGE_SKIP and not k.lower().endswith(("override", "overridev2", "url"))]
    print(f"▸ age rating: {'complete' if not unanswered else 'open: ' + ', '.join(unanswered)}")
    if unanswered:
        missing.append("age rating")
    if not has_price:
        missing.append("price")
    print("▸ App Privacy: cannot be read through the API – check on the web that it says \"Data Not Collected\"")
    return missing


def submit(app):
    missing = status(app)
    if missing:
        sys.exit(f"** not ready: {', '.join(missing)}")
    answer = input("App Privacy on the web filled in and published (\"Data Not Collected\")? Submit now? [y/N] ")
    if answer.strip().lower() not in ("y", "yes", "j", "ja"):
        sys.exit("not submitted")
    aid = app["id"]
    version = find_version(aid)
    open_subs = call("GET", f"/v1/reviewSubmissions?filter[app]={aid}&filter[platform]=IOS"
                            f"&filter[state]=READY_FOR_REVIEW")["data"]
    sub = open_subs[0] if open_subs else call("POST", "/v1/reviewSubmissions", {"data": {
        "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
        "relationships": {"app": rel("apps", aid)}}})["data"]
    items = call("GET", f"/v1/reviewSubmissions/{sub['id']}/items")["data"]
    if not items:
        call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": rel("reviewSubmissions", sub["id"]),
            "appStoreVersion": rel("appStoreVersions", version["id"])}}})
    patch("reviewSubmissions", sub["id"], {"submitted": True})
    print("▸ submitted for App Review. Apple usually answers within one or two days (mail and App Store Connect).")


def main():
    args = sys.argv[1:]
    app = find_app()
    if "--apply" in args:
        apply(app)
        app = find_app()
    if "--screenshots" in args:
        upload_screenshots(app)
    if "--build" in args:
        i = args.index("--build")
        if i + 1 >= len(args):
            sys.exit("** --build needs the build number, e.g. --build 261201.1530")
        number = args[i + 1]
        if number == "last":      # written by release.sh after a successful upload
            last = ROOT / "build/last-build"
            if not last.exists():
                sys.exit("** no upload from release.sh to use – run tools/appstore/release.sh first")
            number = last.read_text().strip()
        choose_build(app, number, family="--family" in args)
    if "--submit" in args:
        submit(app)
    elif not args or args == ["--check"]:
        missing = status(app)
        print("▸ missing: " + (", ".join(missing) if missing else "nothing (App Privacy: see above)"))


if __name__ == "__main__":
    main()
