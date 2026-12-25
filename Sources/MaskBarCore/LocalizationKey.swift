public enum LocalizationKey: String, CaseIterable, Sendable {
    case inspectionOutsideMenu, inspectionCancelled
    case appName, appIcon, enabled
    case displayTab, aliasesTab, positionTab, privacyTab
    case permissionsSection, positioningSection, maskContentSection, stealthSection, shortcutsSection
    case systemSection
    case screenCapturePermission, relaunchApp, permissionStaleHint, permissionBannerMissing
    case openPermissionsAction, relaunchingApp, relaunchFailed
    case footer, language, followSystem, languageHint
    case defaultAlias, defaultAliasValue, blankPlaceholder
    case quickPresets, presetBlank, presetFinder, presetNotes, onlyConfigured
    case backgroundStyle, systemColor, light, dark, custom, backgroundMatching
    case diagnosticsTitle, inspectButton, inspectionHelp, allowScreen
    case blendHelp, background, foreground, fontSize, solidHelp
    case switchToConfigure, lastUsed, addApp, chooseApp
    case noAliases, noAliasesHelp
    case ruleAliasPlaceholder, ruleActive, ruleExcluded, deleteRule, rulesHelp
    case chooseAppTitle, choose
    case positionMode, accessibilityPermission, granted, notGranted
    case lastRegion, positionHelp
    case leftOffset, topOffset, width, height, matchBarHeight, manualHelp
    case launchAtLogin, launchAtLoginHelp, launchAtLoginRequiresApproval, launchAtLoginError
    case openLoginItems
    case hideDockIcon, hideDockIconHelp, hideMenuBarIcon, hideMenuBarIconHelp
    case menuBarObscuredBanner, showDockIconAction
    case globalHotkey, globalHotkeyHelp
    case recordHotkey, recordSettingsHotkey, recordingHotkey, resetHotkey
    case hotkeyStatusUnavailable, settingsHotkeyStatusUnavailable
    case menuPause, menuResume, menuSettings, menuAddLast, menuHideIcon, menuQuit, menuTooltip
    case waitingSample, starting, notRead, noSamples, noError, needScreen
    case inspectionPending, inspectionTimedOut, screenFallback
    case paused, inactiveSession, waitingApp
    case ownForeground, appExcluded, menuHidden, noDisplay
    case manualStatus, needAccessibility, cannotReadRegion, outsideMenu
    case covering, blending, retryKeeping, retrySolid, diagnosticCounts
    case errorPermission, errorRegion, errorDisplay, errorApplication, errorImage, errorSystem
    case inspectionDone, inspectionFailed
    case inspectionWindow, inspectionTitle
    case inspectionOriginal, inspectionActual, inspectionZoom
    case inspectionRegion, inspectionNote, cannotCompare, noBoundary, edgeErrors
    case taglineShort, versionLabel
    case previewSection, previewPeek, previewMenuItems
    case previewExample, manualMenuWarning, manualClipped, manualOutside, returnToMask
    case systemShort, screenBannerMissing, bothPermissionsMissing, lastSample, reopenSettingsHint
    case obscuredWithoutShortcut
    case previewOriginal, previewPaused, previewExcluded, previewBlank, previewMaskedAs
    case onlyConfiguredHelp, automaticBlendShort, recommendedBadge
    case quickAddSection, quickAddHelp, ruleExists, excludedPlaceholder
    case accessibilityPermissionHelp, screenCapturePermissionHelp
    case openSettingsShort, grantShort
    case positionAutoShort, positionManualShort, positionAutoHint, positionManualHint
    case appearanceSection, interfaceAppearance, interfaceAppearanceHelp
}
