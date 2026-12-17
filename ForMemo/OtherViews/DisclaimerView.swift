import SwiftUI

struct DisclaimerView: View {
    @Environment(\.dismiss) private var dismiss

    let disclaimer_title = String(localized: "Disclaimer")
    let disclaimer_button = String(localized: "View Disclaimer")

    let disclaimer_text = String(localized: """
DISCLAIMER AND TERMS OF USE

The \(appName) app ("ForMemo" or the "App") is an independent personal software project developed and distributed by an individual in a private capacity. The App is provided free of charge and does not include advertising, subscriptions, in-app purchases, donations, or other payment mechanisms. It is intended as a general-purpose tool for personal organization and information management.

This Disclaimer describes important conditions and limitations relating to the use of the App. It must be read together with the App's Privacy Policy and the applicable terms of the Apple platform. It is governed by the law applicable to the user and the circumstances of use. Nothing in this Disclaimer excludes, restricts, or waives any mandatory right, protection, remedy, or liability that cannot lawfully be excluded, restricted, or waived.

1. PERSONAL AND NON-COMMERCIAL PROJECT

ForMemo is developed and distributed as an independent personal, non-commercial project. The developer does not operate a proprietary ForMemo server, user-account service, or backend intended to collect or store users' app content.

App information is stored on the user's device and, if the user enables the relevant feature, may be synchronized through the user's personal iCloud account using Apple services. The developer has no autonomous remote access to the content stored in the App or in users' personal iCloud accounts, does not receive copies of that content through a developer-operated service, and does not intend to obtain such access.

The developer may receive information only when a user voluntarily sends it directly, for example by email or by sharing a diagnostic report. The scope of any such information is limited to the material actually sent by the user.

The free and non-commercial nature of the project does not, by itself, exclude obligations or liability imposed by applicable law.

2. PURPOSE AND GENERAL NATURE OF THE APP

The App provides general-purpose tools for managing tasks, notes, reminders, alarms, recurring activities, checklists, documents, attachments, loyalty cards, tickets, stored credentials, and other personal information.

The App is not a substitute for professional services, official records, independent verification, qualified advice, certified systems, or appropriate safety procedures. Information, calculations, schedules, search results, and other outputs may be incomplete, inaccurate, delayed, unavailable, or affected by technical limitations. No particular result or uninterrupted operation is promised, subject to mandatory legal obligations.

3. USER RESPONSIBILITIES AND DEVICE SECURITY

You are responsible for the information you enter, the decisions you make based on information displayed by the App, and the way you use the App. You should check that information is accurate and suitable for its intended purpose, keep your device and operating system appropriately secured, protect your Apple Account and device passcode, manage permissions carefully, and maintain independent backups of important information.

You are responsible for safeguarding exported files, backup passwords, and credentials or sensitive information that you choose to store, export, or share. You should avoid sending passwords, access codes, personal content, or other unnecessary information in support requests or diagnostic reports.

This section does not transfer to you any responsibility that applicable law places on the developer, nor does it exclude or limit any mandatory right or remedy.

4. NOTIFICATIONS, ALARMS, BADGES, AND REMINDERS

ForMemo provides notifications, alarms, app icon badges, reminders, recurring schedules, countdowns, snooze functions, and related scheduling features. These features depend on operating-system services and may be affected by device configuration, permissions, notification and alarm settings, Focus modes, power and battery management, device availability, operating-system behavior, and other technical circumstances.

A notification or alarm may therefore be delayed, suppressed, changed, duplicated, or not delivered. App icon badges and scheduling behavior may also be affected by operating-system settings and limitations. The App cannot guarantee delivery at a particular time or successful execution in every circumstance.

Do not rely exclusively on ForMemo for emergencies, safety-critical activities, medication or health monitoring, security, supervision of people or animals, legal deadlines, or any other matter requiring guaranteed or time-critical notification or intervention. Use appropriate dedicated and, where required, certified systems.

5. LOCATION-BASED REMINDERS AND MAPS

Location-based reminders and map features depend on device permissions, positioning technologies, Apple location services, network availability, and information supplied by external services. Location information, search results, routes, and nearby places may be inaccurate, incomplete, delayed, or unavailable. A location reminder may not trigger at the expected place or time.

Routes and travel information may not reflect current road conditions, closures, restrictions, or other relevant circumstances. Always verify important information independently and follow applicable signs, traffic rules, and safety instructions.

ForMemo does not provide weather forecasts and does not send location coordinates to external weather providers for that purpose. Other location-based features may still use Apple location services as described in the Privacy Policy.

6. SIRI AND VOICE FEATURES

Siri Shortcuts, voice commands, and related integrations depend on Apple services, operating-system features, device configuration, language support, and permissions. Voice recognition and interpretation may be inaccurate, incomplete, unavailable, or affected by environmental conditions. The App cannot guarantee that voice commands will always be recognized or carried out as intended.

7. LOYALTY CARDS, TICKETS, BARCODES, AND QR CODES

Loyalty cards, tickets, logos, barcode information, QR codes, generated codes, scanned codes, and related images are stored or displayed for convenience. Their validity, accuracy, readability, acceptance, and compatibility with issuers, stores, scanners, ticketing systems, payment systems, or other services are not guaranteed.

ForMemo does not issue, authenticate, or validate the underlying cards or tickets. You are responsible for checking that the stored information is valid and accepted by the relevant issuer or service.

8. VAULT AND STORED INFORMATION

The Vault allows you to store supported information such as usernames, email addresses, passwords, websites, PIN codes, OTP secrets, notes, tags, favorites, custom secrets, and password-expiration details. A Vault item may contain multiple custom secrets with labels defined by you.

Password values, PIN codes, OTP secrets, and custom secret values stored in the Vault are encrypted using AES-GCM. Descriptive information, including titles, categories, usernames, email addresses, websites, notes, and tags, is not encrypted by this specific Vault encryption. You should not assume that every field associated with a Vault item is encrypted.

Encryption reduces certain risks but cannot guarantee absolute security. The security of stored information also depends on device security, operating-system protections, access controls, backups, and the absence of malware or unauthorized device modifications. Rooted, jailbroken, compromised, or otherwise insecure devices may expose information to additional risks.

9. DEVICE AUTHENTICATION AND BIOMETRICS

Access to the Vault may use Face ID, Touch ID, the device passcode, or other authentication mechanisms provided by the operating system. Individual Vault items may optionally require biometric authentication even after the Vault has been unlocked.

Biometric authentication is performed through supported device hardware and the operating system. The App does not receive, store, or transmit biometric information. Availability and operation depend on the device, operating-system support, and user settings. You should maintain an appropriate device passcode and review the authentication settings configured on your device.

10. PASSWORD GENERATOR, CLIPBOARD, AND AUTOFILL

Password generation, password visibility controls, automatic Vault locking, clipboard auto-clearing, and AutoFill are provided to assist with password management. Generated passwords are created locally on the device. You are responsible for choosing appropriate passwords and ensuring that they meet the requirements of the services where they are used.

Clipboard contents may remain available temporarily according to operating-system behavior until cleared automatically or manually. The App cannot guarantee that clipboard contents will be cleared at a particular time or that other applications will not access clipboard data where the operating system permits such access.

AutoFill depends on Apple Password AutoFill services, system configuration, supported applications and websites, and operating-system capabilities. Compatibility and correct operation cannot be guaranteed for every application, website, or service.

11. DATA STORAGE, ICLOUD, AND THIRD-PARTY SERVICES

App information is stored locally on the user's device and, when iCloud synchronization is enabled and available, may be synchronized through the user's personal iCloud account using Apple services.

The developer does not operate a separate ForMemo account service or proprietary backend for collecting and storing users' app content. The developer has no autonomous remote access to personal content stored on users' devices or in their personal iCloud accounts and does not receive copies of that content through a developer-operated service.

The developer may receive information that a user voluntarily sends directly, including support emails, diagnostic reports, screenshots, or other attachments. Such material may contain information selected by the user. Users should review it before sending and avoid including credentials or unrelated personal content.

iCloud storage and synchronization are provided by Apple and are subject to Apple's services, terms, availability, settings, and privacy practices. Other features may rely on Apple technologies or services, including Apple Maps, location services, Siri, biometric authentication, Password AutoFill, and operating-system notification services.

The handling of information by Apple or another independent provider is governed by that provider's applicable terms and privacy practices. Further information about the App's data practices and the services it uses is provided in the Privacy Policy.

12. BACKUPS, RESTORE, IMPORT, AND EXPORT

ForMemo provides backup, restore, import, and export functions for supported data. Depending on the selected options and the App version, a backup may include tasks, notes, reminders, recurrence rules, attachments, loyalty cards, tickets, documents, checklists, Vault items, application settings, and other supported information.

You are responsible for creating backups regularly, keeping independent copies in a secure location separate from the App and, where appropriate, from the device, and checking that backup files are available and usable. A backup reduces the risk of data loss but does not guarantee that every item can be recovered or restored.

When a backup includes Vault data, a password chosen by you protects the encrypted package containing the Vault encryption key. This password does not encrypt the entire backup file or all other information contained in it. The password is required to restore the Vault from that backup. The developer does not receive or store this password and cannot recover or reset it if it is lost or forgotten.

Restore operations may support all data or selected compatible categories. Successful restoration may depend on the integrity and completeness of the backup, the App version, data format, device, available storage, permissions, and service availability. You should not rely on a single backup copy.

The developer does not provide a data-recovery service and cannot retrieve files that are available only on your device, in your personal iCloud account, or in storage locations selected by you. The developer cannot access your device or personal iCloud account remotely to repair or restore data.

13. BACK UP BEFORE UPDATING

Before installing a ForMemo update, create a recent backup, keep a copy in a secure location independent of the App and the device, and check that the file is available and, where reasonably possible, accessible and usable. Updates may change the App's data structures, storage, synchronization, or attachment handling. A backup reduces the risk of data loss but does not guarantee complete recovery.

For additional control over the timing of updates, you may choose to disable automatic app updates and install ForMemo updates manually after creating and checking a recent backup. On iPhone or iPad, the setting is generally available under Settings > Apps > App Store > App Updates. This setting applies to automatic updates for apps generally; iOS does not provide a standard setting to disable automatic updates for ForMemo alone. You can check for and install ForMemo updates manually through the App Store.

14. IMPORT, EXPORT, AND SHARING

Import and export features, including credential import or export where available, are intended to facilitate data portability between compatible applications and file formats. Compatibility with external formats, cloud providers, third-party applications, and future App versions may vary. Imported information may require checking or correction.

Where credential export is supported through Apple's credential exchange technologies, the information transferred depends on the fields supported by the source application, destination application, and applicable Apple format. Not every custom field, note, or item of metadata is necessarily included. You should verify exported credentials and protect exported files as sensitive information.

Notes and other supported information may be shared with other applications through system sharing features. Once information is shared or exported to another application or service, its subsequent handling is subject to that application's or service's terms and privacy practices.

15. DIAGNOSTIC REPORTS AND SUPPORT COMMUNICATIONS

ForMemo may provide a diagnostic report intended to contain technical events, configuration information, and aggregate counts rather than the user's task titles, notes, document contents, or attachment contents. The report is filtered to remove known personal content and unnecessary identifiers before it is displayed or exported.

Filtering is a data-minimization measure and cannot be represented as an absolute guarantee that every possible identifying detail or indirect identifier is absent in all circumstances. A report may still contain technical metadata, timestamps, app version information, and aggregate statistics. You should review the report before sharing it.

Diagnostic reports are not automatically transmitted to the developer. If you choose to send a report, email, screenshot, file, or other material to the developer, you decide what information to include and the developer may receive the content actually sent. Do not send passwords, access codes, Vault secrets, or unrelated personal information.

16. FEATURE AVAILABILITY, COMPATIBILITY, AND CHANGES

Some features may not be available on every device, operating-system version, geographic region, language, hardware configuration, or user account. Certain functions require specific permissions, Apple services, network connectivity, compatible hardware, or supported operating-system versions.

The developer may update, modify, suspend, or discontinue individual features, or stop developing, maintaining, supporting, or distributing the App, subject to applicable law and obligations that cannot lawfully be excluded. No future update, continued availability, or ongoing maintenance is promised beyond what applicable mandatory law requires. Where the law requires advance information, a valid reason, continued provision, compatibility or support measures, or specific remedies, those requirements apply.

17. NO PROFESSIONAL SUPPORT OR DATA RECOVERY SERVICE

ForMemo is an independent personal project and is not accompanied by a professional customer-support or service-level commitment. The developer may be contacted at formemo.app@gmail.com. There is no guaranteed response time, and the developer does not promise to provide technical assistance, data recovery, or restoration of user data.

The developer does not retain copies of users' backups and cannot retrieve content stored exclusively on users' devices, in their personal iCloud accounts, or in storage locations chosen by them. Users remain responsible for maintaining independent backups and safeguarding exported files and backup passwords. Nothing in this section excludes any support or other obligation that applicable law may require.

18. PROHIBITED RELIANCE FOR EMERGENCY OR SAFETY-CRITICAL PURPOSES

ForMemo is not designed or certified for emergency response, medical use, safety-critical operations, security monitoring, or guaranteed supervision. Do not use it as the sole means of monitoring health conditions, medication schedules, personal safety, security systems, dependent persons or animals, industrial processes, legal deadlines, or any other matter requiring guaranteed and time-critical notification or intervention.

An App malfunction, interruption, unavailability, data loss, or delayed, missed, or inaccurate notification, reminder, alarm, or location alert could result in harm or loss. Use appropriate dedicated and, where required, certified systems.

19. INTELLECTUAL PROPERTY AND PERMITTED USE

The App, its original software, design, text, graphics, and other original materials are protected by applicable intellectual-property laws and remain the property of their respective rights holders. Subject to applicable law and the terms of the Apple platform, users are granted a limited, personal, non-exclusive, non-transferable right to install and use the App for lawful personal purposes. No ownership rights are transferred.

Third-party and open-source components remain subject to their respective licenses and notices. You must not use the App to violate the rights of others or interfere with its security or operation. You must not redistribute or modify the App except where expressly permitted by an applicable license or mandatory law.

20. LIMITATION OF LIABILITY

To the fullest extent permitted by applicable law, the developer is not responsible for indirect or consequential losses that are not reasonably foreseeable, or for failures caused exclusively by circumstances beyond the developer's reasonable control, including interruptions of independent third-party services, failures of external infrastructure, or problems arising from devices or systems not controlled by the developer.

Any limitation in this Disclaimer applies only to the extent that liability may lawfully be limited. Nothing in this Disclaimer excludes or limits liability for wilful misconduct, gross negligence, or any other liability that cannot lawfully be excluded or limited. Nothing excludes, restricts, or affects mandatory consumer rights or remedies, including rights relating to the conformity, supply, modification, or termination of digital content or digital services where applicable. Nothing limits rights or remedies arising under applicable data-protection legislation or other mandatory provisions of law.

21. NO WAIVER OF MANDATORY RIGHTS; ACCEPTANCE

Nothing in this Disclaimer requires you to waive any mandatory right or protection available under the law applicable to you. If any provision is found unenforceable, the remaining provisions continue to apply to the extent permitted by law.

By using ForMemo, you acknowledge that you have had the opportunity to read this Disclaimer. Your use of the App remains subject to applicable law and any valid terms presented to you. This acknowledgement does not constitute a waiver of any mandatory right or remedy.
""")

    var body: some View {
        NavigationStack {
            Text(LocalizedStringKey(disclaimer_title))
                .font(.title3)
                .bold()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(LocalizedStringKey(disclaimer_text))
                }
                .padding()
                .font(.body)
                .multilineTextAlignment(.leading)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
