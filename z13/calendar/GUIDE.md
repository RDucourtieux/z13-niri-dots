# Google Calendar in the dashboard

The calendar panel (click the calendar card on the dashboard, or run
`qs ipc call shell calendar`) reads and edits your Google Calendar. vdirsyncer
keeps a local copy in `~/.local/share/calendars/google/`, synced every
5 minutes, whenever the panel opens and after every change.

Google requires each user to create their own "app key": it's free, you only
do it once, and it takes about ten clicks.

## 1. Create the key in the Google Cloud console

1. Open <https://console.cloud.google.com/> with your Google account.
2. At the top, project menu → **New project** → name: `pc-calendar` →
   **Create**, then select that project.
3. Menu ☰ → **APIs & Services** → **Library** → search for **CalDAV API** →
   **Enable**.
4. Menu ☰ → **APIs & Services** → **OAuth consent screen** (or
   "Google Auth Platform") → **Get started**:
   - app name: `pc-calendar`, user support email: your own address;
   - audience: **External**;
   - contact information: your address; agree and click **Create**.
5. Under **Audience**: add your address to the **test users**, then click
   **Publish app** → **Confirm**. The status must read **In production**.
   *Important: while the status is "Testing", Google signs you out every 7 days.*
   During authorisation Google will warn that the app isn't verified: that's
   expected, it's your own app (Advanced → Go to pc-calendar).
6. **Clients** (or **Credentials**) → **Create client** → application type
   **Desktop app** → name `vdirsyncer` → **Create** → **Download JSON**.
7. Move that file here (and never into a git repository):

   ```bash
   mkdir -p ~/.config/vdirsyncer && mv ~/Downloads/client_secret_*.json ~/.config/vdirsyncer/google-client.json
   ```

## 2. Install

```bash
~/z13-niri-dots/z13/install-calendar.sh
```

The script installs vdirsyncer (asks for your sudo password), asks for your
Google address, opens your browser so you can grant access, then sorts your
calendars: your own calendar is editable, holidays and other subscriptions are
read-only, and for any other calendar it asks whether it's yours to edit.
Read-only calendars (holidays, calendars shared by others) show a padlock in
the panel, and local changes to them are undone at the next sync.

It also writes the khal config and enables a systemd user timer
(`calendar-sync.timer`) that syncs every 5 minutes.

## Troubleshooting

- **"Reconnect Google"** at the bottom of the panel: the authorisation expired
  or was revoked. Run `~/z13-niri-dots/z13/install-calendar.sh --reconnect`.
- **"Offline"**: no network; your changes go out at the next successful sync.
- **"1 change replaced by Google — copy kept"**: the same event was edited on
  the PC and somewhere else; Google's version won, and yours is saved in
  `~/.local/share/calendars/conflicts/`.
- Manual sync: `python3 ~/.config/quickshell/utils/calendar_helper.py sync`
  (or click the sync status at the bottom of the panel).
- New calendar created on Google: run `install-calendar.sh` again.
