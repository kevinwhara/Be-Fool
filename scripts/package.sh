#!/bin/bash
set -euo pipefail

APP_NAME="CBTAssistant"
BUNDLE_NAME="Be Fool.app"
BUILD_DIR="build"
DIST_DIR="dist"
OUTPUT_APP="$BUILD_DIR/$BUNDLE_NAME"
CONTENTS_DIR="$OUTPUT_APP/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
FRAMEWORKS_DIR="$CONTENTS_DIR/Frameworks"

echo "==> Building $APP_NAME (Release)..."
swift build -c release

RELEASE_BIN_DIR="$(swift build -c release --show-bin-path)"
RELEASE_BIN="$RELEASE_BIN_DIR/$APP_NAME"

echo "==> Packaging into $OUTPUT_APP..."
rm -rf "$OUTPUT_APP"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$FRAMEWORKS_DIR" "$DIST_DIR"

cp "$RELEASE_BIN" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Copy Sparkle framework
if [ -d "$RELEASE_BIN_DIR/Sparkle.framework" ]; then
    echo "  ✓ Installing Sparkle.framework..."
    cp -R "$RELEASE_BIN_DIR/Sparkle.framework" "$FRAMEWORKS_DIR/Sparkle.framework"
    install_name_tool -add_rpath @executable_path/../Frameworks "$MACOS_DIR/$APP_NAME" 2>/dev/null || true
fi

# Copy App Icon & Logo assets
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
    echo "  ✓ Installed AppIcon.icns"
elif [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
    echo "  ✓ Installed AppIcon.icns"
fi

if [ -f "Resources/BeFoolLogo.png" ]; then
    cp "Resources/BeFoolLogo.png" "$RESOURCES_DIR/BeFoolLogo.png"
    echo "  ✓ Installed BeFoolLogo.png"
fi

if [ -f "Resources/BE FOOL LOGO.svg" ]; then
    cp "Resources/BE FOOL LOGO.svg" "$RESOURCES_DIR/BE FOOL LOGO.svg"
    echo "  ✓ Installed BE FOOL LOGO.svg"
fi

cat <<EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.befool.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Be Fool</string>
    <key>CFBundleDisplayName</key>
    <string>Be Fool</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.2</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.education</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Be Fool requires screen recording authorization to capture and analyze practice test questions on screen.</string>
    <key>NSAccessibilityUsageDescription</key>
    <string>Be Fool utilizes accessibility services to read displayed test questions when authorized.</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 Be Fool. All rights reserved.</string>
    <key>SUFeedURL</key>
    <string>https://raw.githubusercontent.com/kevinwhara/Be-Fool/main/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string>7cLr9662vK2QLtUywifBwVUvCl/c6N03xpik62gXMKA=</string>
    <key>SUEnableAutomaticChecks</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Signing application bundle..."
if [ -d "$FRAMEWORKS_DIR/Sparkle.framework" ]; then
    codesign --force --deep --sign - "$FRAMEWORKS_DIR/Sparkle.framework"
fi

if [ -f "Resources/BeFool.entitlements" ]; then
    codesign --force --deep --sign - --entitlements "Resources/BeFool.entitlements" "$OUTPUT_APP"
else
    codesign --force --deep --sign - "$OUTPUT_APP"
fi

echo "==> Verifying bundle signature integrity..."
codesign --verify --deep --strict --verbose=2 "$OUTPUT_APP"

echo "==> Creating distribution archives in $DIST_DIR..."
ZIP_NAME="BeFool-1.0.2.zip"
rm -f "$DIST_DIR/$ZIP_NAME"
ditto -c -k --keepParent "$OUTPUT_APP" "$DIST_DIR/$ZIP_NAME"
echo "  ✓ Created $DIST_DIR/$ZIP_NAME"

# Create DMG if hdiutil is present
DMG_NAME="BeFool-1.0.2.dmg"
rm -f "$DIST_DIR/$DMG_NAME"
hdiutil create -volname "Be Fool" -srcfolder "$OUTPUT_APP" -ov -format UDZO "$DIST_DIR/$DMG_NAME" > /dev/null
echo "  ✓ Created $DIST_DIR/$DMG_NAME"

echo "==> Package & Distribution completed successfully!"
echo "    App Bundle: $OUTPUT_APP"
echo "    Zip Distribution: $DIST_DIR/$ZIP_NAME"
echo "    DMG Distribution: $DIST_DIR/$DMG_NAME"
