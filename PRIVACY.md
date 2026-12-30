# Privacy

How Nyx handles data, for anyone reading the code. The user-facing policy is at [get-nyx.com/privacy](https://get-nyx.com/privacy).

Nyx has no account, no server, no analytics or crash SDK, no ads and no tracking. There's no App Tracking Transparency prompt and no iCloud sync. The App Store label is **Data Not Collected**.

## Network

All requests go through `SafeHTTP`. It only allows HTTPS to these four hosts and rejects redirects:

| Host | Used for | What's sent |
|---|---|---|
| `developer.nps.gov` | Alerts, ranger programs, campgrounds | Alerts and campgrounds: all 63 park codes in one request, so it says nothing about which park you care about. Programs: the code of the park page you have open. |
| `api.open-meteo.com` | Cloud forecasts; for the 63 parks also three forecast models for comparison, cloud layers, temperature, dew point, wind gusts, visibility, the chance of rain or snow, the kind of weather and the water vapor in the air | Public coordinates of all 63 parks together. For saved spots, a separate request with coordinates rounded to 0.1° (about 7 miles, or 11 km). For world places, every place in a 10°×10° tile. |
| `air-quality-api.open-meteo.com` | Smoke and haze | Public coordinates of the 63 parks. For world places, once one of their pages has been opened, the same 10°×10° tiles as their clouds. Nothing for saved spots. |
| `services.swpc.noaa.gov` | Aurora forecast (NOAA's Kp index for the next three days) | Nothing: one global file, at most every three hours, or every hour when you pull to refresh. |

Each host has its own switch in Settings › Your privacy, and saved-spot forecasts have a separate switch. Sessions are ephemeral with cookies and caching off. The device's location is never sent, except when you save where you're standing as a spot, and then only rounded.

Requests are cached (six hours for clouds) and paced per device to stay well inside Open-Meteo's free limits. 429 and 5xx responses back off and respect `Retry-After`. Background refresh repeats the same requests, and only when a widget, reminder, Live Activity or the watch needs the result.

The NPS key ships in the app and is sent in the `X-Api-Key` header. It's a free key for public park data. You can enter your own under Your privacy › Advanced; it's stored in the Keychain.

Links to nps.gov, recreation.gov, Wikidata, Globe at Night and similar sites open in Safari only when tapped. Nyx doesn't request them.

## On the device

- **Journal, saved places and saved spots** – SwiftData. Photos come from `PhotosPicker` only, so Nyx sees just the ones you pick. A journal export (`.nyxjournal`) leaves the device only if you share it.
- **Location** – When In Use, asked in context with an explainer first. Used on the device for distances, to notice when you are at a U.S. national park, to turn the star map to true north and for night vision at dusk. It is only kept if you save where you stand as a spot. The app is fully usable with location off.
- **Calendar** – add-only access, asked when you choose to add dark nights to your calendar. Nyx never reads the calendar.
- **Photo descriptions** – "Suggest a description" runs on the device, with Apple's on-device model or Vision. Nothing is saved unless you keep it.
- **Translate** – opens the system's translation sheet for Park Service text. Nyx sends nothing; iOS may download its own language pack.
- **Motion** – field mode's compass, and "Follow my iPhone" in Tonight's sky, read device attitude while they're on, with no permission prompt. "Where to look by sound" reads headphone motion and asks for Motion & Fitness access once. Neither is stored.
- **Notifications** – local only. Alarms use AlarmKit; the Live Activity is started and updated locally, with no push token.
- **Ask Nyx** – Foundation Models on the device. No Private Cloud Compute, no network.
- **Looking back** – for Tonight's answer, the place id, night, score and cloud figure Nyx showed, and the next day's look back from the same cloud forecast: up to 60 nights in the app's settings, never sent. "Forget these nights" removes them.
- **MetricKit performance metrics** – only the average pixel luminance is kept, to show how dark the screen stays. Nothing is sent.
- **Diagnostics** – crash and hang reports iOS hands Nyx through MetricKit: the last five, kept on the device in the App Group container. Nyx never sends them; one leaves only if you copy or share it, and Delete reports removes them.
- **Handoff** – a park's page can be picked up on your own devices signed in to the same Apple Account. Only the park and the night's date are handed over, by Apple's system.
- **Age range** – where the law requires it, Nyx asks iOS through Declared Age Range. The answer isn't stored or used.

## Apple Watch and Vision Pro

The watch makes no network requests; the network code isn't compiled into the watch targets. The iPhone sends it saved places, its starting point (a park or the town you chose, never your location), the place Tonight shows, the night vision settings, which network services are off, the latest cloud, smoke and aurora forecasts, the range of scores the forecast models allow, known park closures and safety alerts, and small pictures of the Moon, all over WatchConnectivity.

The Vision Pro app reaches the same four hosts as the iPhone, with the same requests and pacing, each behind its own switch in its Your privacy screen: `api.open-meteo.com` (clouds), `air-quality-api.open-meteo.com` (smoke and haze), `developer.nps.gov` (park alerts, all 63 park codes in one request) and `services.swpc.noaa.gov` (the aurora forecast, one global file). They carry only the parks' public coordinates and codes, or nothing at all. It requests no permissions.

## Privacy manifests

Every target bundles `PrivacyInfo.xcprivacy`: tracking off, no tracking domains, no collected data. Required-reason APIs, where a target uses them: UserDefaults (CA92.1, and 1C8F.1 where an App Group is shared) in the app only, disk space (E174.1, checked before moving journal photos); and in the app and on Vision Pro, file timestamps (C617.1, the dates their own kept forecasts were last written, inside the app's container, so forecasts no one has looked at for a month are deleted).
