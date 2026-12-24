# Product

<!-- impeccable:product-schema 1 -->

## Platform

android

## Users

Other geocachers on an Android phone with a free geocaching.com account, out in the field or planning at home, who want to see what caches are nearby without the official app. They already have an account and use the real website; they are not looking for a second identity or a separate community.

## Product Purpose

An unofficial Android client for geocaching.com. The user signs in once in the site's own web page, then sees the caches around them as pins on a map, opens one for its name, type, distance, details and logs, and searches for places.

Success: from cold start to "what is around me" in seconds, on a free account, with the cache facts the site itself reports.

## Positioning

It runs on the real geocaching.com session, not a wrapper around an official-API key, and it needs no premium membership. What a neighbouring client could not truthfully copy: the same account, the same cache data, on a map built for looking around rather than for logging a find.

## Operating Context

- Used outdoors, often with weak or no signal, one-handed, phone held next to a cache.
- One geocaching.com account on one device. No sync, no multi-account.
- Sign-in happens inside the real site in a WebView; the app keeps that session and sends the user back to sign-in when it expires.
- Map tiles are OpenFreeMap vector tiles, with OpenMapTiles and OpenStreetMap attribution. Attribution and the ODbL credit are a licence obligation, not decoration.
- Distributable to the public through Google Play, built per-ABI for the phone it runs on.

## Capabilities and Constraints

Confirmed today: web sign-in with automatic session capture; nearby-cache map with clustering, filters and Map/List switch; pin card; cache details with description, logs and images; place search; account Found, DNF and Owned lists; found/DNF status badges; cache logging with rich text, photos and trackables; log editing; Premium-only cache markers and locked details; settings and themes; About and licences; Android only.

Confirmed next: none.

Constraints:

- The write paths are the site's cache logging and log editing endpoints. No other writes to the site.
- No premium features required; premium-only caches appear with a marker, and their details stay locked for Basic accounts.
- No ads, no tracking, no analytics, no accounts of our own.
- Free, with no monetization.
- Access is the unofficial website endpoints, as shipped now. This is a real risk accepted by the owner: endpoints can change without notice, and Groundspeak can object to the app.
- Flutter app, Android APKs split per ABI.

Undecided: privacy policy and store listing content, developer identity for the Play listing, and what happens if Groundspeak asks the app to stop.

## Brand Commitments

- Name: Kitko (app and package name).
- Explicitly unofficial and not affiliated with or endorsed by Groundspeak, Inc. This must stay visible where it matters, not buried.
- Map attribution stays on the map, with the full OpenFreeMap, OpenMapTiles and ODbL copyright links in About.
- Voice: plain, factual, no hype. The app reports what the site reports.

## Evidence on Hand

- No users, testimonials, press, benchmarks or pricing exist; future work must not invent them.

## Product Principles

1. Use the user's real account, never a parallel one.
2. Show the site's truth unchanged; never fabricate cache data, logs or numbers.
3. A free account is the baseline; premium gains nothing and loses nothing.
4. Nothing about the user leaves the device: no ads, no tracking, no server of ours.
5. Say plainly that this is unofficial, and keep the data licences honoured.
