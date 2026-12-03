# Triathlon Connect IQ

Each race phase is saved as a separate FIT session with its own sport:

- Swim: `SPORT_SWIMMING`
- T1: `SPORT_TRANSITION`
- Bike: `SPORT_CYCLING`
- T2: `SPORT_TRANSITION`
- Run: `SPORT_RUNNING`

At every phase boundary, the current FIT session is stopped and saved before
the next session is started. This prevents the workout from being saved as one
generic multisport session with unlabeled sport laps.

Important: each saved phase is a separate Garmin/Connect activity. This lets
Garmin Connect and third-party platforms identify the sport of every phase.
Discard is available throughout the race, but the SDK can discard only the
currently recording phase; earlier FIT sessions already saved at transitions
remain on the watch.

After saving the final phase, the app archives the combined race summary on the
watch, including transitions, totals, heart-rate zones, and sampled route maps.
To reopen the latest summary after leaving or restarting the app, open Settings
from the start screen and choose **View last summary**. The archive is kept
until another race is completed; route maps are downsampled to fit device
storage.

See [PRIVACY.md](./PRIVACY.md) for information about the optional FIT
consolidation service and how activity files are processed.

## Optional Intervals.icu consolidation

The separate FIT activities can optionally be consolidated after they sync to
Intervals.icu using the Node.js service in [fit-merger/](./fit-merger/README.md).
The service polls Intervals.icu every five minutes, replaces one activity with
the multisport FIT, and can remove the other split activities after verifying
the replacement. It does not run on the watch and does not upload the combined
activity back to Garmin Connect. Start with the documented dry-run mode.