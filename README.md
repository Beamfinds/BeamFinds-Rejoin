BeamFinds Rejoin
================

A BeamMP server plugin with a small client mod. When a player crashes or leaves, Rejoin holds the car they were
driving. When they join again they get a bar at the bottom of the screen: "Resume in your blue D-Series?". One click
brings back the same car with the same parts, paint, tune and plate, plus its trailer, parked near where they dropped.

Install
-------
1. Stop your BeamMP server.
2. Extract this zip into your server folder, the one with ServerConfig.toml. You get:
     Resources/Server/BeamFindsRejoin/        the server plugin
     Resources/Client/beamfinds-rejoin.zip    the client mod, BeamMP sends it to players when they join
     beamfinds-rejoin-settings.json           the hold time
     rejoin.json                              which Rejoin version this is
   If ResourceFolder in your ServerConfig.toml is not "Resources", move both folders into that folder instead.
3. Start the server. The console shows a line like
     [LUA] beamfinds-rejoin:{"event":"ready","held":0,"holdMinutes":30}

Hold time
---------
beamfinds-rejoin-settings.json holds {"holdMinutes":30}. Use 5, 15, 30, 60 or 120. Anything else means 30.
Restart the server after a change.

What players need
-----------------
Nothing. BeamMP sends them the client mod when they join. Only players signed in to a BeamMP account get an offer,
guests never do.

Good to know
------------
- Held cars are kept in beamfinds-rejoin.json next to ServerConfig.toml, so they survive a server restart. A hold has the
  player's BeamMP account id and name and the car's config and spot. It is deleted on Resume, on Start fresh and when
  the hold time is up.
- Only the player who dropped sees the bar. Other players see nothing.
- The bar follows the game language: English, German, French and Dutch. Other languages get English.
- Server rules still apply. MaxCars and other plugins can refuse the Resume spawn, the bar then says so and keeps the
  offer until the hold ends.
- The console prints one beamfinds-rejoin: line per event (ready, held, offer, resumed, refused, discarded, expired).
- Tested with BeamMP-Server 3.9.3 and BeamNG.drive 0.40.

Update
------
Stop the server and delete the Resources/Server/BeamFindsRejoin folder, then extract the new zip the same way. If you
changed the hold time, keep your own beamfinds-rejoin-settings.json instead of the one in the zip. Held cars stay.

Remove
------
Stop the server and delete Resources/Server/BeamFindsRejoin, Resources/Client/beamfinds-rejoin.zip,
beamfinds-rejoin-settings.json, beamfinds-rejoin.json and rejoin.json.

License
-------
Made by BeamFinds, under the BeamFinds License 1.0 in LICENSE.txt. In short: free on any BeamMP server, paid and
donation servers included. Changes are fine for your own servers but may not be shared. Share the pack only unchanged,
free and with LICENSE.txt. Never sell it. LICENSE.txt is what counts, this summary is not.

The Manrope font inside the client mod is under the SIL Open Font License, its license text is inside the client mod.
