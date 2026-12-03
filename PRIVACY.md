# Privacy Policy

Last updated: December 3, 2026

## About this project

Triathlon Connect IQ and the optional FIT merger are open-source software
provided for athletes who want to record and consolidate their own triathlon
activities. The project maintainer does not operate a hosted data-processing
service. Users run the FIT merger on their own computer or on infrastructure
they control.

The current FIT-merger integration obtains activity files from a user's
Intervals.icu account using the user's personal API key. It does not currently
connect directly to Garmin Connect or use the Garmin Health API. The Connect IQ
app records the individual race stages on the user's Garmin device, which the
user may sync to Garmin Connect and, if configured, Intervals.icu.

## Purpose of activity-data use

If enabled by the user, activity FIT files and related activity summaries are
used only to identify and consolidate sequential triathlon stages—swimming,
T1, cycling, T2, and running—into one multisport activity. The merger retains
the original activity records, such as timestamps, route coordinates, heart
rate, cadence, and power when present, and calculates transition durations
from the stage timestamps when separate transition files are not supplied.

The software does not use activity data for advertising, profiling, sale,
training unrelated machine-learning models, or purposes unrelated to the
athlete's activity consolidation.

## Data processed

Depending on the features the user runs, the software may process:

- FIT files and their recorded data, which can include timestamps, GPS
  coordinates, heart rate, speed, distance, cadence, power, and device
  identifiers;
- activity metadata returned by Intervals.icu, such as activity ID, sport,
  local start time, and device name;
- the Intervals.icu personal API key, which the user supplies in a local
  `.env` file to authorize API requests.

The project does not ask users to send FIT files or API keys to the maintainer.
Do not post FIT files, API keys, or other sensitive activity data in public
GitHub issues.

## Processing, storage, and sharing

- **FIT merger CLI and worker:** run on the user's computer or chosen host.
  FIT files are processed there. In automatic mode, original stage FITs and
  the merged FIT are saved locally in `.data/fit-backups/` before the activity
  is replaced. This backup is not automatically expired; the user controls
  when to remove it.
- **Local state and credentials:** the worker stores its processing state in
  `.data/intervals-state.json` and reads the API key from `.env`. These files
  should remain private and must not be committed to Git.
- **Optional HTTP endpoint:** uploaded FIT files are held in memory while the
  merger processes them and are not written to disk by the application. If a
  user deploys the endpoint, that user is responsible for securing the host,
  network, access controls, and any infrastructure logs or backups.
- **Intervals.icu:** when the user enables automation, activity metadata and
  FIT files are retrieved from Intervals.icu over HTTPS. The merged activity
  is uploaded to Intervals.icu by replacing the selected activity. Intervals.icu
  processes and stores data under its own terms and privacy policy.
- **Garmin Connect:** the Connect IQ app saves the race stages on the watch.
  The user's normal Garmin sync is separate from the FIT merger. The merger
  does not upload the consolidated FIT back to Garmin Connect.

The project maintainer does not receive, host, sell, or share users' FIT files,
activity summaries, or API keys. The user may choose to enable deletion of the
separate stage activities from Intervals.icu after the merged file has been
verified; that action is optional and is controlled by the user.

## Retention and deletion

The maintainer has no central store of activity data to delete. Users can
remove locally stored data at any time:

- delete `.data/fit-backups/` to remove downloaded and merged FIT backups;
- delete `.data/intervals-state.json` to remove local automation state;
- remove `.env` and revoke or regenerate the personal API key in Intervals.icu
  to stop the worker from accessing the account.

To remove activities stored by Garmin Connect or Intervals.icu, use the
respective service's account controls or contact that provider. If you need
help with the software's data handling, contact the maintainer through
[GitHub Issues](https://github.com/RodrigoNaguel/iron-man-/issues). Do not
include activity files, API keys, or private health details in a public issue.

## Security

API requests to Intervals.icu use HTTPS. The user is responsible for protecting
the computer or server where the worker, `.env`, local state, and FIT backups
are stored. Do not expose the optional HTTP endpoint to the public internet
unless you have added appropriate authentication and transport security.

## Changes and contact

This policy may be updated when the software's data practices change. The
current version is published in this repository. For privacy questions or
requests concerning data held by the project maintainer, use
[GitHub Issues](https://github.com/RodrigoNaguel/iron-man-/issues); no activity
data is required to make such a request.
