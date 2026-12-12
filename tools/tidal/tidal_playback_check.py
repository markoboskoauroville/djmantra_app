#!/usr/bin/env python3
"""DJ Mantra: does TIDAL give this app FULL tracks now that the scope "playback" is on? (12.12.2026)

Logs in (official OAuth PKCE, browser), asks /v2/trackManifests/{id} for a few tracks and prints only what kind of
answer came back (FULL or PREVIEW, formats, DRM), never the token and never a stream address.
Usage: python3 tools/tidal/tidal_playback_check.py [--browser Firefox]
"""
import json, os, secrets, subprocess, sys, urllib.parse
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import tidal_check as tc

CLIENT_ID = "JjTAmDVohiV7GgOL"   # public id of the app "DJ Mantra" on developer.tidal.com
SCOPES = "collection.read entitlements.read playback playlists.read search.read user.read"
PORT = 8765

def main():
    browser = sys.argv[sys.argv.index("--browser") + 1] if "--browser" in sys.argv else "Firefox"
    redirect = f"http://localhost:{PORT}/tidal-callback"
    verifier, challenge = tc.pkce_pair(); state = secrets.token_urlsafe(16)
    login = tc.LOGIN_URL + "?" + urllib.parse.urlencode({"response_type": "code", "client_id": CLIENT_ID, "redirect_uri": redirect,
        "scope": SCOPES, "code_challenge_method": "S256", "code_challenge": challenge, "state": state})
    subprocess.Popen(["open", "-a", browser, login])
    print("WAITING for Authorize in", browser, flush=True)
    code = tc.wait_for_code(PORT, state, timeout=540)
    token = tc.post_form(tc.TOKEN_URL, {"client_id": CLIENT_ID, "code": code, "code_verifier": verifier,
        "grant_type": "authorization_code", "redirect_uri": redirect, "scope": SCOPES})
    print("GRANTED:", token.get("scope", ""), flush=True)
    api = tc.Api(token["access_token"]); del token
    st, me = api.get("/users/me"); country = (me.get("data", {}).get("attributes", {}) or {}).get("country", "HR")
    print("users/me", st, "country", country)
    for p in ("/userEntitlements/me",):
        st, b = api.get(p); print(p, st, json.dumps((b.get("data", {}) or {}).get("attributes", b.get("errors", {})))[:300])
    st, s = api.get("/searchResults", {"filter[query]": "Daft Punk Around the World", "countryCode": country, "include": "tracks"})
    ids = [r["id"] for r in s.get("included", []) if r.get("type") == "tracks"][:3]
    if not ids:
        print("search body", json.dumps(s)[:400])
        ids = ["251380837", "5756235"]
    print("search", st, ids)
    variants = [{}, {"manifestType": "HLS", "formats": "HEAACV1,AACLC,FLAC", "uriScheme": "HTTPS", "usage": "PLAYBACK", "adaptive": "true"},
                {"manifestType": "MPEG_DASH", "formats": "HEAACV1,AACLC,FLAC,FLAC_HIRES", "uriScheme": "DATA", "usage": "PLAYBACK", "adaptive": "false"}]
    for tid in ids[:2]:
        for v in variants:
            st, m = api.get("/trackManifests/" + tid, v)
            a = dict((m.get("data", {}) or {}).get("attributes", {}) or {})
            for k in list(a):
                if isinstance(a[k], str) and len(a[k]) > 60: a[k] = f"<{len(a[k])} chars>"
            print("manifest", tid, "params" if v else "plain", st, json.dumps(a)[:500] if a else json.dumps(m.get("errors", m))[:400])

if __name__ == "__main__": main()
