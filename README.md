# Nyx

A dark-sky planner for iPhone, iPad, Apple Watch and Apple Vision Pro.

Nyx gives every night a darkness score from 0 to 100 so you can pick where to go and which night to take off. It looks at the Moon, cloud cover, sky glow and how long true darkness lasts. It covers the 63 U.S. national parks, about 3,400 national parks and dark-sky places around the world, and any spot you save.

No account, no ads, no tracking, no backend. Everything is computed on the device and the core app works offline.

[App Store](https://apps.apple.com/app/id6818817800) · [Website](https://get-nyx.com) · [Privacy](https://get-nyx.com/privacy) · [Support](https://get-nyx.com/support)

## Features

- **Tonight** – the darkest places near you, with the score and what it's made of.
- **Parks** – every park with tonight's score, a map, alerts and closures from the NPS, viewing spots and ranger night-sky programs.
- **Plan** – the best nights in reach over the next 30, a month of nights per park with its best stretch marked, and a planner for your free nights.
- **Tonight's sky** – a full-screen sky with the brightest stars named. Drag to turn it, or let it follow your iPhone.
- **Journal** – nights you've been out, with notes and photos. Stays on the device.
- **Field mode** – a red, full-screen view for the night itself: countdown to true darkness, moonrise and moonset, where the Milky Way core is, a dark-adaptation clock.
- **Widgets, Live Activity, Siri and Shortcuts**, Control Center controls.
- **Apple Watch** app and complications. **Vision Pro** app with an immersive sky.
- English, Spanish, German, French and Japanese.

## How the score works

The score blends four things: how much moonlight falls during true darkness, how clear the sky is, how dark the place is (its Bortle class), and how long true darkness lasts. The Moon counts most.

90+ Pristine, 75+ Excellent, 60+ Good, 40+ Fair, below that Poor.

The weakest condition then limits the total, so a moonless night under heavy cloud or next to a city can't score well just because the other parts are good. Where there is no true darkness, or smoke fills the sky, the score is held down to match. A forecast counts in full for the next few days. Further out it is eased toward each place's usual clouds for the month, which stand alone from ten days ahead; a place with no usual clouds is scored on the Moon and darkness only. Each night is labelled with which it is.

The astronomy runs on the device: NOAA solar equations for sunrise, sunset and twilight, and a low-precision Meeus lunar model for the Moon. Moonrise and moonset agree with the U.S. Naval Observatory to within about a minute, at mid-latitude parks and at parks from Alaska to American Samoa; terrain can shift what you see. Results were checked against USNO data, including polar and tropical cases.

## Privacy

Nyx only talks to four hosts, each with its own switch in Settings › Your privacy:

- `developer.nps.gov` – park alerts, events and campgrounds
- `api.open-meteo.com` – cloud forecasts
- `air-quality-api.open-meteo.com` – smoke and haze
- `services.swpc.noaa.gov` – NOAA's aurora (Kp) forecast, one global file

Your location isn't sent anywhere, except a spot you choose to save: its coordinates are rounded to 0.1° (about 7 miles, or 11 km) before its forecast is requested. Notifications are local. The App Store privacy label is "Data Not Collected". Full details in [PRIVACY.md](PRIVACY.md).

## Building

You need Xcode 27 and an iOS 26 simulator or device.

1. Open `Nyx.xcodeproj` and run the **Nyx** scheme.
2. For a device, change the team and register the bundle IDs and the App Group `group.com.harrypakhale.nyx` under your account.

The project file is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`. Source folders are synchronized, so adding files doesn't need a project change. To change targets or settings, edit `project.yml` and run `xcodegen generate`.

### NPS API key (optional)

The app works without a key using the bundled park data. To get live alerts and events, get a free key at [developer.nps.gov](https://developer.nps.gov/) and create `Config/Secrets.xcconfig` (it's git-ignored):

```
NPS_API_KEY = your_key
```

### Other targets

- **NyxWatch** – watchOS 26. It's embedded in the iOS app, so the Nyx scheme builds it too. The watch never uses the network; it gets saved places and forecasts from the iPhone.
- **NyxVision** – visionOS 26. It makes the iPhone's optional requests (clouds, smoke, park alerts, the aurora forecast), each behind its own switch, and reads `NPS_API_KEY` from the same xcconfig.

### Tests

```sh
xcodebuild test -project Nyx.xcodeproj -scheme Nyx \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

Unit tests use Swift Testing. The UI tests include Apple's accessibility audit across the main screens, in both palettes and at the largest text size.

DEBUG builds accept launch arguments that open a screen in a fixed state, e.g. `-nyx-screen detail -nyx-park deva -nyx-state offline`. See `Nyx/App/Debug/DebugScenario.swift`.

## Project layout

| Path | |
|---|---|
| `Nyx/App/` | Entry point and tab shell; `Model` (app state), `Upkeep` (background work), `Debug` |
| `Nyx/DesignSystem/` | `Theme`, `Layout`, `Dial`, `Moon`, `Sky`, `Timeline`, `Map`, `Widgets` |
| `Nyx/Services/` | `Astronomy`, `Scoring`, `Data` (the only network code), `Places`, `System`, `Watch`, `Field`, `Sensory`, `Intelligence`, `Wording` |
| `Nyx/Views/` | One folder per area: `Tonight`, `Park`, `Parks`, `Plan`, `Field`, `Journal`, `Learn`, `Settings` and so on |
| `Nyx/Models/`, `Nyx/Intents/`, `Nyx/Resources/` | Data types; App Intents; bundled data, essays and String Catalog |
| `NyxWidgets/` | Widgets, controls and the field-mode Live Activity |
| `NyxWatch/`, `NyxWatchWidgets/`, `NyxWatchShared/` | Apple Watch app and complications |
| `NyxVision/`, `NyxVisionWidgets/` | Vision Pro app and widget |
| `NyxTests/`, `NyxUITests/` | Unit tests, grouped by area, and UI tests |
| `Config/` | Info.plists, entitlements, xcconfig |
| `docs/` | The website, get-nyx.com |

No third-party packages.

## Data sources

- Weather: [Open-Meteo](https://open-meteo.com/) (CC BY 4.0). Smoke and haze contain modified Copernicus Atmosphere Monitoring Service information, via Open-Meteo.
- Usual cloud cover and night temperatures: ERA5 reanalysis 2015–2024 (Hersbach et al. 2020), modified Copernicus Climate Change Service information, CC BY 4.0. Neither the European Commission nor ECMWF is responsible for any use of it. Night temperatures at Capitol Reef, Cuyahoga Valley and Denali are taken from ERA5 hourly data in the NSF NCAR Research Data Archive ([doi:10.5065/BH6N-5N20](https://doi.org/10.5065/BH6N-5N20), CC BY 4.0).
- Sky glow: NASA Black Marble nighttime lights (VNP46A4), public domain.
- Parks, alerts, events, night access and visitor statistics: National Park Service. Measured night skies: NPS Night Skies Program.
- World parks and dark-sky places: [Wikidata](https://www.wikidata.org/) (CC0).
- Towns: [GeoNames](https://www.geonames.org/) (CC BY 4.0) and the U.S. Census Bureau.
- World map: Natural Earth. US outline: U.S. Census Bureau.
- Terrain horizons: USGS 3D Elevation Program (public domain); produced using Copernicus WorldDEM-30 and WorldDEM-90 © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; all rights reserved. The organisations in charge of the Copernicus programme by law or by delegation do not incur any liability for any use of the Copernicus WorldDEM-30 and WorldDEM-90.
- Stars: Yale Bright Star Catalogue, via NASA HEASARC; star names from the IAU Working Group on Star Names.
- Deep-sky objects: Wikidata (CC0), the SIMBAD database (CDS, Strasbourg) and the Harris globular cluster catalog.
- Moon: NASA LRO colour map and LOLA elevation (CGI Moon Kit). Moon names: IAU Gazetteer of Planetary Nomenclature, USGS.
- Meteor showers: International Meteor Organization calendar. Lunar eclipses: Fred Espenak, NASA/GSFC.
- Planets: Paul Schlyter's orbital elements. Aurora: IGRF-14 geomagnetic latitude (IAGA, via NOAA NCEI) and NOAA's Space Weather Prediction Center forecast.

The same credits appear in the app. No endorsement by the NPS, NASA or DarkSky International is implied.

## Licence

Copyright © 2026 Hardik Pakhale. All rights reserved.

The source is public so people can see how Nyx works and what it does with data. It is not open source and is not licensed for reuse. You may not copy, fork for redistribution, republish, or build an app or service from the code, the bundled data, the designs, the icon or the screenshots. See [LICENSE](LICENSE) for the full terms. Bundled third-party data keeps its own licence.

To ask for permission, email the address in [SECURITY.md](SECURITY.md).

Security issues: see [SECURITY.md](SECURITY.md).
