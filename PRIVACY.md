# Privacy Policy

Last updated: December 3, 2026

## About this project

Triathlon Connect IQ and the optional FIT merger are open-source software
provided for athletes who want to record and consolidate their own triathlon
activities. The project maintainer does not operate a hosted data-processing
service. Users run the FIT merger on their own computer or on infrastructure
they control.

The FIT merger can obtain activity files either from Garmin's Activity API
Push webhooks (for users with approved Garmin Developer Program access) or,
as a legacy alternative, from the user's Intervals.icu account. The Connect IQ
app records the individual race stages on the user's Garmin device.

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
- Garmin OAuth 2.0 access/refresh tokens, webhook activity metadata, and
  callback URLs used to download the user's original FIT files;
- a local administrative token used to protect merged-activity download routes;
- the Intervals.icu personal API key, if configured, to authorize legacy
  polling or optional upload of a consolidated activity.

The project does not ask users to send FIT files or API keys to the maintainer.
Do not post FIT files, API keys, or other sensitive activity data in public
GitHub issues.

## Processing, storage, and sharing

- **FIT merger CLI and service:** run on the user's computer or chosen host.
  Garmin webhook jobs are acknowledged after their metadata and callback URLs
  are persisted; FIT downloads and merging run asynchronously. Original
  Garmin FIT files are stored in `.data/fit-backups/garmin/`, merged FIT files
  in `.data/merged/`, and webhook/processing state in
  `.data/garmin-state.json`. These files are not automatically expired.
- **Local state and credentials:** OAuth tokens are stored in
  `.data/garmin-oauth.json` unless the user supplies a token through `.env`.
  The legacy Intervals worker uses `.data/intervals-state.json`. These files,
  `.env`, administrative token, callback URLs, and FIT backups should remain
  private and must not be committed to Git.
- **Optional HTTP endpoint:** uploaded FIT files are held in memory while the
  merger processes them and are not written to disk by the application. If a
  user deploys the endpoint, that user is responsible for securing the host,
  network, access controls, and any infrastructure logs or backups.
- **Garmin:** when the user configures approved Activity API access, Garmin
  sends activity notifications and the service downloads the associated FIT
  files over HTTPS using OAuth 2.0. The callback URLs and tokens are processed
  only by the user's deployed instance.
- **Intervals.icu:** when the user enables legacy polling, activity metadata
  and FIT files are retrieved from Intervals.icu over HTTPS. If the user
  selects it as the webhook destination, the consolidated FIT is uploaded as a
  new activity. Intervals.icu processes and stores data under its own terms
  and privacy policy.
- **Garmin Connect:** the Connect IQ app saves the race stages on the watch.
  The user's normal Garmin sync is separate from the FIT merger. The merger
  does not upload the consolidated FIT back to Garmin Connect.

The project maintainer does not receive or centrally host users' FIT files,
activity summaries, callback URLs, OAuth tokens, or API keys. The user may
choose to enable deletion of separate stage activities in the legacy
Intervals.icu workflow after the merged file has been verified; that action
is optional and controlled by the user.

## Retention and deletion

The maintainer has no central store of activity data to delete. Users can
remove locally stored data at any time:

- delete `.data/fit-backups/` and `.data/merged/` to remove local FIT files;
- delete `.data/garmin-state.json`, `.data/garmin-oauth.json`, and
  `.data/intervals-state.json` to remove local processing state and stored
  credentials;
- remove `.env`, rotate the administrative token, and revoke Garmin/Intervals
  credentials in their respective account portals to stop the service from
  accessing those accounts.

To remove activities stored by Garmin Connect or Intervals.icu, use the
respective service's account controls or contact that provider. If you need
help with the software's data handling, contact the maintainer through
[GitHub Issues](https://github.com/RodrigoNaguel/iron-man-/issues). Do not
include activity files, API keys, or private health details in a public issue.

## Security

Garmin and Intervals.icu API requests use HTTPS. The user is responsible for
protecting the server, `.env`, local state, OAuth tokens, and FIT backups.
Callback hosts are restricted by an allowlist. Do not expose the service to the
public internet unless the approved Garmin webhook/OAuth setup, TLS, and
appropriate access controls are in place.

## Changes and contact

This policy may be updated when the software's data practices change. The
current version is published in this repository. For privacy questions or
requests concerning data held by the project maintainer, use
[GitHub Issues](https://github.com/RodrigoNaguel/iron-man-/issues); no activity
data is required to make such a request.
