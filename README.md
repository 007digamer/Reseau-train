# Réseaux

**English** · [Français](README.fr.md)

Design, simulate and drive analog DC model railways (Jouef HO, HOe) from a Windows PC or an Android tablet.
The app's interface is in French.

- **Design**: to-scale track plan, rail catalogue, levels and ramps, 3D view.
- **Simulate**: powered sections and polarity, turnouts, automatic wiring, routes, auto mode.
- **Drive**: Arduino Uno/Mega or ESP32 (USB or Wi-Fi), L298N, relays, train identification by NFC.

## Install

### Windows 10/11

1. Download **[Reseaux-Setup.exe](https://github.com/007digamer/Reseau-train/releases/latest/download/Reseaux-Setup.exe)**.
2. Run it. No administrator rights needed. The installer is not signed, so SmartScreen may warn on first launch: *More info → Run anyway*.

Updates: the home screen shows a button when a new version is out. One click downloads it, checks its SHA-256 and installs it over the current one. Your plans stay in `Documents/Reseaux`.

Coming from an older MSIX version: export your plans, uninstall it once, then use the installer.

### Android (arm64)

Download `reseaux-android.apk` from the [latest release](https://github.com/007digamer/Reseau-train/releases/latest) and open it. New versions install on top of the old one.

## Add-ons

Home screen → **Bibliothèque** installs optional features (first one: [Faller Car System](https://github.com/007digamer/Reseaux-FallerCarSystem-addon)). The base app stays without them. Developers: [docs/ADDONS.md](docs/ADDONS.md) (French).

## Safety

This app switches real hardware. Use an isolated, current-limited low-voltage supply made for model trains, never mains voltage, and do not leave a running layout unattended. Hardware features are tested in software only unless stated otherwise in the [changelog](CHANGELOG.md).

## Build it yourself

Flutter (stable), plus Visual Studio 2022 "Desktop development with C++" (Windows) or the Android SDK:

```
flutter create --platforms=android,windows --org fr.antoine --project-name reseaux .
dart run tool/nommer_app.dart
flutter pub get
flutter test
flutter run -d windows
```

| Folder | Content |
|---|---|
| `lib/model`, `lib/logic` | data model, simulation, wiring, Arduino code generation |
| `lib/screens`, `lib/editor`, `lib/theme` | user interface |
| `lib/services` | storage, sync, cloud backup, updates |
| `assets` | rail catalogue |
| `test` | automated tests |
| `packaging` | Windows installer |
| `docs` | [user guide](docs/GUIDE.fr.md), [design notes](docs/CONCEPTION.md), [publishing](docs/PUBLIER.md), [add-ons](docs/ADDONS.md) (French) |

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md): use, modify and share freely for any non-commercial purpose. Selling it is not allowed.

Security issues: see [SECURITY.md](SECURITY.md).

Not affiliated with or endorsed by Jouef, Hornby, Roco or any other brand named here; names belong to their owners and are used only to identify compatible parts.
