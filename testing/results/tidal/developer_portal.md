# TIDAL developer portal, 14.10.2026 (Marko's account, set up from his Chrome)

- Marko accepted TIDAL's Developer Terms himself.
- His developer account had **no apps**: client `Etv8AkwIcduV4SYO` (used 8.10.2026) belongs to another login and is not visible here.
- New app created: **DJ Mantra** — tier shown: **"Third party"**.
- **Client ID: `JjTAmDVohiV7GgOL`** (public).
- Client secret: exists. Not in this repo, never sent. Kept only on Marko's Mac in `~/Downloads/API/tidal-djmantra-app.txt` (he points the cloud session to it himself).
- Redirect URIs: `http://localhost:8765/tidal-callback`
- Allowed scopes (saved): collection.read, collection.write, entitlements.read, playlists.read, **playlists.write**, recommendations.read, search.read, user.read. (Not enabled: playback, search.write.)
- Rate limits / extended or partner access: nothing shown on the app's Overview or Settings (only Client Credentials + Details/OAuth/Scopes/Danger zone).

## 12.12.2026: scope "playback" switched on, test with the paid account
Marko ticked every scope (playback, search.write added) and the session pressed Save. `tools/tidal/tidal_playback_check.py`,
logged in as the account with the Individual plan: the token carries `playback`; `GET /v2/trackManifests/{id}` (manifestType HLS
and MPEG_DASH, usage PLAYBACK) answers 200 with `trackPresentation: PREVIEW`, `previewReason: FULL_REQUIRES_HIGHER_ACCESS_TIER`.
In October the reason was FULL_REQUIRES_SUBSCRIPTION: the subscription is now seen, the stop is the APP's tier ("Third party").
Full tracks need TIDAL to raise the app's access tier (their partner programme); nothing on the dashboard switches it.
`/userEntitlements/me` is still 404.
