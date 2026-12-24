# Tray for Mac

Keep Mac screenshots and AirDropped images handy. Copy or drag a whole batch at once.

[![Tray in the bottom-right corner of a Mac desktop, copying an AirDrop batch and dragging recent captures from the tray](docs/tray-tour.webp)](https://github.com/zachpogrob/tray-mac/raw/refs/heads/main/docs/tray-tour.mp4)

## Install Tray

Requires an Apple silicon Mac running macOS 26 or later.

1. Press **⌘ Space**, type **Terminal**, and press **Return**.
2. Copy the line below, paste it into Terminal, and press **Return**.

   ```sh
   git clone https://github.com/zachpogrob/tray-mac.git && cd tray-mac && bash build.sh install
   ```

   If your Mac asks to install Apple's **Command Line Tools**, finish installing them, then run the same line again.

3. Tray opens automatically. Click **Set up folder access**, then **Allow** when macOS asks about your screenshot folder and Downloads. If both use Downloads, you'll see just one folder.

The command downloads the source, builds Tray on your Mac, and installs it in `~/Applications`.

<details>
<summary>Having trouble installing?</summary>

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

## Using Tray

Click the capsule in the bottom corner to reopen recent captures. With no images to show, it closes down to its arrow. Hover over a thumbnail and click its circle to select it, then drag the whole selection or press ⌘C. Drag an AirDrop batch by its header.

- **Auto-Copy** is off by default. Turn it on in the menu bar to copy only the latest Mac screenshot or an entire AirDrop batch, even when Tray is hidden. Mac retakes stay separate. Shift-click to select a range for copying or dragging.
- **Chose Later?** Click the stacked rectangles in the menu bar and choose **Set Up Tray…**.
- **Missing a folder?** Check System Settings → Privacy & Security → Files & Folders → Tray. Retry from setup or choose **Check Folders Again** from the menu bar. You can continue with one available folder.
- **Close Downloads After AirDrop** is optional and off by default. Turning it on requests permission to control Finder. You can decline and still collect, copy and drag images.
- **Two screenshot previews?** Press ⌘⇧5, open Options and turn off Show Floating Thumbnail. You can turn it back on anytime.

The automatic tour uses sample images and leaves your clipboard alone. Click or press Escape to skip it. Use the menu bar, or the gear in the corner of the Inbox, to replay it, switch themes, choose a side with **Position** or change the 60-second preview timeout. **Hide Menu Bar Icon** leaves the gear as the way in. If Tray itself is hidden too, the icon comes back.

## Files and privacy

Tray looks for new images while it runs. It stores recent file references locally and leaves originals in place. Copy provides original image data and file URLs. Drag uses the original files. The receiving app decides how to handle them. Removing an item from Tray leaves the file on disk.

AirDrop detection uses transfer metadata and common iPhone filenames in Downloads. Transfers close together may merge, and slow batches can split.

## Development

- `bash build.sh` builds a locally signed app in `.build/Tray.app` without installing or launching it.
- `bash build.sh test` checks file intake, selection, dragging and copying using temporary files and private pasteboards.
- `bash Tests/upgrade.sh` tests the one-time upgrade and recovery using a disposable app.
- `bash Tests/updates.sh` checks update verification, rollback and relaunch with a temporary app and a disposable signing key.
- `bash Tests/welcome.sh` runs the welcome and permission scenarios in a separate test app. Use a test Mac with a logged-in desktop. The tests show windows, use temporary folders and simulate Finder permission responses.
- `bash build.sh capture` runs a separate screen capture test that may ask for Screen Recording permission. Normal use of Tray doesn't require it.
