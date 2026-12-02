# Changelog

## 1.0.1

- **Fixed a serious memory leak.** With the dashboard window open, Swift Charts leaked roughly 100 to 300 MB per minute, which could grow to many gigabytes over a few days. Charts are now drawn directly on a Canvas (no Swift Charts), and memory stays flat in testing.
- Added a safety net: if the app's memory ever exceeds 1.5 GB it restarts itself cleanly.
- **Much lower energy use.** The dashboard used to keep working while it was closed, minimized or buried behind other windows, and heavy lookups (process lists, `top`, `nettop`, Bluetooth `system_profiler`) ran whether or not you were looking at them. Now:
  - a closed or hidden dashboard or Settings window keeps no content alive and costs nothing;
  - work only happens for the module and page you are actually looking at;
  - everything pauses after 3 minutes without keyboard or mouse input;
  - the dashboard refreshes every 2 seconds (dropdowns every second), and the menu bar icons are redrawn at most as often as your refresh setting;
  - helper-program lookups are cached (Bluetooth every 5 minutes, lifetime battery stats every 10) and run on the efficiency cores.
  Measured: a minimized dashboard went from an energy impact of 5.4 to 1.0.
- Hold charge (computer only): pauses charging at the current level from 80% upward, using macOS's Charge Limit. It releases itself when you unplug, quit, or if the battery starts to fall.
- Corrected a "Charging at 0 W" caption while charging had stalled.

## 1.0.0

First release.

- Menu bar battery pill with live wattage (battery gauge read once a second).
- Battery dropdown: health, temperature, power and electrical, power flow, charger profile, capacity, lifetime stats, apps using significant energy, connected device batteries.
- Daily battery-health record and charge / on-battery session log with CSV export.
- Stats-style modules: CPU, GPU, memory, disk, network, sensors, fans, Bluetooth, clock. Per-module menu bar widgets, or merge them into one item.
- Dashboard window with a detailed page per module.
- Reorderable and hideable dropdown sections.
- Animated on-screen alerts (plug-in, unplug, low, critical, fully charged, charge limit) and threshold notifications.
- Optional core sensors helper (admin, once) for CPU / GPU / Neural Engine watts, frequencies and thermal pressure.
- Single-instance behaviour: a newly launched copy replaces any older one.
- DMG installer with a drag-to-Applications window, plus a zip.
