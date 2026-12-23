# Tray for Mac

Tray keeps Mac screenshots and AirDropped images in reach. Click the capsule in the bottom-right corner to reopen recent captures. Hover over a thumbnail and click its circle to select it, then drag the whole selection or press ⌘C. Drag an AirDrop batch by its header.

## Install from source

You'll need an Apple silicon Mac running macOS 26 or later and Xcode or Xcode Command Line Tools with the macOS 26 SDK or newer. If you need the tools, run `xcode-select --install` and finish the installation first.

Open Terminal in the extracted or cloned source folder and run

```sh
bash build.sh install
```

This compiles Tray locally, installs it in `~/Applications`, and opens it. No administrator password is needed for Tray. If you already have Tray, quit it from the menu bar and move the old app aside before installing. The installer won't overwrite it.

## First launch

Click **Set up folder access**. Allow access to your screenshot folder and Downloads when macOS asks. If screenshots already save to Downloads, you'll see one folder. Choose **Later** to defer setup, then use **Set Up Tray…** from the stacked rectangles in the menu bar.

- **Missing a folder?** Check System Settings → Privacy & Security → Files & Folders → Tray. Retry from setup or choose **Check Folders Again** from the menu bar. You can continue with one available folder.
- **Close Downloads After AirDrop** is optional and off by default. Turning it on requests permission to control Finder. You can decline and still collect, copy and drag images.
- **Two screenshot previews?** Press ⌘⇧5, open Options and turn off Show Floating Thumbnail. You can turn it back on anytime.

The automatic tour uses sample images and leaves your clipboard alone. Click or press Escape to skip it. Use the menu bar to replay it, switch themes or change the 60-second preview timeout.

## Files and privacy

Tray looks for new images while it runs. It stores recent file references locally and leaves originals in place. Copy provides original image data and file URLs. Drag uses the original files. The receiving app decides how to handle them. Removing an item from Tray leaves the file on disk.

AirDrop detection uses transfer metadata and common iPhone filenames in Downloads. Transfers close together may merge, and slow batches can split.

## Development

- `bash build.sh` builds a locally signed app in `.build/Tray.app` without installing or launching it.
- `bash build.sh test` checks file intake, selection, dragging and copying using temporary files and private pasteboards.
- `bash Tests/welcome.sh` runs the welcome and permission scenarios in a separate test app. Use a test Mac with a logged-in desktop. The tests show windows, use temporary folders and simulate Finder permission responses.
- `bash build.sh capture` runs a separate screen capture test that may ask for Screen Recording permission. Normal use of Tray doesn't require it.
