#!/bin/bash
# Install FleetBar.app to ~/Applications and register a LaunchAgent (RunAtLoad).
set -euo pipefail
cd "$(dirname "$0")/.."

./Scripts/bundle.sh

mkdir -p ~/Applications
rm -rf ~/Applications/FleetBar.app
cp -R FleetBar.app ~/Applications/FleetBar.app
# Keep Launchpad clean: only the installed copy should be visible there.
rm -rf FleetBar.app

mkdir -p ~/Library/LaunchAgents
PLIST=~/Library/LaunchAgents/io.github.crimsonsithria.fleetbar.plist
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>io.github.crimsonsithria.fleetbar</string>
    <key>ProgramArguments</key>
    <array><string>$HOME/Applications/FleetBar.app/Contents/MacOS/FleetBar</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><false/>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST

launchctl bootout "gui/$(id -u)/io.github.crimsonsithria.fleetbar" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed. FleetBar will start at login and is running now."
