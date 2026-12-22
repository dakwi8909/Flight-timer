# Flight Timer ✈️

An iPhone/iPad app that uses **Apple Maps (MapKit)** to fly a plane between two airports
as a live timer.

- **Every airport in the world**: search 48,000+ airports, from big international hubs to
  small airstrips, by name, city, country or code, and filter by size. Watch the plane fly the
  real great-circle route on Apple Maps, in standard or satellite view.
- **3D planes**: each aircraft is a detailed 3D model (SceneKit) built from its real proportions:
  shaped fuselage with livery, window rows, doors and windscreen; tapered aerofoil wings with
  dihedral and winglets; T-tails where the real plane has one; engine pods with intakes and
  nozzles; spinning propellers; landing gear that retracts after takeoff; flashing navigation
  lights. On the map it pitches up on takeoff, banks in turns and casts a shadow that moves away
  as it climbs. It also follows the map's tilt.
- **Task, Route, Plane**: three tabs over the satellite map. Pick what you'll do (study, work,
  read, code and more), where you'll fly or how long you want (25, 30, 45 or 60 minutes in one
  tap), and the plane. Your last choices are remembered, and a ticket button skips ahead.
- **Focus flights**: choose your seat, then tear the stub off your ticket with your finger to
  board; it bumps, pops and rips. While you fly, a small panel shows the countdown, what you're
  doing and the phase. The cabin sound follows the flight (engines spool up on takeoff, quieter in
  cruise), with a soft seatbelt chime and no voices. Leaving the app counts as an interruption and
  sends a "please return to your seat" reminder. You can end a flight early.
  If iOS closes the app in the background, the flight carries on where it should be when you reopen it.
- **App blocking**: choose apps and websites to block during a flight (Screen Time). See the
  note under *Running it*.
- **Logbook**: every flight is saved, with total focus time, flights, distance, a daily streak,
  a chart of the week, time by activity and passport stamps for each city you've reached. You get an arrival
  summary when you land.
- **Live 3D cam**: while you fly, watch the flight in 3D: taxi out along the yellow line, take off
  from a runway with the real length and number, climb through cloud, cruise with vapour trails, then
  approach, touch down in a puff of tyre smoke and taxi in. The sky follows the real time of day
  where the plane is. Eight cameras: Auto (picks the best shot), Chase, Gear, Side, Front, Window (from your
  side of the plane), Pilot and Tower. Drag to look round, pinch to zoom, double-tap to reset.
  The ground is Apple's satellite imagery of the real airport and the land you cross, lined up with
  the real runway. Buildings, parked planes and taxiways are generic. Without a connection you see painted fields.
- **Working landing gear, flaps and spoilers**: the gear folds up 3 seconds after lift-off and comes
  down about a minute before landing, with gear lights on the flight panel. You can also work the
  gear yourself on the plane turntable before you book.
- **Timer suggestions**: pick a time (say 25 or 30 minutes) and the app suggests destinations from
  your departure airport, with the current plane, whose real gate-to-gate time matches.
- **Map styles**: satellite (default), flat map, or 3D map.
- **See how long it takes**: distance (km and mi), total flight time, a live countdown,
  and the clock time you land.
- **Change the plane** at any time, from a Cessna 172 to an A380 or Concorde. Change it
  mid-flight and the plane stays where it is while the time left is recalculated.
  You also get a warning if the route is beyond that plane's range.
- **Real time**: the timer runs at real speed, so a 7-hour flight takes 7 hours.
- **Real runways**: the plane taxis to the end of a real runway, takes off along it, climbs
  straight out, then makes a smooth turn towards the destination. Near the end it turns onto a
  long final approach lined up with a real runway, touches down on it and rolls out. It picks the
  runway that best fits the direction of flight. Runway data covers about 29,500 airports; at
  airports without it the plane takes off and lands in the direction of the route.
- **Realistic flight**: 30 seconds of taxi to the runway, a takeoff run that speeds up to
  lift-off speed, a climb to cruising height, cruise, descent, a landing run that slows down,
  and 30 seconds of taxi to the gate. Each plane uses its own takeoff speed, climb time,
  cruising altitude and landing speed. The panel shows the phase, altitude and speed, and
  the camera follows the plane down the runway and pulls back as it climbs.
- **Landing notification** when the flight arrives, even if the app is in the background.
- Follow mode keeps the camera on the plane.
- **iPad layout**: the map or the 3D view fills the whole screen, with the controls in a small
  floating panel. It works in both orientations and in Split View.

Flight time is worked out from the flight profile in `FlightProfile.swift`: taxi, takeoff run,
climb, cruise, descent, landing run and taxi. Short flights don't reach full cruising height.

## Running it

Requires iOS/iPadOS 17 or later. No API key is needed — MapKit is built in.

- **iPad or Mac with Swift Playgrounds**: open `FlightTimer.swiftpm` and tap Run.
- **Mac with Xcode 15+**: open `FlightTimer.swiftpm`, choose an iPhone simulator or your
  device, and press Run.

### App blocking

Blocking other apps uses Apple's Screen Time API (Family Controls). Apple only grants this to
apps built with the **Family Controls** capability, which Swift Playgrounds can't add. In
Playgrounds the app still works: leaving it during a flight is counted as an interruption. To
turn on real blocking, open the package in Xcode, add the Family Controls capability
to the app target, and run it on a device.

## Files

| File | What it does |
| --- | --- |
| `ContentView.swift` | The map, plane, route lines and control panel |
| `FlightModel.swift` | Timer, flight progress, flight-time maths, landing notification |
| `FlightPath.swift` | The track: taxi, runway, departure turn, great circle, approach turn, final, landing |
| `FlightProfile.swift` | Taxi, takeoff, climb, cruise, descent and landing over time |
| `Geo.swift` | Great-circle distance, position and heading |
| `Data.swift` | Airport loading and search, and the plane list |
| `Aircraft3D.swift` | 3D aircraft models, the live 3D plane on the map, and plane pictures |
| `TimerSuggestions.swift` | Suggests destinations whose flight time matches a chosen timer |
| `Booking.swift` | Booking and logbook entry data, settings keys |
| `BoardingPass.swift` | Boarding pass and seat map |
| `FocusSession.swift` | Focus flight session, the in-flight focus screen and settings |
| `CabinAudio.swift` | Generated cabin sound and chimes |
| `GroundPhotos.swift` | Satellite pictures of the real ground for the 3D view |
| `FocusActivity.swift` | The tasks you can choose |
| `Feel.swift` | Vibration and generated sounds for tearing the ticket, picking a seat and the arrival stamp |
| `AppBlocker.swift` | Screen Time app blocking |
| `Logbook.swift` | Saved flights, stats, streak and the arrival summary |
| `FlightScene.swift` | The live 3D cam, its cameras, and the plane turntable |
| `FlightWorld.swift` | Runways, airport scenery, clouds, sky and light for the 3D cam |
| `UIStyle.swift` | Shared look: corner radii, tiles and readable colours |
| `AircraftView.swift` | Top-down 2D drawing of each aircraft (used for the shadow) |
| `Resources/airports.tsv` | Every large, medium and small airport with its runways (built by `tools/build_airports.py`) |

Airport data comes from [OurAirports](https://ourairports.com/data/) (public domain). To refresh it,
download `airports.csv` and `runways.csv` from https://github.com/davidmegginson/ourairports-data and run
`python3 tools/build_airports.py airports.csv runways.csv FlightTimer.swiftpm/Resources/airports.tsv`.
