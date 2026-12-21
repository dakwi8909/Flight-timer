# Flight Timer ✈️

An iPhone/iPad app that uses **Apple Maps (MapKit)** to fly a plane between two airports
as a live timer.

- **Every airport in the world**: search 48,000+ airports, from big international hubs to
  small airstrips, by name, city, country or code, and filter by size. Watch the plane fly the
  real great-circle route on Apple Maps, in standard or satellite view.
- **Real plane models**: each aircraft is drawn as a top-down 2D model built from its real
  proportions (wingspan, wing sweep, engines, propellers, tail). It turns to its real heading,
  casts a shadow on the map, and bigger planes look bigger.
- **See how long it takes**: distance (km and mi), total flight time, a live countdown,
  and the clock time you land.
- **Change the plane** at any time, from a Cessna 172 to an A380 or Concorde. Change it
  mid-flight and the plane stays where it is while the time left is recalculated.
  You also get a warning if the route is beyond that plane's range.
- **Real time**: the timer runs at real speed, so a 7-hour flight takes 7 hours.
- **Landing notification** when the flight arrives, even if the app is in the background.
- Follow mode keeps the camera on the plane.
- **iPad layout**: on iPad (and iPhone in landscape) the controls move to a side panel so
  the map uses the full height, and every plane is shown at once in a grid. In Split View or
  Slide Over it switches back to the compact iPhone layout automatically.

Flight time = great-circle distance ÷ the plane's typical cruise speed + about 30 minutes
for taxi, takeoff and landing.

## Running it

Requires iOS/iPadOS 17 or later. No API key is needed — MapKit is built in.

- **iPad or Mac with Swift Playgrounds**: open `FlightTimer.swiftpm` and tap Run.
- **Mac with Xcode 15+**: open `FlightTimer.swiftpm`, choose an iPhone simulator or your
  device, and press Run.

## Files

| File | What it does |
| --- | --- |
| `ContentView.swift` | The map, plane, route lines and control panel |
| `FlightModel.swift` | Timer, flight progress, flight-time maths, landing notification |
| `Geo.swift` | Great-circle distance, position and heading |
| `Data.swift` | Airport loading and search, and the plane list |
| `AircraftView.swift` | Top-down 2D drawing of each aircraft |
| `Resources/airports.tsv` | Every large, medium and small airport (built by `tools/build_airports.py`) |

Airport data comes from [OurAirports](https://ourairports.com/data/) (public domain). To refresh it,
download `airports.csv` from https://github.com/davidmegginson/ourairports-data and run
`python3 tools/build_airports.py airports.csv FlightTimer.swiftpm/Resources/airports.tsv`.
