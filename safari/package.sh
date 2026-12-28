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
cp assets/safari-icons/icon-1024.png "$ICON"

# The app's own screen: Apple's template plus a setup guide for iPhone and iPad.
APP="build/Popup Blocker for Reddit/Shared (App)"
cp safari/app/ViewController.swift "$APP/"
cp safari/app/Script.js safari/app/Style.css "$APP/Resources/"
cp safari/app/Main.html "$APP/Resources/Base.lproj/"

XCODEPROJ="build/Popup Blocker for Reddit/Popup Blocker for Reddit.xcodeproj"
# Match the extension version, and set the values App Store upload checks for.
if [ -f "$XCODEPROJ/project.xcproj" ]; then # Xcode 27.3 writes this format; Xcode 26 writes project.pbxproj.
  PROJECT="$XCODEPROJ/project.xcproj"
  sed -i '' -e "s/\"MARKETING_VERSION\": \"1.0\"/\"MARKETING_VERSION\": \"$VERSION\"/" \
    -e 's/^\( *\)"PRODUCT_BUNDLE_IDENTIFIER": .*/&\
\1"INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.utilities",\
\1"INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",/' "$PROJECT"
else
  PROJECT="$XCODEPROJ/project.pbxproj"
  sed -i '' -e "s/MARKETING_VERSION = 1.0;/MARKETING_VERSION = $VERSION;/" \
    -e 's/^\(	*\)PRODUCT_BUNDLE_IDENTIFIER = .*/&\
\1INFOPLIST_KEY_LSApplicationCategoryType = "public.app-category.utilities";\
\1INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;/' "$PROJECT"
fi
# Stop here rather than build an app with the wrong version.
[ "$(grep -c "MARKETING_VERSION.*$VERSION" "$PROJECT")" -ge 4 ] && [ "$(grep -c "ITSAppUsesNonExemptEncryption" "$PROJECT")" -ge 4 ] ||
  { echo "Could not set the version in $PROJECT; Xcode's project format may have changed." >&2; exit 1; }
