# Tray for Mac

Keep Mac screenshots, iPhone screenshots and AirDrops in one place. Copy or drag a whole batch at once.

[![Tray in the bottom-right corner of a Mac desktop, copying an AirDrop batch and dragging recent captures from the tray](docs/tray-tour.webp)](https://github.com/zachpogrob/tray-mac/raw/refs/heads/main/docs/tray-tour.mp4)

## Install Tray

Requires Apple silicon and macOS 26 or later. Check **Apple menu → About This Mac**. Already installed? [Update Tray](#update-tray).

1. Press **⌘ Space**, type **Terminal**, then press **Return**.
2. Copy this line, paste it into Terminal (**⌘V**), and press **Return** to install Tray.

   ```sh
   git clone https://github.com/zachpogrob/tray-mac.git && cd tray-mac && bash build.sh install
   ```

   If asked to install developer tools, click **Install**. When it finishes, repeat step 2.

3. When Tray opens, click **Set up folder access**, then **Allow** for each folder.

<details>
<summary>Having trouble installing?</summary>

The command downloads the source, builds Tray on your Mac, and installs it in `~/Applications`.

- **Missing developer tools?** Run `xcode-select --install` in Terminal. Tray needs Xcode or the Command Line Tools with the macOS 26 SDK or newer.
- **Already downloaded the source?** If Terminal says `tray-mac` already exists, open Terminal in the Tray source folder and run `bash build.sh install` there.
- **Tray already installed?** Follow [Update Tray](#update-tray) below.

</details>

## Update Tray

Click the stacked rectangles in the menu bar and choose **Check for Updates…**. If a release is available, click **Update & Relaunch**. Tray checks GitHub only when you ask. It verifies the signed release and builds it on your Mac using Xcode or Command Line Tools.

**Missing that menu item?** Leave Tray running. Open Terminal, paste this line and press **Return**.

```sh
d=$(mktemp -d) && git clone --depth 1 https://github.com/zachpogrob/tray-mac.git "$d" && bash "$d/build.sh" update
```

The command builds the new version, closes Tray, backs up the old app and reopens Tray with your settings. You can delete the original source folder. If macOS asks for folder access again, allow the folders you want Tray to watch.

## iPhone screenshots (optional)

Take a screenshot on your iPhone and paste it on your Mac with ⌘V. You can also drag it from Tray or find it again under **Incoming**.

You’ll need iOS 27+, iCloud Drive for Shortcuts and nearby devices using the same Apple Account with Wi-Fi, Bluetooth and Handoff on.

**Upgrading from 1.2?** Turn off the old **Send to Tray** automation on iPhone first. If you already use Tray Clip, just do step 1.

1. **Mac** — Open **iPhone Screenshots…** in Tray’s menu and turn on **Show in Tray**. Allow paste access if asked.
2. **Mac** — Click **Add Shortcut to iCloud Drive**.
3. **iPhone** — Open **Files → iCloud Drive → Shortcuts → Tray Clip** and tap **Add Shortcut**.
4. **iPhone** — In Shortcuts, edit **Tray Clip → Automation → Screenshot**. Select **Photos** only and turn off **Confirm Before Run**.

Take a test screenshot and swipe away the preview. It should appear above the Mac capsule. Tray’s **Auto-Copy** setting only affects Mac screenshots and AirDrops.

Take several screenshots while the preview is visible and they stack together. ⌘V pastes the latest iPhone delivery, which may include several images. To use the whole stack, drag it or hover and click the copy button (for example, **Copy 3**). Dismiss the preview to start fresh.

While the automation is on, screenshots saved to Photos replace your clipboard even when Tray is closed. Turn off the automation on iPhone to stop copying. [Setup, privacy and troubleshooting](Phone/README.md)

## Using Tray

Click the capsule to reopen recent captures. Drag it anywhere, even to another display, and Tray remembers the spot. Everything opens toward the middle of the screen. Use **Position** in the menu bar to keep it in place or send it back to the bottom right.

Hover over a thumbnail and click its circle to select it, then drag the whole selection or press ⌘C. Drag an AirDrop batch by its header.

- **Auto-Copy** is off by default. Turn it on in the menu bar to copy only the latest Mac screenshot or an entire AirDrop batch, even when Tray is hidden. Mac retakes stay separate. Shift-click to select a range for copying or dragging.
- **Chose Later?** Click the stacked rectangles in the menu bar and choose **Set Up Tray…**.
- **Missing a folder?** Check System Settings → Privacy & Security → Files & Folders → Tray. Retry from setup or choose **Check Folders Again** from the menu bar. You can continue with one available folder.
- **Close Downloads After AirDrop** is optional and off by default. Turning it on requests permission to control Finder. You can decline and still collect, copy and drag images.
- **Two screenshot previews?** Press ⌘⇧5, open Options and turn off Show Floating Thumbnail. You can turn it back on anytime.

The automatic tour uses sample images and leaves your clipboard alone. Click or press Escape to skip it. Use the menu bar to replay it, switch themes or change the 60-second preview timeout.

## Files and privacy

Tray looks for new images while it runs. It stores recent file references locally and leaves originals in place. Copy provides original image data and file URLs. Drag uses the original files. The receiving app decides how to handle them. Removing an item from Tray leaves the file on disk.

With **Show in Tray** on, Tray reads remote images from Universal Clipboard to identify screenshots. It caches the PNGs it recognizes for about 24 hours, up to 200 files, outside Downloads. Drag one to a folder to keep it. Cropped images or rapid clipboard changes can cause missed screenshots.

AirDrop detection uses transfer metadata and common iPhone filenames in Downloads. Transfers close together may merge, and slow batches can split.

## Development

- `bash build.sh` builds a locally signed app in `.build/Tray.app` without installing or launching it.
- `bash build.sh test` checks file intake, selection, dragging and copying using temporary files and private pasteboards.
- `bash Phone/check-setup.sh` simulates iPhone screenshot delivery, clipboard privacy and cache cleanup.
- `bash Tests/upgrade.sh` tests the one-time upgrade and recovery using a disposable app.
- `bash Tests/updates.sh` checks update verification, rollback and relaunch with a temporary app and a disposable signing key.
- `bash Tests/welcome.sh` runs the welcome and permission scenarios in a separate test app. Use a test Mac with a logged-in desktop. The tests show windows, use temporary folders and simulate Finder permission responses.
- `bash build.sh capture` runs a separate screen capture test that may ask for Screen Recording permission. Normal use of Tray doesn't require it.
