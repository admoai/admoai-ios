# Admoai iOS SDK


The AdMoai iOS SDK is a lightweight wrapper around the Decision Engine API, enabling iOS applications to request, render, and track native and video advertisements with advanced targeting capabilities.

[![Swift Package Manager](https://img.shields.io/badge/SPM-compatible-brightgreen.svg)](https://swift.org/package-manager/)
[![Platform](https://img.shields.io/badge/platform-iOS%2014%2B%20%7C%20macOS%2011%2B-blue.svg)](https://developer.apple.com)
[![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)](https://swift.org)
[![Conventional Commits](https://img.shields.io/badge/Conventional%20Commits-1.0.0-yellow.svg)](https://conventionalcommits.org)



## Features

- **Native Ads** – Multiple template types (wide, image+text, text-only, carousel)
- **Admoai standard formats** – Native Display, Carousel, Tap-to-expand, Branded Assets, Standard Video
  and Sponsored Pin Locations, plus templates based on a standard. Read
  [Admoai standard formats](#admoai-standard-formats): the SDK draws none of them, and it never
  fires a beacon on its own (one exception: the form of a
  [Lead Generation](#lead-generation-forms) ad fires its own events)
- **Video Ads** – JSON, VAST Tag, and VAST XML delivery methods
- **Journey Ads** – Single-advertiser experiences spanning a session. Read
  [Journey Ads](#journey-ads) before integrating: it is the one feature that
  requires the same `sessionId` on **every** call
- **Sponsored Pin Locations** – Promote an advertiser's real places as pins on your map.
  Read [Sponsored Pin Locations](#sponsored-pin-locations) before integrating: the SDK
  renders nothing and never infers that a pin was seen, so the measurement contract is
  yours to honour
- **Lead Generation forms** – A native creative whose tap opens a hosted form inside your app.
  Read [Lead Generation forms](#lead-generation-forms): the app never sees the answers
- **Preference Collector surveys** – A native creative whose tap opens a short hosted survey inside your app.
  Read [Preference Collector surveys](#preference-collector-surveys): declare surveys first
- **Save to Wallet** – A native creative whose tap leads to a pass for the viewer's phone wallet, with no
  wallet code in your app. Read [Save to Wallet](#save-to-wallet): declare it first
- **Rich Targeting** – Geo, location, and custom key-value targeting
- **Format Filter** – Request native-only, video-only, or any format
- **User Consent** – GDPR compliance with consent management
- **Event Tracking** – Impressions, clicks, video quartiles, Carousel slide views and swipes (manual and automatic), and custom events
- **SwiftUI Ready** – Native Swift async/await integration
- **Per-Request Control** – Override user/device data collection per request

## Requirements

- **iOS** 14.0+
- **Swift** 5.9+
- **Xcode** 15.0+

## Installation

### Swift Package Manager

#### Using Xcode UI

In Xcode, go to File > Add Package Dependencies, enter `https://github.com/admoai/admoai-ios.git` in the search field, select version, and click "Add Package".

#### Using Package.swift

Add the following dependency to your `Package.swift`:

<!-- x-release-please-start-version -->
```swift
dependencies: [
    .package(url: "https://github.com/admoai/admoai-ios.git", from: "1.13.1")
]
```
<!-- x-release-please-end-version -->

Then run `swift package resolve` to download and integrate the package.

---

## Quick Start

### 1. Initialize the SDK

```swift

// Initialize SDK with base URL and optional configurations
let config = SDKConfig(
    baseUrl: "https://api.admoai.com",
    apiVersion: "2025-11-01",        // Recommended: gates Journey Ads, video, POI targeting and more
    defaultLanguage: "en"            // Optional: default language for requests
)

var sdk = AdMoai(config: config)
```

### 2. Configure User Settings (Optional)

```swift
sdk.setUserConfig(
    id: "user_123",
    ip: "203.0.113.1",
    timezone: TimeZone.current.identifier,
    consent: User.Consent(gdpr: true)
)

// Device and app info are auto-populated by default
// You can also manually configure them:
sdk.setDeviceConfig(model: "iPhone", os: "iOS", osVersion: "17.0")
sdk.setAppConfig(name: "MyApp", version: "1.0.0")
```

### 3. Build and Send a Request

```swift
let request = sdk.createRequestBuilder()
    .addPlacement(key: "home", format: .native)
    .addPlacement(key: "promotions", format: .video)
    .addGeoTargeting(2643743)  // London
    .addCustomTargeting(key: "category", value: "news")
    .build()

// Request ads (async/await)
let response = try await sdk.requestAds(request)

response.body.data?.forEach { adData in
    adData.creatives?.forEach { creative in
        // Render creative
    }
}
```

### Audience signals

Audience signals describe the viewer (who they are) and the device (what they hold) in a
standard shape every AdMoai workspace understands, so advertisers can target them and reports
can group them. Use the typed helpers below instead of hand-written custom keys: they can only
produce values the engine accepts.

**Requirements**

- **Decision version:** Standard values are validated and matched on every decision version.
  Reporting by audience (the audience recorded with each tracking event) requires
  `SDKConfig(baseUrl: ..., apiVersion: "2025-11-01")`.
- **Workspace:** AdMoai must enable audience signals for your workspace first. Until then:
  - the engine refuses the typed Standard keys (`age_group`, `gender`, … and `publisher_segments`)
    with `422` / `10028`, so do not call their setters yet;
  - it refuses any device field it does not know yet with `400` / `10009`, and the whole request
    then gets no ads. So send no device fields: do not call `setDeviceCarrier`, do not enable
    category collection, and do not call `setDeviceCategory` (see below).
- **Refusals:** both arrive as a thrown `APIError` that carries the engine's code (see
  [Reading an error code](#reading-an-error-code)).

#### Standard signals

One setter per signal on `DecisionRequestBuilder`. Each takes an enum from `AudienceSignals`, whose
raw values are the wire strings. `nil` removes only that signal, and the last call for a key wins
(also against `addCustomTargeting` with the same key).

| Setter | Wire key | Values (`case` → wire) |
|---|---|---|
| `setAgeGroup` | `age_group` | `under18` → `under_18`, `age18To24` → `18_24` … `age55To64` → `55_64`, `age65Plus` → `65_plus` |
| `setGender` | `gender` | `female`, `male`, `other`, `preferNotToSay` → `prefer_not_to_say` |
| `setAccountType` | `account_type` | `personal`, `business`, `family`, `student`, `other` |
| `setSubscriptionStatus` | `subscription_status` | `noSubscription` → `none`, `trial`, `active`, `paused`, `expired` |
| `setAccountTenure` | `account_tenure` | `days0To30` → `0_30d`, `days31To90` → `31_90d`, `days91To365` → `91_365d`, `days366Plus` → `366d_plus` |
| `setActivityFrequency30d` | `activity_frequency_30d` | `zero` → `0`, `times1To2` → `1_2`, `times3To9` → `3_9`, `times10Plus` → `10_plus` |
| `setLastActivityRecency` | `last_activity_recency` | `never`, `days0To7` → `0_7d`, `days8To30` → `8_30d`, `days31To90` → `31_90d`, `days91Plus` → `91d_plus` |

`AudienceSignals.Key` lists the eight wire keys, and every enum is `CaseIterable`.

```swift
let request = sdk.createRequestBuilder()
    .addPlacement(key: "home")
    .setAgeGroup(.age25To34)
    .setSubscriptionStatus(.noSubscription)   // sent as "none"
    .setActivityFrequency30d(.zero)               // sent as the string "0"
    .build()
```

```json
"targeting": { "custom": [
  { "key": "age_group", "value": "25_34" },
  { "key": "subscription_status", "value": "none" },
  { "key": "activity_frequency_30d", "value": "0" }
] }
```

#### What each value means

Compute every value from facts your app already holds about the viewer. Neither the SDK nor the
engine derives one value from another. **When you do not know a value, do not set it**: an
absent signal is correct, and a guessed one misleads advertisers and reports.

| Signal | Meaning |
|---|---|
| `age_group` | Age in completed years at the time of the request. `under18` is below 18, each numbered bucket includes both its end ages, and `age65Plus` starts at 65. Unknown age: leave it unset. |
| `gender` | The value the viewer stated in their profile. `other` is a stated gender outside `female` and `male`. `preferNotToSay` is a choice the viewer recorded, never a default for missing data. An app that already sends `gender` through `addCustomTargeting` may keep sending `non-binary`, `non_binary` or `nonbinary`: the engine reads these three spellings as `other` (targeting and reporting). The enum offers only the four values. |
| `account_type` | The type of the profile in use (not every membership the viewer holds). `other` is a known type outside the four named ones. |
| `subscription_status` | The one relevant current subscription or pass. `noSubscription` (`none`) means you know the viewer has no current or previous relevant subscription. Leave it unset only when the state is unknown, or when several subscriptions apply and none of them is the relevant one (a segment can carry those). |
| `account_tenure` | The age of the viewer's account with your service, not the age of the app installation. |
| `activity_frequency_30d` | Completed activities in the 30 × 24 hours before the request. An activity is one completed use of your service: a ride, a parking session, a ticket, a rental. A booking, a cancelled or a failed use does not count. `zero` (`"0"`) means you know there were none. |
| `last_activity_recency` | Elapsed days since the latest completed activity. `never` means you know the viewer has never completed one. |

- **Elapsed days** count completed 24-hour periods between two UTC instants,
  `floor(seconds / 86400)`, so day 0 starts at the instant the account was created or the activity
  was completed. A negative or unknown duration is not day 0: leave the signal unset.
- **Device carrier and category are not targetable in V1.** Advertisers cannot target them yet.

#### Publisher segments

Your own audience segments, registered by your ad-ops team in the AdMoai platform, sent by code.

```swift
let builder = try sdk.createRequestBuilder()
    .addPlacement(key: "home")
    .setPublisherSegments(["airport_commuter", "high_value", "airport_commuter"])
```

```json
"targeting": { "custom": [
  { "key": "publisher_segments", "value": ["airport_commuter", "high_value"] }
] }
```

- **Set:** always sent as an array, even for one code; duplicates are dropped (first occurrence
  kept). Codes are sent verbatim: no trimming, no case change.
- **Replace:** calling it again replaces the whole list (the last call wins).
- **Clear:** `setPublisherSegments(nil)` or `setPublisherSegments([])` removes the entry.
- **Checked on the device:** a code must fully match `^[a-zA-Z0-9_]+$`. A blank, padded or
  invalid code throws `SDKError.invalidPublisherSegment` and the builder keeps its previous
  segments; nothing is dropped silently.
- **Checked by AdMoai:** a code must be registered in your workspace; registered codes are at most
  32 characters, so a longer code is never accepted. A request carries at most **20** codes.
  Archived codes are still accepted. The engine refuses the whole request with `422`, surfaced as
  `APIError.validationError`, whose `[AdMoaiError]` contains the `code`:

  | Code | When |
  |---|---|
  | `10029` | a code that is not registered in your workspace, or not a valid code |
  | `10030` | `publisher_segments` sent as a single string instead of a list (or a list for a single-value signal) |
  | `10073` | the same code twice in one request (the helper removes duplicates, so only a hand-built custom array can hit it) |
  | `10076` | more than 20 codes |

#### Device carrier

iOS never collects the carrier: Apple's CoreTelephony returns static, home-provider values on
modern iOS. Your app can state it:

```swift
sdk.setDeviceCarrier("Example Mobile")   // trimmed; nil removes it
```

```json
"device": { ..., "carrier": "Example Mobile" }
```

The carrier is the name of the mobile operator the device's data subscription is registered on
right now, as the operator displays it. It is not the Wi-Fi provider, not the home SIM's brand while
roaming, and not a country. If you do not know it reliably, do not set it.

A blank value or a placeholder (`--`, `unknown`, `wifi`, `wi-fi`, any case) is treated as absent,
so `sdk.setDeviceCarrier("wifi")` sends no `carrier`.

#### Device category

`phone`, `tablet` or `other`. `other` is a device known to be neither a phone nor a tablet (a Mac,
a TV, a headset), never "unknown": when the class is not known, send no category.
**Nothing is sent unless your app opts in or states it**, so an app that only upgrades the SDK
sends exactly what it sent before (a workspace without audience signals refuses `device.category`).

Opt in to automatic collection, here on an iPhone:

```swift
sdk.enableDeviceCategoryCollection()
```

```json
"device": { ..., "category": "phone" }
```

Or state it yourself; a manual value always wins:

```swift
sdk.setDeviceCategory(.tablet)
```

```json
"device": { ..., "category": "tablet" }
```

`sdk.setDeviceCategory(nil)` removes it: the `device` object carries no `category`.

- **Collected (opt-in):** phone idiom → `phone`; pad idiom → `tablet`; Mac (including iOS and Mac
  Catalyst apps running on a Mac), TV, CarPlay and Vision → `other`; absent when the platform
  cannot classify the device. An iPhone-only app running on an iPad reports `phone`. The platform
  is read once per process.
- **Manual:** `setDeviceCategory(_:)` works with or without collection and wins over the
  collected value.
- **Absent:** `setDeviceCategory(nil)` sends no category, and the collected one does not come back
  until `resetDeviceConfig()`.
- **Clear and reset:** `clearDeviceConfig()` clears every device field, including the manual
  carrier and category, and pauses collection. `resetDeviceConfig()` restores the system values
  and discards the manual ones, collecting the category again only if your app enabled it.
- `disableDeviceCollection()` on a request omits the whole `device` object, carrier and category
  included.

#### Reading an error code

When the engine refuses a request, `requestAds` throws an `APIError` that carries the engine's
codes and messages as `[AdMoaiError]`:

- **`422`:** `APIError.validationError(errors)`, for example `10028` (a Standard key on a workspace
  without audience signals) or the segment codes above.
- **Every other `4xx` from the engine** (`400`, `404`, `405`, `410`, `429`; the engine always sends
  its error body): `APIError.requestRejected(status:errors:)`, for example `400` with `10009` (a
  field the engine does not know, such as a device field on a workspace without audience
  signals).
- **A `4xx` without the engine's error body**, for example from a proxy or a CDN:
  `APIError.clientError(_:)` or `APIError.unexpectedStatusCode(_:)`.

`error.engineErrors` reads the codes from either refusal, and is empty for every other error.
`error.httpStatus` gives the HTTP status whichever case carries it, so one check covers both:

```swift
do {
    let response = try await sdk.requestAds(request)
    // render response
} catch let error as APIError {
    for refusal in error.engineErrors {
        print(refusal.code, refusal.message)   // e.g. 10009 The body contains an unknown field ...
    }
    if error.httpStatus == 429 { backOff() }
}
```

**Upgrading from 1.9.0.** Before 1.10.0, every engine `4xx` other than `422` arrived as
`clientError(_:)`; it now arrives as `requestRejected(status:errors:)`, and `clientError` is left
for a `4xx` without the engine's body. Move code that matched those statuses, and add the new case
to any `switch` over `APIError` that has no `default`:

```swift
switch error {
case .requestRejected(429, _), .clientError(.tooManyRequests): backOff()
case .requestRejected(410, _), .clientError(.gone): stopRequesting()
// ...
default: break
}
```

### 4. Extract Content

```swift
let headline = creative.contents.getContent(key: "headline")?.value.description
let posterImage = creative.contents.getContent(key: "poster_image")?.value.description
let videoAsset = creative.contents.getContent(key: "video_asset")?.value.description
```

### 5. Track Events

```swift
// Impressions
sdk.fireImpression(tracking: creative.tracking)

// Clicks
sdk.fireClick(tracking: creative.tracking)

// Video quartiles
sdk.fireVideoEvent(tracking: creative.tracking, key: "start")           // 0%
sdk.fireVideoEvent(tracking: creative.tracking, key: "first_quartile")  // 25%
sdk.fireVideoEvent(tracking: creative.tracking, key: "midpoint")        // 50%
sdk.fireVideoEvent(tracking: creative.tracking, key: "third_quartile")  // 75%
sdk.fireVideoEvent(tracking: creative.tracking, key: "complete")        // 98%
sdk.fireVideoEvent(tracking: creative.tracking, key: "skip")            // on skip

// Custom events
sdk.fireCustomEvent(tracking: creative.tracking, key: "companionOpened")
```

The SDK never fires anything on its own — every beacon above fires only when you call it. The one exception is
the form of a [Lead Generation](#lead-generation-forms) ad: the SDK fires its form open, form start and Website
click events from the URLs the form's activation lists.

### 6. Clean Up on Logout

```swift
sdk.clearUserConfig()
sdk.clearDeviceConfig()
sdk.clearAppConfig()
```

---

## Configuration Reference

### SDKConfig

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `baseUrl` | String | Required | Decision Engine API endpoint |
| `apiVersion` | String? | `nil` | Engine API version. `"2025-11-01"` gates Journey Ads, video ads, POI / destination targeting, mid-flight campaign changes, Open Measurement, the format filter and Lead Generation forms (the response's `interactiveExperience`) |
| `defaultLanguage` | String? | `nil` | Default language for requests |
| `logger` | Logger | SDK default | Custom logger instance |
| `sessionConfiguration` | URLSessionConfiguration | SDK default | Custom URL session configuration |

### Format

| Value | Description |
|-------|-------------|
| `.native` | Request native ads only |
| `.video` | Request video ads only |
| `nil` | Request any format (default, recommended) |

> **Note**: Format filter requires `apiVersion = "2025-11-01"` or later.

---

## API version

`apiVersion` in `SDKConfig` chooses which version of the decision API answers your app. It is
optional. When you set it, the SDK sends it as a version header with every request; when you do not,
the SDK sends no version and the engine answers with its default version.

**From 4 January 2027 the default version is `2025-11-01`.** An app that sets no `apiVersion` then
gets what an app that sets `2025-11-01` gets.

| What your app sets | What answers it |
|---|---|
| `apiVersion` `"2025-11-01"` (recommended) | `2025-11-01`, as before |
| `apiVersion` `"2025-01-01"` | `2025-01-01`, as before, until that version is retired. A retired version answers HTTP 410, so plan to move to `2025-11-01` |
| no `apiVersion` | `2025-11-01` from 4 January 2027; `2025-01-01` before |

Setting `"2025-11-01"` is still the safest choice: your app keeps the same answers whatever the
default is.

### What changes for an app that sets no `apiVersion`

From 4 January 2027 such an app can see these differences:

- **A placement asked without `format` can be answered by any format.** Before, it got native ads
  only. Now it can get a video (JSON, VAST tag or VAST XML), a Carousel or another Admoai standard
  format. Lead Generation forms and Preference Collector surveys still come only to an app that
  declares it can open them. If your app renders native ads only, ask for native, as in the example
  below.
- **A Carousel comes with its slides**, as one `group` content entry with tracking for each slide
  (see [Carousel](#carousel)). Before, it came without its slides, or not at all.
- **A Sponsored Pin ad needs a distance search.** A request with no distance search gets no Sponsored
  Pin ad: another ad can win the slot, or no ad comes back. A request with one gets the campaign's
  pins (see [Sponsored Pin Locations](#sponsored-pin-locations)).
- **Destination and point-of-interest targeting apply.** An ad targeted only by a destination or a
  point of interest serves only to requests that match it. Before, it served to every request.
- **An ad whose third-party trackers cannot be used is not served,** and its slot comes back empty.
  The trackers of an ad that is served are fired by the SDK for you (see
  [Third-party Event Trackers](#third-party-event-trackers-automatic)).
- **A malformed destination or distance in the targeting is refused** with HTTP 422, so the call
  returns an error instead of ads. Before, both were ignored.
- **A request with a `sessionId` can be answered by a Journey Ad**, or get no ad (see
  [Journey Ads](#journey-ads)). A request without one is not affected.
- **Responses carry more fields**, such as `delivery`, `vast`, video tracking events, third-party
  trackers and more metadata. The SDK reads them; your app needs no change.

Example: pin the version, and ask for native ads on a placement that renders only native ads.

```swift
let config = SDKConfig(
    baseUrl: "https://api.admoai.com",
    apiVersion: "2025-11-01"         // the same answers before and after 4 January 2027
)
var sdk = AdMoai(config: config)

let request = sdk.createRequestBuilder()
    .addPlacement(key: "home", format: .native)   // native only: no video, no Carousel
    .build()
```

---

## Video Ad Support

The SDK supports three video delivery methods:

| Delivery | Response Field | Tracking |
|----------|----------------|----------|
| **JSON** | `video_asset` content key | SDK methods (`fireVideoEvent`) |
| **VAST Tag** | `vast.tagUrl` | IMA SDK automatic or manual HTTP |
| **VAST XML** | `vast.xmlBase64` | Manual HTTP GET |

### Detecting Video Ads

```swift
// Check delivery method
let isVideo = creative.delivery == "json" || 
              creative.delivery == "vast_tag" || 
              creative.delivery == "vast_xml"

// Or use helper methods
creative.isJsonDelivery()
creative.isVastTagDelivery()
creative.isVastXmlDelivery()

// Get video URL (JSON delivery)
let videoUrl = creative.contents.getContent(key: "video_asset")?.value.description

// Get VAST tag URL (with optional media type/delivery params)
let vastTagUrl = creative.getVastTagUrl()
let vastTagUrlWithParams = creative.getVastTagUrl(mediaType: "video/mp4", mediaDelivery: "progressive")

// Get VAST XML (Base64 encoded, with optional modifications)
let vastXmlBase64 = creative.getVastXmlBase64()
let vastXmlModified = creative.getVastXmlBase64(mediaType: "video/mp4", mediaDelivery: "streaming")
```


## Journey Ads

A **Journey Ad** is a single-advertiser experience that follows one user across several
screens of a session (e.g. pre-ride → in-ride → post-ride), sold as one commercial deal. Instead
of an independent decision per placement, one advertiser holds the journey: the engine walks the
user through an ordered set of **stages**, keeps progress server-side, and suppresses competing
ads on the placements it owns until the journey ends.

> **Read this section before integrating.** Journey Ads is the first Admoai feature where a
> *sequence* of calls behaves differently from a set of unrelated ones, so it is the first that
> puts an obligation on **every** call: carry the same `sessionId` for the whole of a user's
> session. The SDK cannot do that for you. Get it wrong and journeys silently never progress.

**Minimum engine version:** set `SDKConfig.apiVersion = "2025-11-01"`. With no `apiVersion` you get
the engine's default version, `2025-11-01` from 4 January 2027. On `2025-01-01` the engine
**silently** ignores Journey fields and serves ordinary ads — no error, no warning from the
server — and Journey completion tracking will not record.

`2025-11-01` is not only about Journey Ads. It gates several capabilities, so unless you have a
specific reason not to, set it: **Journey Ads**, **video ads**, **POI / destination targeting**,
**mid-flight campaign changes**, **Open Measurement** support, and the **format filter**.

<!-- MIRRORED SECTION START — this Journey Ads guide is duplicated in admoai-ios, admoai-android
     (sdk/README.md) and admoai-flutter. Prose must stay equivalent in all three; only the code
     samples differ. Change all three together. -->

### Why your integration matters commercially

A Journey Ad is **one advertiser buying one user's activity as a single deal**, usually priced
**CPT** (cost per trip) — the advertiser pays once for the whole journey, not per impression. In
exchange, competing ads are suppressed on the placements the journey owns.

That moves real commercial weight into your app:

| If your app… | Consequence |
|---|---|
| Sends a different `sessionId` per screen | The journey restarts at stage 1 forever. The advertiser's multi-screen story never happens and the campaign under-delivers. |
| Never fires the completion beacon (on `custom_event` deals) | The journey never completes, so **CPT revenue is never recorded**. |
| Fills a journey-owned slot with a different advertiser's ad when the journey returns no ad | Breaks the single-brand exclusivity the advertiser paid for. |
| Uses journey metadata (stage keys, node ids) to drive app logic or layout | Breaks silently the moment someone edits the campaign. |

**None of this raises an error at request time.** Requests succeed, ads appear, and the problem
only shows up later in reporting — which is why the checklist and the checks at the end of this
section matter more than usual.

### What the SDK does, and never does

| The SDK does | The SDK never does |
|---|---|
| Forwards your `sessionId` and `journeyOpt` on the request | Generate, rotate, or persist a `sessionId` |
| Exposes read-only Journey metadata off the served creative | Run a journey state machine or infer the current stage |
| Fires the tracking URLs the engine returned, as returned plus its own timing values, when you call it | Fire anything automatically, or rebuild/parse a tracking URL |
| Reports a no-ad faithfully | Substitute another ad when a journey withholds one |

Everything else is **server-owned**: eligibility, which stage serves next, the
`journeyInstanceId`, takeover protection, frequency capping, runtime-state TTL, completion, and
billing. If you find yourself writing journey logic in your app, something has gone wrong.

### The one rule: the same session id on every call

```swift
let config = SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01")

// One sticky, publisher-owned session id, inherited by every request builder.
var sdk = AdMoai(config: config, sessionId: "trip-9f3c-2025")
```

Two ways to get this wrong, both of which fail quietly:

| Mistake | What happens |
|---|---|
| A **different** `sessionId` per screen | Every call looks like a new session, so the journey restarts at stage 1 forever and never progresses. |
| **No** `sessionId` at all | Journeys never activate. Ordinary ads keep serving — a safe default, but the feature is simply off. |

### What a session actually is

The most common mistake is reaching for something identity-shaped — a login, a user id, an app
launch. **A session is one activity, not one user and not one app run.** Define it as the thing
that starts and finishes in your product, because that is the unit the advertiser is buying.

Examples, **not prescriptions** — pick the equivalent in your own product:

| Product | One `sessionId` = | Starts | Ends |
|---|---|---|---|
| Ride-hailing | one ride | user opens the booking flow | ride completed or cancelled |
| Delivery | one order | checkout begins | order delivered |
| Micromobility | one trip | unlock | lock / trip ends |

Two consequences worth internalising:

- **Login is usually the wrong boundary.** A user who takes three rides today should produce
  three `sessionId` values, not one — otherwise all three collapse into a single journey.
- **Concurrent activities need separate ids.** If your product allows two live orders at once,
  give each its own `sessionId` (a per-request override is the simplest way). One id for both
  makes them share one journey and one stage pointer.

### The `sessionId` contract

- **You own it.** The SDK never generates, rotates, or persists it. It is whatever your app uses
  to mean "one activity" — see above.
- **It is sticky.** The value on `AdMoai` is inherited by every builder from
  `createRequestBuilder()`, and rebuilding never mints a new one.
- **It can be overridden per request**, and cleared per request, without disturbing the sticky
  value:
  ```swift
  let request = sdk.createRequestBuilder()
      .addPlacement(key: "home")
      .setSessionId("just-this-request")   // overrides for this request only
      // .clearSessionId()                 // or omits it for this request only
      .build()
  ```
- **Rotate it when a new business session begins** — app launch after a real break, login,
  logout, or when the activity the journey describes has ended (the trip finished, the order was
  delivered). Rotating is explicit:
  ```swift
  sdk.setSessionId("trip-a17d-2025")
  ```
- **Do not rotate it per screen, per request, or on every app foreground.** That is the first
  failure mode above.
- **Limits:** trimmed before sending; blank becomes absent; must be ≤ **256 UTF-8 bytes**. An
  over-long or blank value silently disables Journey while the request still succeeds as a
  normal ad. The SDK logs a PII-safe reason token only — never the value.
- **It is PII and it is not a user id.** Do not put an email, phone number, or account id in it.
  Use an opaque, rotating value.

### `journeyOpt` — three states, and the trap

```swift
let request = sdk.createRequestBuilder()
    .addPlacement(key: "home")
    .setJourneyOpt(.optIn)     // or .optOut, or omit entirely
    .build()
```

| State | Wire value | Meaning |
|---|---|---|
| `.optIn` | `"in"` | Journeys may serve. |
| `.optOut` | `"out"` | Journeys are suppressed, and an active journey is **ended**. |
| omitted | *(absent)* | **Permissive** — journeys may serve, and an active journey continues. |

> **The single most likely misreading:** omitting `journeyOpt` is **not** the same as
> `.optOut`. Omitting it is permissive and behaves much like opting in. If you mean "no
> journeys for this user", you must send `.optOut` explicitly. Sending a `sessionId` with
> `journeyOpt` omitted is enough to start a journey.

**Opt-out ends rather than pauses.** It closes the active instance; it does not suspend it.
Opting back in later starts a **new** journey with a new `journeyInstanceId` — the previous one
never resumes. A journey that has **completed** is likewise terminal.

> **The exception to "omitted is permissive".** Once a session has explicitly opted out, that
> refusal is remembered. Later requests that simply **omit** `journeyOpt` do **not** re-enable
> journeys for it — the session must **re-consent with an explicit `.optIn`**. So if you wire a
> consent toggle, sending `.optOut` when it is off and *nothing* when it is on will leave journeys
> permanently disabled for that session. Send `.optIn` explicitly when the user opts back in.

### Reading Journey metadata (read-only)

```swift
if creative.isJourneyAd {
    let dealId          = creative.journeyDealId
    let instanceId      = creative.journeyInstanceId       // constant for one journey
    let definitionKey   = creative.journeyDefinitionKey
    let stageId         = creative.journeyStageId
    let stageKey        = creative.journeyStageKey
    let stageNodeId     = creative.journeyStageNodeId
    let sessionId       = creative.journeySessionId        // echoed back by the engine
    let optStatus       = creative.journeyOptStatus        // .optIn / .optOut / nil (unknown)
    let pricing         = creative.journeyPricingModel     // e.g. "cpt"
    let fallbackBilling = creative.journeyFallbackBillingMode
    let isCompletion    = creative.isJourneyCompletion
    let hasBeacon       = creative.hasCompletionUrl
}
```

On an ordinary ad every one of these is `nil` / `false` — never a crash, never a default object.
Unknown, missing, or wrong-typed fields from a future engine version decode to `nil` rather than
throwing.

`creative.metadata?.impId` carries the **render-level attribution key**, minted per served creative
and present on every Journey serve (`nil` on normal ads). Use it to reconcile a specific render
against reporting. It is not a substitute for the tracking token — the encrypted `e=` token stays
authoritative server-side — and the SDK derives nothing from it. `metadata` also carries
`skipOffsetSeconds` and `endCardMode` for video creatives.

> **Do not branch your UI on stage keys or node ids.** They are engine-owned identifiers that
> can change when someone edits the campaign, and your app will not be redeployed when they do.
> Render from `contents` and `template`, exactly as you do for a normal ad.

### Completion — two mutually exclusive modes

Which of the two applies is **configured per campaign in the Ad Manager** by Admoai ad-ops; the
engine reads that configuration and applies it in the ad response. You do not choose, but you must
handle both, and they are **additive** to the normal impression, never a replacement.

**`custom_event`** — the creative carries a completion beacon. **Completion, and therefore CPT
revenue, is recorded only when you fire it.** If you never fire it, the journey never bills.

> **Do not hard-code the completion key.** The key is **campaign-specific** — it is the event name
> the Admoai ad operator configured for this deal, so it differs between campaigns and is not a
> fixed string you can rely on. Read it from `creative.tracking.completions`, which carries exactly
> one entry when the deal uses `custom_event`. Passing a key that is not in that list logs a
> warning and fires **nothing** — no error, no completion, no revenue.

```swift
// Read the key the engine returned; never invent it locally.
if let completion = creative.tracking.completions?.first {
    // Fire ONCE, when the action the deal is paying for actually happens
    // (ride booked, order placed) — not on render.
    sdk.fireCompletion(tracking: creative.tracking, key: completion.key)
}
```

Which **app action** should trigger it is a commercial decision, not something the SDK can tell
you. Get it from your Admoai contact before you ship — see [Before you ship](#before-you-ship).

**`final_stage`** — the engine marks completion itself, at decision time. There is **nothing to
fire**.

```swift
if creative.isJourneyCompletion {
    // Already recorded server-side. Fire only the normal impression.
}
```

`isJourneyCompletion` and `hasCompletionUrl` are mutually exclusive. Completion is **idempotent
server-side**, so firing twice will not double-charge the advertiser — but still fire **once**:
repeated callbacks add confusing analytics rows and make debugging harder. Fire the normal
impression in both modes; the completion beacon is additional, never a replacement.

### No-ad is correct behaviour, not a failure

A placement a journey owns may return **no ad** rather than a competing brand. That is takeover
protection working.

```swift
if decision.isNoAd {
    // Collapse the slot. Render nothing, or your own non-ad UI. Fire no tracking.
}
```

- **Do not** substitute another ad or fall back to a different network on that surface.
- **Do not** immediately retry the same placement in a loop. Collapse the slot and carry on;
  request again when your app naturally reaches its next ad opportunity. A later request may well
  serve — the answer depends on placement, stage, time and campaign state.
- `decision.isNoAd` is `true` for takeover-protected empties *and* ordinary no-fill. The
  distinction is deliberate server-side detail the SDK does not expose, and treating them
  differently is not something your app can or should do.

See [Why a journey can stop serving](#why-a-journey-can-stop-serving) for the reasons behind a
no-ad — worth reading before reporting one as an SDK bug.

### Worked example 1 — one session across three screens

```swift
final class AdSession {
    // One id for the whole trip, rotated only when a new trip begins.
    private var sdk = AdMoai(
        config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"),
        sessionId: "trip-\(UUID().uuidString)"
    )

    func newTrip() {
        sdk.setSessionId("trip-\(UUID().uuidString)")
    }

    func ad(for placement: String) async throws -> Creative? {
        // No setSessionId here — the sticky value is inherited, which is the point.
        let request = sdk.createRequestBuilder()
            .addPlacement(key: placement)
            .setJourneyOpt(.optIn)
            .build()
        let creative = try await sdk.requestAds(request).body.data?.first?.creatives?.first

        if let creative = creative {
            sdk.fireImpression(tracking: creative.tracking)
            // The key comes from the response, never from your code (see Completion).
            if let completion = creative.tracking.completions?.first, tripFinished {
                sdk.fireCompletion(tracking: creative.tracking, key: completion.key)
            }
        }
        return creative
    }

    private var tripFinished = false
}

// vehicleSelection → journey → rideSummary all share one sessionId, so the engine can
// advance the journey one stage at a time.
```

### Worked example 2 — personalisation opt-out

The user has turned off personalised advertising, but you still want to serve ordinary ads.

```swift
let opt: JourneyOpt = userAllowsPersonalisation ? .optIn : .optOut

let request = sdk.createRequestBuilder()
    .addPlacement(key: "home")
    .setJourneyOpt(opt)   // NOT "omit it" — omitting is permissive
    .build()
```

Under `.optOut` the engine serves normal, non-journey ads and closes any active journey. If the
user turns personalisation back on, the next `.optIn` starts a **new** journey.

### Video: the VAST double-count rule

For `vast_tag` and `vast_xml` delivery, the impression, quartile, and click beacons live **inside
the VAST document** and belong to your player. The SDK surfaces the VAST payload and
deliberately exposes **no** video-event beacons for these modes.

```swift
if creative.isVastTagDelivery() || creative.isVastXmlDelivery() {
    // Hand creative.getVastTagUrl() / getVastXmlBase64() to your player.
    // Do NOT also call fireVideoEvent — the player's own beacons already cover it.
}
if creative.isJsonDelivery() {
    // JSON delivery is the opposite: the engine owns the beacons, so you must fire them.
    sdk.fireVideoEvent(tracking: creative.tracking, key: "start")
}
```

### Common mistakes

| Mistake | Consequence | Do this instead |
|---|---|---|
| A new `sessionId` per screen or per request | The journey restarts at stage 1 forever and never progresses | One id per activity, rotated only when the activity ends |
| Reusing a user id, account id or login as the `sessionId` | Every activity by that user collapses into a single journey | Mint an opaque id per activity |
| No `sessionId` at all | Journeys never activate; the feature is silently off (ordinary ads still serve) | Set it once via `AdMoai(config:sessionId:)` |
| Omitting `journeyOpt` to mean "no journeys" | Permissive — journeys still serve, and an active one continues | Send `.optOut` explicitly |
| Expecting opt-out to pause a journey | The instance is **closed**; a later opt-in starts a brand-new one | Treat opt-out as terminal |
| Sending `.optOut`, then omitting `journeyOpt` to re-enable | A stored opt-out persists, so journeys stay off for that session | Send `.optIn` explicitly to re-consent |
| `apiVersion` set to `2025-01-01` | Journey fields are ignored silently, and completions do not record | Set `2025-11-01` |
| Not firing the `custom_event` completion beacon | The journey never completes and CPT never bills | Fire it once when the agreed action happens |
| Hard-coding the completion key | The key is campaign-specific; a wrong key fires **nothing** and only logs a warning | Read it from `creative.tracking``.completions` |
| Firing a completion on a `final_stage` deal | Nothing to fire; the call is a no-op | Check `isJourneyCompletion` and fire only the impression |
| Firing the completion on render instead of on the action | Completions and CPT revenue are reported for journeys that never delivered the outcome | Fire on the real user action |
| Filling a journey-owned slot with another ad when the journey returns no ad | Breaks the single-brand takeover the advertiser paid for | Collapse the slot |
| Immediately re-requesting the same placement in a loop after a no-ad | Wasted calls; a placement the journey is holding will not free up mid-loop | Collapse, then request again at your next natural ad opportunity |
| Treating a repeated `journeyStageKey` as a bug | One stage can own several surfaces, so it legitimately repeats | Use `journeyStageNodeId` for the no-repeat rule |
| Using journey metadata to drive app logic or layout | Breaks silently the moment someone edits the campaign | Render from `contents` / `template` |
| Rebuilding or appending to a tracking URL | Invalidates the encrypted token; attribution is lost | Fire the string verbatim |
| Firing SDK video events for VAST delivery | Every event counts twice | Let the player's VAST beacons do it |

### Two self-checks that catch most integration bugs

**1. The instance id must stay constant across one session.**

```swift
if let instance = creative.journeyInstanceId {
    print("journey instance: \(instance)")   // must be IDENTICAL on every screen of a session
}
```
If it changes between screens, your `sessionId` is changing when it should not.

**2. The stage NODE id must never repeat within one instance.**

```swift
print("stage: \(creative.journeyStageKey ?? "none")  node: \(creative.journeyStageNodeId ?? "none")")
```

- **`journeyStageNodeId` must not repeat** while the same `journeyInstanceId` is active. Each node
  serves at most once per journey. A repeat means something is being re-requested unexpectedly.
- **`journeyStageKey` MAY repeat** — that is not a bug. One stage can own several surfaces, and the
  engine will serve another unserved node from a stage it has already served without advancing.
  Do not treat a repeated stage key as an error.
- What *is* a red flag: the stage key stuck on the **first** stage across a whole session with a
  **changing instance id** — that means every call is starting a new journey, i.e. a `sessionId`
  problem.

### How long a journey stays alive

A journey's server-side progress has an **idle expiry**, configured by the Admoai ad operator **per
journey definition** — not per campaign, and not by your app. It defaults to **24 hours** and can be
set to anything from minutes to days.

Two things follow, and the second surprises people:

- **The clock runs from the last activity, not from the start.** Every serve refreshes it, so an
  active journey does not expire mid-use.
- **After the idle window, the journey is gone — even if your `sessionId` never changed.** The next
  request starts a **new** journey at stage 1 with a new `journeyInstanceId`. An unchanged
  `sessionId` is not enough to keep a journey alive.

Pick the window to match how long your activity realistically pauses. *As an example only:* a
delivery product whose orders complete within a couple of hours has no reason to keep state for a
day. Agree the value with your Admoai contact — there is no universally correct number.

### Why a journey can stop serving

**Frequency capping** decides whether a **new** journey may start. It is set per deal by Admoai
ad-ops, as "X times per Y period". There is **no default — if it is not configured, no cap
applies.** Two properties matter to you:

- It **never interrupts a journey already in progress.** A cap filling up mid-journey cannot cut
  the user off.
- It is scoped per **user + deal**, so it only applies when you send a **user id**. Without one,
  journey frequency capping cannot apply.

**Edge cases — uncommon, but they explain a journey that stops mid-session.** An active journey can
end early if the deal's **budget** runs out, its **pacing** limit is reached, an **event cap** is
hit, or it falls outside its **parting** window (the times of day and days of week the campaign is
allowed to serve). Add the idle expiry above, a **mandatory stage** with nothing servable on the
requested placement, and an explicit **opt-out**, and you have the full list.

Your app's response is identical in every case: collapse the slot and carry on. The distinction
only matters when someone asks ad-ops why delivery stopped.

### How your integration shows up in reporting

Journey reporting is computed from the events your app fires and the session boundaries you chose,
so these numbers are only as good as the integration. What a publisher and an advertiser will be
looking at:

| Metric | What it is | What your app affects |
|---|---|---|
| **Journeys started** | How many journeys began | Your session boundaries. A `sessionId` per screen inflates this; one per login collapses many activities into one. |
| **Completions** | Journeys that reached the finish | Firing the completion beacon on `custom_event` deals. Ad-ops chooses which stages must be served for a journey to count as finished — any combination — and that is reconciled against billing. |
| **Avg duration** | Average time between a journey's first and last event | Whether the journey actually progresses. A restarting journey reports many short ones instead of one real one. |
| **Avg attention time** | Estimated time the ad was on screen: average duration × an attention percentage set on the **journey definition** | Same as duration. This is **estimated from configuration, not measured viewability** — it is not Open Measurement and never affects billing. |
| **CTR** | Clicks ÷ impressions, counted per event | Firing impressions and clicks. |
| **Journey CTR** | Journeys clicked at least once ÷ journeys started | Each journey counts **once** however many times it was clicked, and completion is irrelevant. It reads **higher** than CTR because a journey spans several placements — that is expected, not a bug. |

### Before you ship

**Get these from your Admoai contact.** Guessing any of them produces an integration that looks
fine and reports wrongly:

| What | Why you need it |
|---|---|
| Placement keys owned by the journey | Which of your surfaces participate |
| The billable app action | Which real user action fires completion |
| Completion mode (`custom_event` or `final_stage`) | Whether you fire anything at all |
| Idle expiry for the definition | How long a paused activity survives |
| Video delivery mode (JSON or VAST) | Who owns the video beacons |
| Whether a user id is expected | Frequency capping needs one |

**Then check your own integration:**

- [ ] `apiVersion = "2025-11-01"` is set.
- [ ] One `sessionId` per **activity** (see [What a session actually is](#what-a-session-actually-is)), not per screen and not per login.
- [ ] `journeyInstanceId` is constant across one activity; `journeyStageNodeId` never repeats.
- [ ] Completion key is read from `creative.tracking.completions`, never hard-coded.
- [ ] Completion fires **once**, on the agreed action — not on render.
- [ ] Normal impression still fires on journey serves.
- [ ] A journey no-ad collapses the slot; no substitute ad, no retry loop.
- [ ] Consent toggle sends an explicit `.optIn` to re-enable, not an omitted field.
- [ ] Nothing fires automatically; VAST beacons left to the player.
- [ ] UI renders from `contents` / `template`, never from journey metadata.

### Glossary

For product and ops readers.

| Term | Meaning |
|---|---|
| **Journey** | One advertiser's multi-screen experience across a single user activity. |
| **Journey definition** | The reusable template: ordered stages, and the idle-expiry setting. |
| **Journey deal** | A campaign bought against a definition: pricing, budget, caps, flight dates. |
| **Instance** (`journeyInstanceId`) | One concrete run of a deal for one session. The unit reporting and billing reconcile on. |
| **Stage** | One ordered step of a journey. May own several surfaces. |
| **Stage node** | One placement + template within a stage. Serves at most once per instance. |
| **Takeover protection** | Suppression of competing ads on placements a journey owns. |
| **CPT** | Cost per trip — the advertiser pays once per journey, not per impression. |
| **Completion** | The moment the journey is considered fulfilled; what CPT bills on. |
| **Parting** | The times of day / days of week a campaign may serve. |
| **Pacing** | Spreading delivery over the flight instead of spending at once. |

### Questions publishers ask

**We do not implement `sessionId` at all. Can we still request ads?**
Yes. Everything works exactly as before — only Journey Ads are ineligible. Journeys never activate,
ordinary ads keep serving. It is a valid, safe default.

**Is `apiVersion` only about Journey Ads?**
No. `2025-11-01` also gates video ads, the format filter, mid-flight campaign changes and Open
Measurement support. Journey Ads are one of several reasons to set it — set it unless you have a
specific reason not to.

**Two users share a device. Same `sessionId`?**
No. A session is one activity by one user. On account switch, rotate it.

**The app was killed mid-activity. Reuse the id or rotate?**
Reuse it if the activity is still the same one — that is the whole point of it being yours to
persist. Rotate only when the activity itself ends.

**Our `sessionId` never changed, but the journey restarted at stage 1. Why?**
Almost certainly the idle expiry — see
[How long a journey stays alive](#how-long-a-journey-stays-alive).

**How do we tell the completion beacon apart from our own template custom events?**
They are separate lists. Your template's events are in `tracking.custom` and unchanged. The journey
completion beacon is the single entry in `tracking.completions`, fired with `fireCompletion`.

**We fired the completion twice. Did we double-charge the advertiser?**
No — completion is idempotent server-side. Still fire once; duplicates only clutter analytics.

**We never fire it. What happens?**
On a `custom_event` deal the journey never completes and **CPT revenue is never recorded**. Nothing
errors. This is the most expensive mistake on this page.

**The user opted out, then we stopped sending `journeyOpt`. Why no journeys?**
A stored opt-out is remembered and an omitted field does not clear it. Send an explicit `.optIn`.

**A journey stopped serving mid-session and we never opted out.**
See [Why a journey can stop serving](#why-a-journey-can-stop-serving).

<!-- MIRRORED SECTION END -->

---

## Sample App

The Demo app was removed on 2026-10-21: it had fallen behind the SDK's features. The code
snippets in this README are the reference integration. The last version of the Demo is kept
under the git tag `sample-app-archive`; to bring it back:

```bash
git fetch origin tag sample-app-archive
git checkout sample-app-archive -- Examples/Demo
```

---

## Event Tracking

**The SDK never fires a beacon automatically.** Every tracking call below happens only when your
app makes it — the SDK has no view lifecycle hooks, no visibility detection, and no player
integration. Firing at the right moment is the publisher's responsibility. The one exception is the form
of a [Lead Generation](#lead-generation-forms) ad: the SDK fires its form open, form start and Website
click events itself, from the URLs the form's activation lists. Its impression and click stay yours.

All tracking methods are **fire-and-forget**: they return `Void`, dispatch on the SDK's own
session, and never throw into the caller. Failures are logged, not surfaced — so there is no
return value to branch on and nothing to `await`.

A click beacon records the click and nothing else. The tracking endpoint answers a click with a
`302` to the creative's destination, which is meant for browsers; the SDK takes that response as
final and never requests the destination. Opening it is your app's job — call `fireClick` and
navigate from the creative's contents.

The URLs are opaque (`…/v1/tracking?e=<encrypted token>`). Never parse, rebuild, or append to
them: the attribution identity lives inside the token. The SDK adds optional timing values of its
own to Admoai tracking events; you do not need to do anything. It fires the URLs as returned, plus
those timing values.

### Available Methods

```swift
// Impressions (fire when the ad is actually displayed)
sdk.fireImpression(tracking: trackingInfo, key: "default")

// Clicks (fire on user tap)
sdk.fireClick(tracking: trackingInfo, key: "default")

// Video events (JSON delivery only — for VAST the player owns the beacons)
sdk.fireVideoEvent(tracking: trackingInfo, key: "start")

// Custom events
sdk.fireCustomEvent(tracking: trackingInfo, key: "companionOpened")

// Carousel slides (see Carousel): the first slide shown, every move, every tap that opens
sdk.trackSlideView(slide)
sdk.trackSlideChange(to: slide, by: .user)           // .automatic when your timer moved it
sdk.trackSlideClick(slide, in: creative)

// Journey completion (custom_event completion deals only — see Journey Ads)
if let completion = trackingInfo.completions?.first {          // the key comes from the response, never hard-coded
    sdk.fireCompletion(tracking: trackingInfo, key: completion.key)
}

// Escape hatch: fire a server-provided URL directly, when you already hold the string
sdk.fireTracking(url: someServerProvidedUrl)
```

> `fireCustom(tracking:key:)` is the former name of `fireCustomEvent(tracking:key:)`. It still
> works but is deprecated; all three Admoai SDKs now use `fireCustomEvent`.

### Tracking Keys

Each tracking type supports multiple keys. Use `"default"` for standard events, or the custom
keys defined in your campaign configuration. A key that does not exist fires nothing — it is a
safe no-op, not an error.

### Third-party Event Trackers (automatic)

#### Why this exists commercially

Advertisers often buy through an agency, and the agency counts impressions and clicks on
**its own ad server** (Google CM360 and similar) before it will activate or renew a campaign.
Their trafficking sheet supplies fixed measurement URLs — "GET this URL of mine every time
the ad is shown". Without a safe way to fire those URLs, campaigns stall at activation.
This feature closes that gap, and **it asks nothing of your integration**: if your app
already calls `fireImpression`/`fireClick` at the right moments, agency measurement works
the day the campaign is configured.

#### What the SDK does — and never does

- It **does** fire each matching third-party URL automatically when you call
  `fireImpression(tracking:)` or `fireClick(tracking:key:)`. Your call sites do not change.
- It **never** fires anything on its own — no view-lifecycle hooks, no visibility detection.
  You still decide when an impression or click happened, exactly as before.
- It **never** lets a third-party tracker affect your app: dispatch is fire-and-forget on a
  separate session, so a slow or dead agency server cannot delay rendering, the Admoai
  beacon, or the other trackers.

#### What arrives in the response

Under `X-Decision-Version: 2025-11-01`, a creative that carries trackers gains one extra,
read-only list. There are exactly three shapes:

```jsonc
"tracking": {
  "impressions": [...], "clicks": [...],            // canonical — unchanged
  "thirdPartyTrackers": [                            // absent when the campaign has none
    { "trackerId": "tpt_…", "eventType": "impression", "url": "https://…" },
    { "trackerId": "tpt_…", "eventType": "click", "matchType": "any", "url": "https://…" },
    { "trackerId": "tpt_…", "eventType": "click", "matchType": "specific",
      "eventKey": "cta_tap", "url": "https://…" }
  ]
}
```

You can read `creative.tracking.thirdPartyTrackers` (e.g. to display in a debug screen),
but you never fire these yourself — the helpers own dispatch.

#### When exactly a tracker fires — and why

| Your call | What fires alongside the canonical beacon |
|---|---|
| `fireImpression(tracking:)` | every `eventType: "impression"` tracker |
| `fireClick(tracking:, key: "anyValidKey")` | every `matchType: "any"` click tracker |
| `fireClick(tracking:, key: "cta_tap")` | the above **plus** every `matchType: "specific"` tracker whose `eventKey == "cta_tap"` |
| A key with **no canonical URL** | **nothing** — canonical or third-party |

The "specific" shape exists because an operator can tie a tracker to one named click event
(say, the CTA button) instead of every tap on the card — the agency then counts CTA
engagement, not card touches.

Worked example — same code you already have:

```swift
// Ad displayed:
sdk.fireImpression(tracking: creative.tracking)
// → 1 Admoai impression beacon + 1 GET per impression tracker

// User taps the CTA (a click event your template names "cta_tap"):
sdk.fireClick(tracking: creative.tracking, key: "cta_tap")
// → 1 Admoai click beacon + every any-click tracker + the cta_tap-specific trackers
```

#### The guarantees behind the counts

Agencies reconcile their numbers against Admoai reporting, so dispatch is deliberately strict:

- **One attempt per matching unique URL per invocation.** No retries, no queuing, no re-fire
  on app lifecycle. Calling `fireImpression` twice fires everything twice — by design, the
  SDK never second-guesses your event reporting.
- **Third-party can never out-count Admoai**: trackers fire only when the canonical beacon
  for that key fires.
- **The URL goes out byte-identical** to what the operator stored. A URL the platform cannot
  represent verbatim (e.g. a raw `%%MACRO%%` placeholder) is discarded rather than fired
  mutated — a corrupted URL would silently skew the agency's counts.
- **Credential isolation**: a plain GET with no Admoai headers, no cookies stored or sent,
  redirects never followed, HTTP cache bypassed. The agency sees an anonymous hit, never
  your users' or Admoai's identity.
- **Privacy**: tracker URLs never appear in SDK logs (outcomes log the `trackerId` only).

#### What can you configure? Nothing — by design

There is no opt-in, no opt-out, and no per-tracker setting on the SDK side. Which trackers
exist, on which events, is entirely a campaign-configuration decision made in the Ad Manager
by the people trafficking the campaign — the SDK is a faithful dispatcher. Older SDK versions
simply ignore the field, so upgrading is the only integration step that exists.

#### "Why didn't my tracker fire?"

1. **Wrong API version** — the field is only served under `X-Decision-Version: 2025-11-01`.
2. **The key had no canonical URL** — an unknown key is a safe no-op for everything.
3. **A `specific` tracker on a different key** — it only fires when the reported key equals
   its `eventKey`.
4. **The URL is not a plain, final HTTPS URL** — macro placeholders and malformed URLs are
   discarded (check the campaign configuration).
5. **VAST-delivered video** — the engine never serves third-party trackers with VAST
   creatives; the player owns those beacons.

---

### Video Tracking Events

**Important**: Always fire the **impression** event first when the ad is displayed, then fire video-specific events as playback progresses.

| Event | When to Fire | Key |
|-------|--------------|-----|
| **Impression** | Ad displayed (before playback) | `default` |
| Start | Video begins playing (0%) | `start` |
| First Quartile | 25% progress | `first_quartile` |
| Midpoint | 50% progress | `midpoint` |
| Third Quartile | 75% progress | `third_quartile` |
| Complete | Video ends (98%) | `complete` |
| Skip | User skips | `skip` |

**Manual tracking** works with any delivery method:

```swift
// 1. Fire impression first (when ad is displayed)
sdk.fireImpression(tracking: creative.tracking)

// 2. Fire video events as playback progresses
sdk.fireVideoEvent(tracking: creative.tracking, key: "start")
sdk.fireVideoEvent(tracking: creative.tracking, key: "first_quartile")
sdk.fireVideoEvent(tracking: creative.tracking, key: "midpoint")
sdk.fireVideoEvent(tracking: creative.tracking, key: "third_quartile")
sdk.fireVideoEvent(tracking: creative.tracking, key: "complete")
sdk.fireVideoEvent(tracking: creative.tracking, key: "skip")  // if user skips
```

- **JSON delivery**: Tracking URLs are in the response—easiest to use with SDK methods
- **VAST Tag/XML**: Requires fetching the tag URL or decoding Base64 XML to extract tracking URLs, then firing HTTP GET beacons manually

> **Note**: Admoai is OM-compatible and passes verification metadata through VAST `<AdVerifications>` tags. See the [Open Measurement Integration](#open-measurement-integration) section below for implementation guidance.

### Video Helper Methods

```swift
// Skippable ad detection
let isSkippable = creative.isSkippable()
let skipOffset = creative.getSkipOffset()  // String?, e.g. "5" or "00:00:05"
```

Both read the engine-owned `creative.metadata` first (`metadata?.isSkippable`,
`metadata?.skipOffsetSeconds`), then fall back to the creative's content fields — accepting either
`is_skippable`/`skip_offset` or the camelCase spellings, because the template field names are
author-controlled. For a typed value read `creative.metadata?.skipOffsetSeconds` (`Int?`) directly;
`getSkipOffset()` returns a `String?` for backwards compatibility.

---

## Admoai standard formats

Admoai defines eight standard ad formats. Each has a fixed set of content keys and a fixed set of
tracking events. The decision response tells your app what to show; your app draws it and reports
what the user did. **The SDK draws none of them**: it decodes the response and gives you the
tracking helpers.

| Format | Format key | What it is | Section |
|---|---|---|---|
| Native Display | `card` | One image with optional text and one destination. | [Native Display](#native-display) |
| Carousel | `carousel` | Two to ten slides, each with its own destination. | [Carousel](#carousel) |
| Tap-to-expand | `expandable_banner` | A small teaser that expands into a larger view. | [Tap-to-expand](#tap-to-expand) |
| Branded Assets | `branded_assets` | A transparent branded image, for example a vehicle marker on a map. | [Branded Assets](#branded-assets) |
| Standard Video | `standard_video` | A video with a poster image and playback tracking. | [Standard Video](#standard-video) |
| Sponsored Pin Locations | `sponsored_pin_location` | An advertiser's real places, shown as pins on your map. | [Sponsored Pin Locations](#sponsored-pin-locations) |
| Lead Generation | `lead_generation` | An image, a headline, supporting text and a call to action; a tap opens Admoai's hosted form inside your app. | [Lead Generation forms](#lead-generation-forms) |
| Save to Wallet | `save_to_wallet` | A native creative whose tap leads to a pass the viewer can keep in their phone's wallet. Served only after your app declares it. | [Save to Wallet](#save-to-wallet) |

An operator can also create a template **based on** a standard and add fields of their own. See
[Templates based on a standard](#templates-based-on-a-standard).

### What you need

- **SDK 1.9.0 or newer.** Older versions decode the response but do not expose the format metadata
  or the Carousel slides, and have no slide, expand, close or asset-tap helpers.
- **`apiVersion: "2025-11-01"` in `SDKConfig`**, as in [Quick Start](#1-initialize-the-sdk). The SDK
  sends the version header only when `apiVersion` is set. Without it the engine answers with
  its default version, `2025-11-01` from 4 January 2027 (see [API version](#api-version)). On
  `2025-01-01` the engine skips standard-format campaigns (warning `10025`, so the placement returns
  no ad from them) and serves a template based on a standard without its format metadata.

### Detecting the format

Every creative served as a standard format has these fields on `creative.metadata`. All are
optional (`nil` when absent).

| Property | Meaning |
|---|---|
| `effectiveStandardFormatKey` | The standard the creative follows: one of the format keys above. |
| `effectiveStandardFormatVersion` | The version of that standard, a whole number starting at 1. A published version never changes. |
| `templateSource` | `admoai_standard` (the standard itself) or `based_on_standard` (an operator's template built on it). |
| `assetContext` | Branded Assets only: what the asset is for, today `vehicle_marker`. |

Choose the renderer from the format key, and always have a default case:

```swift
switch creative.metadata?.effectiveStandardFormatKey {
case "card":                   renderNativeDisplay(creative)
case "carousel":               renderCarousel(creative)
case "expandable_banner":      renderTapToExpand(creative)
case "branded_assets":         renderBrandedAsset(creative)
case "standard_video":         renderStandardVideo(creative)
case "sponsored_pin_location": renderPins(creative)
case "lead_generation":        renderLeadGeneration(creative) // see "Lead Generation forms"
case "save_to_wallet":         renderSaveToWallet(creative)   // see "Save to Wallet"
default:                       renderExistingWay(creative)   // absent, or a value this app does not know
}
```

The fields are absent on ads that do not use a standard format, so your existing rendering does not
change. For a template based on a standard, the key and version are the standard's, not the
operator's template's: a derived Carousel still reports `carousel`. In the default case do not
crash and do not throw; if your app cannot render the creative, show nothing for the slot and fire
no event. Do not branch on `templateSource` or the version to hide an ad.

### Optional content: absent means not set

Some content keys are optional. When an operator leaves one empty, Admoai leaves it out of the
response: it never sends an empty string, an empty image or a placeholder. So a missing key is
normal and never an error. Hide the view for it; do not show a blank label, an empty image view or
a default text. Lay the ad out so it looks right without each optional key.

The examples in the format sections use this helper. It returns a string value, or `nil` when the
key is absent, empty or not a string:

```swift
import AdMoai
import Foundation

extension Array where Element == Content {
    func text(_ key: String) -> String? {
        guard let value = getContent(key: key)?.value,
              let data = try? JSONEncoder().encode(value),
              let string = try? JSONDecoder().decode(String.self, from: data),
              !string.isEmpty else { return nil }
        return string
    }
}

extension Creative {
    /// Changes with every decision response: the signed impression URL is new each time.
    var responseID: String { tracking.impressions?.first?.url ?? "" }
}
```

`responseID` is how the examples notice that a parent has swapped in a new ad without changing the
view's identity: they reset their own state (impression sent, expanded, player) when it changes.

### Who does what

| Admoai | Your app |
|---|---|
| Decides which ad is served and which format it uses. | Draws the format. |
| Sends the content for each key, and only the keys that have a value. | Treats a missing key as "not set". |
| Signs every tracking URL and removes duplicate events on the server. | Calls the tracking helper at the right moment, and passes it the object it received. |
| | Opens the destination when the user taps, and fires the click only when it opened. |

Never build or edit a tracking URL. Fire impressions from your own visibility callback, only when
the ad is really on screen.

### Tolerant-reader rules

1. **Ignore unknown fields.** Admoai adds fields over time without a new API version.
2. **Strings with a fixed set of values are open sets**: format keys, template sources, content types, styles and tracking keys. A value you do not know must not crash your app.
3. **No exhaustive `switch` without a `default`** on a server string.
4. **Absent is not an error.**
5. **Find a content entry by its `key`, never by its index.** The exception is Carousel slides, which you render in the order sent.
6. **One bad entry is not a bad ad.** The SDK drops a malformed entry and keeps the rest; do the same in your own parsing.

### Tracking at a glance

| Format | Fire | Never fire |
|---|---|---|
| Native Display | `fireImpression`, `fireClick` | |
| Carousel | `fireImpression`, `trackSlideView` (first slide), `trackSlideChange` (every move, `.user` or `.automatic`), `trackSlideClick` | `fireClick`; `trackSlideView` and `trackSlideChange` for the same move |
| Tap-to-expand | `fireImpression`, `fireExpand`, `fireClose`, `fireClick` | `fireClick` on expand |
| Branded Assets | `fireImpression`, `fireAssetTap`, `fireClick` | `fireClick` for a tap that opens nothing |
| Standard Video | `fireImpression`, `fireVideoEvent`, `fireClick` | a skip event, `fireClick` without a destination |
| Sponsored Pin Locations | see [Sponsored Pin Locations](#sponsored-pin-locations) | |
| Lead Generation | `fireImpression`, `fireClick` (after `open()` passes the state check) | the form's own events: the SDK fires form open, form start and Website click; see [Request to tracking](#request-to-tracking) |
| Save to Wallet | `fireImpression`, `fireClick` | anything about the pass itself: Admoai counts the saves |

The SDK never fires anything on its own, except the form events of a
[Lead Generation](#lead-generation-forms) ad (form open, form start, Website click), which it fires
from the URLs the form's activation lists.

---

## Native Display

Native Display is one image with optional text and one destination. The format key is `card`.
It needs `apiVersion: "2025-11-01"`.

### Content keys

| Key | Type | Required |
|---|---|---|
| `image` | image | Yes |
| `destination_url` | url | Yes |
| `brand_logo` | image | No |
| `headline` | text | No |
| `supporting_text` | text | No |
| `cta_text` | text | No |

The simplest valid ad is an image and a destination. Hide any optional element whose key is absent.

`creative.template?.style` is `compact`, `default` or `tall`; each response carries exactly one.
An operator can allow several styles on one ad and each decision picks one, so support all three.
`style` is optional: fall back to `default`.

### Tracking

| Event | When | Call |
|---|---|---|
| Impression | The ad is on screen. | `sdk.fireImpression(tracking: creative.tracking)` |
| Click | The user taps and the destination opens. | `sdk.fireClick(tracking: creative.tracking)` |

Native Display has one click, with the key `default`; `fireClick` uses it when you pass no key.

```swift
import AdMoai
import SwiftUI

@available(iOS 15.0, macOS 12.0, *)
struct NativeDisplayView: View {
    let creative: Creative
    let sdk: AdMoai
    @State private var impressionSentFor: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let c = creative.contents
        let style = creative.template?.style ?? "default"        // compact | default | tall
        if let image = c.text("image"), let destination = c.text("destination_url") {
            VStack(alignment: .leading, spacing: 8) {
                AsyncImage(url: URL(string: image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                    .frame(height: style == "tall" ? 360 : style == "compact" ? 120 : 220)
                    .clipped()
                if let logo = c.text("brand_logo") {                                         // hide when nil
                    AsyncImage(url: URL(string: logo)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                        .frame(height: 24)
                }
                if let headline = c.text("headline") { Text(headline).font(.headline) }
                if let body = c.text("supporting_text") { Text(body).font(.subheadline) }
                if let cta = c.text("cta_text") { Text(cta).font(.callout).bold() }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard let url = URL(string: destination) else { return }
                openURL(url) { accepted in
                    if accepted { sdk.fireClick(tracking: creative.tracking) }   // only when it opened
                }
            }
            .onAppear(perform: reportImpression)                 // your visibility callback
            .onChange(of: creative.responseID) { _ in reportImpression() }   // a new ad in the same view
        }
    }

    private func reportImpression() {
        guard impressionSentFor != creative.responseID else { return }
        impressionSentFor = creative.responseID
        sdk.fireImpression(tracking: creative.tracking)
    }
}
```

On iOS 14 replace `AsyncImage` with your image loader. In a scrolling list, `onAppear` is the
minimum; use your own visibility rule when the ad can be partly off screen.

---

## Carousel

A Carousel is one ad with two to ten slides. Each slide has its own image, destination and
tracking. The format key is `carousel` (`creative.metadata?.effectiveStandardFormatKey`). Standard
formats need `2025-11-01`: set `apiVersion: "2025-11-01"`, or leave it unset from 4 January 2027;
`2025-01-01` skips them.

The SDK draws nothing. You render the slides with your own pager, and you tell the SDK four
things: the Carousel appeared, a slide was shown first, the Carousel moved to another slide (and
who moved it), and a slide was tapped. This section is the whole contract: read it in order the
first time.

### Reading the slides

`creative.slides` is the list to render, in the order to render it. It is the server's order: never
re-sort it by `position`, which is the slide's number and is for information only. The list is
empty for any creative that is not a Carousel.

| `Slide` field | Type | Notes |
|---|---|---|
| `slideId` | String | stable across requests; use it as the identity of your list item |
| `position` | Int | 1-based, informational |
| `contents` | [Content] | `image` and `destination_url` (required), `headline`, `supporting_text`, `cta_text` (optional) |
| `tracking` | SlideTracking? | this slide's own trackers; a slide without it still renders |

Shared keys such as `brand_logo` and `disclaimer` are on the creative (`creative.contents`). Show
them once for the whole Carousel, and hide any optional element whose key is absent.

The examples below use these three helpers:

```swift
import AdMoai

/// A slide's text content, or nil when the key is absent: hide that element.
func text(_ key: String, of slide: Slide) -> String? {
    slide.contents.getContent(key: key)?.value.description
}

/// The Carousel's shared content, shown once for the whole Carousel.
func sharedText(_ key: String, of creative: Creative) -> String? {
    creative.contents.getContent(key: key)?.value.description
}

func isCarousel(_ creative: Creative) -> Bool {
    creative.metadata?.effectiveStandardFormatKey == "carousel" && !creative.slides.isEmpty
}
```

### What each tracker records

Every slide carries its own signed tracking URLs. You never read them: the SDK picks the right one
for each call.

| Tracker | What it records | Sent by | When | Billed |
|---|---|---|---|---|
| Impression | the Carousel was on screen | `fireImpression(tracking:)` | once, when the Carousel is visible | as the line item says |
| `slide_view` | the slide was seen | `trackSlideView(_:)`, and first by `trackSlideChange` and `trackSlideClick` | the first time the slide is on screen, once per response | never |
| `slide_swipe` | the **user** moved the Carousel to this slide (drag, arrow, dot) | `trackSlideChange(to:by: .user)` | once per slide per response | never |
| `slide_auto_swipe` | **your app** moved the Carousel to this slide on its own (auto-play timer) | `trackSlideChange(to:by: .automatic)` | once per slide per response | never |
| `default` click | the user tapped the slide and its destination opened | `trackSlideClick(_:in:)` | on every tap that opens | as the line item says |

Ad Manager shows the swipes each slide received, manual and automatic added together, and how far
into the Carousel users get on average. No third-party tracker ever fires on a view or a swipe.

### Which call do I make when?

| What happened on screen | Call |
|---|---|
| The Carousel became visible (your visibility rule passed) | `sdk.fireImpression(tracking: creative.tracking)` once, then `sdk.trackSlideView(firstSlide)` |
| The user dragged to another slide and the pager came to rest | `sdk.trackSlideChange(to: slide, by: .user)` |
| The user tapped an arrow or a dot and the pager came to rest | `sdk.trackSlideChange(to: slide, by: .user)` |
| Your auto-play timer moved to the next slide | `sdk.trackSlideChange(to: slide, by: .automatic)` |
| The user dragged while auto-play was running | `sdk.trackSlideChange(to: slide, by: .user)` (the user moved it) |
| The Carousel looped back to a slide already reported | the same call as any move; the SDK sends nothing it already sent for this response |
| The user dragged a little and the pager snapped back to the same slide | nothing: the slide did not change |
| The user tapped a slide and its destination opened | `sdk.trackSlideClick(slide, in: creative)` |
| A new decision response replaced the Carousel | start again from the first row: a new response is counted again |

`trackSlideChange` sends the slide's `slide_view` first when it was not sent yet, then the swipe.
So a slide reached by a move needs no separate `trackSlideView`.

### The one rule for moves: report when the page settles, and say who moved it

- **Report once, after the pager comes to rest on a different slide.** Not on every scroll frame,
  not when the drag starts, not halfway. One settled move, one call.
- **Your app says who moved it.** No pager API tells you whether a page changed because of a finger
  or because of your own code. Remember it yourself: set "automatic" just before your timer scrolls,
  and treat every other move as the user's.
- **Pass the `Slide` you rendered**, never an index and never the creative.

### Example: a manual Carousel (UIKit)

A paging `UICollectionView` with a page control and two arrows. A drag ends in
`scrollViewDidEndDecelerating`; an arrow or a dot scrolls with animation and ends in
`scrollViewDidEndScrollingAnimation`. Both report through one `settle` method, which ignores a
pager that came back to the slide it started from.

```swift
import AdMoai
import UIKit

/// A Carousel only the user moves: drag, arrows, dots. No timer.
final class ManualCarouselView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let sdk: AdMoai
    private let creative: Creative
    private let pager: UICollectionView
    private let dots = UIPageControl()
    private var current = 0                 // the slide on screen now
    private var shown = false

    init(sdk: AdMoai, creative: Creative) {
        self.sdk = sdk
        self.creative = creative
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        pager = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        pager.isPagingEnabled = true
        pager.showsHorizontalScrollIndicator = false
        pager.dataSource = self
        pager.delegate = self
        pager.register(SlideCell.self, forCellWithReuseIdentifier: SlideCell.id)
        dots.numberOfPages = creative.slides.count
        dots.addTarget(self, action: #selector(dotTapped), for: .valueChanged)
        addSubview(pager)
        addSubview(dots)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        pager.frame = bounds
        dots.frame = CGRect(x: 0, y: bounds.height - 28, width: bounds.width, height: 28)
    }

    // First show: call this when your visibility rule passes for the Carousel
    // (50% of it on screen for one continuous second). A view, not a move.
    func carouselBecameVisible() {
        guard !shown else { return }
        shown = true
        sdk.fireImpression(tracking: creative.tracking)
        sdk.trackSlideView(creative.slides[current])
    }

    // The user dragged and the pager came to rest on a page.
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle(by: .user)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settle(by: .user) }  // released without a fling: no deceleration follows
    }

    // Arrows and dots: the user asked for a page. The scroll ends in
    // scrollViewDidEndScrollingAnimation, which reports it.
    @objc func nextTapped() { scroll(to: current + 1) }
    @objc func previousTapped() { scroll(to: current - 1) }
    @objc private func dotTapped() { scroll(to: dots.currentPage) }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        settle(by: .user)
    }

    private func scroll(to index: Int) {
        guard creative.slides.indices.contains(index) else { return }
        pager.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: true)
    }

    /// The one place a move is reported: once, after the page settled.
    private func settle(by change: SlideChange) {
        let width = max(pager.bounds.width, 1)
        let index = Int((pager.contentOffset.x / width).rounded())
        guard index != current, creative.slides.indices.contains(index) else { return }
        current = index
        dots.currentPage = index
        sdk.trackSlideChange(to: creative.slides[index], by: change)
    }

    // A tap on a slide: open its destination, then record the click.
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let slide = creative.slides[indexPath.item]
        guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
        UIApplication.shared.open(url) { [sdk, creative] opened in
            if opened { sdk.trackSlideClick(slide, in: creative) }       // never fireClick
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        creative.slides.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SlideCell.id, for: indexPath)
        (cell as? SlideCell)?.show(creative.slides[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        collectionView.bounds.size
    }
}

/// One page. Load `image` with your image loader; hide an element whose key is absent.
final class SlideCell: UICollectionViewCell {
    static let id = "slide"
    private let headline = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addSubview(headline)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ slide: Slide) {
        headline.text = text("headline", of: slide)
        headline.isHidden = headline.text == nil
        headline.frame = contentView.bounds.insetBy(dx: 16, dy: 16)
    }
}
```

Wire `nextTapped` and `previousTapped` to your arrow buttons, and call `carouselBecameVisible()`
from the visibility check you already use for impressions. Build a new view for each decision
response: its first show is reported again.

### Example: an automatic Carousel (UIKit)

The same pager, moved by a timer. The timer marks its move automatic **before** it scrolls; a drag
marks the move as the user's and pauses the timer until the page settles. The timer stops when the
Carousel leaves the screen, so nothing moves, and nothing is reported, unseen.

```swift
import AdMoai
import UIKit

/// A Carousel that plays by itself every few seconds, and that the user can still move.
final class AutoPlayCarouselView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let sdk: AdMoai
    private let creative: Creative
    private let pager: UICollectionView
    private let interval: TimeInterval
    private var timer: Timer?
    private var current = 0
    private var shown = false
    private var visible = false
    /// Who started the scroll that is running now. A pager cannot tell you, so you remember it.
    private var movedBy: SlideChange = .user

    init(sdk: AdMoai, creative: Creative, interval: TimeInterval = 4) {
        self.sdk = sdk
        self.creative = creative
        self.interval = interval
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        pager = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        pager.isPagingEnabled = true
        pager.dataSource = self
        pager.delegate = self
        pager.register(SlideCell.self, forCellWithReuseIdentifier: SlideCell.id)
        addSubview(pager)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        pager.frame = bounds
    }

    // Every time your visibility rule passes. The first time is the first show: a view, not
    // a move. Auto-play starts, or resumes, whenever the Carousel is visible.
    func carouselBecameVisible() {
        visible = true
        if !shown {
            shown = true
            sdk.fireImpression(tracking: creative.tracking)
            sdk.trackSlideView(creative.slides[current])
        }
        startTimer()
    }

    // Off screen: stop the timer, so nothing moves (and nothing is reported) unseen.
    func carouselBecameHidden() {
        visible = false
        stopTimer()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { carouselBecameHidden() }
    }

    // The timer advances: mark the move automatic BEFORE starting the scroll.
    // After the last slide it loops back to the first.
    private func advance() {
        guard creative.slides.count > 1 else { return }
        movedBy = .automatic
        let next = (current + 1) % creative.slides.count
        pager.scrollToItem(at: IndexPath(item: next, section: 0), at: .centeredHorizontally, animated: true)
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        settle(by: movedBy)
    }

    // The user grabs the Carousel during auto-play: that move is the user's.
    // Pause while the finger is down, and restart the countdown when the page settles.
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        movedBy = .user
        stopTimer()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        settle(by: .user)
        startTimer()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {                     // released without a fling: no deceleration follows
            settle(by: .user)
            startTimer()
        }
    }

    private func settle(by change: SlideChange) {
        movedBy = .user                      // anything not started by the timer is the user's
        let width = max(pager.bounds.width, 1)
        let index = Int((pager.contentOffset.x / width).rounded())
        guard index != current, creative.slides.indices.contains(index) else { return }
        current = index
        sdk.trackSlideChange(to: creative.slides[index], by: change)
    }

    private func startTimer() {
        stopTimer()
        guard visible else { return }        // a drag that ends off screen does not restart it
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.advance()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let slide = creative.slides[indexPath.item]
        guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
        stopTimer()                          // the user is leaving for the destination
        UIApplication.shared.open(url) { [sdk, creative] opened in
            if opened { sdk.trackSlideClick(slide, in: creative) }
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        creative.slides.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SlideCell.id, for: indexPath)
        (cell as? SlideCell)?.show(creative.slides[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        collectionView.bounds.size
    }
}
```

Call `carouselBecameVisible()` every time your visibility rule passes (it reports the first show
once and resumes auto-play every time) and `carouselBecameHidden()` every time the Carousel leaves
the screen, including when the user comes back from a slide's destination.

Arrows and dots on an automatic Carousel are the user's: set `movedBy = .user` (the default) and
scroll, exactly as in the manual example.

### Example: SwiftUI (manual, or automatic with `autoPlay`)

A `TabView` with the page style. Every change of `selection`, whatever caused it, arrives in
`onChange`; the view remembers whether the next change is its own timer's. Pass
`autoPlay: .seconds(4)` for an automatic Carousel, or leave it out for a manual one.

```swift
import AdMoai
import SwiftUI

/// SwiftUI, manual and automatic in one view: pass `autoPlay` to let it advance by itself.
@available(iOS 17.0, *)
struct CarouselView: View {
    let sdk: AdMoai
    let creative: Creative
    var autoPlay: Duration? = nil                    // e.g. .seconds(4); nil = manual only

    @State private var selection = 0
    @State private var shown = false
    /// Who caused the next change of `selection`. Anything else (a drag, a dot,
    /// an arrow) is the user's.
    @State private var nextChangeBy: SlideChange = .user
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack {
            TabView(selection: $selection) {
                ForEach(Array(creative.slides.enumerated()), id: \.element.slideId) { index, slide in
                    SlidePage(slide: slide)
                        .tag(index)
                        .onTapGesture { open(slide) }
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))   // the dots move it too: the user's
            .onChange(of: selection) { _, index in
                sdk.trackSlideChange(to: creative.slides[index], by: nextChangeBy)
                nextChangeBy = .user
            }
            HStack {
                Button("Previous") { selection = max(selection - 1, 0) }
                Spacer()
                Button("Next") { selection = min(selection + 1, creative.slides.count - 1) }
            }
        }
        .onAppear {                                   // or your own visibility rule
            guard !shown else { return }
            shown = true
            sdk.fireImpression(tracking: creative.tracking)
            sdk.trackSlideView(creative.slides[selection])
        }
        // Auto-play. The countdown restarts after every change, the user's included,
        // and stops when the view goes away.
        .task(id: selection) {
            guard let autoPlay, creative.slides.count > 1 else { return }
            try? await Task.sleep(for: autoPlay)
            guard !Task.isCancelled else { return }
            nextChangeBy = .automatic                 // mark it BEFORE moving
            withAnimation { selection = (selection + 1) % creative.slides.count }
        }
    }

    private func open(_ slide: Slide) {
        guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
        openURL(url, completion: { opened in
            if opened { sdk.trackSlideClick(slide, in: creative) }
        })
    }
}

@available(iOS 17.0, *)
struct SlidePage: View {
    let slide: Slide

    var body: some View {
        VStack {
            if let image = text("image", of: slide) {
                AsyncImage(url: URL(string: image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray }
            }
            if let headline = text("headline", of: slide) { Text(headline).font(.headline) }
        }
    }
}
```

The example needs iOS 17 for `Task.sleep(for:)` and the two-argument `onChange`. On iOS 15 and 16,
use `onChange(of: selection) { index in … }` and `Task.sleep(nanoseconds:)`; nothing else changes.
On iOS 14, also replace `.task(id:)` with a `Timer` and `AsyncImage` with your image loader.

**One view per decision response.** `selection` and `shown` belong to the response the view was
built for. When a new response replaces the Carousel, give the view a new identity, for example
`CarouselView(sdk: sdk, creative: creative).id(requestCount)` with a counter your app increments for
each response, so the new Carousel starts at its first slide and reports its own impression and first
view. In UIKit, build a new Carousel view for each response.

### What not to do

- **Do not call `trackSlideChange` from `scrollViewDidScroll`**, a drag gesture's `onChanged`, or any
  per-frame callback. Report the settled page only.
- **Do not call it before the page settles.** A drag that snaps back is not a move.
- **Do not call `trackSlideView` and `trackSlideChange` for the same move.** `trackSlideChange`
  already sends the view.
- **Do not report the first slide on first show as a move.** It is a view: `trackSlideView`.
- **Do not report a user's arrow or dot tap as `.automatic`**, and do not report your timer's move
  as `.user`. The two are recorded apart. Reporting one as the other makes the record wrong, and it
  cannot be corrected afterwards.
- **Do not keep the timer running while the Carousel is off screen.**
- **Do not call `fireClick` for a Carousel.** A Carousel has no creative-level click: it sends
  nothing. Use `trackSlideClick`.

### Clicks

`trackSlideClick` records the slide's view first if it was not sent yet, then the slide's `default`
click, then the creative's third-party click trackers once for that tap. Call it only when the
destination actually opened (see the examples). Each tap sends its own click, so a slide tapped
twice has one view and two clicks.

### Once per response, and what is billed

- **A slide's view, its `slide_swipe` and its `slide_auto_swipe` are each sent at most once for each
  decision response.** Moving back, looping, or redrawing sends nothing more. A slide the user
  reaches by hand and later again by the timer records one of each. A new response carries new
  signed URLs and counts again.
- **Views and swipes are never billed** and never fire a third-party tracker. The impression and the
  slide clicks are billed as the line item says.

### Older engines

A response from an engine that does not send `slide_swipe` or `slide_auto_swipe` yet is handled for
you: `trackSlideChange` sends the slide's view and nothing else, and never fails. You do not need to
check the engine version or branch on it.

### Upgrading from an app that only calls `trackSlideView`

Nothing breaks: an app that calls `trackSlideView` on every slide keeps working and keeps recording
views, and records no swipes. To report swipes, replace the `trackSlideView` call you make when the
pager settles on a new slide with `trackSlideChange(to:by:)`, and keep `trackSlideView` for the first
slide on first show.

---

## Tap-to-expand

Tap-to-expand is a small teaser that the user can open into a larger view. The format key is
`expandable_banner`, the template style is `expandable`, and it needs `apiVersion: "2025-11-01"`.

### Content keys

| Key | Type | Required |
|---|---|---|
| `teaser_image` | image | Yes |
| `expanded_image` | image | Yes |
| `destination_url` | url | Yes |
| `teaser_headline` | text | No |
| `headline` | text | No |
| `supporting_text` | text | No |
| `cta_text` | text | No |
| `disclaimer` | text | No |

`teaser_image` and `teaser_headline` belong to the compact state. `expanded_image`, `headline`,
`supporting_text`, `cta_text` and `disclaimer` belong to the expanded state. Both states arrive in
the same creative.

### How to render it

1. Show the teaser in the compact state, with `teaser_image` and `teaser_headline` when present.
2. When the user taps the teaser, expand to the larger view with the expanded keys.
3. Give the user a way to close the expanded view.
4. Open `destination_url` only when the user taps the call to action or the expanded content, never
   when they expand.

You choose how the expansion looks and animates.

### Tracking

| Event | When | Call |
|---|---|---|
| Impression | The teaser is on screen. | `sdk.fireImpression(tracking: creative.tracking)` |
| Expand | The ad actually expanded. | `sdk.fireExpand(tracking: creative.tracking)` |
| Close | The expanded view actually closed. | `sdk.fireClose(tracking: creative.tracking)` |
| Click | The user taps through and the destination opens. | `sdk.fireClick(tracking: creative.tracking)` |

**Expanding is not a click.** `fireExpand` and `fireClose` are custom events (`expand`, `close`).
They send no click and are never billed as one. Only `fireClick` records a click, and only when the
destination opens. Call `fireExpand` and `fireClose` when the state has really changed, not when a
gesture starts that may be cancelled. Admoai counts at most one expand and one close for each
served ad, so a second call does no harm.

```swift
import AdMoai
import SwiftUI

@available(iOS 15.0, macOS 12.0, *)
struct TapToExpandView<Extra: View>: View {
    let creative: Creative
    let sdk: AdMoai
    @ViewBuilder let expandedExtra: () -> Extra          // room for fields an operator adds
    @State private var expanded = false
    @State private var impressionSentFor: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let c = creative.contents
        if let teaser = c.text("teaser_image"), let expandedImage = c.text("expanded_image"),
           let destination = c.text("destination_url") {
            Group {
                if expanded {
                    VStack(alignment: .leading, spacing: 8) {
                        // The expanded content opens the destination, so it works without cta_text.
                        VStack(alignment: .leading, spacing: 8) {
                            AsyncImage(url: URL(string: expandedImage)) { $0.resizable().scaledToFit() } placeholder: { Color.gray.opacity(0.2) }
                            if let headline = c.text("headline") { Text(headline).font(.headline) }
                            if let body = c.text("supporting_text") { Text(body).font(.subheadline) }
                            expandedExtra()
                            if let cta = c.text("cta_text") { Text(cta).font(.callout).bold() }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard let url = URL(string: destination) else { return }
                            openURL(url) { accepted in
                                if accepted { sdk.fireClick(tracking: creative.tracking) }   // only when it opened
                            }
                        }
                        if let disclaimer = c.text("disclaimer") { Text(disclaimer).font(.caption2) }
                        Button("Close") {
                            expanded = false
                            sdk.fireClose(tracking: creative.tracking)       // the view is now closed
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        AsyncImage(url: URL(string: teaser)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                            .frame(height: 100).clipped()
                        if let title = c.text("teaser_headline") { Text(title).font(.headline) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        expanded = true
                        sdk.fireExpand(tracking: creative.tracking)          // the view is now expanded
                    }
                }
            }
            .onAppear(perform: reportImpression)                             // your visibility callback
            .onChange(of: creative.responseID) { _ in                        // a new ad in the same view
                expanded = false                                             // never inherit the last ad's state
                reportImpression()
            }
        }
    }

    private func reportImpression() {
        guard impressionSentFor != creative.responseID else { return }
        impressionSentFor = creative.responseID
        sdk.fireImpression(tracking: creative.tracking)
    }
}

@available(iOS 15.0, macOS 12.0, *)
extension TapToExpandView where Extra == EmptyView {
    init(creative: Creative, sdk: AdMoai) {
        self.init(creative: creative, sdk: sdk) { EmptyView() }
    }
}
```

Fire the impression when the teaser is first on screen, not while you build the view. The expanded
content opens the destination too, so an ad without `cta_text` can still be opened.

---

## Branded Assets

Branded Assets is a transparent branded image that your app places in its own interface. The
first asset context is a vehicle marker on a map. The format key is `branded_assets`, and it needs
`apiVersion: "2025-11-01"`.

### Reading the asset

`creative.metadata?.assetContext` says what the asset is for: `"vehicle_marker"`. It is `nil` for
every other format, and an unknown value is kept as sent.

| Content key | Type | Required |
|---|---|---|
| `branded_image` | image | yes |
| `accessible_label` | text | no |
| `destination_url` | url | no |

```swift
let contents = creative.contents
if creative.metadata?.assetContext == "vehicle_marker",
   let image = contents.getContent(key: "branded_image")?.value.description {
    let label = contents.getContent(key: "accessible_label")?.value.description
    placeVehicleMarker(imageURL: image, accessibilityLabel: label)   // your map code
}
```

Use `accessible_label` as the image's accessibility label when it is present. When
`destination_url` is absent, the asset can be tapped but has nowhere to go: do not show a button
that opens nothing.

### Tracking

| Event | When | Call |
|---|---|---|
| Impression | the asset is on screen | `sdk.fireImpression(tracking: creative.tracking)` |
| Asset tap | the user tapped the asset | `sdk.fireAssetTap(tracking: creative.tracking)` |
| Click | the user opens the destination | `sdk.fireClick(tracking: creative.tracking)` |

**An asset tap is not a click.** `fireAssetTap` is a custom event (`asset_tap`). It sends no click
and is never billed as one. AdMoai counts at most one asset tap for each served ad. When a tap
opens the destination straight away, call `fireAssetTap` and then `fireClick`. When a tap only
shows your own detail view, call `fireClick` later, and only if the user opens the destination.
Without a `destination_url` there is no click tracker, and `fireClick` sends nothing.

```swift
func onAssetTapped(_ creative: Creative) {
    sdk.fireAssetTap(tracking: creative.tracking)         // not a click
    showAssetDetail(creative)                             // what your interface does for a tap
}

func onDestinationChosen(_ creative: Creative) {
    guard let s = creative.contents.getContent(key: "destination_url")?.value.description,
          let url = URL(string: s) else { return }        // no destination, no click
    UIApplication.shared.open(url) { opened in
        if opened { sdk.fireClick(tracking: creative.tracking) }
    }
}
```

---

## Standard Video

Standard Video is a video with a poster image and optional text. The format key is
`standard_video`, it has one style (`default`), and it needs `apiVersion: "2025-11-01"`. It is
delivered as JSON video, so everything in [Video Ad Support](#video-ad-support) and
[Video Tracking Events](#video-tracking-events) applies; this section lists only what the standard
adds. There is no VAST.

- `creative.metadata?.format` is `video` and `creative.delivery` is `json`. The file URL is in `video_asset`.
- The ad is never skippable: the response has no skippable setting and no skip offset. Add no skip control and fire no skip event.

| Key | Type | Required |
|---|---|---|
| `video_asset` | video | Yes |
| `poster_image` | image | Yes |
| `brand_logo` | image | No |
| `headline` | text | No |
| `supporting_text` | text | No |
| `cta_text` | text | No |
| `destination_url` | url | No |
| `disclaimer` | text | No |

`creative.metadata?.duration` and `aspectRatio` can also be present. Show `poster_image` first. If the
video cannot load or play, keep showing it instead of a black view, and fire only the events that
really happened.

| Event | When | Call |
|---|---|---|
| Impression | The ad is on screen, before playback starts. | `sdk.fireImpression(tracking: creative.tracking)` |
| `start`, `first_quartile`, `midpoint`, `third_quartile` | Playback itself reaches 0%, 25%, 50%, 75%. A seek past a point does not fire it. | `sdk.fireVideoEvent(tracking: creative.tracking, key: "<key>")` |
| `complete` | Playback itself reaches 98%. | `sdk.fireVideoEvent(tracking: creative.tracking, key: "complete")` |
| Click | The user taps and the destination opens. | `sdk.fireClick(tracking: creative.tracking)` |

**No click without a destination.** When `destination_url` is absent the creative has no click
tracker: show no tappable call to action, and `fireClick` sends nothing. Admoai stores the events as
you send them and adds no `start` or quartile for you.

```swift
import AVKit
import AdMoai
import Combine
import SwiftUI

@available(iOS 15.0, macOS 12.0, *)
struct StandardVideoView: View {
    let creative: Creative
    let sdk: AdMoai
    @State private var player: AVPlayer?
    @State private var ready = false                     // the poster stays until the video can play
    @State private var observer: Any?
    @State private var statusWatch: AnyCancellable?
    @State private var fired = Set<String>()
    @State private var lastSeconds: Double?
    @State private var impressionSentFor: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let c = creative.contents
        if let poster = c.text("poster_image"), c.text("video_asset") != nil {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    AsyncImage(url: URL(string: poster)) { $0.resizable().scaledToFit() } placeholder: { Color.black }   // also the fallback
                    if ready, let player { VideoPlayer(player: player) }   // never over the poster until it can play
                }
                if let logo = c.text("brand_logo") {                       // hide each optional element when nil
                    AsyncImage(url: URL(string: logo)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                        .frame(height: 24)
                }
                if let headline = c.text("headline") { Text(headline).font(.headline) }
                if let body = c.text("supporting_text") { Text(body).font(.subheadline) }
                if let cta = c.text("cta_text"), c.text("destination_url") != nil { Text(cta).font(.callout).bold() }
                if let disclaimer = c.text("disclaimer") { Text(disclaimer).font(.caption2) }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard let s = c.text("destination_url"), let url = URL(string: s) else { return }   // no destination: no tap, no click
                openURL(url) { accepted in
                    if accepted { sdk.fireClick(tracking: creative.tracking) }
                }
            }
            .onAppear(perform: start)                            // your visibility callback
            .onDisappear(perform: stop)                          // off screen: stop playing and counting
            .onChange(of: creative.responseID) { _ in            // a new ad in the same view
                stop()
                fired = []
                start()
            }
        }
    }

    private func start() {
        guard player == nil, let s = creative.contents.text("video_asset"), let video = URL(string: s) else { return }
        if impressionSentFor != creative.responseID {
            impressionSentFor = creative.responseID
            sdk.fireImpression(tracking: creative.tracking)      // before playback
        }
        let tracking = creative.tracking                         // this ad's tracking, even if the view is reused
        let p = AVPlayer(url: video)
        statusWatch = p.currentItem?.publisher(for: \.status).sink { ready = ($0 == .readyToPlay) }   // failed: poster again
        lastSeconds = nil
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { time in
            guard p.timeControlStatus == .playing,               // only real playback counts
                  let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
            let now = time.seconds
            defer { lastSeconds = now }
            // Count only playback that moved forward a little since the last tick; a seek is a jump.
            guard let last = lastSeconds else { fire("start", tracking); return }
            guard now > last, now - last <= 1.0 else { return }
            for (key, threshold) in [("first_quartile", 0.25), ("midpoint", 0.5),
                                     ("third_quartile", 0.75), ("complete", 0.98)]
            where last / d < threshold && now / d >= threshold {
                fire(key, tracking)
            }
        }
        player = p
        p.play()
    }

    private func fire(_ key: String, _ tracking: Tracking) {
        if fired.insert(key).inserted { sdk.fireVideoEvent(tracking: tracking, key: key) }
    }

    private func stop() {
        player?.pause()
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        statusWatch = nil
        player = nil
        ready = false
    }
}
```

---

## Save to Wallet

A Save to Wallet ad is an ordinary native creative whose tap leads to a pass, such as a voucher, that
the viewer can keep in the wallet of their phone. The format key is `save_to_wallet`. It needs
`apiVersion: "2025-11-01"`, and your app must declare that it shows these ads.

**There is no wallet code in the SDK or in your app**: no wallet framework, entitlement or permission.
Your app draws the creative and opens one link in the system browser. Admoai prepares the pass, and
counts who saved it: your app reports nothing about it.

### Step 1: declare it

Call `sdk.enableSaveToWallet()` once, after you create your `AdMoai`.

- Without the declaration, this app is never served a Save to Wallet ad; the placement's other ads
  serve as usual. Updating the SDK alone never declares it.
- `sdk.saveToWalletEnabled` reads it back, and `sdk.disableSaveToWallet()` withdraws it.
- It is separate from the Lead Generation and survey declarations. Declare any of them, or all.
- The request then lists `save_to_wallet` in `interactiveExperience.supportedTypes`.

### Step 2: draw the creative

| Key | Type | Always sent |
|---|---|---|
| `image` | image | Yes |
| `destination_url` | url | Yes |
| `brand_logo` | image | No |
| `headline` | text | No |
| `supporting_text` | text | No |
| `cta_text` | text | No |

`creative.template?.style` is `default`. Hide any element whose key is absent.

### Step 3: open the link in the system browser

| Event | When | Call |
|---|---|---|
| Impression | The ad is on screen. | `sdk.fireImpression(tracking: creative.tracking)` |
| Click | The user taps and the link opens. | `sdk.fireClick(tracking: creative.tracking)` |

`destination_url` is a private link, made for this viewer and this response:

- **Open it exactly as received, including the part after `#`.** Without that part no pass can be saved.
- **Open it in the system browser** with `UIApplication.shared.open` (or SwiftUI's `openURL`), never in a
  `WKWebView` or an `SFSafariViewController`.
- **Only when the user taps.** Do not load, preview or check it beforehand.
- **Do not log it, store it or send it anywhere**, and add nothing to it.
- **It expires.** Show the creative of a recent response; do not keep one to show another day.

```swift
import AdMoai
import SwiftUI

/// Once, after you create your `AdMoai`.
func declareSaveToWallet(_ sdk: AdMoai) {
    sdk.enableSaveToWallet()
}

@available(iOS 15.0, *)
struct SaveToWalletView: View {
    let creative: Creative
    let sdk: AdMoai
    @State private var impressionSentFor: String?

    private func value(_ key: String) -> String? {
        creative.contents.getContent(key: key)?.value.description
    }

    var body: some View {
        if let image = value("image"), let link = value("destination_url"), let url = URL(string: link) {
            Button { open(url) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    AsyncImage(url: URL(string: image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray.opacity(0.2) }
                        .frame(height: 220)
                        .clipped()
                    if let logo = value("brand_logo") {                              // hide when nil
                        AsyncImage(url: URL(string: logo)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }
                            .frame(height: 24)
                    }
                    if let headline = value("headline") { Text(headline).font(.headline) }
                    if let body = value("supporting_text") { Text(body).font(.subheadline) }
                    if let cta = value("cta_text") { Text(cta).font(.callout).bold() }
                }
            }
            .buttonStyle(.plain)
            .onAppear(perform: reportImpression)                                     // or your own visibility rule
            .id(creative.tracking.impressions?.first?.url)                           // a new ad here appears anew
        }
    }

    private func open(_ url: URL) {
        UIApplication.shared.open(url) { opened in                                   // the system browser
            if opened { sdk.fireClick(tracking: creative.tracking) }                 // only when it opened
        }
    }

    private func reportImpression() {
        let served = creative.tracking.impressions?.first?.url ?? ""                 // new with every response
        guard impressionSentFor != served else { return }
        impressionSentFor = served
        sdk.fireImpression(tracking: creative.tracking)
    }
}
```

`onAppear` stands in for your own visibility rule: in a scrolling view it can run while the ad is still
off screen. Keep the rule above `.id(...)`, so that it runs again when another ad takes this one's place.
On iOS 14 replace `AsyncImage` with your image loader.

What the viewer sees after the tap: the browser opens a short Admoai page, and then the pass. If the
pass is no longer available, that page says so. Your app does nothing in either case.

In a [Journey](#journey-ads), this ad is a screen like any other: ask for the next one with the same
`sessionId` when your activity moves on, whether or not the viewer saved the pass.

---

## Templates based on a standard

An operator can create a template **based on** a standard and add fields of their own. The format
stays the standard's; the creative simply carries more keys. The response then has:

- every content key of the standard that is set, in the standard's order, and
- the operator's extra keys, after them.

The format key and version are the standard's, and `templateSource` is `based_on_standard`: a
derived Carousel reports `carousel`, a derived Tap-to-expand reports `expandable_banner`. The
standard's own keys and tracking events behave exactly as in its section above, and an extra key
never replaces a standard key. (`creative.template?.key` is the operator's template key, not the
standard's, so never choose a renderer from it.)

So your app should:

1. **Pick the renderer from `effectiveStandardFormatKey`**, as in [Detecting the format](#detecting-the-format), and render the standard part with that format's renderer.
2. **Read the extra keys by name** (`contents.text("expanded_headline")`) and show the ones you know how to show. Extra keys use the same `key`, `type` and `value` shape as every other key; read `type` to decide how to show a value.
3. **Treat extra keys as optional**, unless your own template contract says otherwise.
4. **Ignore extra keys you do not know.** Do not fail, do not show an error and do not drop the ad.
5. **Leave custom tracking events alone** unless your app has a reason to fire one. Operators can add their own; fire one with `sdk.fireCustomEvent(tracking: creative.tracking, key: "<key>")` when the user does the matching action.

A template based on Sponsored Pin Locations works the same way: it reports `sponsored_pin_location`
and `creative.matchedPoints` carries the pins, with the operator's extra keys in `creative.contents`.

### Worked example

An operator built the template `promo_expandable` on Tap-to-expand and added a text field
`expanded_headline` that should appear in the expanded view. The response contains the
Tap-to-expand keys that are set (the three required ones and any optional ones) followed by `expanded_headline`, with `effectiveStandardFormatKey` =
`expandable_banner` and `templateSource` = `based_on_standard`. `TapToExpandView` is the one from
[Tap-to-expand](#tap-to-expand); the extra key goes in its `expandedExtra` slot.

```swift
import AdMoai
import SwiftUI

@available(iOS 15.0, macOS 12.0, *)
@ViewBuilder
func adView(for creative: Creative, sdk: AdMoai) -> some View {
    switch creative.metadata?.effectiveStandardFormatKey {
    case "expandable_banner":
        // Standard part: the standard renderer. Extra part: read by name, shown only when set.
        TapToExpandView(creative: creative, sdk: sdk) {
            if let extra = creative.contents.text("expanded_headline") {
                Text(extra).font(.title3)
            }
        }
    default:
        EmptyView()                                  // nothing to render: no view, no event
    }
}
```

Because the format key is the standard's, the same `case` renders the plain standard Tap-to-expand
(no `expanded_headline`, so the extra view is simply absent) and every operator template based on it.

---

## Lead Generation forms

### What it is and what you need

A Lead Generation ad is a native creative that your app renders as it renders any other. When the
viewer taps it, Admoai's hosted form opens inside your app, either in place of the creative
(inline) or full screen. The viewer fills it in and submits. **Your app never sees the answers**:
they go to the advertiser.

You need:

- **SDK 1.11.0 or newer.** Older versions do not read the form from the response.
- **iOS 14 or newer.** The form needs UIKit and WebKit. On macOS `makeLeadFormController` returns `nil`.
- **`SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01")`.** Without the
  `apiVersion` the engine does not return a form.
- **Imports:** `AdMoai`, `UIKit`, and `SafariServices` (to open the form's links).

The dependency line, with the version that contains the form:

```swift
.package(url: "https://github.com/admoai/admoai-ios.git", from: "1.11.0")
```

### Quick start

An app-setup function that opts in, and one class that does the rest: request, render, prepare,
handle the tap, show the form, give the viewer a way out, and handle the delegate. The `render`,
`hideCreative` and `openDestination` stubs at the bottom stand for your own UI. The
retry offer, the loading UI and the inline close control are real code. The listing compiles as written. The steps
below explain each part.

- **One `AdMoai` for the whole app.** `AdMoai` is a struct, but every copy shares the opt-in, the
  session and the live forms. Build it once at app setup and give every host the same holder (`AppAds` in the listing): the
  user set by `setUserConfig` lives in the copy it was called on, so switch users in one place
  that every screen reads. Never build one per ad slot.
- **Keep a strong reference to the controller** while the creative is on screen (the host's
  `controller`). Releasing it tears the form down.

```swift
import AdMoai
import SafariServices
import UIKit

/// The viewer's profile, held in memory. The SDK reads `availableKeys` on every ad request.
/// Without the viewer's consent it lists no key and gives no value.
final class ProfileValues: LeadFormValueProvider {
    private let profile: [StandardAttributeKey: String] = [
        .fullName: "Alex Rider",
        .email: "alex@example.com",
    ]
    private let viewerConsented: Bool

    init(viewerConsented: Bool) {
        self.viewerConsented = viewerConsented
    }

    var availableKeys: Set<StandardAttributeKey> {
        viewerConsented ? Set(profile.keys) : []
    }

    /// Called off the main thread, after a tap: do not touch UIKit here.
    func value(for key: StandardAttributeKey) async -> String? {
        viewerConsented ? profile[key] : nil
    }
}

/// The app's one `AdMoai`, built once at app setup and handed to every screen that shows ads.
/// It is a class so every screen reads the same value: `AdMoai` is a struct, and the user set by
/// `setUserConfig` lives in the copy it was called on.
@MainActor
final class AppAds {
    private(set) var sdk: AdMoai
    /// Moves on every user change, so an ad requested for the previous user can be dropped.
    private(set) var userGeneration = 0

    init(userId: String, viewerConsented: Bool) {
        sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"))
        sdk.setUserConfig(id: userId)
        sdk.enableInteractiveExperiences(valueProvider: ProfileValues(viewerConsented: viewerConsented))
    }

    func userSignedIn(id: String, values: LeadFormValueProvider) {
        sdk.setUserConfig(id: id)                    // a new id disposes every live form
        sdk.enableInteractiveExperiences(valueProvider: values)
        userGeneration += 1
    }

    func userSignedOut() {
        sdk.clearUserConfig()
        sdk.disableInteractiveExperiences()
        userGeneration += 1
    }
}

@MainActor
final class LeadFormHost: LeadFormControllerDelegate {
    private let ads: AppAds                          // the app's one AdMoai, never a new one per slot
    private let container: UIView                    // you own its size, scrolling and keyboard insets
    private weak var presenter: UIViewController?
    private var creative: Creative?
    private var controller: LeadFormController?      // keep it while the creative is on screen
    private var inlineForm: UIView?
    private var closeButton: UIButton?
    private var presentedForm: UIViewController?
    private var retryAlert: UIAlertController?
    private var creativeUserGeneration = 0          // the user the shown creative was chosen for
    private var loadingOverlay: UIView?

    init(ads: AppAds, presenter: UIViewController, container: UIView) {
        self.ads = ads
        self.presenter = presenter
        self.container = container
    }

    // MARK: Request and render

    func loadAd(fullScreen: Bool) async throws {
        let generation = ads.userGeneration
        let request = ads.sdk.createRequestBuilder()
            .addPlacement(key: "home", format: .native)
            .build()
        let response = try await ads.sdk.requestAds(request)
        // The user changed while the ad loaded: it was chosen for someone else, so drop it.
        guard ads.userGeneration == generation else { return }
        guard let creative = response.body.data?.first?.creatives?.first else { return }
        controller?.dispose()                        // a new ad replaces the previous one and its form
        controller = nil
        if self.creative != nil {
            hideCreative()                           // a previous ordinary ad: no form disposal hides it
        }
        self.creative = nil

        switch creative.interactiveExperience {
        case nil:
            self.creative = creative
            creativeUserGeneration = generation
            render(creative)                         // an ordinary creative
        case .unsupported?:
            return                                   // do not show it: a tap would open nothing
        case let .leadGeneration(experience)?:
            let presentation: LeadFormPresentation = fullScreen ? .fullScreen : .inline
            guard let controller = ads.sdk.makeLeadFormController(for: experience, presentation: presentation) else {
                return                               // not opted in, or no secure form view: do not show it
            }
            controller.delegate = self
            self.controller = controller
            self.creative = creative
            creativeUserGeneration = generation
            render(creative)
            controller.prepare()                     // optional: warms the form while the creative is on screen
        }
    }

    /// Call it when the creative is actually on screen, as for any creative.
    func creativeDidAppear() {
        guard let creative, ads.userGeneration == creativeUserGeneration else { return }
        ads.sdk.fireImpression(tracking: creative.tracking)
    }

    // MARK: The tap

    func creativeTapped() {
        guard let creative else { return }
        guard ads.userGeneration == creativeUserGeneration else {
            hideCreative()                           // chosen for the previous user: never opened for this one
            self.creative = nil
            return
        }
        guard let controller else {
            if openDestination(creative) {           // an ordinary creative: click only when it opened
                ads.sdk.fireClick(tracking: creative.tracking)
            }
            return
        }
        guard inlineForm == nil, presentedForm == nil else {
            // The form is already up. After a retryable failure whose offer could not be shown
            // (the form was off screen), the tap retries.
            if case .failed(_, retryable: true) = controller.state, retryAlert == nil {
                showLoading(true)
                controller.retry()
            }
            return
        }
        if controller.presentation == .fullScreen,
           presenter?.viewIfLoaded?.window == nil || presenter?.presentedViewController != nil {
            return                                   // nothing to present from: no open, no click
        }
        controller.open()                            // first: it can end the form at once

        switch controller.state {
        case .expired, .disposed, .failed(_, retryable: false):
            closeForm(controller)                    // no click: there is no form to show
            return
        default:
            break
        }

        ads.sdk.fireClick(tracking: creative.tracking)   // once; the SDK fires no second click
        switch controller.presentation {
        case .inline:
            let form = controller.formView
            form.frame = container.bounds
            form.autoresizingMask = [.flexibleWidth, .flexibleHeight]   // follows rotation
            container.addSubview(form)
            inlineForm = form
            addCloseControl()                        // the form draws no Close while it loads
        case .fullScreen:
            let form = controller.formViewController   // cached: the same one every time
            presentedForm = form
            presenter?.present(form, animated: true) { [weak self] in
                // The transition is still finishing inside this block: offer on the next main-loop turn.
                DispatchQueue.main.async { self?.screenDidAppear() }
            }
        }
        if controller.state != .visible {
            showLoading(true)                        // laid OVER the form's view, never instead of it
        }
    }


    /// Call it when the form is back in view: from `viewDidAppear`, when an inline form's cell is
    /// displayed again, and after another form's retry offer closed. A retryable failure that arrived
    /// while the offer could not be shown gets it now. The listing calls it once a full-screen form has
    /// finished sliding in.
    func screenDidAppear() {
        guard let controller, inlineForm != nil || presentedForm != nil,
              case .failed(_, retryable: true) = controller.state else { return }
        if offerRetry(for: controller) {
            showLoading(false)
        }
    }

    // MARK: LeadFormControllerDelegate

    func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
        if case .failed(_, retryable: true) = state {
            // the retry offer stays while the form is failed
        } else {
            withdrawRetryOffer()
        }
        switch state {
        case .visible:
            showLoading(false)
        case .failed(_, retryable: true):
            // The loading UI, with its Close, stays until the retry offer is really on screen: the
            // viewer always has a way out. Before a tap there is nothing to offer; the tap retries.
            if inlineForm != nil || presentedForm != nil, offerRetry(for: controller) {
                showLoading(false)
            }
        case .failed(_, retryable: false), .expired:
            closeForm(controller)
        case .disposed:                              // closed by you or by the SDK
            removeForm(controller)
        default:
            break                                    // idle ... readyToShow, submitting, submitted
        }
    }

    func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
        closeForm(controller)                        // the form's Close or "Not now"
    }

    func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose) {
        // Never inside the form. A full-screen form is on screen: present the link from it.
        (presentedForm ?? presenter)?.present(SFSafariViewController(url: url), animated: true)
    }

    // MARK: The way out

    /// Presented OVER the form, so a full-screen modal does not hide it. Retry or Close, never a dead end.
    /// Shown only while the form's view is in a window, from a presenter that is in a window and is not
    /// presenting or transitioning. Otherwise nothing is shown now (and the loading UI with its Close
    /// stays): `screenDidAppear()` offers it when the form is back in view.
    @discardableResult
    private func offerRetry(for controller: LeadFormController) -> Bool {
        guard retryAlert == nil, controller.formView.window != nil,
              let host = presentedForm ?? presenter, host.viewIfLoaded?.window != nil,
              host.presentedViewController == nil, host.transitionCoordinator == nil else { return false }
        let alert = UIAlertController(title: "Could not load the form", message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Retry", style: .default) { [weak self] _ in
            self?.retryAlert = nil
            self?.showLoading(true)                  // back to the loading UI, with its Close
            controller.retry()
        })
        alert.addAction(UIAlertAction(title: "Close", style: .cancel) { [weak self] _ in
            self?.retryAlert = nil
            controller.dispose()
        })
        host.present(alert, animated: true)
        guard host.presentedViewController === alert else { return false }   // refused: never kept
        retryAlert = alert
        return true
    }

    private func withdrawRetryOffer() {
        retryAlert?.dismiss(animated: false)
        retryAlert = nil
    }

    /// An inline form draws no Close while it loads or between its first stage and its confirmation.
    private func addCloseControl() {
        let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
            self?.controller?.dispose()
        })
        button.setTitle("Close", for: .normal)
        button.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(button)                 // over the form, in the corner
        NSLayoutConstraint.activate([
            button.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
        ])
        closeButton = button
    }

    private func closeForm(_ controller: LeadFormController) {
        controller.dispose()                         // reports .disposed, which removes the form
    }

    private func removeForm(_ controller: LeadFormController) {
        withdrawRetryOffer()
        closeButton?.removeFromSuperview()
        inlineForm?.removeFromSuperview()
        presentedForm?.presentingViewController?.dismiss(animated: true)   // the form, not an alert above it
        closeButton = nil
        inlineForm = nil
        presentedForm = nil
        showLoading(false)
        if self.controller === controller {
            self.controller = nil
            creative = nil                           // a tap must not fire a click for a form that is gone
            hideCreative()                           // or request a new ad
        }
    }

    // MARK: Your app's own UI (stubs)

    private func render(_ creative: Creative) {}
    private func hideCreative() {}

    /// Your loading UI, laid OVER the form's view, never instead of it: the form keeps loading under it.
    /// A full-screen form has no Close of its own while it loads, so the overlay carries one.
    private func showLoading(_ on: Bool) {
        guard on else {
            loadingOverlay?.removeFromSuperview()
            loadingOverlay = nil
            return
        }
        guard loadingOverlay == nil, let controller else { return }
        let overlay = UIView(frame: .zero)
        overlay.backgroundColor = .systemBackground
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.startAnimating()
        overlay.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
        ])
        if presentedForm != nil {
            let close = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
                self?.controller?.dispose()
            })
            close.setTitle("Close", for: .normal)
            close.translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(close)
            NSLayoutConstraint.activate([
                close.topAnchor.constraint(equalTo: overlay.safeAreaLayoutGuide.topAnchor, constant: 8),
                close.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -8),
            ])
        }
        let parent: UIView = presentedForm?.view ?? controller.formView
        overlay.frame = parent.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        parent.addSubview(overlay)
        loadingOverlay = overlay
    }
    private func openDestination(_ creative: Creative) -> Bool { false }   // true when it opened
}
```

#### SwiftUI

Inline, wrap the form's view in a `UIViewRepresentable`. Full screen, present `formViewController`
from the view controller that hosts your SwiftUI view. The rest (request, controller, delegate,
retry offer, close control) is the host above, held by your view model.

```swift
import AdMoai
import SwiftUI
import UIKit

/// An inline form inside a SwiftUI hierarchy. Keep the controller in an object that outlives the
/// view (a model or view model): releasing the controller tears the form down.
struct InlineLeadForm: UIViewRepresentable {
    let controller: LeadFormController

    func makeUIView(context: Context) -> UIView {
        controller.formView
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// A full-screen form is presented by a view controller: use the one that hosts your SwiftUI view.
@MainActor
func presentLeadForm(_ controller: LeadFormController, from host: UIViewController) {
    host.present(controller.formViewController, animated: true)
}
```

### Step 1: declare support in the ad request

Opting in tells the engine two things: that this app can open a form, and which contact values it
already holds, by name only. In the Quick start it is `AppAds.init`, run once at app setup.

```swift
sdk.enableInteractiveExperiences(valueProvider: ProfileValues(viewerConsented: true))   // opt in, once
sdk.disableInteractiveExperiences()                                // opt out
sdk.interactiveExperiencesEnabled                                  // Bool: opted in and the platform can show a form
```

The keys are the cases of `StandardAttributeKey`:

| Case | Wire key | Type | Form input | Limits |
|---|---|---|---|---|
| `.firstName` | `firstName` | String | text | trimmed, not empty, at most 256 characters |
| `.lastName` | `lastName` | String | text | same |
| `.fullName` | `fullName` | String | text | same |
| `.email` | `email` | String | email | same |
| `.phone` | `phone` | String | phone | same |
| `.age` | `age` | String | number | same; a whole number as text, for example `"34"` |
| `.gender` | `gender` | String | a choice | one of `female`, `male`, `other`, `prefer_not_to_say` |

Every value you return is a Swift `String`; the form's input type decides how the viewer sees and
edits it.

There are no Custom keys: the advertiser's own questions are always typed by the viewer.

- The key names go on every decision request while you are opted in. Values never do.
- **Without the opt-in, this app is never served a Lead Generation ad**; the placement's other ads
  serve as usual. **The key list never decides whether an ad is served**: it only decides which
  fields arrive prefilled, and an empty list is valid.
- A key is a promise that you can supply a value when the form opens. List only keys you hold.
- An app that holds nothing still opts in: the form starts with empty fields. Return `[]` from
  `availableKeys`.
- **When the signed-in user changes,** call `enableInteractiveExperiences(valueProvider:)` again with
  the new user's provider (a new instance: the same one changes nothing), or call
  `disableInteractiveExperiences()` on logout. Open forms are disposed, and no value of the old user
  reaches a new form. `setUserConfig(id:)` with a new id and `clearUserConfig()` also dispose live
  forms but keep your provider, so replace it too. `disposeAllLeadForms()` disposes every live form
  without opting out, and it is synchronous: every form is disposed before it returns. Use it when the
  screens that hold them go away.
- `AdMoai` is a struct. Keep your `sdk` in a `var` wherever you call `setUserConfig` or
  `clearUserConfig`, and keep one for the whole app (see the Quick start).

### Step 2: read the response

For every creative, switch on `creative.interactiveExperience`:

| Value | What to do |
|---|---|
| `nil` | an ordinary creative: render it as today |
| `.unsupported` | do not show this creative: a tap would have nothing to open |
| `.leadGeneration(experience)` | render the creative as today, create a controller, and fire the impression when the creative is on screen (`creativeDidAppear`) |

The creative of the `lead_generation` format carries these four content keys:

| Key | What it is |
|---|---|
| `image` | the creative's image |
| `headline` | the headline |
| `supporting_text` | the supporting text |
| `cta_text` | the call to action |

There is no `destination_url`: a Lead Generation creative has no destination, and its tap opens the
form. Read the keys as for any native creative (see [Optional content](#optional-content-absent-means-not-set)).

The descriptor `experience` carries `formId`, `preparedVersionId`, `formInstanceId`, `expiresAt` and
`prefillAttributeKeys`. Pass it to `makeLeadFormController(for:presentation:)`, with `.inline` or
`.fullScreen`. That is the `loadAd` method of the Quick start.

- **A served form can be opened for 15 minutes.** After that, the next `prepare()` or `open()` reports
  `.expired` (there is no timer). The SDK judges the time on a monotonic clock anchored to the
  server's time, so a wrong device clock does not matter. The 15 minutes are not paused while the
  app is in the background. For an old creative, request a new ad.
- `makeLeadFormController` returns `nil` when you did not opt in, when the platform has no secure
  form view, or when the descriptor's `formInstanceId` is malformed. In each case, do not show the
  creative.

### Step 3: prewarm (optional)

`controller.prepare()` loads the form in a web view in the background while the creative is on
screen, and makes one network round trip per creative. Call it for creatives likely to be tapped.
It is optional: without it, `open()` prepares the form first.

- At most 2 forms prepare in the background at once. A third stays `idle` in a queue until one of the
  two is opened, disposed or failed.
- `open()` never waits for that queue.

### Step 4: the tap

On a tap on a form creative, in this order:

1. Call `controller.open()`. It can end the form at once.
2. Read `controller.state`. If it is `.expired`, `.disposed` or `.failed(_, retryable: false)`, do
   **not** fire the click: close the form and restore or replace the creative.
3. Otherwise call `sdk.fireClick(tracking: creative.tracking)` once, and show the form right
   away: inline, add `controller.formView` to your hierarchy (with
   `form.frame = container.bounds` and
   `form.autoresizingMask = [.flexibleWidth, .flexibleHeight]`, so rotation works); full screen,
   present `controller.formViewController` (the same instance every time).
4. Lay your loading UI over the form's view, and keep it until the delegate reports `.visible`.

A tap on an ordinary creative (no controller) opens its destination (`openDestination`) and fires
the click only when it opened, as for any creative. A Lead Generation creative has no destination.
The listing also drops an ad that finishes loading after the user changed (`userGeneration`): it
was chosen for the previous user.

That is `creativeTapped` in the Quick start. A tap on a form in a retryable failure retries it.

**Never hide the form's view while it loads.** iOS detects visibility itself: a ready form shows as
soon as its view is on screen (in a window, app in the foreground, not hidden, alpha above 0), so a
view covered by your loading UI still counts. There is no not-shown failure on iOS (Android and
Flutter have one, because there the app reports visibility), and no `setVisible`.

### Step 5: values

`LeadFormValueProvider` has two members:

- `availableKeys` is read on every ad request. Answer from memory.
- `value(for:)` is `async`. It is called only after a tap, only for the keys the form asked for and
  you listed. It runs concurrently and **off the main thread**: do not touch UIKit in it.

The SDK waits 1.5 seconds in all. A late value is dropped. An invalid value is dropped (the rules
in Step 1). Return `nil` to leave a field empty. Values go only to the form, and are never stored or
logged.

**Consent.** The SDK does not check consent. Return `nil`, and list no keys, when the viewer has not
consented.

```swift
final class ConsentAwareValues: LeadFormValueProvider {
    private let profile: [StandardAttributeKey: String]
    private let viewerConsented: Bool

    init(profile: [StandardAttributeKey: String], viewerConsented: Bool) {
        self.profile = profile
        self.viewerConsented = viewerConsented
    }

    var availableKeys: Set<StandardAttributeKey> {
        viewerConsented ? Set(profile.keys) : []
    }

    func value(for key: StandardAttributeKey) async -> String? {
        viewerConsented ? profile[key] : nil
    }
}
```

When consent changes, opt in again with a new provider instance.

### Step 6: states

The delegate hears every change of `controller.state` (`LeadFormState`).

| State | What the viewer sees | What your app does |
|---|---|---|
| `idle` | the creative | nothing; `prepare()` or `open()` starts the form (it waits here when two other forms are preparing) |
| `preparing` | the creative | nothing |
| `prepared` | the creative | nothing; `open()` activates it |
| `activating` | your loading UI over the form's view | keep it |
| `readyToShow` | your loading UI over the form's view | nothing: the form is ready and shows as soon as its view is on screen. Never hide the view |
| `visible` | the form (the view is in a window, the app is in the foreground, not hidden, alpha above 0) | hide your loading UI |
| `submitting` | the form, sending | nothing. If the send fails (`submit_failed`) the form shows its own error and goes back to `visible`; your app is not told |
| `submitted(leadId:submittedAt:)` | the confirmation | nothing required; the lead was accepted at `submittedAt` |
| `failed(errorCode:retryable: true)` | your retry offer, over the form | present the retry offer above the form, with Retry (`controller.retry()`) and Close (`dispose()`); withdraw it when the state leaves `.failed` |
| `failed(errorCode:retryable: false)` | your normal content | close the form (`dispose()`), which removes its view |
| `expired` | your normal content | close the form, request a new ad |
| `disposed` | your normal content | remove the form's view and any close control, drop the controller, hide the creative or request a new ad |

**A way out in every state.** The viewer must never be stuck:

- **Full screen.** The form draws its own Close and "Not now" on its first stage and on the
  confirmation. While it loads, and on a failure, your loading UI and your retry offer must offer
  Close too. The listing's `showLoading(_:)` is real code and the one entry point for your loading UI:
  a `UIView` overlay with a `UIActivityIndicatorView` and, for a full-screen form, a Close
  `UIButton` that calls `dispose()`, laid over the form and removed on `.visible` or when the form
  is removed. The listing's retry offer is real code: a `UIAlertController` with Retry and Close,
  presented from `presentedForm ?? presenter`, so it is visible above the full-screen modal. It is
  shown only while the form's view is in a window, from a presenter whose view is in a window and
  that is not presenting or transitioning. Otherwise nothing is shown at that moment, and the loading
  UI with its Close stays, so the viewer always has a way out. Call the host's `screenDidAppear()`
  when the form is back in view: from your screen's `viewDidAppear`, when an inline form's cell is
  displayed again (`tableView(_:willDisplay:forRowAt:)` or its collection-view twin), and on your
  other hosts after one form's retry offer closes. The listing calls it itself once a full-screen
  form has finished sliding in.
- **Inline.** The form draws no Close while it loads or on its middle stages, so your app provides a
  close control that calls `dispose()`. The listing adds a `UIButton` over the form in
  `addCloseControl()` and removes it in `removeForm`. On the first stage and on the confirmation the
  form's own Close is also there, and the app's control may hide then. The retry offer is the same alert, presented
  from `presenter`.
- **Final failure, expiry and an SDK dispose** close and remove the form (`closeForm`, `removeForm`).

### Step 7: closing

| Close path | What the app is told / does |
|---|---|
| the form's Close or "Not now" | `leadFormControllerDidRequestClose`; the app calls `dispose()` |
| inline, while the form loads or on its middle stages (the form draws no Close) | none: your own close control calls `dispose()` |
| full screen, while the form loads or after a failure | none: your loading UI and retry offer carry a Close that calls `dispose()` |
| a back control of the app's own | `handleBack()`; it may lead to a close request |
| system back | none on iOS |
| swipe | none: full screen is a `.fullScreen` modal, and inline has no swipe |
| the app closing it | `dispose()` gives `.disposed` |
| after submit | the confirmation's close, as the first row |
| the SDK closing it | user change, provider change, opt-out or `disposeAllLeadForms()`: `.disposed` |
| failure or expiry | the delegate hears `.failed` or `.expired`; the app closes it (`dispose()`) |

iOS has no system back button. If your screen has its own back control, give the press to the form
first:

```swift
@MainActor
func backPressed(controller: LeadFormController?) -> Bool {
    controller?.handleBack() == true     // true: the form took the press
}
```

While the form is on screen it goes back one stage with the answers kept, or, on its first stage and
on the confirmation, asks to close through `leadFormControllerDidRequestClose`. It returns `false`
when the form is not on screen.

After any close of a Lead Generation form, **hide the creative or request a new ad**. Never open the
same creative again: its form instance has ended. A survey is the exception: a survey that was opened
can be reopened from the same loaded ad, see [Expiry and recovery](#expiry-and-recovery).

A disposed controller never opens again, so a re-tap must not fire a click: drop the controller when
you see `.disposed`.

### Step 8: the Website button and links

The form asks your app to open its https links through the **required** delegate method
`leadFormController(_:openExternalURL:purpose:)`. The purpose is `LeadFormLinkPurpose.privacyPolicy`
or `.websiteCta`.

- Open the link in an `SFSafariViewController`, never inside the form, so the answers typed so far
  stay. Present it from the full-screen form when that is on screen.
- Do not add the form's identifiers or any value to the link.
- The Website click is counted only when the link was handed to your app.
- The Website button appears only after a submission in this session. A reopened form that was
  already sent shows its confirmation with no Website button.

### Request to tracking

| Beacon | Who fires it | When | SDK call | How double counting is prevented |
|---|---|---|---|---|
| impression | your app | when the creative is on screen | `fireImpression(tracking:)` | once per time the creative is shown, as for any creative |
| click | your app | on tap, after `open()` passes the state check | `fireClick(tracking:)` | your app fires it once; the SDK fires no second click |
| form open | the SDK | when the form is first shown to the viewer | automatic | the activation's URL, once per controller, 3 attempts (at once, +1 s, +2 s) |
| form start | the SDK | when the viewer first interacts with a field | automatic | same |
| Website click | the SDK | when the link was handed to your app | automatic | same |
| form submit | Admoai's server, when the form is submitted | when the viewer submits the form | none: your app has nothing to do | counted once per lead by the server |

### Errors

`.failed(errorCode:retryable:)` says why. Decide on retry from `retryable`, never from the code, and
never show the code to the viewer. Log it to understand what happened.

| Code | Retryable | What to show |
|---|---|---|
| `temporary_failure` | yes (see the note) | your retry offer; `retry()` (or the next tap through `open()`) loads it again in the same view. Meaning: no network, 5xx/408/429, a start-up step did not answer in time (page ready 20 s, prepared 30 s, activated 30 s, prefill applied 5 s) |
| `rate_limited` | yes | your retry offer |
| `renderer_gone` | yes before activation, no after | before: your retry offer (fresh page in the same view); after: hide the creative |
| `form_not_available` | no | hide the creative (the page answered 404 or another 4xx) |
| `navigation_blocked` | no | hide the creative (the page tried to leave the form, including a reload) |
| `bridge_error` | no | hide the creative (an unknown bridge version, a refused first `bridge_ready`, a refused message the step waited for, or a message the SDK could not send) |
| `revoked` | no | hide the creative (the form session is no longer valid) |
| `unauthorized` | no | hide the creative (the form session is no longer valid) |

- `temporary_failure` can come back **not** retryable when the page reports it as fatal. Decide from
  `retryable`.
- `expired` is never a failure: it is the `.expired` state.
- A code the catalog marks final is never retryable, whatever the page says.
- Deadlines count foreground time: a viewer who leaves the app mid-load does not come back to a
  failure from the SDK's own deadlines. A page load the system cut while the app was away can still
  fail retryably. The 15 minutes of the form's life are not paused.
- A retry of a form the viewer never opened may wait for a free background slot (Step 3); the state
  stays `.failed` until it starts. A tap retries it at once.
- The SDK logs a warning through your `SDKConfig` logger when the creative's form id is malformed
  ("Lead form not created", or "Form not created" from `makeFormController`), when the page misses a
  handshake deadline ("Lead form page missed the ... deadline"), or when it has no delegate for a link.
- **Nothing is logged** when `makeLeadFormController` or `makeFormController` returns `nil` because
  the form's type was not declared or the device cannot host the form. Check the declaration
  (`interactiveExperiencesEnabled`, `preferenceCollectorEnabled`) when a controller is `nil`.

### Journey Lead Forms

A Journey Takeover can have Lead Generation screens. Such a screen is served as a creative with the
same descriptors as any Lead Generation creative (`interactiveExperience` and `formExperience`) and
is handled exactly like one, with the same controller, steps, states and tracking. Keep your Journey integration as it is
([Journey Ads](#journey-ads)): the same `sessionId`, the same Journey beacons.

- **A Journey with Lead Generation screens is served only to an app that declares support.** Without
  the opt-in, or on a device that cannot host the form, that Journey is never started.
- **Same session, every request.** Declare support on every request of the session, with the same `sessionId`.
- **Form events never complete a Journey.** Sending the form is not the Journey's completion event.
- A request at a Lead Generation stage that does not declare support gets no Lead Generation
  screen. The Journey keeps its place and resumes there on a later request that does.
- **The screen's own tracking.** Fire its impression and click like any other Journey screen; the
  form's own events are the SDK's (see [Request to tracking](#request-to-tracking)).
- Journey Lead Forms are not served in a playground yet.
- A Journey can also have survey screens: see [Journey surveys](#journey-surveys).

### Platform notes

- **Rotation:** set `form.autoresizingMask = [.flexibleWidth, .flexibleHeight]` on an inline form, as in the Quick start; a full-screen form is laid out by its view controller.
- **Process death:** the form and its answers are lost; request a new ad.
- **Keyboard:** inline, your app owns the insets; full screen relies on WKWebView's own scrolling.
- **Dark mode:** the form page draws its own colors.
- **Accessibility:** the web content is exposed to VoiceOver.
- **The secure surface guarantees:** one page and one origin, main frame only; non-persistent
  storage; no pop-ups; not inspectable; navigation away ends the form.
- **Threading:** the controller and the delegate are main-actor; the value provider is not.
- **One `AdMoai` per app:** the background bound (Step 3) and the disposal on a user change are shared
  by every copy of the one you create. Pass that one to every screen.
- **Leads can reach the advertiser's webhook more than once** with the same `lead_id`. Receivers
  should de-duplicate by it.

### Testing your integration

- Use API version `2025-11-01` and a placement with a Lead Generation ad. Ask your Admoai contact for
  a test placement.
- To see `.expired`, wait 15 minutes after the ad was served, then tap.
- To see a failure, turn on airplane mode before the tap: you get `temporary_failure`. Turn it off and retry.
- The simulator works. `formView` needs UIKit.
- Pass your own `Logger` in `SDKConfig` (or watch the `com.admoai.sdk` subsystem) and look for the
  warnings named in Errors.

### For AI coding agents

**Do:**

1. Opt in once, with a provider that answers from memory. Without the opt-in no Lead Generation ad is served; the key list only decides which fields arrive prefilled, and an empty list is valid.
2. Set `apiVersion` to `"2025-11-01"`.
3. Switch on `interactiveExperience` for every creative.
4. Call `open()` before `fireClick`, and check the state between them.
5. Implement all three delegate methods.
6. On `.disposed`, remove the form's view and drop the controller.
7. Request a new ad after a close.
8. Give the viewer a way out in every state: a retry offer over the form with Retry and Close, a loading UI with a Close for a full-screen form (`showLoading(_:)` in the listing), and a close control for an inline form.
9. Keep a strong reference to the controller while the creative is on screen.
10. Use the app's one `AdMoai`.

**Do not:**

1. Put values in the request.
2. Fire form events yourself.
3. Open links inside the form.
4. Retry from the error code.
5. Show a creative whose controller is `nil`.
6. Touch UIKit in `value(for:)`.
7. Hide the form's view while it loads: lay your loading UI over it.
8. Create an `AdMoai` per ad slot.

---

## Preference Collector surveys

A Preference Collector ad is a short survey: one to eight steps of questions (short text, single
choice, multiple choice), then an optional confirmation. Like a Lead Generation ad, it is a
**native creative that your app renders**, and on tap the survey opens in the same secure web view
that the SDK owns. It runs on the same controller, view and delegate as a Lead Generation form, so
everything in [Lead Generation forms](#lead-generation-forms) applies, steps 3 to 8, except what
this section names.

The same section exists, with the same headings in the same order, in the Flutter and Android SDK
READMEs.

### What it is and what you need

| Need | Value |
|---|---|
| Package | `admoai-ios`, the first version with surveys |
| API version | `SDKConfig(apiVersion: "2025-11-01")`, or later. **On `2025-01-01` the engine serves no survey**, and the SDK logs a warning when you declare surveys without one |
| Everything else | As for Lead Generation forms: iOS 14 or newer (UIKit and WebKit; on macOS `makeFormController` returns `nil`), `SafariServices` for the form's links |
| Values | None. A survey never asks your app for a value; you need no `LeadFormValueProvider` |

### Step 1: declare surveys

Call `sdk.enablePreferenceCollector()` once, after you create your `AdMoai`. It is separate from the
Lead Generation opt-in: declare either, or both.

- `sdk.preferenceCollectorEnabled` reads it back. It is `false` on a device that cannot host the form.
- `sdk.disablePreferenceCollector()` withdraws it and closes every open survey. Lead Generation forms stay open.
- `sdk.disableInteractiveExperiences()`, the Lead Generation opt-out, closes Lead Generation forms only. Surveys stay open.
- A change of signed-in user (`setUserConfig(id:)` with another id), or `sdk.disposeAllLeadForms()` on sign-out, closes forms of both types, so no one sees another person's saved answers.
- **Without the declaration, this app is never served a survey** and never opens one; the placement's other ads serve as usual.
- Updating the SDK alone never declares surveys.

What the request carries, `interactiveExperience.supportedTypes`:

| Lead Generation opt-in | Surveys declared | `supportedTypes` |
|---|---|---|
| off | off | no `interactiveExperience` at all |
| on | off | absent (Lead Generation only, as before surveys) |
| off | on | `["preference_collector"]`, with an empty key list |
| on | on | `["lead_generation", "preference_collector"]` |

```swift
import AdMoai

/// Surveys only: no value provider, no Lead Generation opt-in.
func makeSurveyAds() -> AdMoai {
    let sdk = AdMoai(config: SDKConfig(baseUrl: "https://api.admoai.com", apiVersion: "2025-11-01"))
    sdk.enablePreferenceCollector()
    // False on a device that cannot host the form: no survey will be served.
    if !sdk.preferenceCollectorEnabled {
        print("This device cannot host surveys")
    }
    return sdk
}
```

### Step 2: read the response

Read `creative.formExperience`, a `FormExperience?`. It is set for any creative with a form the
SDK can open, a survey or a Lead Generation form, whether or not you declared it:

- `type`: a `FormExperienceType`, `.preferenceCollector` or `.leadGeneration`, compared with `==`. It is open: a type a later SDK adds is a new value, never an error. Read `type.rawValue` to log it.
- `formId`, `formInstanceId`, `preparedVersionId`, `expiresAt`, as for Lead Generation.
- `nil` for an ordinary creative, and for a form this SDK cannot open. **Do not show a creative whose `formExperience` is `nil` while it carries an `interactiveExperience`**: a tap would lead nowhere.

`creative.interactiveExperience` does not change: a survey reads there as
`.unsupported(type: "preference_collector")`, so code written before surveys keeps compiling and
keeps leaving surveys alone.

```swift
import AdMoai

func isSurvey(_ creative: Creative) -> Bool {
    creative.formExperience?.type == .preferenceCollector
}

/// False for a creative whose form this SDK cannot open: do not show it.
func canShow(_ creative: Creative) -> Bool {
    creative.interactiveExperience == nil || creative.formExperience != nil
}
```

### Step 3: the controller

`sdk.makeFormController(for: creative, presentation:)` opens any form type, a survey or a Lead
Generation form, and returns the same `LeadFormController` as `makeLeadFormController`, with
`.inline` or `.fullScreen`. `controller.formType` tells which one it drives. It returns `nil`, never
throws, when the creative's type was not declared, the device cannot host the form, or the creative
has no usable form. **Do not show that creative.**

From here a survey follows Lead Generation steps 3 to 8 (prewarm, the tap, states, closing, links)
with the same `LeadFormControllerDelegate`, `formView` or `formViewController`, and states, and
these differences:

- **No values.** Step 5 does not apply: the SDK asks your app for nothing and sends no prefill.
- **Completion.** `LeadFormState.submitted` carries the survey's receipt, and `state.responseId` reads it (`response_…`). It is the same value as `leadId`; prefer `responseId` for surveys.
- **The Website button** is offered only when the advertiser turned it on in the survey's confirmation, and only on the confirmation after completion. It counts as in Lead Generation step 8.
- **Visibility.** As for Lead Generation on iOS: the SDK sees the form's view on screen, so there is no `setVisible`.
- **Names.** The `LeadForm…` names drive every form type, a survey included: `LeadFormController`, `LeadFormState`, `LeadFormControllerDelegate`, `LeadFormPresentation`, `LeadFormLinkPurpose`, and `disposeAllLeadForms()`, which closes surveys too. There is no separate survey type to learn.

The Lead Generation Quick start's `LeadFormHost` opens surveys unchanged once Step 1 declared them.
Add ONE branch at the top of its `loadAd`, before `switch creative.interactiveExperience`: a
survey's `interactiveExperience` reads `.unsupported`, so without the branch the host drops it.

```swift
if creative.formExperience != nil {
    let presentation: LeadFormPresentation = fullScreen ? .fullScreen : .inline
    guard let controller = ads.sdk.makeFormController(for: creative, presentation: presentation) else {
        return                                   // not declared, or no secure form view: do not show it
    }
    controller.delegate = self
    self.controller = controller
    self.creative = creative
    creativeUserGeneration = generation
    render(creative)
    controller.prepare()                         // optional: warms the survey while the creative is on screen
    return
}
```

The survey's receipt is read in `LeadFormHost.leadFormController(_:didChange:)`, where the Quick
start's `default` case covers `.submitted`; add a case before it:

```swift
case .submitted:
    if let receipt = state.responseId {
        print("survey \(receipt)")
    }
```

Everything else is the Quick start's and applies unchanged: the tap order (`open()` before the
click), the retry offer, the close control, links, and expiry or a final failure ending in
`dispose()`.

**An app with surveys only** does not need the Quick start. This class is a whole inline survey on
a standard Ad, with every step above: it shows the creative, prepares the survey, opens it on the
tap, reopens it on the next tap after the viewer closed it, and hears every outcome. `render`,
`showLoading`, `showRetryOffer` and `hide` stand for your own UI.

```swift
@MainActor
final class SurveyAd: NSObject, LeadFormControllerDelegate {
    private let sdk: AdMoai
    private let container: UIView
    private weak var presenter: UIViewController?
    private var controller: LeadFormController?
    private var creative: Creative?
    private var surveyViews: [UIView] = []
    private var opened = false                             // the survey is on screen
    private var clicked = false                            // one click per ad, reopens included

    init(sdk: AdMoai, container: UIView, presenter: UIViewController) {
        self.sdk = sdk
        self.container = container
        self.presenter = presenter
    }

    /// Shows `creative` and returns true, or returns false: then do not show it.
    func show(_ creative: Creative) -> Bool {
        guard creative.formExperience?.type == .preferenceCollector,
              let controller = sdk.makeFormController(for: creative, presentation: .inline) else {
            return false                                   // not a survey, not declared, or no secure form view
        }
        controller.delegate = self
        self.controller = controller
        self.creative = creative
        opened = false
        clicked = false
        render(creative)
        sdk.fireImpression(tracking: creative.tracking)
        controller.prepare()                               // optional: warms the survey while the creative is on screen
        return true
    }

    /// The viewer tapped the creative: opens the survey, or reopens it after a close.
    func tapped() {
        guard let controller, let creative, !opened else { return }   // one open at a time
        controller.open()                                  // first: it can end the survey at once
        switch controller.state {
        case .expired, .disposed, .failed(_, retryable: false):
            end()                                          // no click for a survey that cannot open
            return
        default:
            break
        }
        opened = true
        if !clicked {                                      // reopening the same ad is not a new click
            clicked = true
            sdk.fireClick(tracking: creative.tracking)
        }
        let form = controller.formView
        form.frame = container.bounds
        form.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let closeButton = UIButton(type: .close, primaryAction: UIAction { [weak self] _ in self?.closeSurvey() })
        closeButton.frame = CGRect(x: container.bounds.width - 44, y: 0, width: 44, height: 44)
        closeButton.autoresizingMask = [.flexibleLeftMargin, .flexibleBottomMargin]
        surveyViews = [form, closeButton]                  // inline: the survey draws no Close on its middle steps
        surveyViews.forEach { container.addSubview($0) }
        showLoading(true)
    }

    func leadFormController(_ controller: LeadFormController, didChange state: LeadFormState) {
        guard controller === self.controller else { return }   // a controller this ad already let go
        switch state {
        case .visible:
            showLoading(false)
        case .submitted:
            print("survey \(state.responseId ?? "")")      // the receipt; never fire an event for it
        case .failed(_, retryable: true):
            if opened {                                    // before the tap, the next tap retries it
                showRetryOffer(retry: { controller.retry() }, close: { [weak self] in self?.closeSurvey() })
            }
        case .failed, .expired, .disposed:
            end()                                          // a reopen past the session ends here too
        default:
            break
        }
    }

    func leadFormControllerDidRequestClose(_ controller: LeadFormController) {
        closeSurvey()                                      // closed halfway or unanswered: the same to your app
    }

    func leadFormController(_ controller: LeadFormController, openExternalURL url: URL, purpose: LeadFormLinkPurpose) {
        presenter?.present(SFSafariViewController(url: url), animated: true)   // .privacyPolicy or .websiteCta
    }

    /// The viewer closed the survey. The creative stays, and its next tap reopens the survey with the
    /// answers saved so far: a disposed controller never opens again, so a new one takes its place.
    private func closeSurvey() {
        guard let closing = controller, let creative else { return }
        controller = nil
        opened = false
        closing.dispose()                                  // removes the form's view
        surveyViews.forEach { $0.removeFromSuperview() }
        surveyViews = []
        guard let next = sdk.makeFormController(for: creative, presentation: .inline) else {
            return end()                                   // surveys withdrawn, or the user changed
        }
        next.delegate = self
        controller = next
    }

    /// The survey can no longer open: remove the ad.
    private func end() {
        guard creative != nil else { return }              // already ended
        let ending = controller
        controller = nil
        creative = nil
        opened = false
        ending?.dispose()
        surveyViews.forEach { $0.removeFromSuperview() }
        surveyViews = []
        hide()                                             // then request a new ad
    }

    private func render(_ creative: Creative) {}          // your creative UI
    private func showLoading(_ visible: Bool) {}           // your loading UI, over the form's view
    private func showRetryOffer(retry: @escaping () -> Void, close: @escaping () -> Void) {}
    private func hide() {}                                 // remove the ad from your screen
}
```

### What the SDK reports

| Event | Who fires it | When |
|---|---|---|
| Impression, click | Your app | As for Lead Generation: `fireImpression(tracking:)` when shown, `fireClick(tracking:)` once on a tap that will open |
| Form open, form start | The SDK | As for Lead Generation, once per survey instance |
| Step reached | The SDK | The first time each question step is visible, once per step and survey instance, even if the viewer goes back to it |
| Website click | The SDK | Only when the SDK hands the confirmation's website link to your app |
| Survey completed | Admoai, on the server | When the response is accepted; never fire it yourself |

Each step's address comes from the survey page, sealed by Admoai; the SDK fires it as given and
never adds the step to it. Never fire a survey's events yourself.

### Expiry and recovery

- **The 15-minute deadline** is the same as for Lead Generation, but a survey not opened in time moves to `.expired` by itself, without a tap: implement `leadFormController(_:didChange:)`. Stop showing the creative, never fire its click, and request a new ad; the survey does not prepare again. The deadline is real time: if it passes while the app is in the background, the survey moves to `.expired` as soon as the app comes back. After the tap, only `open()` judges the deadline.
- **Offline, or the page answered HTTP 408, 429 or 5xx** before the survey opened: `.failed(errorCode: "temporary_failure", retryable: true)`; `retry()` loads it again for the same survey.
- **The page answered any other HTTP 4xx** (such as 404) before the survey opened: `.failed(errorCode: "form_not_available", retryable: false)`. Dispose the controller and stop showing the creative; retrying cannot help.
- **A submission whose answer was lost**: the survey page asks the form service and shows the result; your app only sees `.submitted` when the response was accepted.
- **The web content stopped** after the survey opened: `.failed(errorCode: "renderer_gone", retryable: false)`. Close it and remove the ad.
- **Answers are saved step by step** by the survey page, never by your app. Your app is not told whether the viewer answered any step: a close looks the same either way, and a partial response is the advertiser's, in their reporting.
- **Reopening the same ad.**
  - A served survey ad can be opened for the first time within 15 minutes of being served.
  - Once opened, reopening the same loaded ad restores that session's saved answers while the session is valid: 60 minutes from the first open. Reopen it with a new controller from `makeFormController(for:presentation:)` for the same creative, as the controller you disposed cannot open again.
  - A newly loaded ad starts blank. The earlier answers stay with the advertiser as a partial response.
  - After the survey was completed, tapping the same ad shows the completed outcome, never a second response.

### Journey surveys

A Journey Takeover can have survey screens. Such a screen is a creative that carries both the survey
descriptor (`formExperience`, type Preference Collector) and Journey metadata (`isJourneyAd` is
true). Open it exactly like a survey on a standard Ad, with the same controller, steps, states and
tracking. Keep your Journey integration as it is ([Journey Ads](#journey-ads)): the same `sessionId`,
the same `journeyOpt`, the same Journey beacons.

- **Recognise it by `formExperience`, never by `interactiveExperience`.** In this SDK a survey reads as
  unsupported in `interactiveExperience`, so code that routes on that field hides the screen and the
  viewer never sees that stage. A survey screen is never served without its descriptor. Do not rely
  on the template key, the content keys or a click destination (it has none) to recognise it.
- **Declare surveys, on API version 2025-11-01.**
  - Without `enablePreferenceCollector()`, a Journey that has any survey screen is never started for
    this app. The whole Journey is kept out, its other screens included, and the request is served
    ordinary ads, or no ad.
  - The response gives no warning or error about it.
  - The older API version, 2025-01-01, serves no Journey at all.
- **The viewer is past the survey stage as soon as its screen is served.**
  - Stages advance when the engine serves a screen, never on a tracking event. Whether the viewer
    opens the survey, answers it, answers part of it, closes it, or lets it expire, the next Journey
    request of the same session is offered the next stage.
  - Request the next screen as you always do.
- **Survey events never complete a Journey.**
  - A survey screen carries no completion beacon for a survey event, so there is nothing to fire.
  - A Journey that completes on its final stage completes when that stage's screen is served, also
    when it is the survey: `isJourneyCompletion` is then true.
  - It means the final screen was served, not that the survey was answered.
  - Fire a `custom_event` completion only from `tracking.completions`, as for any Journey.
- **A request that cannot show the survey at its stage** (surveys not declared, or a playground
  request) gets ordinary ads, and the Journey keeps its place: nothing is closed, skipped or counted.
  The next request that can show surveys gets the survey screen.
- **A survey that can no longer serve ends the Journey.**
  - When the advertiser's survey stops being ready, is removed, or its Journey stops being eligible,
    the engine closes that Journey and serves ordinary ads. It never skips the survey stage.
  - Your app sees an ordinary creative, or no ad, on the next request.
- **After a Journey completes**, the next Journey request of the same session can start it again,
  with a new `journeyInstanceId`. A survey screen then carries a new form instance of the same
  survey. Only the deal's frequency cap, which applies when the request carries a user id, limits
  that.
- **Every serve is a new form instance.** Two serves of the same screen have different
  `formInstanceId`s. Never reuse a controller across serves: create one per creative.
- Never fire a survey's events yourself; fire the Journey's impression and click as for any screen.

```swift
/// A Journey screen that is a survey: open it like any survey, with a new controller per serve.
func isJourneySurvey(_ creative: Creative) -> Bool {
    creative.isJourneyAd && creative.formExperience?.type == .preferenceCollector
}

/// The next screen of the viewer's Journey on `placement`. Call it with the same session every time;
/// the stage after a survey comes on the next request, whatever the viewer did with the survey.
func nextJourneyScreen(_ sdk: AdMoai, placement: String) async throws -> Creative? {
    let request = sdk.createRequestBuilder()           // inherits the session's sticky sessionId
        .addPlacement(key: placement)
        .setJourneyOpt(.optIn)
        .build()
    return try await sdk.requestAds(request).body.data?.first?.creatives?.first
}
```

### For AI coding agents

Do:
- Declare with `enablePreferenceCollector()` and send `apiVersion: "2025-11-01"`.
- Read `creative.formExperience`, open it with `makeFormController`, and follow Lead Generation steps 3, 4, 6, 7 and 8.
- Read the receipt from `state.responseId`.
- In a Journey, recognise a survey screen by `formExperience` and `isJourneyAd`, and request the next stage with the same session whatever the viewer did with the survey.

Do not:
- Add a `LeadFormValueProvider` for surveys, or expect `value(for:)` to be called.
- Show a creative whose `formExperience` is `nil` while it carries an `interactiveExperience`, or one `makeFormController` refused.
- Fire step, form or completion events yourself, or add anything to a link.
- Wait for a survey's outcome to advance a Journey, or treat `isJourneyCompletion` as "the survey was answered".

## Sponsored Pin Locations

An advertiser buys a **format**, not a template: a Sponsored Pin Location campaign promotes real
places — their shops, branches, pickup points — as pins on your map.

Those places are **Advertiser Locations**: an inventory the advertiser maintains in the Ad
Manager, each with a name, coordinates, an optional address and an optional destination URL. They
group them into **Location Sets** ("all airport counters", "stores open past 10pm") and attach a
selection to a campaign as its **Distance Targeting**.

Two halves make it work, and they belong to different people:

- the **advertiser** says *which places* — their Locations, in the Ad Manager;
- **you** say *where to look and how far* — the distance search, on the request.

That is why the Ad Manager has no radius or bounds control anywhere. The campaign cannot know
where your user is looking; only your request does.

### Why your integration matters commercially

A Sponsored Pin campaign is bought on the promise that a real person saw a real shop near them.
Three parts of that promise live in your code and nowhere else:

- **Whether a pin is on screen.** We cannot see your map. If you report a view for every pin you
  drew, the advertiser pays attention to numbers that describe nothing.
- **Which pin the user chose.** Attribution is per location, so "someone clicked" is worth far
  less than "someone clicked *Providencia*".
- **Whether an action was a look or a decision.** A tap that opens a card is free. A click that
  opens the shop is billable. Confusing them bills the advertiser for curiosity.

Get those three right and the campaign reports honestly. Get them wrong and the numbers are
confidently false, which is worse than missing.

### What the SDK does, and never does

| The SDK does | The SDK never does |
|---|---|
| Send your distance search and validate it before the network call | Render a map, a pin, a cluster or a card |
| Give you typed, tolerant access to the places that came back | Decide whether a pin is visible |
| Fire the beacon you ask it to, exactly once per call | Fire anything because a response was parsed |
| Resolve nothing about the destination — the server already did | Re-derive a pin's click URL from the creative |

**Rendering is yours.** Deliberately: you know your map, your clustering, your sheets and your
scroll position, and we do not. The whole measurement contract rests on that honesty.

### Before anything else: the API version

```swift
let sdk = AdMoai(config: SDKConfig(
    baseUrl: "https://api.admoai.com",
    apiVersion: "2025-11-01"   // REQUIRED — see below
))
```

**On `2025-01-01`, no pins come back at all.** The decision API is versioned by header, and
`2025-01-01` has no concept of Matched Points: the response is a perfectly ordinary, perfectly
empty-of-pins ad — no error, no warning. If `matchedPoints` is always empty, check this first. A
request with no `apiVersion` gets the engine's default version, `2025-11-01` from 4 January 2027
(see [API version](#api-version)).

### Asking for pins

Two overloads of the same method, one per shape. A call naming both a radius and a rectangle, or neither, does not compile.

**A radius**, when you have a point and a sensible distance — a user's location, a searched
address:

```swift
let request = try sdk.createRequestBuilder()
    .addPlacement(key: "map")
    .setDistanceTargeting(
        latitude: viewer.latitude,
        longitude: viewer.longitude,
        radius: 8000            // metres
    )
    .build()
```

**Bounds**, when the user is looking at a region — the natural call for a map that pans and
zooms, because it matches what is actually on screen:

```swift
let visible = mapView.visibleRegion
let request = try sdk.createRequestBuilder()
    .addPlacement(key: "map")
    .setDistanceTargeting(
        latitude: mapView.centerCoordinate.latitude,
        longitude: mapView.centerCoordinate.longitude,
        bounds: DistanceBounds(
            north: visible.north, south: visible.south,
            east: visible.east,   west: visible.west
        )
    )
    .build()
```

The origin stays required for a bounds search. "Nearest first" needs somewhere to measure from,
and the centre of the viewport is not necessarily where the user is.

**`limit`** is optional and **narrows** the campaign's own cap — it can never widen it. The
advertiser sets a maximum (20 by default); your limit asks for no more than N of those. Omit it to
take as many as the campaign allows:

```swift
.setDistanceTargeting(latitude: lat, longitude: lng, radius: 5000, limit: 10)
```

`clearDistanceTargeting()` removes the search and leaves every other targeting axis alone.

**A Sponsored Pin campaign does not serve without a distance search — at all.** Not "serves with
no pins": the response carries no ad. A publisher who asked no spatial question has no map, and
rendering the creative with an empty pin list would bill for something nobody can act on, so the
campaign is dropped from the auction. The practical consequence: only request the Sponsored Pin
placement from a surface that can send a search. Asking for it from a screen with no map looks
exactly like a fill problem and is not one.

### What the SDK checks, and what the server decides

Checked locally, before any network call, because they are mistakes no round trip should be spent
on — each throws `SDKError`:

- latitude in [-90, 90], longitude in [-180, 180];
- a radius greater than zero;
- bounds with north above south and west below east (a rectangle crossing the antimeridian is
  refused in this version);
- a limit greater than zero.

**Not** checked locally, on purpose:

- **The radius and diagonal ceilings** (50 km and 100 km today). They are server policy. An SDK
  that hard-codes them ships a client that refuses what a newer engine would accept, and every
  publisher would need an app release to benefit from a raised limit. The server's error is the
  authority.
- **Whether any pins will match.** That is the question the request exists to ask.

### `distance` is not `setLocationTargeting`

The one thing every integrator asks. They look alike on the wire and are completely different
questions:

| | what it answers | what it affects |
|---|---|---|
| `setLocationTargeting` | where is the **viewer**? | whether a campaign is eligible to serve at all |
| `distance` | where am **I looking**, and how far? | which of an eligible campaign's places come back |

They compose, and neither implies the other. A Sponsored Pin request often sends both: one says
the user is in Santiago, the other says show me what is within 8 km of this corner.

### Reading the pins

```swift
let response = try await sdk.requestAds(request)

for decision in response.body.data ?? [] {
    guard let creative = decision.creatives?.first else { continue }

    for point in creative.matchedPoints {
        let marker = MKPointAnnotation()
        marker.coordinate = CLLocationCoordinate2D(
            latitude: point.latitude, longitude: point.longitude)
        marker.title = point.name
        marker.subtitle = point.address          // may be nil
        mapView.addAnnotation(marker)
    }
}
```

| field | type | notes |
|---|---|---|
| `id` | String | the Advertiser Location's public id — the unit of attribution |
| `name` | String | the shop's name, as the advertiser maintains it |
| `address` | String? | null when the location has none |
| `latitude`, `longitude` | Double | where to draw it |
| `distance` | Int | **metres** from the point you searched around |
| `clickUrl` | String? | where this pin goes — already resolved, see below |
| `tracking` | object? | this point's own beacons |

The pin artwork, `pinImage`, is a creative-level content key. Read it the same way as any other
content: `creative.contents.getContent(key: "pinImage")?.value.description`.

Points come back **nearest first**. They hang off the creative, so with several winning ads each
creative keeps its own — there is no flat list to confuse.

A creative that is not a Sponsored Pin creative returns an empty list, never an error. Code that
does not know about pins keeps working unchanged: the points ride inside `contents` as one more
entry, and every version of this SDK has tolerated entries it does not recognise.

### The click URL is already decided

`point.clickUrl` is the answer. The server has already applied the precedence — the location's own
URL, unless the campaign deliberately overrides every pin with the creative's default.

**Do not fall back to the creative's URL when it is null.** This is the single most likely place
for a well-meaning integration to go wrong, because the creative also has a URL and it is right
there. A pin with no destination is a pin you render and do not make tappable-through. Falling
back silently defeats a campaign that points each shop at its own page, and the bug surfaces
months later as "our clicks all go to the homepage".

### The three events, and what each one costs

| call | fires when | cost |
|---|---|---|
| `fireImpression(creative.tracking)` | the creative is on screen — **once**, however many pins it shows | the campaign's **CPM** |
| `trackPointView(point)` | that specific pin became visible to the user | free |
| `trackPointTap(point)` | the user tapped that marker | free |
| `trackPointClick(point)` | the user activated that pin's destination | the campaign's **CPC** |

Three consequences worth stating plainly:

1. **A screenful of pins is one impression.** Five pins is one impression and five views. Pin views
   are in addition to the impression, never summed into it.
2. **A tap is not a click.** Opening your detail card is a tap and nothing more.
3. **`trackPointClick` replaces `fireClick` for that action.** Never both — both would count and
   charge the same click twice.

Nothing in the SDK encodes a price. The cost rides inside the signed token the server minted, so
a pricing change never needs an app release.

### Worked example 1 — a map screen, end to end

Ask, render, then report only what was genuinely seen:

```swift
final class SponsoredPinMapController: UIViewController, MKMapViewDelegate {
    private var pins: [String: MatchedPoint] = [:]   // marker id -> point
    private var creative: Creative?
    private var reportedImpression = false

    // 1. ASK. One request per meaningful map move, not per frame.
    func loadPins(around centre: CLLocationCoordinate2D) async throws {
        let request = try sdk.createRequestBuilder()
            .addPlacement(key: "map")
            .setDistanceTargeting(
                latitude: centre.latitude, longitude: centre.longitude, radius: 8000)
            .build()

        let response = try await sdk.requestAds(request)
        guard let creative = response.body.data?.first?.creatives?.first else {
            clearPins()          // no ad: show no sponsored pins at all
            return
        }
        self.creative = creative
        self.reportedImpression = false

        // 2. RENDER. Entirely your code — the SDK draws nothing.
        clearPins()
        for point in creative.matchedPoints {
            pins[point.id] = point
            addMarker(for: point)
        }
    }

    // 3. REPORT what the user actually saw, never what you merely drew.
    func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
        guard let creative else { return }

        // The creative's own impression: ONCE per served creative, however many pins it shows.
        if !reportedImpression {
            sdk.fireImpression(tracking: creative.tracking)
            reportedImpression = true
        }

        // One view per pin that is genuinely on screen. Pins already reported for this
        // response send nothing, so there is no "already seen" set to keep.
        let nowVisible = views
            .compactMap { pointFor($0) }
            .filter { isGenuinelyVisible($0) }

        sdk.trackPointViews(nowVisible)
    }
}
```

The three numbered comments are the whole contract. Note what is missing: nothing fires when the
response arrives, and nothing fires when a marker is added.

### Worked example 2 — a detail card, and the one expensive mistake

```swift
// The user taps a marker and your detail card slides up.
func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
    guard let point = pointFor(view) else { return }

    sdk.trackPointTap(point)        // FREE. The card opening is not a click.
    presentDetailCard(for: point)
}

// The user taps "Order now" inside that card.
func detailCardDidTapCTA(for point: MatchedPoint) {
    sdk.trackPointClick(point)      // BILLABLE at the campaign's CPC.

    // Do NOT also call sdk.fireClick(tracking:) — that would charge the click twice.
    if let url = point.clickUrl.flatMap(URL.init(string:)) {
        UIApplication.shared.open(url)
    }
}
```

If your marker navigates straight to the destination with no card in between, that is a
`trackPointClick` — and a `trackPointTap` beside it if you want the interaction counted, which
remains free.

### Reporting a screenful at once

A map that draws twenty pins reports twenty views. The bulk call saves you the loop:

```swift
sdk.trackPointViews(nowVisiblePoints)
```

Call it on every render with whatever is on screen. **Each pin is reported once per decision
response**: re-rendering the same response — a zoom, a pan, a cluster expanding — sends nothing for
pins already reported, and only the newly visible ones fire. A new response returning the same
location is a new view and is reported again. `trackPointView` follows the same rule. The SDK
remembers the last 500 view URLs (ten full responses); a view that failed to send is not retried.
Taps and clicks are never de-duplicated: two taps are two taps.

There is deliberately no bulk tap and no bulk click. Each of those is one user gesture, so a
plural form could only report something that did not happen.

### Journey Ads

Identical. A Journey screen whose creative is a Sponsored Pin creative exposes `matchedPoints` the
same way and takes the same three calls. A returned Matched Point is not a Journey stage
impression — the stage's own impression event is, exactly as for every other screen type.

### Common mistakes

| Mistake | Consequence | Do this instead |
|---|---|---|
| `apiVersion` set to `2025-01-01` | No pins ever come back; the response looks like an ordinary ad | Set `2025-11-01` |
| Reporting a view when the response arrives | Views for pins nobody saw; the advertiser's numbers describe nothing | Report from your map's visibility signal |
| Reporting a view when a marker is added | Same, including pins inside a collapsed cluster or off screen | Check the pin is genuinely on screen |
| Re-reporting a view on every camera idle | One render inflates to dozens of views | Keep a per-render set of already-reported ids |
| `trackPointClick` when a card opens | The advertiser is charged CPC for someone who only looked | `trackPointTap` for the card, `trackPointClick` for the destination |
| `trackPointClick` **and** `fireClick` for one action | The click is counted and charged twice | Fire only `trackPointClick` |
| Firing the creative impression once per pin | A five-pin render bills five impressions instead of one | Fire it once per served creative |
| Falling back to the creative's URL when `clickUrl` is null | Silently defeats per-location destinations | Treat null as "this pin has no destination" |
| Re-deriving or rebuilding a tracking URL | Invalidates the signed token; the event is lost | Fire it verbatim |
| Hard-coding 50 km or 100 km in your app | You refuse searches a newer server would accept | Let the server answer |
| Sending a new request on every camera frame | Hammers the API and churns pins under the user | One request per settled map move |
| Treating an empty `matchedPoints` as an error | Normal: no campaign matched that search | Render no sponsored pins |
| Requesting the placement without a distance search | **No ad at all**, which reads as a fill problem | Only request it where you can send a search |
| Using `distance` to decide whether the user is in a region | Wrong tool; it does not gate eligibility | Use `setLocationTargeting` |

### Two self-checks that catch most integration bugs

**1. Your view count should exceed your impression count, and never equal it by accident.**

```swift
// Self-check 1 — print what you are about to report.
print("impression: 1, views: \(nowVisible.count), pins drawn: \(creative.matchedPoints.count)")
```

One served creative showing five visible pins should print one impression and five views. If
impressions and views are always equal, you are reporting one view per creative rather than per
pin. If views equal the number of pins *drawn* rather than *seen*, your visibility check is not
doing anything.

**2. Open a card, close it, and check nothing was charged.**

Tap a marker, let the card open, close it without touching the CTA. Exactly one `pin_tap` should
have been reported and zero clicks. If a click appears, `trackPointClick` is wired to the card
instead of the destination — the one mistake in this API that costs the advertiser money.

### How your integration shows up in reporting

The advertiser sees, per location: pin views, pin taps, clicks, and the rates between them. A
location they attached but that never matched shows a row of zeros with a dash for its rates —
deliberately, because "never seen" and "seen and ignored" are different facts and only one of them
is a reason to drop a shop.

A location the campaign later stops targeting keeps its history and is labelled as no longer
targeted. Dropping a shop does not erase what it earned.

### Before you ship

- `apiVersion` is `2025-11-01`.
- Your distance search is sent on the placement the campaign is booked against.
- Pins render from `matchedPoints`, and the screen renders nothing sponsored when it is empty.
- A view is reported from real visibility, once per pin per render.
- The creative impression is fired once per served creative.
- Tap and click are wired to different gestures, and the click is not doubled with `fireClick`.
- `clickUrl` is used verbatim, and a null one is handled.
- A no-ad response leaves no sponsored pins on the map.

### Glossary

| term | meaning |
|---|---|
| **Advertiser Location** | One real place in the advertiser's inventory. The unit of attribution. |
| **Location Set** | A named group of Advertiser Locations, attached to campaigns as a unit. |
| **Distance Targeting** | The campaign's attached selection of Locations and Sets. Set by the advertiser, not by you. |
| **Matched Point** | One Advertiser Location that answered *your* distance search, with its distance and beacons. |
| **Max matched points** | The campaign's own cap on how many points it will return. Your `limit` narrows it. |
| **pin view** | One Advertiser Location seen by the user inside one served creative. Free. |
| **pin tap** | The user tapped that marker. Free. |
| **click** | The user activated the destination. Billable, attributed to that location. |

### Questions publishers ask

**Do I have to use a map?** No. Pins are places with coordinates, a name and a distance; a sorted
list of nearby shops is a perfectly good rendering. The measurement rules do not change — a row
the user scrolled past is a view, a row they never reached is not.

**How often should I request?** When the map settles, not while it moves. Each request is a fresh
decision; churning them changes the pins under the user and spends quota for nothing.

**What if the user denies location permission?** Send the centre of whatever region you are
showing. The search is about where you are looking, not where the user is — only `setLocationTargeting`
carries that claim.

**Can I filter or re-sort the points?** Render fewer if you must, and report views only for the
ones you actually showed. Do not re-sort by your own idea of relevance and call the result
"nearest"; `distance` is there if you want to show it.

**Why is `matchedPoints` empty when I can see the campaign is live?** In order of likelihood:
`apiVersion` is not `2025-11-01`; the search is centred somewhere the advertiser has no locations;
the radius is too small; or the placement you asked for is not the one the campaign is booked
against.

**And why did I get no ad at all?** If you sent no distance search, that is the expected answer
rather than a fill problem — see above. Otherwise it is an ordinary no-fill: no campaign was
eligible for that placement.

**Does any of this fan out third-party trackers?** No. Third-party trackers stay at the creative
level and are not duplicated per pin.

## Request Builder

The `DecisionRequestBuilder` provides a fluent API:

```swift
let request = sdk.createRequestBuilder()
    // Placements
    .addPlacement(key: "home")
    .addPlacement(key: "promotions", format: .video)
    
    // User overrides (per-request)
    .setUserId("user_123")
    .setUserIp("203.0.113.1")
    .setUserTimezone("America/New_York")
    .setUserConsent(User.Consent(gdpr: true))
    
    // Targeting
    .addGeoTargeting(2643743)
    .addLocationTargeting(latitude: 37.7749, longitude: -122.4194)
    .addCustomTargeting(key: "category", value: "news")
    
    // Data collection
    .disableAppCollection()
    .disableDeviceCollection()
    
    .build()
```

`clearAll()` resets a builder for reuse: it drops placements, targeting and user, stops automatic
app and device collection, and clears `journeyOpt`. It deliberately **keeps** the sticky
`sessionId` — that is session-scoped state, not per-request state, so a journey survives a builder
reset. Call `clearSessionId()` to drop it explicitly.

---

## Response Structure

```
APIResponse<DecisionResponse>
├── response: HTTPURLResponse
├── body: APIResponseBody<DecisionResponse>
│   ├── success: Bool
│   ├── data: [Decision]?
│   │   └── Decision
│   │       ├── placement: String
│   │       └── creatives: [Creative]?
│   │           └── Creative
│   │               ├── contents: [Content]         // Key-value pairs
│   │               ├── advertiser: Advertiser
│   │               ├── template: Template?         // {key, style}
│   │               ├── tracking: Tracking
│   │               │   ├── impressions: [TrackingItem]?
│   │               │   ├── clicks: [TrackingItem]?
│   │               │   ├── custom: [TrackingItem]?
│   │               │   ├── videoEvents: [TrackingItem]?   // JSON delivery only
│   │               │   ├── completions: [TrackingItem]?   // Journey custom_event deals only
│   │               │   └── thirdPartyTrackers: [ThirdPartyTracker]?  // agency trackers; fired automatically
│   │               ├── metadata: Metadata?
│   │               ├── delivery: String?           // "json", "vast_tag", "vast_xml"
│   │               ├── vast: VastData?             // {tagUrl} or {xmlBase64}
│   │               ├── journey: CreativeJourney?   // Journey serves only — see Journey Ads
│   │               ├── interactiveExperience: InteractiveExperience?  // Lead Generation form; needs 2025-11-01 — see Lead Generation forms
│   │               └── verificationScriptResources: [VerificationScriptResource]?  // OM verification data
│   ├── errors: [AdMoaiError]?
│   └── warnings: [AdMoaiWarning]?
└── rawBody: String?
```

### Tolerant reader

The SDK reads the response tolerantly, so a server change that adds to it cannot break a shipped app. Decoding never throws on these cases:

- Unknown JSON fields are ignored.
- Server open-set values (`delivery`, `template.key`, `metadata.format`, `metadata.templateSource`) are plain `String`s, and an unknown value is kept as is. `metadata.priority` falls back to `.unknown`.
- A wrong-typed or missing field becomes `nil`. A few non-optional fields fall back to a default instead: `""` for ids and keys (for example `metadata.adId`, `template.key`), an empty list for `contents`, and an empty `advertiser` or `tracking`. Treat an empty value as "nothing sent".
- A list entry that cannot be decoded at all (decision, creative, content entry, carousel slide, matched point, verification resource, third-party tracker) is dropped on its own, and the rest of the response is kept. An entry with only a bad field can stay in the list with that field defaulted, for example a content entry whose `key` has the wrong type keeps `key == ""`.

On your side:

- Never use an exhaustive `switch` on a server string. Always add a `default`.
- Do not reject a response because of a field you do not use. Validate only what your own logic needs.

```swift
switch creative.delivery {
case nil: renderNative(creative)                        // native ads carry no delivery
case "json"?, "vast_tag"?, "vast_xml"?: playVideo(creative)
default: break // a delivery type this app does not support yet: skip it, don't guess
}
```

---

## Default Configuration Helpers

Auto-populate device and app information:

```swift
// Reset to system defaults (auto-detected)
sdk.resetDeviceConfig()  // Device info (model, OS, manufacturer, etc.)
sdk.resetAppConfig()     // App info (name, version, identifier, etc.)

// Clear all config
sdk.clearDeviceConfig()
sdk.clearAppConfig()
```

---

## Thread Safety

The SDK is designed for concurrent use:

- Configuration changes are handled through struct value semantics
- All network calls use async/await with proper concurrency
- URLSession handles connection pooling automatically

---

## Open Measurement Integration

Admoai is **OM-compatible** and passes Open Measurement verification metadata through VAST `<AdVerifications>` tags. This section explains how publishers can implement Open Measurement viewability and verification measurement in their apps.

### Roles and Responsibilities

**What Admoai does:**
- Acts as a strict ad server / decision engine
- Includes `<AdVerifications>` tags in VAST responses
- Provides verification metadata via SDK helper methods
- Documents OM integration patterns

**What Admoai does NOT do:**
- Ship an OM SDK or namespaced OM build
- Act as the "OM integration partner" in the trust chain
- Provide IAB OM certification

**What you (the Publisher) must do:**
- Own the OM integration in your app
- Obtain and use your own IAB namespace
- Integrate the IAB OM SDK or OM-compatible video player
- Manage OM session lifecycle (create, start, track events, finish)

> **Important**: Admoai stays out of the OM trust chain. Your app is the OM integration partner and uses your own IAB namespace for all measurements.

---

### Do I Need My Own IAB Namespace?

**Short answer:** No namespace = verification still works, but the SDK owns OM. Namespace = you own OM.

**Detailed explanation:**

You do **not** need your own IAB OM namespace if you use an OM-certified SDK like Google IMA (Path B). In that case, verification vendors (IAS, DoubleVerify, Moat, etc.) will still receive all required measurement data, but the OM integration partner will be the SDK provider (e.g., Google), not your app.

Creating your own IAB OM namespace is **only required** if you want to implement Open Measurement directly (e.g., using AVPlayer as shown in Path A) and retain full control and ownership of the OM session lifecycle. This gives you complete flexibility over the video player UI and behavior.

**In summary:**
- **Path A (Native OM SDK)**: Requires your own IAB namespace → You own the OM integration
- **Path B (Google IMA SDK)**: No namespace needed → Google owns the OM integration
- **Path C (JW Player)**: No namespace needed → JW Player owns the OM integration

> If you choose Path A and want full control, proceed to Step 1 below. If you choose Path B or C, skip to their respective implementation sections.

---

### Step 1: Get Your IAB Namespace (Path A Only)

If you're implementing Path A (Native OM SDK), you need to obtain your own namespaced OM SDK from IAB Tech Lab:

1. **Visit the IAB Tech Lab website**: Go to [https://iabtechlab.com/standards/open-measurement-sdk/](https://iabtechlab.com/standards/open-measurement-sdk/)
2. **Click "Download OM SDK"**: This will take you to the compliance portal
3. **Sign in or register**: Create an account if you don't have one already
4. **Navigate to "Open Measurement SDK" section**: Find the SDK download area in your account dashboard
5. **Add a namespace**: Create a unique namespace identifier for your organization (e.g., `com.yourcompany-omid`)
   - Use a simple, recognizable name that represents your organization
   - This namespace identifies you as the OM integration partner
6. **Click "Build iOS"**: Generate the iOS SDK with your namespace
7. **Download from iOS tab**: Download the framework (e.g., `OMSDK_Yournamespace.xcframework`)
8. **Add to your Xcode project**: Drag the framework into your project and ensure it's embedded

> **Critical**: Your namespace will follow you throughout the OM trust chain. All verification vendors (IAS, DoubleVerify, Moat, etc.) will see your namespace as the OM integration partner, not Admoai.

---

### Step 2: Choose Your Implementation Path

Admoai is OM-compatible and works with any OM integration approach. We recommend the Native OM SDK for maximum flexibility, but you have multiple options:

| Approach | Pros | Cons | Best For |
|----------|------|------|----------|
| **Path A: Native OM SDK** (Recommended) | Full control, better UX, custom UI | More engineering effort | Publishers wanting complete control over video UX |
| **Path B: Google IMA SDK** | OM handled automatically, less code | Less control, IMA watermarks | Publishers prioritizing speed over customization |
| **Path C: JW Player** | Commercial support, OM built-in | License cost, vendor lock-in | Publishers wanting commercial-grade video player with support |

---

### Path A: Native OM SDK Integration (Recommended for Best UX)

Use this approach for full control over video playback and custom UI.

#### 1. Add the IAB OM SDK to your project

After downloading the namespaced OM SDK framework from IAB:

1. Drag `OMSDK_Yournamespace.xcframework` into your Xcode project
2. Ensure it's added to your target's "Frameworks, Libraries, and Embedded Content"
3. Set the framework to "Embed & Sign"

#### 2. Extract verification resources from Admoai

```swift
import AdMoai
import OMSDK_Yournamespace  // Your IAB namespace

// Get creative from Admoai SDK
if let creative = response.body.data?.first?.creatives?.first {
    // Check if OM verification is available
    if creative.hasOMVerification() {
        let verificationResources = creative.getVerificationResources()
        // Proceed with OM session creation
    }
}
```

#### 3. Create and start OM session

```swift
import AVFoundation
import OMSDK_Yournamespace

class VideoAdPlayer {
    
    private var omAdSession: OMIDAdSession?
    private var omAdEvents: OMIDAdEvents?
    private var omMediaEvents: OMIDMediaEvents?
    
    func setupOMSession(creative: Creative, playerView: UIView) {
        guard creative.hasOMVerification() else { return }
        
        // 1. Activate OM SDK (once per app lifecycle)
        OMIDSDK.activate()
        
        // 2. Create Partner (your company info)
        guard let partner = OMIDPartner(name: "YourCompany", versionString: "1.0.0") else {
            return
        }
        
        // 3. Extract verification scripts from Admoai
        guard let verificationResources = creative.getVerificationResources() else {
            return
        }
        
        var verificationScripts: [OMIDVerificationScriptResource] = []
        for resource in verificationResources {
            if let url = URL(string: resource.scriptUrl),
               let script = OMIDVerificationScriptResource(
                   url: url,
                   vendorKey: resource.vendorKey,
                   parameters: resource.verificationParameters
               ) {
                verificationScripts.append(script)
            }
        }
        
        // 4. Create AdSessionContext
        guard let context = try? OMIDAdSessionContext(
            partner: partner,
            script: OMIDSDK.shared().scriptContent,
            resources: verificationScripts,
            contentUrl: nil,
            customReferenceIdentifier: nil
        ) else {
            return
        }
        
        // 5. Create AdSessionConfiguration
        let config = OMIDAdSessionConfiguration(
            creativeType: .video,
            impressionType: .beginToRender,
            impressionOwner: .nativeOwner,
            mediaEventsOwner: .nativeOwner,
            isolateVerificationScripts: false
        )
        
        // 6. Create AdSession
        guard let session = try? OMIDAdSession(configuration: config, adSessionContext: context) else {
            return
        }
        omAdSession = session
        
        // 7. Register video view
        omAdSession?.mainAdView = playerView
        
        // 8. Create event trackers
        omAdEvents = try? OMIDAdEvents(adSession: session)
        omMediaEvents = try? OMIDMediaEvents(adSession: session)
        
        // 9. Start session
        try? omAdSession?.start()
        
        // 10. Fire loaded event
        let vastProperties = OMIDVASTProperties(
            autoPlay: true,
            position: .standalone
        )
        try? omAdEvents?.loaded(with: vastProperties)
    }
    
    func onVideoStarted(duration: TimeInterval, volume: Float) {
        try? omMediaEvents?.start(duration: duration, mediaPlayerVolume: volume)
        try? omAdEvents?.impressionOccurred()
    }
    
    func onVideoProgress(currentTime: TimeInterval, duration: TimeInterval) {
        let progress = currentTime / duration
        
        if progress >= 0.25 && !firstQuartileFired {
            try? omMediaEvents?.firstQuartile()
            firstQuartileFired = true
        } else if progress >= 0.5 && !midpointFired {
            try? omMediaEvents?.midpoint()
            midpointFired = true
        } else if progress >= 0.75 && !thirdQuartileFired {
            try? omMediaEvents?.thirdQuartile()
            thirdQuartileFired = true
        }
    }
    
    func onVideoCompleted() {
        try? omMediaEvents?.complete()
        omAdSession?.finish()
    }
    
    func onVideoSkipped() {
        try? omMediaEvents?.skipped()
        omAdSession?.finish()
    }
    
    func cleanup() {
        omAdSession?.finish()
        omAdSession = nil
        omAdEvents = nil
        omMediaEvents = nil
    }
    
    private var firstQuartileFired = false
    private var midpointFired = false
    private var thirdQuartileFired = false
}
```

#### 4. Integrate with AVPlayer

```swift
import AVFoundation
import UIKit

class VideoAdViewController: UIViewController {
    
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var videoAdPlayer: VideoAdPlayer?
    private var timeObserver: Any?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Get creative from Admoai SDK
        guard let creative = getCreativeFromAdmoai() else { return }
        
        // Setup video URL (VAST or JSON delivery)
        let videoUrl: URL?
        
        if creative.isVastTagDelivery() {
            // Fetch and parse VAST XML to get MediaFile URL
            videoUrl = fetchVastAndExtractMediaUrl(creative.vast?.tagUrl)
        } else if creative.isVastXmlDelivery() {
            // Decode Base64 VAST XML and extract MediaFile URL
            videoUrl = parseVastXmlAndExtractMediaUrl(creative.vast?.xmlBase64)
        } else {
            // JSON delivery: direct video URL
            if let urlString = creative.contents.getContent(key: "video_asset")?.value.description {
                videoUrl = URL(string: urlString)
            } else {
                videoUrl = nil
            }
        }
        
        guard let url = videoUrl else { return }
        
        // Setup AVPlayer
        player = AVPlayer(url: url)
        playerLayer = AVPlayerLayer(player: player)
        playerLayer?.frame = view.bounds
        playerLayer?.videoGravity = .resizeAspect
        
        if let layer = playerLayer {
            view.layer.addSublayer(layer)
        }
        
        // Setup OM session
        videoAdPlayer = VideoAdPlayer()
        videoAdPlayer?.setupOMSession(creative: creative, playerView: view)
        
        // Observe playback state
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(playerDidFinishPlaying),
            name: .AVPlayerItemDidPlayToEndTime,
            object: player?.currentItem
        )
        
        // Track video progress
        let interval = CMTime(seconds: 0.25, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        timeObserver = player?.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            guard let self = self,
                  let duration = self.player?.currentItem?.duration else { return }
            
            let currentTime = CMTimeGetSeconds(time)
            let totalDuration = CMTimeGetSeconds(duration)
            
            if currentTime > 0 && !self.hasStarted {
                self.videoAdPlayer?.onVideoStarted(duration: totalDuration, volume: 1.0)
                self.hasStarted = true
            }
            
            self.videoAdPlayer?.onVideoProgress(currentTime: currentTime, duration: totalDuration)
        }
        
        // Start playback
        player?.play()
    }
    
    @objc private func playerDidFinishPlaying() {
        videoAdPlayer?.onVideoCompleted()
    }
    
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let observer = timeObserver {
            player?.removeTimeObserver(observer)
        }
        videoAdPlayer?.cleanup()
        player?.pause()
    }
    
    private var hasStarted = false
}
```

---

### Path B: Google IMA SDK (Convenience Path)

Use this approach if you want OM handled automatically with less code, at the cost of less UI control.

#### 1. Add dependencies

```swift
// Using CocoaPods - add to your Podfile:
pod 'GoogleAds-IMA-iOS-SDK', '~> 3.19'

// Or using Swift Package Manager:
dependencies: [
    .package(url: "https://github.com/googleads/swift-package-manager-google-interactive-media-ads-ios.git", from: "3.19.0")
]
```

#### 2. Setup IMA with OM support

```swift
import UIKit
import GoogleInteractiveMediaAds
import AVFoundation

class VideoAdViewController: UIViewController {
    
    private var adsLoader: IMAAdsLoader?
    private var adsManager: IMAAdsManager?
    private var contentPlayer: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        // Get creative from Admoai SDK
        guard let creative = getCreativeFromAdmoai() else { return }
        
        // Setup content player
        setupContentPlayer()
        
        // Setup IMA with OM enabled
        let settings = IMASettings()
        settings.enableOMIDSupport = true  // Enable OM in IMA
        
        adsLoader = IMAAdsLoader(settings: settings)
        adsLoader?.delegate = self
        
        // Get VAST tag URL from Admoai creative
        guard let vastTagUrl = creative.vast?.tagUrl else { return }
        
        // Request ads
        let request = IMAAdsRequest(
            adTagUrl: vastTagUrl,
            adDisplayContainer: IMAAdDisplayContainer(
                adContainer: view,
                viewController: self
            ),
            contentPlayhead: nil,
            userContext: nil
        )
        
        adsLoader?.requestAds(with: request)
    }
    
    private func setupContentPlayer() {
        contentPlayer = AVPlayer()
        playerLayer = AVPlayerLayer(player: contentPlayer)
        playerLayer?.frame = view.bounds
        
        if let layer = playerLayer {
            view.layer.addSublayer(layer)
        }
    }
}

extension VideoAdViewController: IMAAdsLoaderDelegate {
    func adsLoader(_ loader: IMAAdsLoader, adsLoadedWith adsLoadedData: IMAAdsLoadedData) {
        adsManager = adsLoadedData.adsManager
        adsManager?.delegate = self
        adsManager?.initialize(with: nil)
    }
    
    func adsLoader(_ loader: IMAAdsLoader, failedWith adErrorData: IMAAdLoadingErrorData) {
        print("Ad loading failed: \(adErrorData.adError.message ?? "")")
        contentPlayer?.play()
    }
}

extension VideoAdViewController: IMAAdsManagerDelegate {
    func adsManager(_ adsManager: IMAAdsManager, didReceive event: IMAAdEvent) {
        switch event.type {
        case .LOADED:
            adsManager.start()
        case .COMPLETE, .SKIPPED:
            contentPlayer?.play()
        default:
            break
        }
    }
    
    func adsManager(_ adsManager: IMAAdsManager, didReceive error: IMAAdError) {
        print("Ad error: \(error.message ?? "")")
        contentPlayer?.play()
    }
}
```

> **Note on Google IMA**: Google IMA automatically handles OM session creation when `enableOMIDSupport = true` and VAST includes `<AdVerifications>` tags. However, you get less control over UI (IMA shows watermarks, "Learn More" buttons, and default skip buttons). For custom video UX, use Path A.

---

### Accessing Admoai's Verification Metadata

Regardless of which path you choose, Admoai provides helper methods to access OM verification data:

```swift
// Check if creative has OM verification
if creative.hasOMVerification() {
    let resources = creative.getVerificationResources()
    
    resources?.forEach { resource in
        print("Vendor: \(resource.vendorKey)")           // e.g., "company.com-omid"
        print("Script URL: \(resource.scriptUrl)")       // e.g., "https://verification.ias.com/..."
        print("Parameters: \(resource.verificationParameters)")  // e.g., "anId=123&advId=789"
    }
}
```

#### VerificationScriptResource Properties

| Property | Type | Description |
|----------|------|-------------|
| `vendorKey` | String | Vendor identifier (e.g., "ias", "doubleverify", "moat") |
| `scriptUrl` | String | URL to verification JavaScript that OM SDK will load |
| `verificationParameters` | String | Query parameters for verification session |

---

### VAST `<AdVerifications>` Handling

When you use VAST Tag or VAST XML delivery, Admoai includes `<AdVerifications>` in the VAST response:

```xml
<VAST version="4.2">
  <Ad>
    <InLine>
      <AdVerifications>
        <Verification vendor="company.com-omid">
          <JavaScriptResource apiFramework="omid" browserOptional="true">
            <![CDATA[https://verification.ias.com/omid_verification.js]]>
          </JavaScriptResource>
          <VerificationParameters>
            <![CDATA[anId=123&advId=789&creativeId=456]]>
          </VerificationParameters>
        </Verification>
      </AdVerifications>
      <!-- Linear creative, tracking, media files, etc. -->
    </InLine>
  </Ad>
</VAST>
```

- **Path A (Native OM SDK)**: Parse VAST yourself, extract `<AdVerifications>`, map to OM SDK `OMIDVerificationScriptResource` objects
- **Path B (Google IMA SDK)**: IMA automatically parses `<AdVerifications>` and creates OM sessions

---

### Testing Your OM Integration

**Use OM SDK validation**: The IAB OM SDK includes validation modes to verify your integration

---

### Summary

- **Admoai is OM-compatible**: We pass verification metadata via VAST `<AdVerifications>` and SDK helpers
- **Publishers own OM integration**: Publisher's app is the OM integration partner with your own IAB namespace
- **Three paths available**: Native OM SDK (full control), Google IMA SDK (convenience), or JW Player (commercial)
- **Admoai stays out of the trust chain**: We're a strict ad server; you're responsible for OM implementation

---

## Contributing

We welcome contributions! Please see our [Contributing Guidelines](CONTRIBUTING.md) for details on:

- How to submit Pull Requests
- Commit message conventions (Conventional Commits)
- Code style and testing requirements
- Development workflow

## Documentation

For detailed documentation, please visit:
- [API Documentation](https://docs.admoai.com)

---

## Support

- **Email**: support@admoai.com

---

## License

Copyright 2025 Admoai Inc. All rights reserved.
