# App-data synchronization

Open **Settings → App → Data Sync** and enter a WebDAV directory URL, username, and password. Preserve the server directory's letter case. Use **Test Connection** to check directory access.

App data includes settings, favorites, history, cookies, and source files, but excludes local comic images. Comic archive backups and the online WebDAV library are configured separately.

## First connection or upgrade

Export a backup on each device and save a separate copy of the cloud files. Update every device using the folder before enabling automatic sync. Older clients may still delete same-day backups. Keep the app data and recovery files.

For a new real-time or scheduled connection, choose and confirm the initial direction. Manual mode only saves the settings. For an existing connection without a confirmed snapshot, use the sync card on Home.

- **Upload** makes this device the source of the latest backup. Changes from other devices are not merged.
- **Download** replaces the synchronized data on this device, even with an older or equal version when explicitly confirmed. A new local edit during the download stops the import.

Upload once from the device with the data you want to keep, then download on the others. Check all copies before making more edits.

## Modes

| Mode | Behavior |
|---|---|
| Manual | Confirm Upload or Download on the Home sync card |
| Real-time | Check both copies on local edits and startup, with at least 10 minutes between resume checks |
| Scheduled | Check every 5, 15, 30, 60, 180, or 360 minutes. The default is 30 minutes |

The timer runs while the app is running. Startup and resume catch up overdue checks. Edits made during upload stay pending for the next check. Changing the interval for an existing connection does not repeat the initial transfer. Clear the URL, username, and password and save to disconnect.

## When sync pauses

The app compares both copies with the last confirmed snapshot. Local-only changes trigger an upload. A newer cloud version triggers a download if local data is unchanged. When both copies changed, a backup went missing, or the comparison is uncertain, back up both copies and confirm a direction on Home. If several files share the highest version, move the other copies outside the sync folder before downloading.

The connection, schedule and interval stay local. Changing the account, folder, or excluded fields may require confirmation again. Excluding keywords also excludes their matching rules. Agent conversations, attachments, and separate configuration stay on this device.

## Files and recovery

Each upload creates a unique `day-version-id-digest.venera` file. The app reads the file back and checks its contents before considering cleanup. Failed or unverified uploads leave old files intact. Only identifiable new-format files outside the newest ten and without competing versions are eligible. When the service omits a strong ETag or rejects conditional deletion, the affected files remain in the folder. Check available storage periodically.

Legacy archives and service-provided download redirects remain supported. Interrupted local imports use the existing recovery process. The app preserves earlier RC recovery journals and operation markers without replaying those uploads.
