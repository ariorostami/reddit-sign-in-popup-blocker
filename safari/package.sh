#!/bin/sh
# Creates the Mac and iPhone/iPad Xcode project in build/. Needs a Mac with Xcode.
set -e
cd "$(dirname "$0")/.."
VERSION=$(node -p 'require("./package.json").version')
node scripts/build.js
xcrun safari-web-extension-packager dist/safari --project-location build \
  --app-name "Popup Blocker for Reddit" --bundle-identifier com.ariorostami.redditpopupblocker \
  --swift --copy-resources --no-open --no-prompt --force

# The packager adds an alpha channel to every icon; App Store Connect rejects it on the iOS one.
ICON="build/Popup Blocker for Reddit/Shared (App)/Assets.xcassets/AppIcon.appiconset/universal-icon-1024@1x.png"
sips -s format bmp "$ICON" --out build/icon.bmp >/dev/null
sips -s format png build/icon.bmp --out "$ICON" >/dev/null

PROJECT="build/Popup Blocker for Reddit/Popup Blocker for Reddit.xcodeproj/project.pbxproj"
# Match the extension version, and set the values App Store upload checks for.
sed -i '' -e "s/MARKETING_VERSION = 1.0;/MARKETING_VERSION = $VERSION;/" \
  -e 's/^\(	*\)PRODUCT_BUNDLE_IDENTIFIER = .*/&\
\1INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.utilities";\
\1INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;/' "$PROJECT"
