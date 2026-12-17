# Bharat Rail Simulator 2.0 (version 0.1)

An India route map plus a driveable 3D train. Built with Godot 4.3 and Blender (bpy).
This is an early playable build. It is not photorealistic and is not affiliated with Indian Railways.

## Play
**In a browser:** https://akash423610.github.io/rail-similator/ (desktop or phone, landscape; first load downloads about 38 MB)

- Windows: unzip and run BharatRail2.exe. Windows may warn about an unsigned app.
- Android: copy the APK to the phone, open it, and allow installing from that source. It is debug-signed.

Pick From and To (or tap stations on the map), pick a train, press START DRIVING.
To move: tap BRAKE - until the brake reads 0, then POWER +.
Stop with the front of the train at the marker point of booked stations. Obey signals and speed limits.

Keys: W/S power, D/A brake on/off, Space emergency, H horn, C camera, P autopilot, T time, K skip ahead, Esc map.

## What is real and what is not
| Item | Basis |
|---|---|
| State and UT boundaries (28 + 8) | DataMeet maps |
| Station names, codes, positions | DataMeet railways (dates from about 2016; some names are old) |
| Track layout | Natural Earth 1:10m lines, simplified and smoothed; not surveyed alignment |
| Missing corridors (e.g. Konkan) | Straight station-to-station links from timetables, approximate |
| Rivers, coastline | Natural Earth |
| Hills, tunnels, bridges' design, villages, cities, forests | Invented scenery. Gradients are not modelled |
| Train models and performance | Original approximations, not official drawings or data |
| Signals, speed limits, stops | Game rules, not real working timetables |

The line is drawn as single track. There are no junction switching, yards, weather, day/night,
passengers, coach interiors, steam locomotives, MEMU/DEMU or suburban sets yet.
No passenger station is offered in Sikkim, Ladakh, Andaman & Nicobar, Lakshadweep,
or Dadra & Nagar Haveli and Daman & Diu.

## Rebuild
    git clone https://github.com/datameet/maps data/maps
    git clone https://github.com/datameet/railways data/railways
    # from github.com/nvkelso/natural-earth-vector/geojson: ne_10m_railroads, ne_10m_rivers_lake_centerlines,
    # ne_10m_coastline (save the last as data/ne_coast.geojson)
    pip install bpy pyshp shapely
    python3 tools/build_data.py data
    python3 tools/make_models.py
    python3 tools/audit_distances.py data
    cd game && godot --headless --import && godot --headless -s test_run.gd

Testing was done on Linux with software rendering. The Windows and Android builds have not been run on real devices.
