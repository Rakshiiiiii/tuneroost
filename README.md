# TuneRoost

A native macOS stream player built with SwiftUI, AppKit and AVKit. Browse by category or country, filter for HD, and return to favourites or recent channels.

## Run locally

Install Xcode Command Line Tools and Python 3. Copy `catalog.example.json` to `catalog.json` and replace the placeholder with an authorized HTTPS stream supported by AVPlayer. The example URL does not play.

Run `sh build.sh` and then `open TuneRoost.app`. Rebuild after catalog changes. Keep the built app private because it contains your catalog.

Each channel needs a unique ID and all the fields in the example. Set `preferred` to true to include a channel in My languages. The first two entries become presets P+ and P−.
