# Flight Timer ✈️

An iPhone/iPad app that uses **Apple Maps (MapKit)** to fly a plane between two airports
as a live timer.

- **Pick any two airports** (40 major airports worldwide) and watch the plane fly the real
  great-circle route on Apple Maps — standard or satellite view.
- **See how long it takes**: distance (km and mi), total flight time, a live countdown,
  and the clock time you land.
- **Change the plane** at any time, from a Cessna 172 to an A380 or Concorde. Change it
  mid-flight and the plane stays where it is while the time left is recalculated.
  You also get a warning if the route is beyond that plane's range.
- **Timer speed**: real time (a 7-hour flight takes 7 hours) or sped up 10×, 60×, 600× or 3600×.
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
| `Data.swift` | Airport and plane lists |
