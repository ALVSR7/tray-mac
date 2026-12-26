# iPhone Screenshots

Take a screenshot on iPhone and save it to Photos. Once it syncs, you can paste with ⌘V on your Mac, drag the preview, or reopen it in Tray under **Incoming**.

## Taking several screenshots

While the iPhone preview is visible, new iPhone screenshots join it, newest first. Each arrival restarts the preview timer. ⌘V pastes the latest clipboard delivery. If iOS sends several screenshots together, apps that support multiple images can paste the batch. To use the whole stack, drag it or hover and click the copy button (for example, **Copy 3**). Dismiss the preview to start a fresh stack. Previous screenshots stay in Incoming. A Mac screenshot or AirDrop starts a separate preview.

## Switching from Tray 1.2

Turn off the old **Send to Tray** screenshot automation on iPhone first. If you tried an earlier beta, turn off **Tray Fast** and **Tray Direct** too. Keep only **Tray Clip** active.

Tray 1.3 stops the old receiver and leaves previous downloads alone. It ignores old pairing files. Keep any remaining Pair.txt private. If you still have 1.2 and want it to clean up the pairing files, choose **iPhone Screenshots… → Disconnect iPhone** before upgrading. Tray Clip works without SSH or Allow Running Scripts.

## Set up once

Keep the devices nearby, signed into the same Apple Account with Wi-Fi, Bluetooth and Handoff on. Use iOS 27 or later for the Screenshot automation and turn on iCloud Drive for Shortcuts for the setup file.

1. On your Mac, open the stacked rectangles in the menu bar. Choose **iPhone Screenshots…** and turn on **Show in Tray**. Allow paste access for Tray if macOS asks.
2. If **Tray Clip** is already set up on your iPhone, skip to step 4. Otherwise click **Add Shortcut to iCloud Drive**. On iPhone open **Files → iCloud Drive → Shortcuts**, tap the indicated file and choose **Add Shortcut**. Sync can take a minute.
3. In Shortcuts, edit **Tray Clip → Automation → Screenshot**. Select **Photos** only. Enable the automation and turn off **Confirm Before Run**. Leave **Local Only** off in **Copy to Clipboard**.
4. Take a non-sensitive screenshot. Wait for the preview to disappear or swipe it away. Look for it above the Mac capsule before you paste.

## Privacy and storage

A screenshot or group of screenshots saved to Photos replaces your clipboard, including private screenshots. Nearby devices on your Apple Account can paste it through [Universal Clipboard](https://support.apple.com/102430). This can happen even when Tray is closed. Pause copying by disabling the Tray Clip automation on iPhone. Turning off **Show in Tray** stops Mac imports only. Tray’s **Auto-Copy** setting still controls Mac screenshots and AirDrops independently.

While enabled, Tray checks new pasteboard types. If Shortcuts initially offers only a remote label, Tray requests it once and discards the value to check for an image. It can fetch a remote image before you paste to check for a screenshot. It looks for a remote marker, PNG data, phone dimensions and the screenshot tag. These are hints. Other devices’ screenshots may match, and cropped images, missing metadata or clipboard changes can prevent detection. Tray does not copy the incoming image back to the clipboard.

Only thumbnails are downsampled. Drag and Copy use the PNG supplied by Universal Clipboard. Tray keeps temporary files in its private user cache for about 24 hours, up to 200 files. Cleanup runs at launch, periodically while Tray runs and on new imports. macOS can evict caches earlier. Closing a preview hides it. Removing a tile forgets the history entry. It does not remove the original from Photos. Drag anything you want to keep to a permanent folder.

Apple signs a one-action shortcut when you request the setup file. This uses no pairing credentials or personal screenshots. Tray saves the signed file in iCloud Drive without replacing existing files.

## If a screenshot is missing

- Try copying an existing screenshot with **Share → Tray Clip** on iPhone. Paste on Mac immediately. If this works, check the screenshot automation and Photos trigger.
- If ordinary copy and paste across devices also fails, check [Apple’s Handoff requirements](https://support.apple.com/102430). Make sure both devices are awake and nearby.
- If pasting works but the preview is missing, check **Show in Tray**, paste access and **Show Tray**. Take a fresh, unedited screenshot. Tray skips the clipboard contents present when you enable it.
- A new copy can replace a previous one before Tray receives it. Use AirDrop to send a batch or preserve the original files.

## Test locally

Run `bash Phone/check-setup.sh` for simulated remote clipboard, history, expiry, privacy and drag tests on an isolated pasteboard. Set `TRAY_TEST_PACED=1` to replay three clipboard arrivals about 11 seconds apart. Set `TRAY_CHECK_SIGNING=1` to also sign a test shortcut with Apple in a temporary folder. A physical iPhone is required to verify Handoff.
