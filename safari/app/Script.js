function show(platform, enabled, useSettingsInsteadOfPreferences) {
    document.body.classList.add(`platform-${platform}`);

    if (useSettingsInsteadOfPreferences) {
        document.getElementsByClassName('platform-mac state-on')[0].innerText = "Popup Blocker for Reddit’s extension is currently on. You can turn it off in the Extensions section of Safari Settings.";
        document.getElementsByClassName('platform-mac state-off')[0].innerText = "Popup Blocker for Reddit’s extension is currently off. You can turn it on in the Extensions section of Safari Settings.";
        document.getElementsByClassName('platform-mac state-unknown')[0].innerText = "You can turn on Popup Blocker for Reddit’s extension in the Extensions section of Safari Settings.";
        document.getElementsByClassName('platform-mac open-preferences')[0].innerText = "Quit and Open Safari Settings…";
    }

    if (typeof enabled === "boolean") {
        document.body.classList.toggle(`state-on`, enabled);
        document.body.classList.toggle(`state-off`, !enabled);
    } else {
        document.body.classList.remove(`state-on`);
        document.body.classList.remove(`state-off`);
    }
}

function openPreferences() {
    webkit.messageHandlers.controller.postMessage("open-preferences");
}

document.querySelector("button.open-preferences").addEventListener("click", openPreferences);

// iPhone and iPad. enabled is null when the iOS version cannot tell us.
function showIOS(enabled, canOpenSettings, settingsPath) {
    show("ios");
    document.getElementById("ios-on").hidden = enabled !== true;
    document.getElementById("ios-path").innerText = settingsPath;
    document.getElementById("ios-open-path").hidden = canOpenSettings;
    document.getElementById("ios-open-button").hidden = !canOpenSettings;
    document.getElementById("ios-settings").hidden = !canOpenSettings;
}

document.getElementById("ios-settings").addEventListener("click", function openSettings() {
    webkit.messageHandlers.controller.postMessage("open-settings");
});
