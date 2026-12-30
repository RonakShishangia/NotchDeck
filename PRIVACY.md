# Privacy

NotchDeck doesn't collect, track, sell or share any data. It has no accounts, analytics, telemetry or advertising.

## What it uses, and where it stays

| Data | When | Where it goes |
| --- | --- | --- |
| Camera video | Only while the Mirror tab is on screen | Displayed live; never recorded, saved or sent anywhere |
| Now playing (title, artist, album, artwork) | While Music or Spotify is running | Shown in the notch. For Spotify, the artwork image is downloaded from the address Spotify provides |
| Which app is playing sound | While NotchDeck runs, unless you turn it off in Settings › Media | The app's name and icon only, read from macOS audio with no permission. Never titles, web addresses or the audio itself. Not stored. Calls and meetings are never shown |
| A live picture of the playing app's window | Only if you turn on Live video in Settings › Media, and only while the notch is open on the Home tab | Shown live in the tile, cropped to the video. Never recorded, saved or sent. Needs Screen Recording; macOS shows its recording indicator while it runs |
| Calendar events (title, time, call link, whether others are invited) | Only if you turn on **Show upcoming meetings** in Settings › Alerts | Read from the Calendar database on this Mac and shown in the notch. Never changed, stored or sent. A call link opens only when you click Join |
| Names of paired Bluetooth devices | Only if you turn on Bluetooth pop-ups in Settings › Alerts | Shown when a device connects or disconnects. Not stored or sent. NotchDeck never scans for devices |
| Claude Code status (project folder name, session ID, which app it runs in, whether it's working, waiting or finished) | Only if you connect Claude Code in Settings › Agents | Passed from Claude Code's hooks to NotchDeck on this Mac, over a private connection only your account can open. Kept in memory, never stored or sent. Prompts, replies and code are dropped before they reach NotchDeck |
| Claude Code permission requests (tool, folder and the full command or change, which can include code) | Only if you also turn on **Allow or deny from the notch** | Shown in the notch until answered. Kept in memory, never stored or sent |
| Claude Code's settings file | When you connect, change or disconnect it in Settings › Agents, and when NotchDeck starts, to see whether it's connected | NotchDeck adds or removes only its own hooks, after showing you the change, and saves a backup next to the file (`settings.json.notchdeck-backup`) |
| Clipboard text and images | Only if you turn on clipboard history | Kept in memory (last 30 items, up to 10 of them images) and gone when NotchDeck quits. Items marked as concealed by password managers are skipped |
| Pinned clips | When you pin a clip | Saved on this Mac in `~/Library/Application Support/NotchDeck/Pins` so they survive quitting, unless you turn off **Remember pinned clips** in Settings › General (which deletes that folder). Only pins are saved, never the history. Never sent anywhere |
| Files on the Shelf | When you drop them there | Only their locations are remembered, in NotchDeck's preferences. Files are never copied or uploaded. Converting an image, when you choose to, saves a new file next to the original |
| Files from links | Only if you turn on **Download copied links** in Settings › Extras, and only when you click Paste link | The link you copied is read from the clipboard and downloaded to your Downloads folder. The link itself is kept only in macOS's own record of downloaded files |
| Desk (notes, to-do, countdown dates, teleprompter script and typewriter page) | Only if you turn on a Desk tool in Settings › Extras | Saved on this Mac in `~/Library/Application Support/NotchDeck/Desk`, readable only by your account. Kept if you turn a tool off; delete that folder to remove it. Never sent anywhere |
| Your voice | Only if you turn on **Follow my voice** in Settings › Extras, and only while the teleprompter plays | Turned into words on this Mac and compared with your script. The sound and the words are never recorded, stored or sent. If your language can't be recognised on this Mac, it doesn't start. macOS shows its microphone indicator |
| Downloads (file name and progress) | Only if you turn on **Show downloads in the notch** in Settings › Extras | macOS reports the progress of files arriving in your Downloads folder. NotchDeck doesn't read the files or learn where they come from. Not stored |
| Files in a pocket | Only if you turn on pockets in Settings › Extras | Only their locations are kept, in memory, until you close the pocket |
| Shell commands and their output | Only if you turn on Shell in Settings › Extras | Run on this Mac, as you, when you press Return. Kept in memory until the next command, and never stored or sent by NotchDeck. What a command itself does is up to the command |
| New messages (sender, conversation and text) | Only if you turn on **Show new messages, and reply** in Settings › Live | Read from the Messages database on this Mac, without changing it. The last ten since you turned it on are kept in memory so you can reply, and never stored. A reply goes to the Messages app only when you press Send or Return |
| Contacts | Only if you turn on **Show names from Contacts** | Looked up on this Mac by a message's number or email address, to show a name. Never stored or sent |
| Lyrics files | Only if you turn on lyrics and choose a folder in Settings › Live | Read from that folder when a song starts. Never sent |
| Your Finnhub key | Only if you enter one in Settings › Live | Kept in your login keychain and sent only to Finnhub. Remove deletes it |
| Files you AirDrop | When you choose to send | Handed to macOS AirDrop. Copied text and images are first written to a temporary file |
| Running apps | While the Apps tab is shown | Shown in the notch; not stored |
| CPU, memory, battery, thermal state | While the notch is open | Shown in the notch; not stored |
| How long the Mac has been idle | Only if you turn on **Show a clock when you're away** in Settings › Appearance | macOS reports the seconds since the last key, click or movement, never what it was. Not stored |
| Volume and brightness | Only if you turn on their pop-ups in Settings › Alerts | The levels are shown in the notch as they change. Not stored |
| Preferences | Always | NotchDeck's own preferences on your Mac, including Sparkle's update settings and last check time |
| Update checks | Once a day if you allow automatic checks, or when you choose Check for Updates… | A request to the update feed on GitHub Pages; see Network |

## Network

NotchDeck makes only these requests, all over HTTPS:

- **Spotify album artwork,** downloaded from the address Spotify gives NotchDeck.
- **Update checks** (Sparkle): NotchDeck downloads the update feed (`appcast.xml`) from GitHub Pages.
  - **What's sent:** an ordinary web request. Its User-Agent names the app and versions, for example `NotchDeck/1.0.0 Sparkle/2.10.1`.
  - **What isn't sent:** no identifier, usage data or system profile. Sparkle's optional system profiling is off.
  - **When:** Sparkle asks on the second launch whether to check automatically (once a day). You can change this in **Settings › General**, or check by hand from the menu bar icon.
- **Links you choose to download:** if you turn on **Download copied links** and click Paste link, NotchDeck requests that link from its website, which sees your IP address as it would from a browser. It sends no cookies or saved sign-ins.
- **Weather:** if you turn it on, Apple looks up the town you type when you press Set. The town's position, rounded to about a kilometre, then goes to [MET Norway](https://api.met.no/doc/TermsOfService) with the app's name, version and contact address, at most every ten minutes and only while the open notch shows the weather. MET Norway sees your IP address and keeps logs. NotchDeck never asks for your location.
- **Market prices:** if you turn them on and enter your key, NotchDeck asks Finnhub for your symbols, each minute while the open notch shows them. Finnhub sees your key, the symbols and your IP address.
- **Lyrics from a server:** only if you enter a server's address. It gets the title, artist, album and length of each song that isn't in your folder, and your IP address.
- **Update downloads:** if you install an update, the DMG is downloaded from GitHub Releases.

GitHub hosts the feed and the downloads, so GitHub sees your IP address for those requests, as for any website ([GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)). Nothing else leaves your Mac.

## Permissions

macOS asks before NotchDeck uses the camera, reads your calendars (only if you turn on meetings), uses Bluetooth (only if you turn on device pop-ups), listens to the microphone and recognises speech (only if the teleprompter follows your voice), reads your contacts (only if you turn on names for messages), controls another app (Automation), sends media keys (Accessibility), or shows another app's window live (Screen Recording, only if you turn on Live video). New messages need Full Disk Access, which you turn on yourself in System Settings and which covers all your files, so leave it off unless you use them. macOS may also ask before NotchDeck saves a file to your Desktop, Documents or Downloads folder. You can see and change them in **NotchDeck Settings › Permissions** or **System Settings › Privacy & Security**.

The app's privacy manifest (`Resources/PrivacyInfo.xcprivacy`) declares no tracking and no collected data. It lists the required-reason APIs:

- **NotchDeck:** app preferences (UserDefaults, reason CA92.1), and elapsed time (35F9.1) to notice a file being shaken.
- **Sparkle,** which ships no manifest of its own:
  - elapsed time (35F9.1);
  - whether the app's volume is writable (E174.1);
  - metadata of NotchDeck's own files during an update (C617.1).
