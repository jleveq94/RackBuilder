# RackBuilder

A native macOS app for planning AV racks for church installs, before anything gets bolted in. You drag real gear photos into scale rack drawings, then plan cables, power and costs, and export documents for the install crew.

## Features

- **Scale rack elevations.** Racks are drawn at real proportions (1U = 1.75", 19" wide), with front and rear views, U numbering from the top or bottom, and zoom. You can show several racks side by side (FOH, stage, booth, broadcast).
- **One rack at a time.** The editor shows the rack selected in the sidebar. Switch with the ‹ › arrows or menu above the rack, or ⌘[ / ⌘]. Tick **Front + Rear** to see both sides of that rack together.
- **Half-rack and third-rack gear.** Set a device's width to full, 1/2 or 1/3 (the importer detects it from the product page, and you can change it). Narrow devices sit side by side in the same rack space, or centered on their own. Drop them where you want them, slide them with ←/→, or pick **Left / Center / Right** in the inspector or the right-click **Position** menu. Shelves are marked "holds gear", so you can put half- and third-rack devices on them, and moving a shelf carries everything on it.
- **Drag-and-drop gear.** Drag gear from the library onto a rack. You can also drag it between racks, nudge it with ↑/↓, or flip it to the rear rails. Collisions are blocked. Gear on the front and rear rails can share the same U only if their combined depth fits the rack.
- **Gear importer.** A built-in browser searches B&H, Sweetwater, Full Compass, Google Images or the web. On a product page, click **Scan This Page** and the app pulls the name, brand, price, rack units, power draw, weight, depth and photos. It reads schema.org product data and spec text, and it asks B&H for 2500 px images. You pick the front and rear photos, and they're auto-trimmed and saved to your library.
- **Image tools.** You can drop images in from Finder, Safari or the import browser, or paste them. **Straighten…** turns a panel photographed at an angle into a straight-on view: the Mac auto-detects the panel where it can, and you fine-tune four corner handles with a magnifier. There's also Auto-Trim to remove white or transparent margins, Crop, and Rotate. Gear with no photo gets a drawn placeholder faceplate.
- **Ports and cables.** You define each device's inputs, outputs, network and power connectors. Bulk-add is available ("Input 1–32"), plus presets for Dante primary/secondary, SDI, wordclock and so on. You then create labeled cable runs (C-001…) between ports. A cable can also end off-rack (stage pocket, projector, wall plate). Each run has a type, color and length. When you select a device, everything cabled to it is outlined in orange.
- **Power and heat.** Each rack has a voltage and a breaker rating per circuit. You assign each device to a circuit (A, B, UPS…). The app shows watts, amps per circuit and BTU/hr, and flags loads over 80% (the continuous-load guideline) or over the breaker. It also lists devices with no power figure entered.
- **Bill of materials.** Quantities, prices and links for all racked gear, plus cable totals by type and length.
- **Exports.**
  - A PDF or PNG sheet of every rack's front and rear with a device legend.
  - CSV files for the cable schedule, BOM, rack layout and power report.
- **Projects and a shared library.** Each project is a self-contained `.rackbuilder` file that includes its own copies of the gear it uses, so you can email it to another tech. The gear library can be exported and imported as a `.racklibrary` file so the whole team builds from the same parts.
- **Undo and autosave.** You can undo everything with ⌘Z, and projects save automatically.

## Download

**[RackBuilder 0.2.0 (DMG)](releases/RackBuilder-0.2.0.dmg)**: open it and drag RackBuilder to Applications. Requires macOS 14 or later. The first time you open it, macOS will say it can't be verified: go to **System Settings › Privacy & Security** and click **Open Anyway** (see [Sharing with other people on your team](#sharing-with-other-people-on-your-team)).

## Install it as a Mac app

Requires macOS 14 Sonoma or later and Xcode 15.3 or later (Xcode 16+ recommended). In Terminal, from the project folder:

```bash
make install
```

This builds RackBuilder in release mode, installs `RackBuilder.app` in `/Applications`, and opens it. The first build takes a few minutes. To keep it in the Dock, right-click its icon › **Options** › **Keep in Dock**. You can also find it in Launchpad and Spotlight, and double-clicking a `.rackbuilder` file opens it.

To update after pulling new changes, run `make install` again. Your projects and gear library aren't touched.

| Command | What it does |
| --- | --- |
| `make install` | Build, install in /Applications, and open |
| `make app` | Just build `build/RackBuilder.app` |
| `make dmg` | Build `build/RackBuilder-<version>.dmg` to share with your team |
| `make test` | Run the logic tests |

By default the app is built for both Apple Silicon and Intel Macs. Add `--native` (`./scripts/build-app.sh --install --native`) to build only for your Mac, which is faster. The version number lives in the `VERSION` file.

### Sharing with other people on your team

The DMG from `make dmg` contains the app and a shortcut to Applications. Recipients drag the app across.

The app is signed only for your Mac, so on other Macs macOS will say it "can't be verified" the first time. To open it anyway: try to open it once, then go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**. That's needed only once per Mac.

To avoid that warning entirely, you need a paid Apple Developer account ($99/year). Then sign and notarize:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE="rackbuilder" ./scripts/build-app.sh --dmg
```

Create the notary profile once with `xcrun notarytool store-credentials rackbuilder`.

### Developing in Xcode

Open `Package.swift` in Xcode, choose the **RackBuilder** scheme and **My Mac**, then press ⌘R.

## Where things are stored

| What | Where |
| --- | --- |
| Projects (default) | `~/Documents/RackBuilder Projects/*.rackbuilder` |
| Gear library | `~/Library/Application Support/RackBuilder/library.json` |

## How to use it

1. **Gear › Import Gear From Web** (⇧⌘I). Search for something like "Allen & Heath DX168", open the product, click **Scan This Page**, pick the photos, then **Create Gear Item**.
2. In the gear editor, check the rack units, depth and power draw. Add ports so you can cable the device later.
3. Drag the gear from the library onto a rack. Right-click a rack for **Fill Empty Space With Blanks**.
4. Click a device and use **Connect** next to a port in the inspector to create a cable run.
5. Use the **Power** tab to balance circuits, and the **Bill of Materials** tab for budget approval.
6. **File › Export** to produce the elevation PDF and the cable schedule for the install day.

### A note on B&H and other retailers

The importer doesn't bulk-scrape B&H or any other store. Their terms forbid automated scraping, and their sites block it. Instead, you browse normally in the built-in browser and import one product at a time from the page you're looking at. That works on B&H, Sweetwater, Full Compass and most manufacturer sites. If a site won't let the app download a photo, drag the image from the page into the gear editor, or right-click › Copy Image and use Paste.

Product photos belong to their owners. They're fine for your own planning documents, but think twice before republishing them.

## Ideas for what to build next

**Planning accuracy**
- Half-rack and third-rack gear side by side on shelves (Mac minis, IEM transmitters, converters).
- Rack accessories that take no U: vertical PDUs, side-mount cable managers, rear rail depth, fans.
- Weight distribution and tip warnings (heavy gear at the bottom), plus checks for casters and road cases.
- Airflow direction per device (front-to-back vs side-to-side) and heat warnings for things like amps stacked without vent space.

**Signal flow**
- A signal flow or patch diagram view generated from the cables, with drawn paths between racks.
- A Dante/AES67 subscription planner (channel routing between devices), separate from the physical Cat6 runs.
- A network planner: switch port map, VLANs (Dante, video, lighting, house network), static IP assignments, PoE budget per switch.
- Stage box and console input lists: channel, source, mic, stand, phantom power, patch point. A church's weekly input list lives here.
- An RF plan for wireless mics and IEMs (frequencies, groups and channels per receiver).

**Cables and install day**
- Printable cable labels (Brady, Dymo or Avery) with matching labels at both ends, and QR codes on rack labels that link to the rack's documentation.
- Cable length estimation from a simple room map (distances from FOH to stage, booth to projector).
- A cut list and order sheet: how many of each length and color to buy, with snake and multicore planning.
- An install checklist per rack (mounted, dressed, labeled, tested) that volunteers can tick off on an iPad.

**Gear library**
- A shared team or church-network library (iCloud or a Git repo) so every tech uses the same models.
- Manufacturer spec sheet PDFs attached to each item, plus firmware versions, serial numbers, purchase date and warranty, which turns the app into an asset register.
- Templates for common church setups ("Sunday stream rack", "Youth room portable rack").

**Budget and approvals**
- Multiple versions or scenarios per project (Good / Better / Best) with cost comparison.
- A client-facing PDF proposal with elevations, BOM, labor estimate and notes, ready for an elders or facilities committee.

**Operations**
- A volunteer quick-reference sheet per rack: what each device does, power-on order, who to call.
- A power sequencing plan (which outlets come on first) and UPS runtime estimates.
