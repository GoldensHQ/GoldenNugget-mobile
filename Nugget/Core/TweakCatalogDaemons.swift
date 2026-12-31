// GENERATED FILE — do not edit by hand.
//
// Source of truth: GoldenNugget's `src/tweaks/daemons_tweak.py` and the
// group tables in `src/gui/ios/daemons.py`.  Regenerate with:
//
//     scripts/gen-daemons-from-goldennugget.py [--goldennugget <path>]
//
// Daemons are not in `registry.py` -- upstream registers them in
// `load_daemons()` as a single `AdvancedPlistTweak` over the launchd
// `disabled.plist`, and builds the per-group switches in the GUI. One
// spec per group is what lets them ride the port's Apply, autosave and
// preset paths, all of which work off the catalog.

import Foundation

/// One switch on the Daemons page: a named group of launchd labels that
/// are disabled together.
///
/// `showsSwitch` is false for interface-visible groups upstream
/// gives no switch of its own (AppleAds, CrashReports, Diagnostics,
/// Feedback, SettingsStats, Shazam). They stay in the catalog -- they are
/// part of `INTERFACE_DAEMONS` and the Recommended set turns them on --
/// but the page must not offer a per-group switch for them.
struct DaemonGroup: Sendable {
    let name: String
    let title: String
    let labels: [String]
    let section: DaemonSection
    let isRecommended: Bool
    let showsSwitch: Bool
    /// The reference's row warning line (its `Risky tweaks` rows): the
    /// sentence the desktop shows under the title, e.g. what breaking
    /// thermal monitoring or ATWAKEUP costs. nil everywhere else.
    let information: String?
}

/// The two groups of switches on the Daemons page, in the reference's order.
enum DaemonSection: String, CaseIterable, Identifiable, Sendable {
    case disable = "Daemons to Disable"
    case analytics = "Analytics, Data Tracking & Logging"
    var id: String { rawValue }
}

enum DaemonGroups {
    static let all: [DaemonGroup] = [
        DaemonGroup(
            name: "OTA",
            title: "Disable OTA Update Services",
            labels: ["com.apple.mobile.softwareupdated", "com.apple.OTATaskingAgent", "com.apple.softwareupdateservicesd", "com.apple.mobile.NRDUpdated"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Requests disabling the listed software-update services. Does not modify MobileAsset preferences or guarantee that every update mechanism is blocked."
        ),
        DaemonGroup(
            name: "GameCenter",
            title: "Disable Game Center",
            labels: ["com.apple.gamed"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Game Center sign-in, achievements and online game features."
        ),
        DaemonGroup(
            name: "Tips",
            title: "Disable Tips Suggestions",
            labels: ["com.apple.tipsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the Tips app's background suggestions updating."
        ),
        DaemonGroup(
            name: "VPN",
            title: "Disable IPsec VPN Connections",
            labels: ["com.apple.racoon"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops IPsec VPNs connecting."
        ),
        DaemonGroup(
            name: "ChineseLAN",
            title: "Disable WAPI Wi-Fi Connections",
            labels: ["com.apple.wapic", "com.apple.wifi.wapic"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops connections to Wi-Fi networks using WAPI security."
        ),
        DaemonGroup(
            name: "HealthKit",
            title: "Disable Health Data Service",
            labels: ["com.apple.healthd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps reading or updating Health data."
        ),
        DaemonGroup(
            name: "AirPrint",
            title: "Disable AirPrint",
            labels: ["com.apple.printd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops printing from this device with AirPrint."
        ),
        DaemonGroup(
            name: "AssistiveTouch",
            title: "Disable AssistiveTouch",
            labels: ["com.apple.assistivetouchd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AssistiveTouch's on-screen controls."
        ),
        DaemonGroup(
            name: "iCloud",
            title: "Disable Cloud Media Service",
            labels: ["com.apple.itunescloudd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops cloud music and media tasks handled by this service."
        ),
        DaemonGroup(
            name: "InternetTethering",
            title: "Disable Personal Hotspot",
            labels: ["com.apple.MobileInternetSharing"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops this device sharing its internet connection with other devices."
        ),
        DaemonGroup(
            name: "PassBook",
            title: "Disable Wallet Pass Service",
            labels: ["com.apple.passd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Wallet passes loading or updating."
        ),
        DaemonGroup(
            name: "Spotlight",
            title: "Disable System Search Updates",
            labels: ["com.apple.searchd", "com.apple.corespotlightservice", "com.apple.spotlightknowledged", "com.apple.spotlightknowledged.updater", "com.apple.spotlight.IndexAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops search results and suggestions updating or appearing."
        ),
        DaemonGroup(
            name: "VoiceControl",
            title: "Disable Siri and Voice Helpers",
            labels: ["com.apple.assistant_service", "com.apple.assistantd", "com.apple.voiced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Siri requests and related voice features."
        ),
        DaemonGroup(
            name: "News",
            title: "Disable Apple News Updates",
            labels: ["com.apple.newsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Apple News content updating in the background."
        ),
        DaemonGroup(
            name: "FamilySharing",
            title: "Disable Family Sharing Updates",
            labels: ["com.apple.familycircled", "com.apple.familynotificationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops family information syncing and Family Sharing notifications arriving."
        ),
        DaemonGroup(
            name: "VideoSubscriptions",
            title: "Disable TV Provider Sign-In Helper",
            labels: ["com.apple.videosubscriptionsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps signing in to a TV provider or checking access."
        ),
        DaemonGroup(
            name: "WebBookmarks",
            title: "Disable Safari Bookmark Service",
            labels: ["com.apple.webbookmarksd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Safari bookmarks updating or syncing."
        ),
        DaemonGroup(
            name: "WifiLogging",
            title: "Disable Wi-Fi Problem Logs",
            labels: ["com.apple.wifilogd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Wi-Fi troubleshooting logs."
        ),
        DaemonGroup(
            name: "Maps",
            title: "Disable Maps Background Service",
            labels: ["com.apple.geod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops place searches or map information loading. The Home Screen Weather widget can show as unavailable while this is disabled."
        ),
        DaemonGroup(
            name: "SafariSuggestions",
            title: "Disable Online Search Suggestions",
            labels: ["com.apple.parsecd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops online suggestions used by Safari and other system search features."
        ),
        DaemonGroup(
            name: "Reminders",
            title: "Disable Reminders Background Service",
            labels: ["com.apple.reminderd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops reminders syncing or alerts arriving."
        ),
        DaemonGroup(
            name: "AirPlay",
            title: "Disable AirPlay Service",
            labels: ["com.apple.airplay"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AirPlay streaming and connections."
        ),
        DaemonGroup(
            name: "GameKitService",
            title: "Disable Game Services Helper",
            labels: ["com.apple.gamekitservice"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts game features that depend on this helper."
        ),
        DaemonGroup(
            name: "Sidecar",
            title: "Disable Companion Display Helper",
            labels: ["com.apple.sidecarcore"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts companion-display features."
        ),
        DaemonGroup(
            name: "SpeechRecognition",
            title: "Disable Speech-to-Text Helper",
            labels: ["com.apple.speechrecognition"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops features that turn spoken words into text."
        ),
        DaemonGroup(
            name: "MockLocation",
            title: "Disable Test Locations",
            labels: ["com.apple.mocksynclocationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops development tools simulating the device's location."
        ),
        DaemonGroup(
            name: "Shazam",
            title: "Disable Music Recognition",
            labels: ["com.apple.shazamd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the device identifying songs with Music Recognition."
        ),
        DaemonGroup(
            name: "FollowUp",
            title: "Disable Account Reminder Notices",
            labels: ["com.apple.followupd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops system reminders to finish account setup or resolve account issues."
        ),
        DaemonGroup(
            name: "Location",
            title: "Disable Location Services",
            labels: ["com.apple.locationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps getting your location, including Maps and location sharing."
        ),
        DaemonGroup(
            name: "Diagnostics",
            title: "Disable System Problem Reports",
            labels: ["com.apple.diagnosticd", "com.apple.diagnosticextensionsd", "com.apple.diagnosticservicesd", "com.apple.diagnosticspushd", "com.apple.symptomsd-diag", "com.apple.sysdiagnose", "com.apple.sysdiagnose.darwinos", "com.apple.sysdiagnose_helper"],
            section: .disable,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops system troubleshooting tools and reports."
        ),
        DaemonGroup(
            name: "CrashReports",
            title: "Disable Crash Reports and System Logs",
            labels: ["com.apple.ReportCrash", "com.apple.ReportCrash.Jetsam", "com.apple.ReportMemoryException", "com.apple.OTACrashCopier", "com.apple.aslmanager", "com.apple.coresymbolicationd", "com.apple.crash_mover", "com.apple.crashreportcopymobile", "com.apple.DumpBasebandCrash", "com.apple.DumpPanic", "com.apple.logd", "com.apple.logd.admin", "com.apple.logd.events", "com.apple.logd.watchdog", "com.apple.logd_helper", "com.apple.logd_reporter", "com.apple.logd_reporter.report_statistics", "com.apple.system.logger", "com.apple.hangreporter", "com.apple.hangtracerd", "com.apple.spindump", "com.apple.tailspind", "com.apple.syslogd", "com.apple.signpost.signpost_reporter", "com.apple.pluginkit.pkreporter", "com.apple.ProxiedCrashCopier", "com.apple.ProxiedCrashCopier.ProxyingDevice", "com.apple.ReportSystemMemory"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops many crash-report and system-log services."
        ),
        DaemonGroup(
            name: "CoreDuet",
            title: "Disable Activity-Based Suggestions",
            labels: ["com.apple.coreduetd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops suggestions based on app use and other activity updating. Disabling it can also stop Screen Time from recording local usage."
        ),
        DaemonGroup(
            name: "Insight",
            title: "Disable Insight Helper",
            labels: ["com.apple.insightd"],
            section: .disable,
            isRecommended: true,
            showsSwitch: true,
            information: "The effect of stopping this service is unknown."
        ),
        DaemonGroup(
            name: "MediaExperience",
            title: "Disable Playback Control Service",
            labels: ["com.apple.mediaremoted"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts Now Playing information and remote playback controls."
        ),
        DaemonGroup(
            name: "Symptomsd",
            title: "Disable Network Health Reports",
            labels: ["com.apple.symptomsd", "com.apple.symptomsd-app"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops network and app health troubleshooting information being collected."
        ),
        DaemonGroup(
            name: "StatisticalDiagnostic",
            title: "Disable Statistical Problem Reports",
            labels: ["com.apple.StatisticalDiagnosticService"],
            section: .disable,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting system measurements used to investigate problems."
        ),
        DaemonGroup(
            name: "WirelessDiagnostics",
            title: "Disable Wireless Troubleshooting",
            labels: ["com.apple.wirelessdiagnostics"],
            section: .disable,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops wireless troubleshooting tools and reports."
        ),
        DaemonGroup(
            name: "DuetHeuristic",
            title: "Disable Background Scheduling Helper",
            labels: ["com.apple.DuetHeuristic-BM", "com.apple.DuetHeuristic-BM.Baseband"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts when background work runs."
        ),
        DaemonGroup(
            name: "DuetExpert",
            title: "Disable Activity Prediction Helper",
            labels: ["com.apple.duetexpertd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts activity-based suggestions and background task scheduling. Disabling it leaves hidden apps visible in the App Library and breaks Unhide; keep it enabled if you use Hide App."
        ),
        DaemonGroup(
            name: "Triald",
            title: "Disable Apple Feature Trials",
            labels: ["com.apple.triald"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Apple's feature trials and related background downloads."
        ),
        DaemonGroup(
            name: "Sociald",
            title: "Disable Social Account Helper",
            labels: ["com.apple.sociald"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts social-account features."
        ),
        DaemonGroup(
            name: "appinstallationmetricsd",
            title: "Disable App Installation Reports",
            labels: ["com.apple.AppInstallationMetrics"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops reports about app installations."
        ),
        DaemonGroup(
            name: "geoanalyticsd",
            title: "Disable Location Reports",
            labels: ["com.apple.geoanalyticsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops location-related usage reports."
        ),
        DaemonGroup(
            name: "hangtelemetryd",
            title: "Disable App Freeze Reports",
            labels: ["com.apple.hangtelemetryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting reports about apps that freeze or stop responding."
        ),
        DaemonGroup(
            name: "fitnessintelligenced",
            title: "Disable Fitness Insights",
            labels: ["com.apple.fitnessintelligenced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops personalized activity insights updating."
        ),
        DaemonGroup(
            name: "icloudsubscriptionoptimizerd",
            title: "Disable iCloud Subscription Helper",
            labels: ["com.apple.icloudsubscriptionoptimizerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops an iCloud subscription helper."
        ),
        DaemonGroup(
            name: "gamepolicyd",
            title: "Disable Game Performance Management",
            labels: ["com.apple.gamepolicyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May change Game Mode and game performance."
        ),
        DaemonGroup(
            name: "batteryintelligenced",
            title: "Disable Battery Analysis",
            labels: ["com.apple.batteryintelligenced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background battery analysis."
        ),
        DaemonGroup(
            name: "anomalydetectiond",
            title: "Disable Unusual-Event Detection",
            labels: ["com.apple.anomalydetectiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden event-detection service."
        ),
        DaemonGroup(
            name: "callintelligenced",
            title: "Disable Smart Calling Features",
            labels: ["com.apple.callintelligenced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops calling features that use this service."
        ),
        DaemonGroup(
            name: "appmanagedfeaturesd",
            title: "Disable Managed App Features",
            labels: ["com.apple.appmanagedfeaturesd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts checks for apps managed by an organization or administrator."
        ),
        DaemonGroup(
            name: "appprotectiond",
            title: "Disable App Protection Helper",
            labels: ["com.apple.appprotectiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops an app-protection service."
        ),
        DaemonGroup(
            name: "iconservicesagent",
            title: "Disable App Icons",
            labels: ["com.apple.iconservices.iconservicesagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Can remove icons from the Home Screen, App Library and Dock."
        ),
        DaemonGroup(
            name: "biomesyncd",
            title: "Disable Activity Data Sync",
            labels: ["com.apple.biomesyncd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops sharing activity data used by suggestions between devices."
        ),
        DaemonGroup(
            name: "eligibilityd",
            title: "Disable Feature Availability Checks",
            labels: ["com.apple.eligibilityd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts checks for which features your device can use."
        ),
        DaemonGroup(
            name: "mlhostd",
            title: "Disable Background AI Tasks",
            labels: ["com.apple.mlhostd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops features that need this service's background AI tasks."
        ),
        DaemonGroup(
            name: "inboxupdaterd",
            title: "Disable Inbox Updater",
            labels: ["com.apple.inboxupdaterd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "The effect of stopping this service is unknown."
        ),
        DaemonGroup(
            name: "visioncompaniond",
            title: "Disable Vision Companion Helper",
            labels: ["com.apple.visioncompaniond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts companion-device features."
        ),
        DaemonGroup(
            name: "icloudmailagent",
            title: "Disable iCloud Mail Helper",
            labels: ["com.apple.icloudmailagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background iCloud Mail tasks from completing."
        ),
        DaemonGroup(
            name: "attributionkitd",
            title: "Disable Ad Download Measurement",
            labels: ["com.apple.attributionkitd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops measuring which ads lead to app downloads."
        ),
        DaemonGroup(
            name: "wirelessinsightsd",
            title: "Disable Wireless Connection Reports",
            labels: ["com.apple.wirelessinsightsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting wireless connection information for troubleshooting."
        ),
        DaemonGroup(
            name: "axauditd",
            title: "Disable Accessibility Inspection",
            labels: ["com.apple.accessibility.axAuditDaemon.deviceservice"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops accessibility checks used by app inspection and development tools."
        ),
        DaemonGroup(
            name: "bookdatastored",
            title: "Disable Books Library Data",
            labels: ["com.apple.bookdatastored"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts access to book library information and updates."
        ),
        DaemonGroup(
            name: "bookassetd",
            title: "Disable Book Downloads",
            labels: ["com.apple.bookassetd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops books downloading or opening."
        ),
        DaemonGroup(
            name: "calaccessd",
            title: "Disable Calendar Data Service",
            labels: ["com.apple.calaccessd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops calendars being read, changed or synced."
        ),
        DaemonGroup(
            name: "callhistoryd",
            title: "Disable Recent Call History",
            labels: ["com.apple.callhistoryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops recent calls being saved or synced between devices."
        ),
        DaemonGroup(
            name: "chronod",
            title: "Disable Widget Refreshing",
            labels: ["com.apple.chronod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops widgets refreshing in the background."
        ),
        DaemonGroup(
            name: "cloudphotod",
            title: "Disable iCloud Photos Sync",
            labels: ["com.apple.cloudphotod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops photos and videos uploading to or downloading from iCloud."
        ),
        DaemonGroup(
            name: "donotdisturbd",
            title: "Disable Focus Mode",
            labels: ["com.apple.donotdisturbd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Focus controls opening, schedules running or modes changing."
        ),
        DaemonGroup(
            name: "photoanalysisd",
            title: "Disable Photo Content Analysis",
            labels: ["com.apple.photoanalysisd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Experimental: requests stopping the PhotoAnalysis service, including its photoLibraryOnBatteryTasks activity (scheduled every 8 hours and not marked external-power-only in the inspected iOS 27.2 policy). The schedule does not prove actual execution or battery cost. People recognition, photo search, Memories and other Photos analysis may stop. Device disable behavior and battery savings are unverified."
        ),
        DaemonGroup(
            name: "stickersd",
            title: "Disable Sticker Service",
            labels: ["com.apple.stickersd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts sticker creation or make stickers unavailable in apps."
        ),
        DaemonGroup(
            name: "storekitd",
            title: "Disable In-App Purchases",
            labels: ["com.apple.storekitd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts purchases and subscription checks inside apps."
        ),
        DaemonGroup(
            name: "appstorecomponentsd",
            title: "Disable App Store Helpers",
            labels: ["com.apple.appstorecomponentsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts App Store content or features that use its helper services."
        ),
        DaemonGroup(
            name: "avatarsd",
            title: "Disable Memoji Service",
            labels: ["com.apple.avatarsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Memoji being created, changed or made available to apps."
        ),
        DaemonGroup(
            name: "medialibraryd",
            title: "Disable Media Library Service",
            labels: ["com.apple.medialibraryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps reading or updating music and other media library information."
        ),
        DaemonGroup(
            name: "mediaartworkd",
            title: "Disable Album Cover Downloads",
            labels: ["com.apple.mediaartworkd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops album covers and other media artwork loading or updating."
        ),
        DaemonGroup(
            name: "liveactivitiesd",
            title: "Disable Live Activity Updates",
            labels: ["com.apple.liveactivitiesd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Live Activities updating on the Lock Screen and Dynamic Island."
        ),
        DaemonGroup(
            name: "contactsd",
            title: "Disable Contacts Service",
            labels: ["com.apple.contactsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops contacts being read, edited or synced."
        ),
        DaemonGroup(
            name: "postersyncd",
            title: "Disable Contact Poster Sync",
            labels: ["com.apple.contacts.postersyncd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops contact photos and posters syncing between devices."
        ),
        DaemonGroup(
            name: "fileproviderd",
            title: "Disable Cloud File Access",
            labels: ["com.apple.FileProvider"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops cloud documents appearing, downloading or opening in Files and other apps."
        ),
        DaemonGroup(
            name: "axremoted",
            title: "Disable Remote Accessibility Control",
            labels: ["com.apple.accessibility.axremoted"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts accessibility features that control another device."
        ),
        DaemonGroup(
            name: "motiontrackingd",
            title: "Disable Accessibility Motion Tracking",
            labels: ["com.apple.accessibility.motiontrackingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts accessibility features that use this service's movement tracking."
        ),
        DaemonGroup(
            name: "biomed",
            title: "Disable Activity-Based Suggestions Data",
            labels: ["com.apple.biomed"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops processing activity data used by system suggestions. Disabling it can also stop Screen Time from recording local usage."
        ),
        DaemonGroup(
            name: "ckdiscretionaryd",
            title: "Disable Background iCloud Task Scheduling",
            labels: ["com.apple.ckdiscretionaryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May delay or stop background iCloud database syncing for apps."
        ),
        DaemonGroup(
            name: "dataaccessd",
            title: "Disable Account Data Sync",
            labels: ["com.apple.dataaccess.dataaccessd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Mail, Contacts and Calendar syncing data for accounts that use this service."
        ),
        DaemonGroup(
            name: "exchangesyncd",
            title: "Disable Exchange Account Sync",
            labels: ["com.apple.exchangesyncd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops mail, contacts and calendars syncing for Exchange accounts."
        ),
        DaemonGroup(
            name: "eyedropperd",
            title: "Disable Screen Color Picker",
            labels: ["com.apple.uikit.eyedropperd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the color picker sampling colors from the screen."
        ),
        DaemonGroup(
            name: "homeenergyd",
            title: "Disable Home Energy Updates",
            labels: ["com.apple.homeenergyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops energy-related features in Home updating."
        ),
        DaemonGroup(
            name: "homeeventsd",
            title: "Disable Home Event Helper",
            labels: ["com.apple.homeeventsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts smart-home features that use this helper."
        ),
        DaemonGroup(
            name: "jetpackassetd",
            title: "Disable Jetpack Content Helper",
            labels: ["com.apple.jetpackassetd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden content-download helper."
        ),
        DaemonGroup(
            name: "mstreamd",
            title: "Disable Photo Stream Helper",
            labels: ["com.apple.mediastream.mstreamd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts photo-stream features that still use this service."
        ),
        DaemonGroup(
            name: "pointeruid",
            title: "Disable Mouse and Trackpad Pointer",
            labels: ["com.apple.PointerUI.pointeruid"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the on-screen mouse or trackpad pointer working."
        ),
        DaemonGroup(
            name: "previewsd",
            title: "Disable App Design Previews",
            labels: ["com.apple.dt.previewsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops development tools previewing an app's interface on the connected device."
        ),
        DaemonGroup(
            name: "replicatord",
            title: "Disable Data Copy Helper",
            labels: ["com.apple.replicatord"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden data-copy service."
        ),
        DaemonGroup(
            name: "contentlinkingd",
            title: "Disable Related Content Links",
            labels: ["com.apple.synapse.contentlinkingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops links and suggestions based on related content."
        ),
        DaemonGroup(
            name: "cloudtelemetryd",
            title: "Disable iCloud Diagnostic Reports",
            labels: ["com.apple.cloudtelemetryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting troubleshooting reports about cloud services."
        ),
        DaemonGroup(
            name: "filederivatived",
            title: "Disable File Preview Copy Generation",
            labels: ["com.apple.filederivatived"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps creating alternate versions of files they need."
        ),
        DaemonGroup(
            name: "shazameventsd",
            title: "Disable Music Recognition History Updates",
            labels: ["com.apple.shazameventsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops recognized-song events being processed and added to history."
        ),
        DaemonGroup(
            name: "visualintelligenced",
            title: "Disable Visual Intelligence",
            labels: ["com.apple.visualintelligenced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops features that understand images or what the camera sees."
        ),
        DaemonGroup(
            name: "agentstored",
            title: "Disable AI Task Storage Helper",
            labels: ["com.apple.GenerativeFunctions.agentstored"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts AI tasks that use this storage helper."
        ),
        DaemonGroup(
            name: "cksharingmanagementd",
            title: "Disable Shared iCloud App Data",
            labels: ["com.apple.cksharingmanagementd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts shared app data and invitations that use iCloud databases."
        ),
        DaemonGroup(
            name: "messagesescrowd",
            title: "Disable Messages Recovery Helper",
            labels: ["com.apple.messagesescrowd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a Messages recovery-related helper."
        ),
        DaemonGroup(
            name: "imageplaygroundd",
            title: "Disable Image Playground",
            labels: ["com.apple.imageplaygroundd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Image Playground generating images."
        ),
        DaemonGroup(
            name: "callverificationd",
            title: "Disable Call Verification Helper",
            labels: ["com.apple.callverificationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts call-verification features."
        ),
        DaemonGroup(
            name: "cameraispd",
            title: "Disable Camera Image Processing",
            labels: ["com.apple.cameraispd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the camera taking photos or video."
        ),
        DaemonGroup(
            name: "clocksyncd",
            title: "Disable Device Clock Sync Helper",
            labels: ["com.apple.clocksyncd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a low-level clock-sync helper."
        ),
        DaemonGroup(
            name: "dbtelemetryd",
            title: "Disable Database Error Reports",
            labels: ["com.apple.libsqlite3.dbtelemetryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting database troubleshooting reports."
        ),
        DaemonGroup(
            name: "diagnosticscheckupd",
            title: "Disable Diagnostic Checkups",
            labels: ["com.apple.diagnosticscheckupd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops system troubleshooting checks that use this service."
        ),
        DaemonGroup(
            name: "fpassetmanagerd",
            title: "Disable Cloud File Download Helper",
            labels: ["com.apple.fpassetmanagerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops cloud documents downloading through file-provider apps."
        ),
        DaemonGroup(
            name: "hybridsearchd",
            title: "Disable Combined Search Helper",
            labels: ["com.apple.hybridsearchd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May leave results missing in features that use this search service."
        ),
        DaemonGroup(
            name: "riskdatad",
            title: "Disable Risk Assessment Helper",
            labels: ["com.apple.riskdatad"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden risk-checking service."
        ),
        DaemonGroup(
            name: "sharereportingd",
            title: "Disable Sharing Report Helper",
            labels: ["com.apple.sharereportingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Apple's sharing-report service."
        ),
        DaemonGroup(
            name: "symptomsd_darwin",
            title: "Disable System Health Reports",
            labels: ["com.apple.symptomsd-darwin"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May reduce troubleshooting information about system problems."
        ),
        DaemonGroup(
            name: "inputanalyticsd",
            title: "Disable Input Usage Reports",
            labels: ["com.apple.inputanalyticsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting troubleshooting reports about user input."
        ),
        DaemonGroup(
            name: "metrickitd",
            title: "Disable App Performance Reports",
            labels: ["com.apple.metrickitd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops apps receiving reports about crashes, freezes, memory use and performance."
        ),
        DaemonGroup(
            name: "photosfaced",
            title: "Disable Photos Face Helper",
            labels: ["com.apple.photosface"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the Photos Face helper."
        ),
        DaemonGroup(
            name: "sportsd",
            title: "Disable Sports Updates",
            labels: ["com.apple.sportsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops scores and other sports information updating."
        ),
        DaemonGroup(
            name: "wifivelocityd",
            title: "Disable Wi-Fi Troubleshooting Helper",
            labels: ["com.apple.wifivelocityd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Wi-Fi troubleshooting data being collected."
        ),
        DaemonGroup(
            name: "textunderstandingd",
            title: "Disable Text Understanding",
            labels: ["com.apple.textunderstandingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts system features that interpret the meaning of text."
        ),
        DaemonGroup(
            name: "proactiveeventtrackerd",
            title: "Disable Activity-Based Event Suggestions",
            labels: ["com.apple.proactiveeventtrackerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops event suggestions based on your activity updating."
        ),
        DaemonGroup(
            name: "locationpushd",
            title: "Disable Remote Location Update Helper",
            labels: ["com.apple.locationpushd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops features that request location updates remotely."
        ),
        DaemonGroup(
            name: "modelmanagerd",
            title: "Disable AI Model Loading",
            labels: ["com.apple.modelmanagerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AI features loading or updating the files they need."
        ),
        DaemonGroup(
            name: "gamesaved",
            title: "Disable Game Save Helper",
            labels: ["com.apple.gamesaved"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops games saving progress or syncing saves."
        ),
        DaemonGroup(
            name: "syncdefaultsd",
            title: "Disable Settings Sync",
            labels: ["com.apple.syncdefaultsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops app or system settings syncing between devices."
        ),
        DaemonGroup(
            name: "securityuploadd",
            title: "Disable Security Report Uploads",
            labels: ["com.apple.securityuploadd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops uploading security-related troubleshooting reports."
        ),
        DaemonGroup(
            name: "watchlistd",
            title: "Disable TV Watchlist Updates",
            labels: ["com.apple.watchlistd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops TV watchlists updating."
        ),
        DaemonGroup(
            name: "swiftuitraced",
            title: "Disable App Interface Tracing",
            labels: ["com.apple.swiftuitracingsupport.xpc"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops interface troubleshooting traces used by development tools."
        ),
        DaemonGroup(
            name: "soundanalysisd",
            title: "Disable Sound Recognition Service",
            labels: ["com.apple.soundanalysisd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops features that identify or analyze sounds."
        ),
        DaemonGroup(
            name: "powerdatad",
            title: "Disable Power Use Reports",
            labels: ["com.apple.powerdatad"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting battery and power-use troubleshooting data."
        ),
        DaemonGroup(
            name: "facemetricsd",
            title: "Disable Face Metrics Helper",
            labels: ["com.apple.facemetricsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "The effect of stopping this service is unknown."
        ),
        DaemonGroup(
            name: "contactsdonationagent",
            title: "Disable Contact Suggestions Data",
            labels: ["com.apple.contacts.donation-agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops contact information being shared with system suggestion features."
        ),
        DaemonGroup(
            name: "voicebankingd",
            title: "Disable Personal Voice Processing",
            labels: ["com.apple.voicebankingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Personal Voice creating or processing a saved voice."
        ),
        DaemonGroup(
            name: "voicememod",
            title: "Disable Voice Memos Background Tasks",
            labels: ["com.apple.voicememod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Voice Memos managing recordings or syncing them."
        ),
        DaemonGroup(
            name: "amsondevicestoraged",
            title: "Disable Apple Media Storage Helper",
            labels: ["com.apple.amsondevicestoraged"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts locally stored data used by Apple media and store features."
        ),
        DaemonGroup(
            name: "intelligencetasksd",
            title: "Disable Background Intelligence Tasks",
            labels: ["com.apple.intelligencetasksd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AI features completing background work or updating results."
        ),
        DaemonGroup(
            name: "accessoryupdaterd",
            title: "Disable Accessory Software Updates",
            labels: ["com.apple.accessoryupdaterd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops accessories receiving software updates."
        ),
        DaemonGroup(
            name: "deferredmediad",
            title: "Disable Photo and Video Finishing",
            labels: ["com.apple.deferredmediad"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May leave captured photos or videos without their final background processing."
        ),
        DaemonGroup(
            name: "mediaplaybackd",
            title: "Disable Media Playback Helper",
            labels: ["com.apple.mediaplaybackd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops audio or video playing in apps that depend on this service."
        ),
        DaemonGroup(
            name: "mediasetupd",
            title: "Disable Media Setup Helper",
            labels: ["com.apple.mediasetupd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden media-setup service."
        ),
        DaemonGroup(
            name: "enhancedloggingd",
            title: "Disable Extra System Logs",
            labels: ["com.apple.enhancedloggingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops additional system troubleshooting logs."
        ),
        DaemonGroup(
            name: "betaenrollmentd",
            title: "Disable Beta Update Enrollment",
            labels: ["com.apple.betaenrollmentd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the device joining a beta software update program."
        ),
        DaemonGroup(
            name: "remoteappintentsd",
            title: "Disable App Actions Across Devices",
            labels: ["com.apple.remoteappintentsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops app actions running between devices."
        ),
        DaemonGroup(
            name: "safetyalertsd",
            title: "Disable Safety Alert Helper",
            labels: ["com.apple.safetyalertsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May prevent safety alerts that depend on this service."
        ),
        DaemonGroup(
            name: "relatived",
            title: "Disable Relative Service",
            labels: ["com.apple.relatived"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "The effect of stopping this service is unknown."
        ),
        DaemonGroup(
            name: "naturallanguaged",
            title: "Disable System Text Analysis",
            labels: ["com.apple.naturallanguaged"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts text features that analyze language or meaning."
        ),
        DaemonGroup(
            name: "textcontextd",
            title: "Disable Context-Aware Text Help",
            labels: ["com.apple.textcontextd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts text assistance that uses nearby words or context."
        ),
        DaemonGroup(
            name: "ospredictiond",
            title: "Disable Battery Predictions",
            labels: ["com.apple.ospredictiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops battery and charging predictions updating."
        ),
        DaemonGroup(
            name: "locationaccessstored",
            title: "Disable Location Access History",
            labels: ["com.apple.locationaccessstored"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops location-access records used by privacy reporting being saved."
        ),
        DaemonGroup(
            name: "powerexperienced",
            title: "Disable Power Mode Management",
            labels: ["com.apple.powerexperienced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts power modes and battery-related system behavior."
        ),
        DaemonGroup(
            name: "powerexceptionsd",
            title: "Disable Power Limit Exception Helper",
            labels: ["com.apple.powerexceptionsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts system checks for tasks exceeding power limits."
        ),
        DaemonGroup(
            name: "proximitycontrold",
            title: "Disable Nearby Device Controls",
            labels: ["com.apple.proximitycontrold"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Interrupts interactions and controls between nearby devices."
        ),
        DaemonGroup(
            name: "webkit_adattributiond",
            title: "Disable WebKit Ad Attribution",
            labels: ["com.apple.webkit.adattributiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops WebKit measuring ad clicks and conversion events in Safari and web views."
        ),
        DaemonGroup(
            name: "privacyaccountingd",
            title: "Disable Privacy Accounting Service",
            labels: ["com.apple.privacyaccountingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background tracking of app sensor, camera, and microphone usage."
        ),
        DaemonGroup(
            name: "parsec_fbf",
            title: "Disable Parsec Feedback Telemetry",
            labels: ["com.apple.parsec-fbf"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops CoreParsec uploading search and Siri feedback logs."
        ),
        DaemonGroup(
            name: "sensorkitd",
            title: "Disable SensorKit Research Service",
            labels: ["com.apple.sensorkitd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops SensorKit collecting sensor research and study data."
        ),
        DaemonGroup(
            name: "activitysharingd",
            title: "Disable Activity Sharing Sync",
            labels: ["com.apple.activitysharingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Fitness activity and workout sharing with friends."
        ),
        DaemonGroup(
            name: "activityawardsd",
            title: "Disable Fitness Awards Service",
            labels: ["com.apple.activityawardsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops calculating and generating Fitness badges and award notifications."
        ),
        DaemonGroup(
            name: "maps_geocorrectiond",
            title: "Disable Maps Geo Correction",
            labels: ["com.apple.Maps.geocorrectiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Maps submitting correction logs and map feedback."
        ),
        DaemonGroup(
            name: "maps_pushdaemon",
            title: "Disable Maps Push Daemon",
            labels: ["com.apple.Maps.mapspushd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops push updates and notifications for Apple Maps."
        ),
        DaemonGroup(
            name: "safarifetcherd",
            title: "Disable Safari Background Fetcher",
            labels: ["com.apple.safarifetcherd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Safari pre-fetching Reading List articles and web pages in the background."
        ),
        DaemonGroup(
            name: "safari_historyd",
            title: "Disable Safari History Indexing",
            labels: ["com.apple.Safari.History"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background indexing and maintenance of Safari browsing history."
        ),
        DaemonGroup(
            name: "safari_safebrowsing",
            title: "Disable Safari Safe Browsing Service",
            labels: ["com.apple.Safari.SafeBrowsing.Service"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Safari verifying suspicious websites against Apple anti-phishing service."
        ),
        DaemonGroup(
            name: "webkit_webpushd",
            title: "Disable Web Push Notifications",
            labels: ["com.apple.webkit.webpushd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Safari and web apps from receiving background web push notifications."
        ),
        DaemonGroup(
            name: "textcomposerd",
            title: "Disable Text Composer Service",
            labels: ["com.apple.textcomposerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background text proofreading and composition tools in Apple Intelligence."
        ),
        DaemonGroup(
            name: "speechmodeltrainingd",
            title: "Disable Speech Model Training",
            labels: ["com.apple.speechmodeltrainingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background training and fine-tuning of personal speech recognition models."
        ),
        DaemonGroup(
            name: "reversetemplated",
            title: "Disable Suggestions Template Extraction",
            labels: ["com.apple.reversetemplated"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops extracting events, flight details, and reservation suggestions from messages."
        ),
        DaemonGroup(
            name: "featureaccessd",
            title: "Disable Feature Entitlements Service",
            labels: ["com.apple.featureaccessd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts cloud subscription and feature entitlement checks."
        ),
        DaemonGroup(
            name: "cloudsettingssyncagent",
            title: "Disable Cloud Settings Sync",
            labels: ["com.apple.cloudsettingssyncagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops syncing system settings across iCloud devices."
        ),
        DaemonGroup(
            name: "recentsd",
            title: "Disable Recent Contacts History",
            labels: ["com.apple.recentsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops CoreRecents logging recent contacts, recipients, and message history."
        ),
        DaemonGroup(
            name: "keychainsharingmessagingd",
            title: "Disable Keychain Group Sharing Sync",
            labels: ["com.apple.keychainsharingmessagingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background communication for shared iCloud Keychain password groups."
        ),
        DaemonGroup(
            name: "assetcachelocatorservice",
            title: "Disable Content Caching Discovery",
            labels: ["com.apple.AssetCacheLocatorService"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops searching local network for macOS Content Caching servers."
        ),
        DaemonGroup(
            name: "watchconnectivityd",
            title: "Disable Watch Connectivity Daemon",
            labels: ["com.apple.wcd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background WatchConnectivity communication and data transfers with Apple Watch."
        ),
        DaemonGroup(
            name: "announced",
            title: "Disable Announce Notifications",
            labels: ["com.apple.announced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Siri announcing notifications through AirPods and HomePod."
        ),
        DaemonGroup(
            name: "barcodesupport_notification",
            title: "Disable Barcode Notification Service",
            labels: ["com.apple.BarcodeSupport.BarcodeNotificationService"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops automatic QR code and barcode banner notifications from camera detections."
        ),
        DaemonGroup(
            name: "photos_imageconversionservice",
            title: "Disable Photo Conversion Service",
            labels: ["com.apple.photos.ImageConversionService"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background image transcoding and media format conversion."
        ),
        DaemonGroup(
            name: "photos_videoconversionservice",
            title: "Disable Video Conversion Service",
            labels: ["com.apple.photos.VideoConversionService"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background video transcoding and media format conversion."
        ),
        DaemonGroup(
            name: "quicklook_thumbnailsagent",
            title: "Disable Thumbnail Generation Service",
            labels: ["com.apple.quicklook.ThumbnailsAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops generating QuickLook preview thumbnails for documents and media."
        ),
        DaemonGroup(
            name: "healtheventsd",
            title: "Disable Health Events Daemon",
            labels: ["com.apple.healtheventsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background health event detection and alert evaluations."
        ),
        DaemonGroup(
            name: "webinspectord",
            title: "Disable Remote Web Inspector",
            labels: ["com.apple.webinspectord"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops remote WebKit inspection and debugging connections from Safari on Mac."
        ),
        DaemonGroup(
            name: "abdatabasedoctor",
            title: "Disable Address Book Doctor",
            labels: ["com.apple.ABDatabaseDoctor"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops periodic database optimization and checkup on local contacts."
        ),
        DaemonGroup(
            name: "asktod",
            title: "Disable Ask To Buy Daemon",
            labels: ["com.apple.asktod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background handling of Ask To Buy notifications and family approvals."
        ),
        DaemonGroup(
            name: "progressd",
            title: "Disable ClassKit Progress Daemon",
            labels: ["com.apple.progressd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops ClassKit tracking and syncing school and assignment progress."
        ),
        DaemonGroup(
            name: "storagedatad",
            title: "Disable Storage Breakdown Service",
            labels: ["com.apple.storagedatad"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background calculation of app storage and disk category breakdowns."
        ),
        DaemonGroup(
            name: "tzlinkd",
            title: "Disable Time Zone Database Linker",
            labels: ["com.apple.tzlinkd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background updates and linking of system timezone data."
        ),
        DaemonGroup(
            name: "businessservicesd",
            title: "Disable Apple Business Chat Service",
            labels: ["com.apple.businessservicesd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background sync of business icons and business messaging profiles."
        ),
        DaemonGroup(
            name: "carkitd",
            title: "Disable CarPlay Daemon",
            labels: ["com.apple.carkitd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts wireless and wired Apple CarPlay connection handling."
        ),
        DaemonGroup(
            name: "useractivityd",
            title: "Disable Handoff & Universal Clipboard",
            labels: ["com.apple.coreservices.useractivityd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Handoff activity broadcasting and Universal Clipboard sync between devices."
        ),
        DaemonGroup(
            name: "maps_destinationd",
            title: "Disable Maps Suggested Destinations",
            labels: ["com.apple.maps.destinationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops proactive destination predictions and suggested commute alerts."
        ),
        DaemonGroup(
            name: "nanobackupd",
            title: "Disable Apple Watch Backup Service",
            labels: ["com.apple.nanobackupd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background backups of paired Apple Watches."
        ),
        DaemonGroup(
            name: "passcodenagd",
            title: "Disable Passcode Policy Nag Daemon",
            labels: ["com.apple.managedconfiguration.passcodenagd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops periodic notifications prompting you to change or update passcodes."
        ),
        DaemonGroup(
            name: "safetycheckd",
            title: "Disable Safety Check Daemon",
            labels: ["com.apple.safetycheckd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background reviews and auditing of shared permissions and devices."
        ),
        DaemonGroup(
            name: "hearingaid_heard",
            title: "Disable Hearing Devices Daemon",
            labels: ["com.apple.accessibility.heard"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background audio routing and connection to MFi hearing aids."
        ),
        DaemonGroup(
            name: "cmfsyncagent",
            title: "Disable Blocked Contacts Sync",
            labels: ["com.apple.cmfsyncagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops syncing blocked phone numbers and message spam filters across devices."
        ),
        DaemonGroup(
            name: "agxgpu_raw_counter",
            title: "Disable AGX GPU Counters",
            labels: ["com.apple.AGXGPURawCounter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AGX GPU performance counter collection."
        ),
        DaemonGroup(
            name: "ak_diagnostic_extension",
            title: "Disable AuthKit Diagnostics",
            labels: ["com.apple.AKDiagnosticExtension"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops AuthKit diagnostic reports."
        ),
        DaemonGroup(
            name: "biomeagent",
            title: "Disable Biome Agent",
            labels: ["com.apple.BiomeAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background activity-reporting agent."
        ),
        DaemonGroup(
            name: "classkit_diagnostic_extension",
            title: "Disable ClassKit Diagnostics",
            labels: ["com.apple.ClassKitDiagnosticExtension"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops ClassKit diagnostic reports."
        ),
        DaemonGroup(
            name: "core_location_agent",
            title: "Disable Location Helper Agent",
            labels: ["com.apple.CoreLocationAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May affect location features that use this agent."
        ),
        DaemonGroup(
            name: "crash_housekeeping",
            title: "Disable Crash Cleanup",
            labels: ["com.apple.CrashHousekeeping"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops cleanup of old crash reports."
        ),
        DaemonGroup(
            name: "duet_expert_center",
            title: "Disable Activity Prediction Center",
            labels: ["com.apple.DuetExpertCenter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May change Siri suggestions and activity predictions."
        ),
        DaemonGroup(
            name: "dumppanic_accessory",
            title: "Disable Accessory Panic Dumps",
            labels: ["com.apple.DumpPanic.Accessory"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops accessory panic report dumps."
        ),
        DaemonGroup(
            name: "dumppanic_recoveryos",
            title: "Disable RecoveryOS Panic Dumps",
            labels: ["com.apple.DumpPanic.RecoveryOS"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops RecoveryOS panic report dumps."
        ),
        DaemonGroup(
            name: "gpu_raw_counter",
            title: "Disable GPU Raw Counters",
            labels: ["com.apple.GPURawCounter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops GPU performance counter collection."
        ),
        DaemonGroup(
            name: "maps_map_push_agent",
            title: "Disable Maps Push Agent",
            labels: ["com.apple.Maps.MapsMapPushAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Maps push updates from this agent."
        ),
        DaemonGroup(
            name: "problem_reporter",
            title: "Disable Problem Reporter",
            labels: ["com.apple.ProblemReporter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops automatic problem reports."
        ),
        DaemonGroup(
            name: "reportcrash_root",
            title: "Disable Root Crash Reporter",
            labels: ["com.apple.ReportCrash.Root"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops root-level crash reporting."
        ),
        DaemonGroup(
            name: "reportcrash_self",
            title: "Disable Self Crash Reporter",
            labels: ["com.apple.ReportCrash.Self"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops self crash reporting."
        ),
        DaemonGroup(
            name: "screentimeagent",
            title: "Disable Screen Time Agent",
            labels: ["com.apple.ScreenTimeAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts Screen Time tracking and limits."
        ),
        DaemonGroup(
            name: "spotlight_diagnostic",
            title: "Disable Spotlight Diagnostics",
            labels: ["com.apple.SpotlightDiagnostic"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Spotlight diagnostic reports."
        ),
        DaemonGroup(
            name: "submit_diag_info",
            title: "Disable Diagnostic Submission",
            labels: ["com.apple.SubmitDiagInfo"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops sending diagnostic information to Apple."
        ),
        DaemonGroup(
            name: "tv_provider_signin_helper",
            title: "Disable TV Provider Sign-In Helper",
            labels: ["com.apple.TVProviderSignInHelper"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops TV provider sign-in helper tasks."
        ),
        DaemonGroup(
            name: "taptoradar",
            title: "Disable Tap to Radar",
            labels: ["com.apple.TapToRadar"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops internal bug report prompts."
        ),
        DaemonGroup(
            name: "trace_harvest",
            title: "Disable Trace Harvesting",
            labels: ["com.apple.TraceHarvest"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting system traces."
        ),
        DaemonGroup(
            name: "adtrackingd",
            title: "Disable Ad Tracking",
            labels: ["com.apple.adtrackingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops app ad-tracking attribution."
        ),
        DaemonGroup(
            name: "aggregated",
            title: "Disable Aggregated Data",
            labels: ["com.apple.aggregated"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops aggregated data collection."
        ),
        DaemonGroup(
            name: "aggregated_addaily",
            title: "Disable Daily Aggregated Data",
            labels: ["com.apple.aggregated.addaily"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops daily aggregated data collection."
        ),
        DaemonGroup(
            name: "analyticsagent",
            title: "Disable Analytics Agent",
            labels: ["com.apple.analyticsagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops an analytics collection agent."
        ),
        DaemonGroup(
            name: "analyticsd_report",
            title: "Disable Analytics Report Upload",
            labels: ["com.apple.analyticsd.report"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops analytics report uploads."
        ),
        DaemonGroup(
            name: "analyticsd_upload",
            title: "Disable Analytics Upload",
            labels: ["com.apple.analyticsd.upload"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background analytics uploads."
        ),
        DaemonGroup(
            name: "and_daemon",
            title: "Disable Background Activity Daemon",
            labels: ["com.apple.and"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background activity daemon."
        ),
        DaemonGroup(
            name: "ap_adprivacyd",
            title: "Disable Ad Privacy Daemon",
            labels: ["com.apple.ap.adprivacyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops ad-privacy processing."
        ),
        DaemonGroup(
            name: "ap_adservicesd",
            title: "Disable Ad Services Daemon",
            labels: ["com.apple.ap.adservicesd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Apple ad services."
        ),
        DaemonGroup(
            name: "ap_promotedcontentd",
            title: "Disable Promoted Content Daemon",
            labels: ["com.apple.ap.promotedcontentd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops promoted content and ad features."
        ),
        DaemonGroup(
            name: "applessdstatistics",
            title: "Disable App Store Statistics",
            labels: ["com.apple.applessdstatistics"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops App Store usage statistics."
        ),
        DaemonGroup(
            name: "appstored",
            title: "Disable App Store Daemon",
            labels: ["com.apple.appstored"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts App Store updates and downloads."
        ),
        DaemonGroup(
            name: "asp_carry_log",
            title: "Disable ASP Carry Log",
            labels: ["com.apple.aspCarryLog"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Apple Support diagnostics log collection."
        ),
        DaemonGroup(
            name: "awdd",
            title: "Disable Wireless Analytics Daemon",
            labels: ["com.apple.awdd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops wireless analytics collection."
        ),
        DaemonGroup(
            name: "bosreporter",
            title: "Disable BOS Reporter",
            labels: ["com.apple.bosreporter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background diagnostic reporter."
        ),
        DaemonGroup(
            name: "boswatcher",
            title: "Disable BOS Watcher",
            labels: ["com.apple.boswatcher"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background diagnostic watcher."
        ),
        DaemonGroup(
            name: "contactsdonationagent_direct",
            title: "Disable Contacts Donation Agent",
            labels: ["com.apple.contactsdonationagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops contact suggestion donations."
        ),
        DaemonGroup(
            name: "contentlinkingd_direct",
            title: "Disable Content Linking Daemon",
            labels: ["com.apple.contentlinkingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops related content linking."
        ),
        DaemonGroup(
            name: "cplogd",
            title: "Disable Carrier Log Daemon",
            labels: ["com.apple.cplogd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops cellular carrier log collection."
        ),
        DaemonGroup(
            name: "cr4shedd",
            title: "Disable Crash Reporter Helper",
            labels: ["com.apple.cr4shedd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops extra crash report collection."
        ),
        DaemonGroup(
            name: "crashd",
            title: "Disable Crash Daemon",
            labels: ["com.apple.crashd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background crash report handling."
        ),
        DaemonGroup(
            name: "daily",
            title: "Disable Daily Data Collection",
            labels: ["com.apple.daily"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops daily background data collection."
        ),
        DaemonGroup(
            name: "devicecheckd",
            title: "Disable DeviceCheck Daemon",
            labels: ["com.apple.devicecheckd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "May affect DeviceCheck and app attestation."
        ),
        DaemonGroup(
            name: "dprivacyd",
            title: "Disable Data Privacy Daemon",
            labels: ["com.apple.dprivacyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops data privacy processing."
        ),
        DaemonGroup(
            name: "dt_fetchsymbolsd",
            title: "Disable Symbol Fetch Daemon",
            labels: ["com.apple.dt.fetchsymbolsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops fetching debug symbols."
        ),
        DaemonGroup(
            name: "familynotification",
            title: "Disable Family Notifications",
            labels: ["com.apple.familynotification"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops family notification delivery."
        ),
        DaemonGroup(
            name: "hangdetectiond",
            title: "Disable Hang Detection",
            labels: ["com.apple.hangdetectiond"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops detecting unresponsive apps."
        ),
        DaemonGroup(
            name: "helpd",
            title: "Disable Help Daemon",
            labels: ["com.apple.helpd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Spotlight help index updates."
        ),
        DaemonGroup(
            name: "homed",
            title: "Disable Home Daemon",
            labels: ["com.apple.homed"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts HomeKit accessory control."
        ),
        DaemonGroup(
            name: "homehubd",
            title: "Disable Home Hub Daemon",
            labels: ["com.apple.homehubd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts HomeKit hub features."
        ),
        DaemonGroup(
            name: "ios_diagnostics_d",
            title: "Disable iOS Diagnostics",
            labels: ["com.apple.iosdiagnosticsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops iOS diagnostics collection."
        ),
        DaemonGroup(
            name: "locationmenu",
            title: "Disable Location Menu Helper",
            labels: ["com.apple.locationmenu"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops the location menu helper."
        ),
        DaemonGroup(
            name: "maps_destinationd_legacy",
            title: "Disable Maps Destination Daemon",
            labels: ["com.apple.maps_destinationd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Maps suggested destination updates."
        ),
        DaemonGroup(
            name: "marco_agent",
            title: "Disable Marco Agent",
            labels: ["com.apple.marcoagent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background Spotlight helper."
        ),
        DaemonGroup(
            name: "milod",
            title: "Disable Milod Helper",
            labels: ["com.apple.milod"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a hidden background helper."
        ),
        DaemonGroup(
            name: "mobile_obliteration",
            title: "Disable Erase Daemon",
            labels: ["com.apple.mobile.obliteration"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops remote erase support."
        ),
        DaemonGroup(
            name: "mobile_storage_mounter",
            title: "Disable Storage Mounter",
            labels: ["com.apple.mobile.storage_mounter"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops mounting storage images; may break updates."
        ),
        DaemonGroup(
            name: "mobile_storage_mounter_proxy",
            title: "Disable Storage Mounter Proxy",
            labels: ["com.apple.mobile.storage_mounter_proxy"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops storage mounting proxy tasks."
        ),
        DaemonGroup(
            name: "nand_aspcarry",
            title: "Disable NAND Carry Log",
            labels: ["com.apple.nand.aspcarry"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops NAND diagnostics log collection."
        ),
        DaemonGroup(
            name: "navd",
            title: "Disable Navigation Daemon",
            labels: ["com.apple.navd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background navigation updates."
        ),
        DaemonGroup(
            name: "nearby_d",
            title: "Disable Nearby Daemon",
            labels: ["com.apple.nearbyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops nearby device discovery."
        ),
        DaemonGroup(
            name: "newsyslog",
            title: "Disable System Log Rotation",
            labels: ["com.apple.newsyslog"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops system log rotation."
        ),
        DaemonGroup(
            name: "osanalytics_agent",
            title: "Disable OS Analytics Agent",
            labels: ["com.apple.osanalytics.OsAnalyticsAgent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops OS analytics collection."
        ),
        DaemonGroup(
            name: "osanalytics_osanalyticshelper",
            title: "Disable OS Analytics Helper",
            labels: ["com.apple.osanalytics.osanalyticshelper"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops OS analytics helper tasks."
        ),
        DaemonGroup(
            name: "osanalytics_osanalyticshelper_agent",
            title: "Disable OS Analytics Helper Agent",
            labels: ["com.apple.osanalytics.osanalyticshelper.agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops OS analytics helper agent tasks."
        ),
        DaemonGroup(
            name: "osanalyticshelper",
            title: "Disable Analytics Helper",
            labels: ["com.apple.osanalyticshelper"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops an analytics helper."
        ),
        DaemonGroup(
            name: "perfdiags_selfenabled",
            title: "Disable Performance Diagnostics",
            labels: ["com.apple.perfdiagsselfenabled"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops performance diagnostics collection."
        ),
        DaemonGroup(
            name: "pfd",
            title: "Disable Power Failure Diagnostics",
            labels: ["com.apple.pfd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops power-failure diagnostics."
        ),
        DaemonGroup(
            name: "photosfaced_direct",
            title: "Disable Photos Face Daemon",
            labels: ["com.apple.photosfaced"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Photos face analysis helper."
        ),
        DaemonGroup(
            name: "powerlog",
            title: "Disable Power Log",
            labels: ["com.apple.powerlog"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops power logging."
        ),
        DaemonGroup(
            name: "powerlog_helper_d",
            title: "Disable Power Log Helper",
            labels: ["com.apple.powerlogHelperd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops power log helper collection."
        ),
        DaemonGroup(
            name: "powerlogd",
            title: "Disable Power Log Daemon",
            labels: ["com.apple.powerlogd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops power log collection."
        ),
        DaemonGroup(
            name: "problem_reporter_d",
            title: "Disable Problem Reporter Daemon",
            labels: ["com.apple.problemreporterd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background problem reports."
        ),
        DaemonGroup(
            name: "rapportd",
            title: "Disable Rapport Daemon",
            labels: ["com.apple.rapportd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts Continuity and nearby device features."
        ),
        DaemonGroup(
            name: "reportd",
            title: "Disable Reporting Daemon",
            labels: ["com.apple.reportd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background report collection."
        ),
        DaemonGroup(
            name: "routine_d",
            title: "Disable Routine Daemon",
            labels: ["com.apple.routined"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops location routine and frequent-location tracking."
        ),
        DaemonGroup(
            name: "screentimed",
            title: "Disable Screen Time Daemon",
            labels: ["com.apple.screentimed"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts Screen Time tracking and limits."
        ),
        DaemonGroup(
            name: "sharingd",
            title: "Disable Sharing Daemon",
            labels: ["com.apple.sharingd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts AirDrop and Continuity sharing."
        ),
        DaemonGroup(
            name: "sharktrace",
            title: "Disable Shark Trace",
            labels: ["com.apple.sharktrace"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops background trace collection."
        ),
        DaemonGroup(
            name: "siri_actions_d",
            title: "Disable Siri Actions",
            labels: ["com.apple.siriactionsd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Siri action suggestions."
        ),
        DaemonGroup(
            name: "spindump_agent",
            title: "Disable Spin Dump Agent",
            labels: ["com.apple.spindump_agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops automatic hang dumps."
        ),
        DaemonGroup(
            name: "symptomsd_diag_agent",
            title: "Disable Symptoms Diagnostic Agent",
            labels: ["com.apple.symptomsd-diag.agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops network diagnostic agent reports."
        ),
        DaemonGroup(
            name: "symptomsd_distributed",
            title: "Disable Symptoms Distributed",
            labels: ["com.apple.symptomsd.distributed"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops distributed network health checks."
        ),
        DaemonGroup(
            name: "symptomsd_distributed_agent",
            title: "Disable Symptoms Distributed Agent",
            labels: ["com.apple.symptomsd.distributed-agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops distributed network health agent reports."
        ),
        DaemonGroup(
            name: "symptomsd_helper",
            title: "Disable Symptoms Helper",
            labels: ["com.apple.symptomsd.helper"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops network health helper tasks."
        ),
        DaemonGroup(
            name: "sysdiagnose_agent",
            title: "Disable Sysdiagnose Agent",
            labels: ["com.apple.sysdiagnose_agent"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops automatic system diagnostics."
        ),
        DaemonGroup(
            name: "tailspin",
            title: "Disable Tailspin Tracer",
            labels: ["com.apple.tailspin"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops collecting system traces."
        ),
        DaemonGroup(
            name: "terminusd",
            title: "Disable Terminus Daemon",
            labels: ["com.apple.terminusd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops a background system service."
        ),
        DaemonGroup(
            name: "triald_system",
            title: "Disable System Trial Daemon",
            labels: ["com.apple.triald.system"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops system feature trial checks."
        ),
        DaemonGroup(
            name: "usbc_telemetry_d",
            title: "Disable USB-C Telemetry",
            labels: ["com.apple.usbctelemetryd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops USB-C telemetry collection."
        ),
        DaemonGroup(
            name: "userreportd",
            title: "Disable User Report Daemon",
            labels: ["com.apple.userreportd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops user report collection."
        ),
        DaemonGroup(
            name: "uwbd",
            title: "Disable Ultra Wideband Daemon",
            labels: ["com.apple.uwbd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts Ultra Wideband features."
        ),
        DaemonGroup(
            name: "vibrationmanagerd",
            title: "Disable Vibration Manager",
            labels: ["com.apple.vibrationmanagerd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts haptic feedback."
        ),
        DaemonGroup(
            name: "webprivacyd",
            title: "Disable Web Privacy Daemon",
            labels: ["com.apple.webprivacyd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops WebKit privacy reporting."
        ),
        DaemonGroup(
            name: "wifi_p2p_d",
            title: "Disable Wi-Fi Peer-to-Peer Daemon",
            labels: ["com.apple.wifip2pd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts AirDrop, AirPlay and peer Wi-Fi."
        ),
        DaemonGroup(
            name: "wifi_report_d",
            title: "Disable Wi-Fi Report Daemon",
            labels: ["com.apple.wifireportd"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops Wi-Fi troubleshooting reports."
        ),
        DaemonGroup(
            name: "thermalmonitord",
            title: "Disable Temperature Monitoring",
            labels: ["com.apple.thermalmonitord"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Disrupts temperature monitoring; can cause instability."
        ),
        DaemonGroup(
            name: "ATWAKEUP",
            title: "Disable ATWAKEUP Helper",
            labels: ["com.apple.atc.atwakeup"],
            section: .disable,
            isRecommended: false,
            showsSwitch: true,
            information: "Reported to cause repeated interface restarts with AirPods when disabled."
        ),
        DaemonGroup(
            name: "UsageTrackingAgent",
            title: "Disable App Usage Reports",
            labels: ["com.apple.UsageTrackingAgent"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops app-usage reports; existing Screen Time restrictions can remain. Disabling it can also stop Screen Time from recording local usage."
        ),
        DaemonGroup(
            name: "AppleAds",
            title: "Disable Apple Ad Services",
            labels: ["com.apple.promotedcontentd", "com.apple.adprivacyd", "com.apple.adservicesd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops several Apple ad and ad-privacy helpers."
        ),
        DaemonGroup(
            name: "Feedback",
            title: "Disable Feedback Background Tasks",
            labels: ["com.apple.feedbackd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops Feedback Assistant completing background work."
        ),
        DaemonGroup(
            name: "SettingsStats",
            title: "Disable Settings Usage Reports",
            labels: ["com.apple.settings-statsd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting reports about how Settings is used."
        ),
        DaemonGroup(
            name: "WifiAnalytics",
            title: "Disable Wi-Fi Usage Reports",
            labels: ["com.apple.wifianalyticsd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting Wi-Fi usage and connection reports."
        ),
        DaemonGroup(
            name: "AnalyticsHelper",
            title: "Disable System Usage Reports",
            labels: ["com.apple.analyticsd", "com.apple.analyticsd.admin", "com.apple.analyticsd.events"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops the listed system usage-report services."
        ),
        DaemonGroup(
            name: "AudioAnalytics",
            title: "Disable Audio Problem Reports",
            labels: ["com.apple.audioanalyticsd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting audio troubleshooting reports."
        ),
        DaemonGroup(
            name: "EcosystemAnalytics",
            title: "Disable Cross-Device Usage Reports",
            labels: ["com.apple.ecosystemanalyticsd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting reports about activity across Apple devices."
        ),
        DaemonGroup(
            name: "CallAnalytics",
            title: "Disable Call Quality Reports",
            labels: ["com.apple.rtcreportingd"],
            section: .analytics,
            isRecommended: false,
            showsSwitch: true,
            information: "Stops call-quality troubleshooting reports."
        ),
        DaemonGroup(
            name: "Metrics",
            title: "Disable System Measurement Reports",
            labels: ["com.apple.metricsd"],
            section: .analytics,
            isRecommended: true,
            showsSwitch: true,
            information: "Stops collecting system measurements used for troubleshooting."
        ),
    ]

    /// The one-tap "Recommended" set: pure analytics, tracking and
    /// logging, nothing boot-critical.  Upstream's comment on
    /// `RECOMMENDED_ANALYTICS` says the same.
    static let recommended: [DaemonGroup] = all.filter(\.isRecommended)

    static let byName: [String: DaemonGroup] =
        Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })

    /// Every launchd label the reference will let a preset carry.  Mirrors
    /// `INTERFACE_KEYS`: a label outside this set must never reach the
    /// plist, because disabling those daemons broke whole apps on 26.5.
    static let allowedKeys: Set<String> = [
        "com.apple.ABDatabaseDoctor",
        "com.apple.AGXGPURawCounter",
        "com.apple.AKDiagnosticExtension",
        "com.apple.AppInstallationMetrics",
        "com.apple.AssetCacheLocatorService",
        "com.apple.BarcodeSupport.BarcodeNotificationService",
        "com.apple.BiomeAgent",
        "com.apple.ClassKitDiagnosticExtension",
        "com.apple.CoreLocationAgent",
        "com.apple.CrashHousekeeping",
        "com.apple.DuetExpertCenter",
        "com.apple.DuetHeuristic-BM",
        "com.apple.DuetHeuristic-BM.Baseband",
        "com.apple.DumpBasebandCrash",
        "com.apple.DumpPanic",
        "com.apple.DumpPanic.Accessory",
        "com.apple.DumpPanic.RecoveryOS",
        "com.apple.FileProvider",
        "com.apple.GPURawCounter",
        "com.apple.GenerativeFunctions.agentstored",
        "com.apple.Maps.MapsMapPushAgent",
        "com.apple.Maps.geocorrectiond",
        "com.apple.Maps.mapspushd",
        "com.apple.MobileInternetSharing",
        "com.apple.OTACrashCopier",
        "com.apple.OTATaskingAgent",
        "com.apple.PointerUI.pointeruid",
        "com.apple.ProblemReporter",
        "com.apple.ProxiedCrashCopier",
        "com.apple.ProxiedCrashCopier.ProxyingDevice",
        "com.apple.ReportCrash",
        "com.apple.ReportCrash.Jetsam",
        "com.apple.ReportCrash.Root",
        "com.apple.ReportCrash.Self",
        "com.apple.ReportMemoryException",
        "com.apple.ReportSystemMemory",
        "com.apple.Safari.History",
        "com.apple.Safari.SafeBrowsing.Service",
        "com.apple.ScreenTimeAgent",
        "com.apple.SpotlightDiagnostic",
        "com.apple.StatisticalDiagnosticService",
        "com.apple.SubmitDiagInfo",
        "com.apple.TVProviderSignInHelper",
        "com.apple.TapToRadar",
        "com.apple.TraceHarvest",
        "com.apple.UsageTrackingAgent",
        "com.apple.accessibility.axAuditDaemon.deviceservice",
        "com.apple.accessibility.axremoted",
        "com.apple.accessibility.heard",
        "com.apple.accessibility.motiontrackingd",
        "com.apple.accessoryupdaterd",
        "com.apple.activityawardsd",
        "com.apple.activitysharingd",
        "com.apple.adprivacyd",
        "com.apple.adservicesd",
        "com.apple.adtrackingd",
        "com.apple.aggregated",
        "com.apple.aggregated.addaily",
        "com.apple.airplay",
        "com.apple.amsondevicestoraged",
        "com.apple.analyticsagent",
        "com.apple.analyticsd",
        "com.apple.analyticsd.admin",
        "com.apple.analyticsd.events",
        "com.apple.analyticsd.report",
        "com.apple.analyticsd.upload",
        "com.apple.and",
        "com.apple.announced",
        "com.apple.anomalydetectiond",
        "com.apple.ap.adprivacyd",
        "com.apple.ap.adservicesd",
        "com.apple.ap.promotedcontentd",
        "com.apple.applessdstatistics",
        "com.apple.appmanagedfeaturesd",
        "com.apple.appprotectiond",
        "com.apple.appstorecomponentsd",
        "com.apple.appstored",
        "com.apple.asktod",
        "com.apple.aslmanager",
        "com.apple.aspCarryLog",
        "com.apple.assistant_service",
        "com.apple.assistantd",
        "com.apple.assistivetouchd",
        "com.apple.atc.atwakeup",
        "com.apple.attributionkitd",
        "com.apple.audioanalyticsd",
        "com.apple.avatarsd",
        "com.apple.awdd",
        "com.apple.batteryintelligenced",
        "com.apple.betaenrollmentd",
        "com.apple.biomed",
        "com.apple.biomesyncd",
        "com.apple.bookassetd",
        "com.apple.bookdatastored",
        "com.apple.bosreporter",
        "com.apple.boswatcher",
        "com.apple.businessservicesd",
        "com.apple.calaccessd",
        "com.apple.callhistoryd",
        "com.apple.callintelligenced",
        "com.apple.callverificationd",
        "com.apple.cameraispd",
        "com.apple.carkitd",
        "com.apple.chronod",
        "com.apple.ckdiscretionaryd",
        "com.apple.cksharingmanagementd",
        "com.apple.clocksyncd",
        "com.apple.cloudphotod",
        "com.apple.cloudsettingssyncagent",
        "com.apple.cloudtelemetryd",
        "com.apple.cmfsyncagent",
        "com.apple.contacts.donation-agent",
        "com.apple.contacts.postersyncd",
        "com.apple.contactsd",
        "com.apple.contactsdonationagent",
        "com.apple.contentlinkingd",
        "com.apple.coreduetd",
        "com.apple.coreservices.useractivityd",
        "com.apple.corespotlightservice",
        "com.apple.coresymbolicationd",
        "com.apple.cplogd",
        "com.apple.cr4shedd",
        "com.apple.crash_mover",
        "com.apple.crashd",
        "com.apple.crashreportcopymobile",
        "com.apple.daily",
        "com.apple.dataaccess.dataaccessd",
        "com.apple.deferredmediad",
        "com.apple.devicecheckd",
        "com.apple.diagnosticd",
        "com.apple.diagnosticextensionsd",
        "com.apple.diagnosticscheckupd",
        "com.apple.diagnosticservicesd",
        "com.apple.diagnosticspushd",
        "com.apple.donotdisturbd",
        "com.apple.dprivacyd",
        "com.apple.dt.fetchsymbolsd",
        "com.apple.dt.previewsd",
        "com.apple.duetexpertd",
        "com.apple.ecosystemanalyticsd",
        "com.apple.eligibilityd",
        "com.apple.enhancedloggingd",
        "com.apple.exchangesyncd",
        "com.apple.facemetricsd",
        "com.apple.familycircled",
        "com.apple.familynotification",
        "com.apple.familynotificationd",
        "com.apple.featureaccessd",
        "com.apple.feedbackd",
        "com.apple.filederivatived",
        "com.apple.fitnessintelligenced",
        "com.apple.followupd",
        "com.apple.fpassetmanagerd",
        "com.apple.gamed",
        "com.apple.gamekitservice",
        "com.apple.gamepolicyd",
        "com.apple.gamesaved",
        "com.apple.geoanalyticsd",
        "com.apple.geod",
        "com.apple.hangdetectiond",
        "com.apple.hangreporter",
        "com.apple.hangtelemetryd",
        "com.apple.hangtracerd",
        "com.apple.healthd",
        "com.apple.healtheventsd",
        "com.apple.helpd",
        "com.apple.homed",
        "com.apple.homeenergyd",
        "com.apple.homeeventsd",
        "com.apple.homehubd",
        "com.apple.hybridsearchd",
        "com.apple.icloudmailagent",
        "com.apple.icloudsubscriptionoptimizerd",
        "com.apple.iconservices.iconservicesagent",
        "com.apple.imageplaygroundd",
        "com.apple.inboxupdaterd",
        "com.apple.inputanalyticsd",
        "com.apple.insightd",
        "com.apple.intelligencetasksd",
        "com.apple.iosdiagnosticsd",
        "com.apple.itunescloudd",
        "com.apple.jetpackassetd",
        "com.apple.keychainsharingmessagingd",
        "com.apple.libsqlite3.dbtelemetryd",
        "com.apple.liveactivitiesd",
        "com.apple.locationaccessstored",
        "com.apple.locationd",
        "com.apple.locationmenu",
        "com.apple.locationpushd",
        "com.apple.logd",
        "com.apple.logd.admin",
        "com.apple.logd.events",
        "com.apple.logd.watchdog",
        "com.apple.logd_helper",
        "com.apple.logd_reporter",
        "com.apple.logd_reporter.report_statistics",
        "com.apple.managedconfiguration.passcodenagd",
        "com.apple.maps.destinationd",
        "com.apple.maps_destinationd",
        "com.apple.marcoagent",
        "com.apple.mediaartworkd",
        "com.apple.medialibraryd",
        "com.apple.mediaplaybackd",
        "com.apple.mediaremoted",
        "com.apple.mediasetupd",
        "com.apple.mediastream.mstreamd",
        "com.apple.messagesescrowd",
        "com.apple.metrickitd",
        "com.apple.metricsd",
        "com.apple.milod",
        "com.apple.mlhostd",
        "com.apple.mobile.NRDUpdated",
        "com.apple.mobile.obliteration",
        "com.apple.mobile.softwareupdated",
        "com.apple.mobile.storage_mounter",
        "com.apple.mobile.storage_mounter_proxy",
        "com.apple.mocksynclocationd",
        "com.apple.modelmanagerd",
        "com.apple.nand.aspcarry",
        "com.apple.nanobackupd",
        "com.apple.naturallanguaged",
        "com.apple.navd",
        "com.apple.nearbyd",
        "com.apple.newsd",
        "com.apple.newsyslog",
        "com.apple.osanalytics.OsAnalyticsAgent",
        "com.apple.osanalytics.osanalyticshelper",
        "com.apple.osanalytics.osanalyticshelper.agent",
        "com.apple.osanalyticshelper",
        "com.apple.ospredictiond",
        "com.apple.parsec-fbf",
        "com.apple.parsecd",
        "com.apple.passd",
        "com.apple.perfdiagsselfenabled",
        "com.apple.pfd",
        "com.apple.photoanalysisd",
        "com.apple.photos.ImageConversionService",
        "com.apple.photos.VideoConversionService",
        "com.apple.photosface",
        "com.apple.photosfaced",
        "com.apple.pluginkit.pkreporter",
        "com.apple.powerdatad",
        "com.apple.powerexceptionsd",
        "com.apple.powerexperienced",
        "com.apple.powerlog",
        "com.apple.powerlogHelperd",
        "com.apple.powerlogd",
        "com.apple.printd",
        "com.apple.privacyaccountingd",
        "com.apple.proactiveeventtrackerd",
        "com.apple.problemreporterd",
        "com.apple.progressd",
        "com.apple.promotedcontentd",
        "com.apple.proximitycontrold",
        "com.apple.quicklook.ThumbnailsAgent",
        "com.apple.racoon",
        "com.apple.rapportd",
        "com.apple.recentsd",
        "com.apple.relatived",
        "com.apple.reminderd",
        "com.apple.remoteappintentsd",
        "com.apple.replicatord",
        "com.apple.reportd",
        "com.apple.reversetemplated",
        "com.apple.riskdatad",
        "com.apple.routined",
        "com.apple.rtcreportingd",
        "com.apple.safarifetcherd",
        "com.apple.safetyalertsd",
        "com.apple.safetycheckd",
        "com.apple.screentimed",
        "com.apple.searchd",
        "com.apple.securityuploadd",
        "com.apple.sensorkitd",
        "com.apple.settings-statsd",
        "com.apple.sharereportingd",
        "com.apple.sharingd",
        "com.apple.sharktrace",
        "com.apple.shazamd",
        "com.apple.shazameventsd",
        "com.apple.sidecarcore",
        "com.apple.signpost.signpost_reporter",
        "com.apple.siriactionsd",
        "com.apple.sociald",
        "com.apple.softwareupdateservicesd",
        "com.apple.soundanalysisd",
        "com.apple.speechmodeltrainingd",
        "com.apple.speechrecognition",
        "com.apple.spindump",
        "com.apple.spindump_agent",
        "com.apple.sportsd",
        "com.apple.spotlight.IndexAgent",
        "com.apple.spotlightknowledged",
        "com.apple.spotlightknowledged.updater",
        "com.apple.stickersd",
        "com.apple.storagedatad",
        "com.apple.storekitd",
        "com.apple.swiftuitracingsupport.xpc",
        "com.apple.symptomsd",
        "com.apple.symptomsd-app",
        "com.apple.symptomsd-darwin",
        "com.apple.symptomsd-diag",
        "com.apple.symptomsd-diag.agent",
        "com.apple.symptomsd.distributed",
        "com.apple.symptomsd.distributed-agent",
        "com.apple.symptomsd.helper",
        "com.apple.synapse.contentlinkingd",
        "com.apple.syncdefaultsd",
        "com.apple.sysdiagnose",
        "com.apple.sysdiagnose.darwinos",
        "com.apple.sysdiagnose_agent",
        "com.apple.sysdiagnose_helper",
        "com.apple.syslogd",
        "com.apple.system.logger",
        "com.apple.tailspin",
        "com.apple.tailspind",
        "com.apple.terminusd",
        "com.apple.textcomposerd",
        "com.apple.textcontextd",
        "com.apple.textunderstandingd",
        "com.apple.thermalmonitord",
        "com.apple.tipsd",
        "com.apple.triald",
        "com.apple.triald.system",
        "com.apple.tzlinkd",
        "com.apple.uikit.eyedropperd",
        "com.apple.usbctelemetryd",
        "com.apple.userreportd",
        "com.apple.uwbd",
        "com.apple.vibrationmanagerd",
        "com.apple.videosubscriptionsd",
        "com.apple.visioncompaniond",
        "com.apple.visualintelligenced",
        "com.apple.voicebankingd",
        "com.apple.voiced",
        "com.apple.voicememod",
        "com.apple.wapic",
        "com.apple.watchlistd",
        "com.apple.wcd",
        "com.apple.webbookmarksd",
        "com.apple.webinspectord",
        "com.apple.webkit.adattributiond",
        "com.apple.webkit.webpushd",
        "com.apple.webprivacyd",
        "com.apple.wifi.wapic",
        "com.apple.wifianalyticsd",
        "com.apple.wifilogd",
        "com.apple.wifip2pd",
        "com.apple.wifireportd",
        "com.apple.wifivelocityd",
        "com.apple.wirelessdiagnostics",
        "com.apple.wirelessinsightsd",
    ]

    /// `DANGEROUS_KEYS` upstream, which is empty by design: entries are
    /// deleted from the reference rather than blocked at runtime.  Kept so a
    /// future upstream entry shows up as a diff instead of silently
    /// becoming writable.
    static let dangerousKeys: Set<String> = [
    ]

    /// `TweakID.ClearScreenTimeAgentPlist`: a `NullifyFileTweak`, i.e. a
    /// valid empty plist written over the plist rather than a serialised
    /// dict (`plistlib.dumps({})`; zero bytes would be a truncated plist).
    static let screenTime = DaemonNullify(
        id: "ClearScreenTimeAgentPlist",
        title: "Disable Screen Time Agent",
        path: "/var/mobile/Library/Preferences/com.apple.ScreenTimeAgent.plist"
    )
}

/// A file the port overwrites with zero bytes rather than serialising.
struct DaemonNullify: Sendable {
    let id: String
    let title: String
    let path: String
}

extension TweakCatalog {
    /// The daemon groups as tweak specs, so Apply, autosave and preset
    /// import all work on them unchanged.
    ///
    /// `multiValues` carries the group's labels mapped to `false`: a group is
    /// "on" when the user wants it disabled, and the compiler writes the
    /// labels of every on-group into the launchd `disabled.plist`.
    static let daemonSpecs: [TweakSpec] = DaemonGroups.all.map { group in
        TweakSpec(
            id: "Daemon.\(group.name)",
            section: .daemons,
            title: group.title,
            location: .disabledDaemons,
            key: "",
            value: .bool(false),
            kind: .toggle,
            minValue: 0.0,
            maxValue: 1.0,
            step: 1.0,
            minVersion: nil,
            maxVersion: nil,
            iphoneOnly: false,
            ipadOnly: false,
            disabled: false,
            detail: group.information ?? (group.labels.count == 1
                ? String(localized: "Disables 1 launchd daemon: \(group.labels.joined(separator: ", ")).")
                : String(localized: "Disables \(group.labels.count) launchd daemons: \(group.labels.joined(separator: ", ")).")),
            multiValues: Dictionary(
                uniqueKeysWithValues: group.labels.map { ($0, TweakValue.bool(false)) }
            )
        )
    }

    /// The ScreenTime nullify, which is not a daemon group and so has no
    /// `multiValues`: it truncates a file instead of writing a dict.
    static let screenTimeSpec = TweakSpec(
        id: "\(DaemonGroups.screenTime.id)",
        section: .daemons,
        title: "\(DaemonGroups.screenTime.title)",
        location: .screentime,
        key: "",
        value: .bool(false),
        kind: .toggle,
        minValue: 0.0,
        maxValue: 1.0,
        step: 1.0,
        minVersion: nil,
        maxVersion: nil,
        iphoneOnly: false,
        ipadOnly: false,
        disabled: false,
        detail: String(localized: "Writes an empty plist over \(DaemonGroups.screenTime.path)."),
        multiValues: nil
    )
}
