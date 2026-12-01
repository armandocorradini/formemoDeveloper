import Foundation
import SwiftUI

// MARK: - FAQ View
struct FAQItem: Identifiable {
    let id = UUID()
    let question: String
    let answer: String
}
struct FAQSection: Identifiable {
    let id = UUID()
    let title: String
    let items: [FAQItem]
}

struct FAQView: View {
    
    @State private var searchText: String = ""
    @Environment(\.dismiss) private var dismiss
    
    // MARK: - DATA
    private let sections: [FAQSection] = [

        // MARK: - GENERAL
        FAQSection(title: String(localized: "General"), items: [
            FAQItem(
                question: String(localized:"What features does this app offer?"),
                answer: String(localized:"ForMemo lets you create, organize, and manage tasks and notes in a simple and intuitive way.\n\nYou can quickly create tasks, even with Siri. Attachments (photos, documents, audio) can be added directly within the app.\n\nWhen you set a due date, the app automatically schedules a notification: at the due time or in advance (from 1 to 7 days), based on your settings. At the due time, you can choose whether to receive a notification or an alarm. You can also add a custom reminder and a location-based notification.\n\nWith reminders, you can choose when to be notified or, using Siri, let them be set automatically.\n\nYou can associate a location with a task and receive a notification when you arrive, with the option to open navigation apps to reach it.\n\nThe app offers customization options, light and dark mode, and different viewing layouts.\n\nYou can import tasks from Calendar, Apple Reminders, or CSV files, and export them to Calendar, CSV, or ICS format.\n\nThe app also includes a Wallet section for loyalty cards and tickets, with barcode and QR code scanning and quick access to your saved items.\n\nYou can create and manage Checklists, and keep track of important documents and their expiration dates in the Documents section. You can attach photos, documents, PDFs, audio recordings, and scanned pages directly to tasks.\n\nBackup and restore are available for supported data, which may include tasks, notes, reminders, attachments, cards, tickets, checklists, documents, Vault data, and app settings. Successful restoration depends on backup contents, file integrity, app and device compatibility, and other technical conditions.\n\nAvailable in English, Italian, French, German, and Spanish.\n\nYour data is stored on your device and may be synchronized through your personal iCloud account when iCloud synchronization is enabled. ForMemo does not require a separate account and does not use advertising tracking. Location-based reminders continue to use Apple location services.")
            ),
            FAQItem(
                question: String(localized:"What is the Dashboard?"),
                answer: String(localized:"The Dashboard gives you a quick overview of what needs your attention. It highlights overdue tasks, tasks due today, upcoming activities, and recently opened items from Wallet, Documents, and Checklists, helping you access important information from a single screen.")
            ),
            FAQItem(
                question: String(localized:"What is the Overview?"),
                answer: String(localized:"Overview gives you a quick summary of the information that matters most. It provides an at-a-glance view of your tasks, documents, Wallet items, Checklists, and other useful information, helping you quickly understand the current status of your data.")
            ),
            FAQItem(
                question: String(localized:"How does task creation work?"),
                answer: String(localized:"You can create tasks manually or with Siri. When using Siri, you are guided step by step: first what to add, then when, and finally which reminder to set. The app saves the task using the information you provide.")
            ),
            FAQItem(
                question: String(localized:"Can I duplicate a task?"),
                answer: String(localized:"Yes. You can duplicate an existing task to quickly create a new task based on it. The duplicated task can then be edited independently.")
            ),
            FAQItem(
                question: String(localized:"How are tags assigned automatically?"),
                answer: String(localized:"This feature applies only to tasks created with Siri. The app analyzes the task title using a multilingual keyword system. Each category has its own keywords, and the best match is applied automatically.")
            ),
            FAQItem(
                question: String(localized:"Does the app work offline?"),
                answer: String(localized:"Most features work offline. Cloud synchronization and some online services require an internet connection.")
            ),
            FAQItem(
                question: String(localized:"Why are weather forecasts no longer available?"),
                answer: String(localized:"Weather forecasts have been removed from ForMemo to avoid sending your location coordinates to an external weather provider. Location-based reminders are still available and continue to use Apple location services.")
            ),
            FAQItem(
                question: String(localized:"Can I organize checklists?"),
                answer: String(localized:"Yes. The Checklists section lets you create and manage checklists organized into sections. They can be used for travel, projects, work, home, events, personal activities and other needs.")
            ),
            FAQItem(
                question: String(localized:"How do recurring tasks work?"),
                answer: String(localized:"Set tasks to repeat hourly, daily, weekly, monthly, or yearly. When you create a recurrence, ForMemo creates the selected occurrences as individual tasks. Each occurrence can be completed, edited, rescheduled, or deleted independently. You can define when the recurrence starts, when it ends, or how many occurrences should be created. When you complete the last scheduled occurrence, you can extend the same series by adding more occurrences. The recurrence rule and interval are preserved, and past tasks and their completion status remain unchanged.")
            ),
            FAQItem(
                question: String(localized:"How do I create a recurring task on multiple days of the week?"),
                answer: String(localized:"Create a separate weekly recurrence for each day. For example, if you want the same activity to repeat every Wednesday and Sunday, create one weekly recurrence for Wednesday and another for Sunday. Each recurrence has its own schedule, so you can set a different time and reminders for each day.")
            ),
            FAQItem(
                question: String(localized:"Can I extend a recurring series?"),
                answer: String(localized:"Yes. When you complete the last scheduled occurrence, ForMemo lets you extend the same series by adding more occurrences. You can choose how many additional occurrences to add. The recurrence rule and interval are preserved, and past tasks and their completion status remain unchanged.")
            ),
            FAQItem(
                question: String(localized:"Does the app include a Wallet for cards and tickets?"),
                answer: String(localized:"Yes. ForMemo includes a Wallet section where you can save and organize loyalty cards and tickets, barcodes, QR codes, holder information, notes, custom colors, and optional logos.")
            ),
            FAQItem(
                question: String(localized:"Can I scan cards and tickets with the camera?"),
                answer: String(localized:"Yes. You can quickly scan barcodes and QR codes using the device camera and save cards and tickets directly inside the Wallet. Tickets can also be imported from images containing supported codes.")
            )
        ]),

        // MARK: - NOTIFICATIONS
        FAQSection(title: String(localized: "Notifications & Reminders"), items: [
            FAQItem(
                question: String(localized:"How are notifications managed?"),
                answer: String(localized: "Every task with a due date automatically generates an alert at its deadline. At the due time, you can choose whether to receive a notification or an alarm. In Settings > Notifications & Alarms > Global Notifications and Badges, you can configure the global early notification from 1 to 7 days before the deadline. This notification applies to all tasks unless it is excluded for an individual task. You can also add custom reminders and location-based alerts.\n\nForMemo manages all task events through a single global chronological scheduling queue. It schedules the earliest upcoming events first, respecting the maximum number of events the system allows to be scheduled at once. Whenever a scheduled event is delivered and a slot becomes available, ForMemo adds the next earliest event waiting outside the scheduled queue. This rule applies across all tasks and recurring occurrences, ensuring that events are always selected in chronological order.")
            ),
            FAQItem(
                question: String(localized:"Does every task generate a notification when it becomes overdue?"),
                answer: String(localized: "Yes. Every task with a due date automatically generates an alert at its deadline. You can choose whether to receive a notification or an alarm. The global early notification can be scheduled from 1 to 7 days before the deadline, but it can be excluded for individual tasks. Custom reminders and location-based alerts are managed separately.")
            ),
            FAQItem(
                question: String(localized:"What is the difference between a due date notification and a reminder?"),
                answer: String(localized:"The due date alert is automatically generated when a task reaches its deadline. You can choose whether to receive a notification or an alarm. Reminders are optional notifications that can occur before the deadline at a time you choose.")
            ),
            FAQItem(
                question: String(localized:"Why am I not receiving notifications?"),
                answer: String(localized:"Check system permissions, Focus modes, and app settings. Notifications are only scheduled when valid and allowed.")
            ),
            FAQItem(
                question: String(localized:"Why did a notification disappear?"),
                answer: String(localized:"It may no longer be relevant. If a task changes, old notifications are removed and replaced with updated ones if needed.")
            ),
            FAQItem(
                question: String(localized:"Why do I receive fewer notifications than expected?"),
                answer: String(localized:"The app avoids duplicates, past alerts, and night-time notifications to reduce noise.")
            ),
            FAQItem(
                question: String(localized:"Why do I receive notifications at unexpected times?"),
                answer: String(localized:"Notification times depend on the task date, reminder settings, and system adjustments. The app avoids past or invalid times and schedules only valid future alerts.")
            ),
            FAQItem(
                question: String(localized:"Can Siri read notifications from the app?"),
                answer: String(localized:"Yes. If Siri notification announcements are enabled in iOS Settings, Siri can read ForMemo notifications aloud on supported devices such as AirPods or CarPlay.")
            )
        ]),

        // MARK: - SNOOZE
        FAQSection(title: String(localized: "Snooze"), items: [
            FAQItem(
                question: String(localized:"How does snooze work?"),
                answer: String(localized:"Snooze delays a notification. The current alert is removed and a new one is scheduled for the selected time.")
            ),
            FAQItem(
                question: String(localized:"Can I snooze an overdue task?"),
                answer: String(localized:"Yes. If a task is already overdue, you can manually snooze its notification by choosing one of the available time intervals. Unlike Reschedule, Snooze does not change the task deadline—it only postpones the notification.")
            ),
            FAQItem(
                question: String(localized:"What is reschedule and how is it different from snooze?"),
                answer: String(localized:"Reschedule changes the task deadline itself by moving it to a new date or time. Snooze only delays the current notification without changing the original deadline. Reschedule is useful when plans change, while snooze is meant for temporary delays.")
            ),
            FAQItem(
                question: String(localized:"Why does snooze seem to disappear?"),
                answer: String(localized:"Snooze is temporary. Once its time passes or the task changes, it is no longer shown.")
            ),
            FAQItem(
                question: String(localized:"Why did my snooze not trigger?"),
                answer: String(localized:"Snooze follows specific rules. For reminders and early notifications, snooze is ignored if it would go beyond the task’s deadline. For deadline notifications, snooze is always applied and triggers at the selected time. If a snooze seems missing, it was ignored to respect the deadline.")
            )
        ]),

        // MARK: - BADGE
        FAQSection(title: String(localized: "Badges & Indicators"), items: [
            FAQItem(
                question: String(localized:"How is the app badge calculated?"),
                answer: String(localized: "The app badge shows tasks that require attention based on the selected badge mode. In Settings > Notifications & Alarms > Global Notifications and Badges, you can choose whether the badge updates when tasks reach their deadline or when their global early notification is triggered. For tasks excluded from the global early notification, the badge always updates at the deadline. If global early notifications are disabled, the badge updates only when tasks reach their deadlines.")
            ),
            FAQItem(
                question: String(localized:"Why does the badge change suddenly?"),
                answer: String(localized:"The badge is dynamic and updates based on time, deadlines, and task status.")
            ),
            FAQItem(
                question: String(localized:"What do badges in task rows mean?"),
                answer: String(localized:"They indicate the task status, for example if it is approaching its deadline, but only if a priority is set.")
            ),
            FAQItem(
                question: String(localized:"Can I filter tasks without a deadline?"),
                answer: String(localized:"Yes. Open the Filters menu and select No Deadline to display only tasks that do not have a due date assigned.")
            ),
            FAQItem(
                question: String(localized:"Can I combine multiple filters?"),
                answer: String(localized:"Yes. You can combine category, priority, due date period, and other filters to quickly focus on the tasks that matter most.")
            ),
            FAQItem(
                question: String(localized:"What are Powerful Filters?"),
                answer: String(localized:"Powerful Filters help you quickly find tasks by category, priority, due date period, overdue status, or tasks without a deadline. Multiple filters can be combined at the same time.")
            ),
            // --- ADDED FAQItems ---
            FAQItem(
                question: String(localized:"Why is the badge not updating?"),
                answer: String(localized:"The badge updates automatically based on task changes and time. If it seems incorrect, try reopening the app or checking your notification settings.")
            ),
            FAQItem(
                question: String(localized:"What is the difference between badge modes?"),
                answer: String(localized: "At deadline updates the badge when tasks reach their deadlines. With global notification updates the badge when the global early notification is triggered, before the deadline. Tasks excluded from the global early notification still update the badge at their deadline. This option is available only when global early notifications are enabled.")
            ),
            FAQItem(
                question: String(localized:"Can I choose how the app badge works?"),
                answer: String(localized: "Yes. In Settings > Notifications & Alarms > Global Notifications and Badges, you can choose whether the badge updates at the task deadline or when the global early notification is triggered. The second option is available only when global early notifications are enabled. Tasks excluded from the global early notification always update the badge at their deadline.")
            ),
            FAQItem(
                question: String(localized:"Why is the badge different from what I expect?"),
                answer: String(localized:"The badge behavior depends on the selected mode. In classic mode, tasks appear in the badge only after their deadline has passed. In global notification mode, tasks can appear earlier, when the advance notification is triggered.")
            ),
            // --- BEGIN NEW FAQItems ---
            FAQItem(
                question: String(localized:"Why are some tasks highlighted?"),
                answer: String(localized:"Tasks with critical priority that are due today or overdue are highlighted to help you quickly identify the most urgent items.")
            ),
            FAQItem(
                question: String(localized:"Can I disable the highlight for critical tasks?"),
                answer: String(localized:"Yes. Open Settings > Appearance > Customize Task List to customize the appearance of critical task highlights, including their color. You can also disable the highlight.")
            ),
            FAQItem(
                question: String(localized:"Can I view tasks on a map?"),
                answer: String(localized:"Yes. Tasks with a location are shown as pins on the map. Tap a pin to open task details.")
            ),
            FAQItem(
                question: String(localized:"Does the map adjust zoom automatically?"),
                answer: String(localized:"The map automatically adjusts to show all tasks when it opens. After that, your zoom level is preserved.")
            ),
            FAQItem(
                question: String(localized:"Can I customize task highlighting?"),
                answer: String(localized:"Yes. Open Settings > Appearance > Customize Task List to customize the color and appearance of critical task highlights.")
            ),
            FAQItem(
                question: String(localized:"Can I customize the appearance of task rows?"),
                answer: String(localized:"Yes. Open Settings > Appearance > Customize Task List to personalize the appearance of task rows, including styles, rounded corners, borders, and materials.")
            ),
            // --- END NEW FAQItems ---
        ]),

        // MARK: - LOCATION
        FAQSection(title: String(localized: "Location Reminders"), items: [
            FAQItem(
                question: String(localized:"How do location reminders work?"),
                answer: String(localized:"The app reminds you when you arrive at a place. It focuses on the most relevant tasks based on distance and timing.")
            ),
            FAQItem(
                question: String(localized:"Why is a location task not monitored?"),
                answer: String(localized:"iOS limits monitored regions, so only top-priority tasks are active.")
            ),
            FAQItem(
                question: String(localized:"Why does a location reminder not trigger?"),
                answer: String(localized:"Check permissions, accuracy, and whether the task is actively monitored.")
            ),
            // --- ADDED FAQItem ---
            FAQItem(
                question: String(localized:"Why does location reminder not trigger when I arrive?"),
                answer: String(localized:"Location accuracy, permissions, or system limits may affect this. Make sure location access is set to Always and that the task is actively monitored.")
            ),
            FAQItem(
                question: String(localized:"Can I open navigation apps from a task?"),
                answer: String(localized:"Yes. Tasks with a saved location can be opened directly in supported navigation apps.")
            ),
        ]),

        // MARK: - SIRI & AUTOMATIONS
        FAQSection(title: String(localized: "Siri & Automations"), items: [
            FAQItem(
                question: String(localized:"What is “Add reminders automatically”?"),
                answer: String(localized:"When using Siri, if “Add reminders automatically” is enabled, Siri adds a reminder automatically based on the task. If disabled, Siri will ask you which reminder to set.")
            ),
            FAQItem(
                question: String(localized: "How can I use Siri with ForMemo?"),
                answer: String(localized: "ForMemo supports four main Siri commands:\n\n• “New ForMemo” creates a new task using natural language. The app can automatically assign a category and reminder based on your task title and deadline.\n• “Search ForMemo” lets you search tasks by keyword.\n• “Check ForMemo” reads tasks planned for a date or period such as today, tomorrow, weekends, weeks, or specific dates.\n• “Note ForMemo” creates a new note.\n\nAutomatic reminder assignment can be enabled in Settings > Siri & Shortcuts by turning on Add reminders automatically.")
            ),
            FAQItem(
                question: String(localized:"Can Siri search tasks by keyword?"),
                answer: String(localized:"Yes. Use commands like “Search ForMemo” followed by a keyword to find matching tasks.")
            ),
            FAQItem(
                question: String(localized:"Can Siri read tasks for a specific date or period?"),
                answer: String(localized:"Yes. Use “Check ForMemo” and say periods like today, tomorrow, this week, next week, weekend, next weekend, or a specific date.")
            ),
            FAQItem(
                question: String(localized:"Can Siri automatically assign categories?"),
                answer: String(localized:"Yes. Tasks created with Siri can automatically receive a category based on the task title.")
            ),
            FAQItem(
                question: String(localized:"Can Siri automatically add reminders?"),
                answer: String(localized:"Yes. Open Settings > Siri & Shortcuts and enable Add reminders automatically. Siri can then add reminders based on the task deadline.")
            )
        ]),
        // MARK: - NOTES
        FAQSection(title: String(localized: "Notes"), items: [
            FAQItem(
                question: String(localized:"What are Notes?"),
                answer: String(localized:"Notes lets you create, edit, organize, and store personal notes separately from your tasks. Notes are designed for information that does not need to be managed as a task.")
            ),
            FAQItem(
                question: String(localized:"Can I format text in a note?"),
                answer: String(localized:"Yes. Notes supports bold, italic, and underlined text, as well as bulleted, dash, and numbered lists.")
            ),
            FAQItem(
                question: String(localized:"Can I share a note?"),
                answer: String(localized:"Yes. You can share notes with other apps using the system sharing features.")
            ),
            FAQItem(
                question: String(localized:"Can I import notes?"),
                answer: String(localized:"Yes. Notes can be imported from Apple Notes using the supported import feature.")
            ),
            FAQItem(
                question: String(localized:"Are Notes synchronized with iCloud?"),
                answer: String(localized:"Yes. Notes are synchronized through the user's iCloud account when iCloud synchronization is enabled.")
            ),
            FAQItem(
                question: String(localized:"Are Notes included in backups?"),
                answer: String(localized:"Yes. Notes are included in ForMemo backups together with their title, content, creation and modification dates, pinned and archived status, and related dates. Notes can also be restored selectively from a backup.")
            ),
            FAQItem(
                question: String(localized:"Can I use Notes with Siri?"),
                answer: String(localized:"Yes. You can use Siri with the “Note ForMemo” command to create a new note.")
            )
        ]),

        // MARK: - ATTACHMENTS / COMPLETED TASKS
        FAQSection(title: String(localized: "Completed Tasks & Attachments"), items: [
            FAQItem(
                question: String(localized:"Can I add attachments to tasks?"),
                answer: String(localized:"Yes. You can attach files, images, documents, and record audio.")
            ),
            FAQItem(
                question: String(localized:"Which file types can I attach?"),
                answer: String(localized:"You can attach photos, scanned documents, files, PDFs, and audio recordings.")
            ),
            FAQItem(
                question: String(localized:"Can I record audio directly from the app?"),
                answer: String(localized:"Yes. Audio recordings can be attached directly to tasks.")
            ),
            FAQItem(
                question: String(localized:"Can I scan documents and attach them to tasks?"),
                answer: String(localized:"Yes. You can use your device camera to scan pages and attach them directly to a task.")
            ),
            FAQItem(
                question: String(localized:"Are attachments deleted automatically?"),
                answer: String(localized:"Only attachments of completed tasks are deleted automatically if Auto-delete attachments is enabled in Settings > Data Management.")
            ),
            FAQItem(
                question: String(localized:"After how many days are attachments deleted?"),
                answer: String(localized:"In Settings > Data Management, you can choose after how many days attachments of completed tasks are automatically removed.")
            ),
            FAQItem(
                question: String(localized:"Can I delete all attachments at once?"),
                answer: String(localized:"Yes. Open Settings > Data Management and select Delete all attachments now to manually remove all attachments of completed tasks.")
            ),
            FAQItem(
                question: String(localized:"Can I save multiple cards or tickets from the same provider?"),
                answer: String(localized:"Yes. You can save multiple cards or tickets from the same store, event, or provider and distinguish them using the holder field or custom notes.")
            )
        ]),

        // MARK: - DOCUMENTS & checklists
        FAQSection(title: String(localized: "Documents & Checklists"), items: [
            FAQItem(
                question: String(localized:"What is the Documents section?"),
                answer: String(localized:"The Documents section helps you keep track of important documents and their expiration dates. You can store document details, issue dates, expiry dates, notes, and receive reminders before a document expires.")
            ),
            FAQItem(
                question: String(localized:"Can I save where a document is physically stored?"),
                answer: String(localized:"Yes. For each document you can record its physical storage location, such as a drawer, cabinet, folder, or safe. This helps you quickly find the original document whenever you need it.")
            ),
            FAQItem(
                question: String(localized:"Can I receive reminders before a document expires?"),
                answer: String(localized:"Yes. You can enable a reminder and choose how many days before the expiration date you want to be notified.")
            ),
            FAQItem(
                question: String(localized:"What are Checklists?"),
                answer: String(localized:"Checklists help you organize tasks and items into sections. They can be used for travel, projects, work, home, events, personal activities and other needs. You can create them from scratch or start from a template, organize them into sections, and mark items as completed as you prepare them.")
            ),
            FAQItem(
                question: String(localized:"Are Checklists synchronized and backed up?"),
                answer: String(localized:"Yes. Checklists, sections, items and templates are synchronized with iCloud if enabled and included in manual backups.")
            )
        ]),
        // MARK: - VAULT & AUTOFILL
        FAQSection(title: String(localized: "Vault & AutoFill"), items: [
            FAQItem(
                question: String(localized: "What is the Vault?"),
                answer: String(localized:
            """
            The Vault lets you securely store and organize personal credentials such as usernames, email addresses, websites, passwords, PINs, OTP secrets, notes, and custom secrets.

            You can organize credentials into categories, mark them as favorites, generate strong passwords, keep track of password updates and expiry dates, and import credentials from compatible password managers.
            """
                )
            ),
            FAQItem(
                question: String(localized: "How is Vault content protected?"),
                answer: String(localized: "Vault passwords, PINs, and custom secret labels and values are encrypted using AES-GCM. Descriptive information such as titles, categories, usernames, email addresses, websites, notes, and tags is not encrypted by this Vault encryption. Access to the Vault and password visibility may require Face ID, Touch ID, or your device passcode. ForMemo does not receive or store biometric data.")
            ),
            FAQItem(
                question: String(localized: "How do I use AutoFill?"),
                answer: String(localized:
            """
            Open your device's Settings app, then go to General > AutoFill & Passwords and enable ForMemo.

            Once enabled, ForMemo can securely suggest credentials stored in the Vault when you sign in to supported apps and websites.
            """
                )
            ),
            FAQItem(
                question: String(localized: "What happens when I copy a password?"),
                answer: String(localized: "ForMemo can automatically clear copied passwords from the clipboard after the interval selected in Vault settings. You can change this interval or disable automatic clearing at any time.")
            ),
            FAQItem(
                question: String(localized: "Are Vault credentials included in backups?"),
                answer: String(localized: "Yes. When a backup includes Vault data, you create a password that protects the encrypted package containing the Vault encryption key. This password is required to restore the Vault on a device, but it does not encrypt the entire backup file. Keep this password safe: it cannot be recovered by ForMemo.")
            ),
            FAQItem(
                question: String(localized: "Can I restore only Vault data from a backup?"),
                answer: String(localized: "Yes. During restore, you can select the Vault independently from other data categories, such as tasks, cards, documents, checklists, and settings.")
            ),
            FAQItem(
                question: String(localized: "Can I recover a forgotten Vault backup password?"),
                answer: String(localized: "No. For security reasons, ForMemo cannot recover or reset the password used to unlock the encrypted Vault key package in a backup.")
            ),
            FAQItem(
                question: String(localized: "Can I import credentials into the Vault?"),
                answer: String(localized:
            """
            Yes. The Vault supports importing credentials from compatible password managers.

            Depending on the source application, credentials can be imported directly or by using a supported import format.
            """
                )
            ),
            FAQItem(
                question: String(localized: "How do I import passwords from Apple Passwords into the Vault?"),
                answer: String(localized:
            """
            ForMemo supports direct credential import from the Apple Passwords app.

            1. Open the Passwords app.
            2. Tap the More button (...), then choose Export Data to Another App.
            3. Select the credentials you want to transfer.
            4. Authenticate with Face ID, Touch ID, or your device passcode.
            5. Select ForMemo.

            The selected credentials are imported directly into the Vault.
            """
                )
            ),
            FAQItem(
                question: String(localized: "Can I import only selected passwords?"),
                answer: String(localized:
            """
            Yes. If the source application supports it, you can choose which credentials to import instead of transferring your entire password database.
            """
                )
            ),
            FAQItem(
                question: String(localized: "Can I export Vault credentials?"),
                answer: String(localized: "Where available, ForMemo supports exporting credentials through Apple's credential exchange technologies. The fields transferred depend on the source and destination apps and the supported exchange format. Custom fields, notes, or all metadata may not be included. Check the exported result and protect the exported file as sensitive information.")
            ),
            FAQItem(
                question: String(localized: "Does credential export include every custom field?"),
                answer: String(localized: "Not necessarily. Credential exchange transfers only the fields supported by the exchange format and the participating apps. Always review the exported credentials before relying on the transfer.")
            ),
            FAQItem(
                question: String(localized: "Are imported passwords encrypted?"),
                answer: String(localized:
            """
            Passwords, PINs, and custom secret labels and values are encrypted using AES-GCM when stored in the Vault. Descriptive information such as usernames, email addresses, websites, titles, and notes is not encrypted by this Vault encryption.
            """
                )
            ),
            FAQItem(
                question: String(localized: "What are custom secrets?"),
                answer: String(localized: "Each Vault item can contain multiple custom secrets. You can store additional confidential information with your own labels alongside the main credential.")
            ),
            FAQItem(
                question: String(localized: "Does the Vault include a password generator?"),
                answer: String(localized: "Yes. The Vault includes a password generator to help you create strong passwords when adding or updating credentials.")
            )
        ]),

        // MARK: - DATA
        FAQSection(title: String(localized: "Important Information"), items: [
            FAQItem(
                question: String(localized: "Is ForMemo free?"),
                answer: String(localized: "Yes. ForMemo is a personal, non-commercial project provided free of charge, without advertising, subscriptions, in-app purchases, donations, or other financial compensation.")
            ),
            FAQItem(
                question: String(localized: "Can I rely on ForMemo for emergencies or critical activities?"),
                answer: String(localized: "No. ForMemo must not be used for emergencies or critical activities, or as the sole means of monitoring health, medication, personal safety, security, dependent persons or animals, or deadlines where a missed, delayed, or inaccurate alert could cause harm. Use dedicated and, where required, certified systems.")
            ),
            FAQItem(
                question: String(localized: "Is technical support or data recovery available?"),
                answer: String(localized: "The developer can be contacted at formemo.app@gmail.com for general inquiries or to report issues. However, ForMemo does not include a technical support service, guaranteed response times, or a data recovery service.\nThe developer does not have access to users' devices or private iCloud accounts and cannot retrieve data stored exclusively there or at storage locations chosen by users. \nThe developer does not retain copies of users' backup files.Users are responsible for keeping independent backups of their important data.")
            ),
            FAQItem(
                question: String(localized: "Will ForMemo always be updated and available?"),
                answer: String(localized: "No future updates or continued availability are promised. Development, maintenance, updates, or distribution may be discontinued, subject to applicable law.")
            )
        ]),
        FAQSection(title: String(localized: "Data & Recovery"), items: [
            FAQItem(
                question: String(localized:"What is Recently Deleted?"),
                answer: String(localized:"Deleted items are temporarily stored and can be restored before permanent removal.")
            ),
            FAQItem(
                question: String(localized:"Why do things change automatically?"),
                answer: String(localized:"The app reacts to time, task updates, and system events to keep everything consistent.")
            ),
            FAQItem(
                question: String(localized:"Does the app support backup and restore?"),
                answer: String(localized:"Yes. ForMemo lets you create backups of supported data, which may include tasks, notes, reminders, attachments, cards, tickets and logos, checklists, documents, Vault data, and app settings. You can restore supported content or transfer it to another compatible device, subject to backup integrity and compatibility.")
            ),
            FAQItem(
                question: String(localized:"What is included in a backup?"),
                answer: String(localized:"Depending on the options selected and the app version, backups can include tasks, notes, reminders, recurrence rules, tags, priorities, locations, attachments, cards, tickets and logos, checklists, documents, Vault data, and app settings. Backups are separate from iCloud synchronization and may be used to transfer supported data to another compatible device.")
            ),
            FAQItem(
                question: String(localized:"Are attachments included in backups?"),
                answer: String(localized:"Yes. Backups can include supported task attachments, such as images, documents, scans, and audio recordings. Their restoration depends on backup contents, file integrity, and compatibility.")
            ),
            FAQItem(
                question: String(localized:"Are checklists included in backups?"),
                answer: String(localized:"Yes. Backups can include checklists, sections, items, and templates.")
            ),
            FAQItem(
                question: String(localized:"Are documents included in backups?"),
                answer: String(localized:"Yes. Backups can include document records, expiry dates, notes, and reminder settings stored in the Documents section.")
            ),
            FAQItem(
                question: String(localized:"Can I restore backups on another device?"),
                answer: String(localized:"Yes. You can import a backup file on another compatible device to restore supported data. The result depends on backup contents and integrity, app version, device compatibility, available storage, permissions, and required service availability.")
            ),
            FAQItem(
                question: String(localized:"Can I restore only specific data from a backup?"),
                answer: String(localized:"Yes. During restore, you can select supported data categories available in the backup. The available choices depend on backup contents, app version, and compatibility.")
            ),
            FAQItem(
                question: String(localized:"Can I transfer my data to another device?"),
                answer: String(localized:"Yes. You can restore supported data from a backup on another compatible device, subject to backup integrity and compatibility.")
            ),
            FAQItem(
                question: String(localized:"Are cards and tickets included in backups?"),
                answer: String(localized:"Backups can include cards, tickets, barcodes, QR codes, notes, custom colors, and logos. Restoration depends on backup contents and device and app compatibility.")
            ),
            FAQItem(
                question: String(localized: "Should I create a backup before updating ForMemo?"),
                answer: String(localized: "Yes. Before installing a ForMemo update, create a recent backup and keep a copy in a secure location independent of the app and the device. Check that the file is available and, where reasonably possible, accessible and usable. A backup reduces the risk of data loss but does not guarantee that all data or attachments can be restored.")
            ),
            FAQItem(
                question: String(localized: "How can I turn off automatic app updates?"),
                answer: String(localized: "ForMemo recommends turning off automatic app updates and installing its updates manually only after creating and checking a recent backup. On iPhone or iPad, open Settings > Apps > App Store and turn off App Updates. This setting applies to apps generally; iOS does not provide a standard setting to disable automatic updates for ForMemo alone. You can check for and install updates manually in the App Store. If automatic updates remain enabled, an update may be installed before you can create or check a backup.")
            ),
            FAQItem(
                question: String(localized:"Does iCloud replace backups?"),
                answer: String(localized:"No. iCloud synchronization and manual backups are separate features. Keep independent backups of important information.")
            ),
            FAQItem(
                question: String(localized:"Are app settings included in backups?"),
                answer: String(localized:"Yes. Backups can include app settings such as appearance preferences, navigation preferences, badge options, attachment management settings, and other supported preferences. During restore, app settings can be restored separately from your data.")
            )
        ])
    ]
    
    // MARK: - FILTER
    
    private var filteredSections: [FAQSection] {
        if searchText.isEmpty { return sections }
        
        return sections.compactMap { section in
            let filteredItems = section.items.filter {
                $0.question.localizedCaseInsensitiveContains(searchText)
                || $0.answer.localizedCaseInsensitiveContains(searchText)
            }
            return filteredItems.isEmpty ? nil : FAQSection(title: section.title, items: filteredItems)
        }
    }

    // MARK: - HIGHLIGHT

    private func highlight(_ text: String) -> Text {
        guard !searchText.isEmpty else { return Text(text) }

        var attributed = AttributedString(text)

        if let range = attributed.range(of: searchText, options: .caseInsensitive) {
            attributed[range].foregroundColor = .blue
            attributed[range].font = .body.bold()
        }

        return Text(attributed)
    }

    // MARK: - UI

    var body: some View {
        ZStack {
            AppGlassBackground()
            List {
                ForEach(filteredSections) { section in
                    Section(section.title) {
                        ForEach(section.items) { item in
                            DisclosureGroup {
                                Text(item.answer)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(.top, 4)
                            } label: {
                                highlight(item.question)
                                    .font(.body)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: String(localized: "Search FAQ")
            )
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle(String(localized: "Help"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(String(localized: "Done")) {
                        dismiss()
                    }
                }
            }
        }
    }
    // MARK: - DETAIL VIEW

    struct FAQDetailView: View {
        
        let item: FAQItem
        
        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    
                    Text(item.question)
                        .font(.title3)
                        .fontWeight(.semibold)
                    
                    Text(item.answer)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle(String(localized:"FAQ"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
