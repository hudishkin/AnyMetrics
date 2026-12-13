import ProjectDescription

let version = Environment.marketingVersion.getString(default: "4.2.0")
let buildNumber = Environment.buildNumber.getString(default: "1")
let bundleId = "app.anymetrics.AnyMetrics"
let teamId = Environment.teamId.getString(default: "")
let appStoreSigning = Environment.appStoreSigning.getBoolean(default: false)
let builderAPIURL = Environment.builderApiUrl.getString(default: "")
let gitHubClientID = Environment.githubClientId.getString(default: "")
let googleClientID = Environment.googleClientId.getString(default: "")

let appProfile = Environment.appProfile.getString(default: "AnyMetrics App Store")
let widgetProfile = Environment.widgetProfile.getString(default: "AnyMetrics Widget App Store")
let intentProfile = Environment.intentProfile.getString(default: "AnyMetrics Intent App Store")

func signing(profile: String?) -> SettingsDictionary {
    guard appStoreSigning else {
        return ["CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_IDENTITY": "Apple Development"]
    }
    var settings: SettingsDictionary = ["CODE_SIGN_STYLE": "Manual", "CODE_SIGN_IDENTITY": "Apple Distribution"]
    if let profile {
        settings["PROVISIONING_PROFILE_SPECIFIER"] = .string(profile)
    }
    return settings
}

let appInfoPlist: [String: Plist.Value] = [
    "NSAppTransportSecurity": .dictionary([
        "NSAllowsArbitraryLoads": .boolean(true)
    ]),
    "UIApplicationSceneManifest": .dictionary([
        "UIApplicationSupportsMultipleScenes": .boolean(false)
    ]),
    "UIApplicationSupportsIndirectInputEvents": .boolean(true),
    "UILaunchScreen": .dictionary([:]),
    "UIBackgroundModes": .array([
        .string("remote-notification")
    ]),
    "UISupportedInterfaceOrientations": .array([
        .string("UIInterfaceOrientationPortrait"),
        .string("UIInterfaceOrientationLandscapeLeft"),
        .string("UIInterfaceOrientationLandscapeRight")
    ]),
    "UISupportedInterfaceOrientations~ipad": .array([
        .string("UIInterfaceOrientationPortrait"),
        .string("UIInterfaceOrientationPortraitUpsideDown"),
        .string("UIInterfaceOrientationLandscapeLeft"),
        .string("UIInterfaceOrientationLandscapeRight")
    ]),
    "NSUserActivityTypes": .array([
        .string("ConfigurationIntent")
    ]),
    "CFBundleShortVersionString": .string(version),
    "CFBundleVersion": .string(buildNumber),
    "ITSAppUsesNonExemptEncryption": .boolean(false),
    "FirebaseAutomaticScreenReportingEnabled": .boolean(false),
    "CFBundleURLTypes": .array([
        .dictionary([
            "CFBundleURLName": .string(bundleId),
            "CFBundleURLSchemes": .array([
                .string("anymetrics")
            ])
        ])
    ]),
    "GitHubClientID": .string("$(GITHUB_CLIENT_ID)"),
    "GoogleClientID": .string("$(GOOGLE_CLIENT_ID)"),
    "BuilderAPIURL": .string("$(BUILDER_API_URL)")
]

let widgetInfoPlist: [String: Plist.Value] = [
    "CFBundleIdentifier": .string("$(PRODUCT_BUNDLE_IDENTIFIER)"),
    "CFBundleDisplayName": .string("Widget"),
    "CFBundleShortVersionString": .string(version),
    "CFBundleVersion": .string(buildNumber),
    "NSExtension": .dictionary([
        "NSExtensionPointIdentifier": .string("com.apple.widgetkit-extension")
    ])
]

let intentInfoPlist: [String: Plist.Value] = [
    "CFBundleIdentifier": .string("$(PRODUCT_BUNDLE_IDENTIFIER)"),
    "CFBundleDisplayName": .string("Intent"),
    "CFBundleShortVersionString": .string(version),
    "CFBundleVersion": .string(buildNumber),
    "NSExtension": .dictionary([
        "NSExtensionAttributes": .dictionary([
            "IntentsRestrictedWhileLocked": .array([]),
            "IntentsRestrictedWhileProtectedDataUnavailable": .array([]),
            "IntentsSupported": .array([
                .string("ConfigurationIntent")
            ])
        ]),
        "NSExtensionPointIdentifier": .string("com.apple.intents-service"),
        "NSExtensionPrincipalClass": .string("$(PRODUCT_MODULE_NAME).IntentHandler")
    ])
]

let sharedTarget: Target = .target(
    name: "AnyMetricsShared",
    destinations: .iOS,
    product: .framework,
    bundleId: "\(bundleId).Shared",
    deploymentTargets: .iOS("16.0"),
    infoPlist: .default,
    sources: [
        "AnyMetricsShared/**/*.swift"
    ],
    resources: [
        "AnyMetrics/Resources/Assets.xcassets",
        "AnyMetrics/Resources/en.lproj/Localizable.strings",
        "AnyMetrics/Resources/ru.lproj/Localizable.strings"
    ],
    dependencies: [
        .external(name: "SwiftyJSON"),
        .external(name: "SwiftSoup")
    ],
    settings: .settings(
        base: signing(profile: nil).merging([
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "SWIFT_VERSION": "5.0"
        ]) { $1 }
    )
)

let appTarget: Target = .target(
    name: "AnyMetrics",
    destinations: .iOS,
    product: .app,
    bundleId: bundleId,
    deploymentTargets: .iOS("16.0"),
    infoPlist: .extendingDefault(with: appInfoPlist),
    sources: [
        "AnyMetrics/**/*.swift",
        "Widget/Base.lproj/Widget.intentdefinition"
    ],
    resources: [
        "AnyMetrics/Resources/**",
        "AnyMetrics/Preview Content/**",
        "AnyMetrics/GoogleService-Info.plist"
    ],
    entitlements: .file(path: "AnyMetrics/AnyMetrics.entitlements"),
    scripts: [
        .post(
            script: """
            if [ "${CONFIGURATION}" != "Release" ] || [ "${PLATFORM_NAME}" = "iphonesimulator" ]; then
              echo "Skipping Crashlytics for ${CONFIGURATION} ${PLATFORM_NAME}"
              exit 0
            fi

            CRASHLYTICS_RUN="$(SRCROOT)/Tuist/.build/checkouts/firebase-ios-sdk/Crashlytics/run"
            if [ ! -f "${CRASHLYTICS_RUN}" ]; then
              CRASHLYTICS_RUN="${BUILD_DIR%/Build/*}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run"
            fi
            if [ ! -f "${CRASHLYTICS_RUN}" ]; then
              echo "Crashlytics run script is missing, skipping."
              exit 0
            fi

            "${CRASHLYTICS_RUN}"
            """,
            name: "Firebase",
            inputPaths: [
                "${DWARF_DSYM_FOLDER_PATH}/${DWARF_DSYM_FILE_NAME}/Contents/Resources/DWARF/${TARGET_NAME}",
                "$(SRCROOT)/$(BUILT_PRODUCTS_DIR)/$(INFOPLIST_PATH)"
            ]
        )
    ],
    dependencies: [
        .target(name: "AnyMetricsShared"),
        .target(name: "WidgetExtension"),
        .target(name: "Intent"),
        .external(name: "FirebaseAnalyticsCore"),
        .external(name: "FirebaseCrashlytics"),
        .external(name: "SwiftyJSON"),
        .external(name: "SwiftSoup"),
        .external(name: "Highlightr"),
        .external(name: "VVSI")
    ],
    settings: .settings(
        base: signing(profile: appProfile).merging([
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
            "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
            "DEVELOPMENT_ASSET_PATHS": "\"AnyMetrics/Preview Content\"",
            "ENABLE_PREVIEWS": "YES",
            "SWIFT_VERSION": "5.0",
            "TARGETED_DEVICE_FAMILY": "1",
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks",
            "OTHER_LDFLAGS": "$(inherited) -ObjC",
            "INFOPLIST_KEY_CFBundleDisplayName": "AnyMetrics",
            "GITHUB_CLIENT_ID": .string(gitHubClientID),
            "GOOGLE_CLIENT_ID": .string(googleClientID),
            "BUILDER_API_URL": .string(builderAPIURL)
        ]) { $1 }
    )
)

let widgetTarget: Target = .target(
    name: "WidgetExtension",
    destinations: .iOS,
    product: .appExtension,
    bundleId: "\(bundleId).WidgetExtension",
    deploymentTargets: .iOS("16.0"),
    infoPlist: .extendingDefault(with: widgetInfoPlist),
    sources: [
        "Widget/Widget.swift",
        "Intent/IntentHandler.swift",
        "Widget/Base.lproj/Widget.intentdefinition"
    ],
    resources: [
        "Widget/Assets.xcassets"
    ],
    entitlements: .file(path: "WidgetExtension.entitlements"),
    dependencies: [
        .target(name: "AnyMetricsShared"),
        .sdk(name: "SwiftUI", type: .framework),
        .sdk(name: "WidgetKit", type: .framework)
    ],
    settings: .settings(
        base: signing(profile: widgetProfile).merging([
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "SWIFT_VERSION": "5.0",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) WIDGET_EXTENSION",
            "TARGETED_DEVICE_FAMILY": "1,2",
            "SKIP_INSTALL": "YES",
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks",
            "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
            "ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME": "WidgetBackground"
        ]) { $1 }
    )
)

let intentTarget: Target = .target(
    name: "Intent",
    destinations: .iOS,
    product: .appExtension,
    bundleId: "\(bundleId).IntentExtension",
    deploymentTargets: .iOS("16.0"),
    infoPlist: .extendingDefault(with: intentInfoPlist),
    sources: [
        "Intent/IntentHandler.swift",
        "Widget/Base.lproj/Widget.intentdefinition"
    ],
    entitlements: .file(path: "Intent/Intent.entitlements"),
    dependencies: [
        .target(name: "AnyMetricsShared"),
        .sdk(name: "Intents", type: .framework)
    ],
    settings: .settings(
        base: signing(profile: intentProfile).merging([
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "SWIFT_VERSION": "5.0",
            "TARGETED_DEVICE_FAMILY": "1,2",
            "SKIP_INSTALL": "YES",
            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks"
        ]) { $1 }
    )
)

let unitTestsTarget: Target = .target(
    name: "AnyMetricsTests",
    destinations: .iOS,
    product: .unitTests,
    bundleId: "\(bundleId).AnyMetricsTests",
    deploymentTargets: .iOS("16.0"),
    infoPlist: .default,
    sources: ["AnyMetricsTests/**/*.swift"],
    dependencies: [.target(name: "AnyMetrics")],
    settings: .settings(
        base: [
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "SWIFT_VERSION": "5.0",
            "TARGETED_DEVICE_FAMILY": "1,2",
            "BUNDLE_LOADER": "$(TEST_HOST)",
            "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/AnyMetrics.app/AnyMetrics"
        ]
    )
)

let uiTestsTarget: Target = .target(
    name: "AnyMetricsUITests",
    destinations: .iOS,
    product: .uiTests,
    bundleId: "\(bundleId).AnyMetricsUITests",
    deploymentTargets: .iOS("16.0"),
    infoPlist: .default,
    sources: ["AnyMetricsUITests/**/*.swift"],
    dependencies: [.target(name: "AnyMetrics")],
    settings: .settings(
        base: [
            "DEVELOPMENT_TEAM": .string(teamId),
            "CURRENT_PROJECT_VERSION": .string(buildNumber),
            "MARKETING_VERSION": .string(version),
            "SWIFT_VERSION": "5.0",
            "TARGETED_DEVICE_FAMILY": "1,2",
            "TEST_TARGET_NAME": "AnyMetrics"
        ]
    )
)

let project = Project(
    name: "AnyMetrics",
    settings: .settings(
        base: [
            "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
            "SWIFT_VERSION": "5.0",
            "MARKETING_VERSION": .string(version),
            "CURRENT_PROJECT_VERSION": .string(buildNumber)
        ],
        defaultSettings: .recommended
    ),
    targets: [
        sharedTarget,
        appTarget,
        unitTestsTarget,
        uiTestsTarget,
        widgetTarget,
        intentTarget
    ]
)
