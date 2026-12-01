import SwiftUI
import UserNotifications


// MARK: - MODEL

struct AppQuickGuide: Identifiable {
    let id = UUID()
    let title: String
    let description: String
    let icon: String
    let tint: Color
}

// MARK: - VIEW

struct AppQuickGuideView: View {
    
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPage = 0
    @State private var isFAQPresented = false
    
    // let start: GuideStart
    
    // MARK: - DATA
    
    private static let stepsData: [AppQuickGuide] = [
        
        // ⭐ SIRI
        .init(
            title: String(localized: "Use Siri Shortcuts"),
            description: String(localized:
                """
                Control \(appName) with four simple commands:

                • New \(appName)
                Create a new task.

                • Search \(appName)
                Find tasks by keyword.

                • Check \(appName)
                Hear planned tasks.

                • Note \(appName)
                Create a new note.
                """
            ),
            icon: "waveform.circle",
            tint: .teal
        ),
        .init(
            title: String(localized: "Tasks"),
            description: String(localized: "Create and manage your tasks with due dates, priorities, categories, reminders, recurring schedules, locations and attachments. Quickly complete, edit,duplicate, archive or delete tasks, and use filters to focus on what matters."),
            icon: "checklist",
            tint: .blue
        ),
        .init(
            title: String(localized: "Notes"),
            description: String(localized: "Create and organize notes with rich text formatting. Add bold, italic and underlined text, and use bullet, dash and numbered lists. Share notes with other apps and import notes from Apple Notes."),
            icon: "note.text",
            tint: .green
        ),
        .init(
            title: String(localized:"Dashboard"),
            description: String(localized:"The Dashboard automatically highlights what needs your attention first. View overdue tasks, tasks due today, upcoming activities and recently opened items from Wallet, Documents and Checklists in one place."),
            icon: "house",
            tint: .blue
        ),
        
        .init(
            title: String(localized:"Smart Priorities"),
            description: String(localized:"Tasks with critical priority that are due today or overdue are highlighted automatically. You can customize the highlight color in Settings > Appearance > Customize Task List."),
            icon: "exclamationmark.circle",
            tint: .red
        ),
        
        .init(
            title: String(localized:"Smart Badges"),
            description: String(localized:"Choose what the app icon badge displays: overdue tasks or tasks that reached the global notification time in Settings > Notifications & Alarms > Global Notifications and Badges. Inside the app, each task shows how many days are left."),
            icon: "app.badge",
            tint: .orange
        ),

        .init(
            title: String(localized:"Powerful Filters"),
            description: String(localized:"Instantly filter tasks by category, priority, due date period, overdue status or tasks without a deadline. Combine filters to focus only on what matters."),
            icon: "line.3.horizontal.decrease.circle",
            tint: .orange
        ),

            .init(
                title: String(localized:"Rich Attachments"),
                description: String(localized:"Attach photos, documents and scanned pages. All files remain linked to the related task."),
                icon: "paperclip",
                tint: .blue
            ),
        
        .init(
            title: String(localized:"Choose Your Map"),
            description: String(localized:"Select your preferred navigation app in Settings > General > Navigation app. Open task locations with your favorite navigation app or choose which app to use each time."),
            icon: "iphone.badge.location",
            tint: .green
        ),
        .init(
            title: String(localized:"Map View"),
            description: String(localized:"View tasks directly on the map. Tasks with a location appear as pins. Tap a pin to open task details. The map automatically fits all tasks on first load and preserves your zoom level afterward."),
            icon: "map",
            tint: .green
        ),

        .init(
            title: String(localized:"Wallet for Cards and Tickets"),
            description: String(localized:"Store and organize loyalty cards and tickets with barcodes or QR codes, holder information, notes, custom colors and optional logos always available inside the app."),
            icon: "creditcard",
            tint: .mint
        ),

        .init(
            title: String(localized:"Documents Expiry Tracker"),
            description: String(localized:"Keep track of important documents, expiry dates, notes and reminders. Receive notifications before documents expire."),
            icon: "doc.text",
            tint: .brown
        ),

        .init(
            title: String(localized:"Barcode Scanner"),
            description: String(localized:"Quickly scan loyalty cards and tickets using the device camera or import ticket images to automatically save barcode and QR code information into your Wallet."),
            icon: "barcode.viewfinder",
            tint: .orange
        ),

            .init(
                title: String(localized:"Checklists"),
                description: String(localized:"Create and manage checklists organized into sections."),
                icon: "list.bullet.clipboard",
                tint: .mint
            ),
        
            .init(
                title: String(localized:"Selective Sharing"),
                description: String(localized:"When sharing a task, you can choose what to include, such as text, dates, locations and attachments."),
                icon: "square.and.arrow.up",
                tint: .purple
            ),

            .init(
                title: String(localized: "Interactive Calendar"),
                description: String(localized:
                                        "Visualize your schedule at a glance. Dots highlight days with open tasks, while intuitive swipes let you complete or delete tasks instantly.\n\nPublic holidays and Sundays are shown in red."
                                   ),
                icon: "calendar",
                tint: .pink
            ),
        
            .init(
                title: String(localized:"Automatic iCloud Login"),
                description: String(localized:"ForMemo automatically uses your Apple ID and personal iCloud account when iCloud is available. No separate ForMemo account or sign-in is required."),
                icon: "icloud",
                tint: .cyan
            ),
        
            .init(
                title: String(localized:"Your Data, Your Control"),
                description: String(localized:"Your data is stored on your device and, when iCloud synchronization is enabled, may be synchronized through your personal iCloud account using Apple services. The developer does not operate a ForMemo account service or proprietary backend for users' task data and, in the normal operation of the App, has no tools or credentials to browse or retrieve content stored on users' devices or in their private iCloud accounts. The developer does not receive or retain copies of users' backup files. Location-based features use Apple location services and require the relevant permissions."),
                icon: "lock.shield",
                tint: .indigo
            ),
        
            .init(
                title: String(localized: "Enable notifications"),
                description: String(localized:
                                        "To show the badge on the app icon and receive reminders and sound notifications, you must allow notifications for \(appName)."
                                   ),
                icon: "bell.badge",
                tint: .blue
            ),
        .init(
            title: String(localized: "Siri Notification Announcements"),
            description: String(localized:
                                    "If Siri notification announcements are enabled in iOS Settings, Siri can read \(appName) notifications aloud on supported devices such as AirPods or CarPlay."
                               ),
            icon: "waveform.badge.mic",
            tint: .teal
        ),
        
        .init(
            title: String(localized: "Smart Notifications"),
            description: String(localized: "Every task with a due date automatically generates an alert at its deadline. You can choose whether to receive a notification or an alarm. Configure the global early notification in Settings > Notifications & Alarms > Global Notifications and Badges. It can be scheduled from 1 to 7 days before the deadline and excluded for individual tasks. You can also add custom reminders and location-based alerts."),
            icon: "deskclock",
            tint: .orange
        ),
        .init(
            title: String(localized: "Recurring Tasks"),
            description: String(localized: "Set tasks to repeat hourly, daily, weekly, monthly, or yearly. When you create a recurrence, ForMemo creates the selected occurrences as individual tasks. Each occurrence can be completed, edited, rescheduled, or deleted independently. You can define when the recurrence starts, when it ends, or how many occurrences should be created."),
            icon: "arrow.triangle.2.circlepath",
            tint: .blue
        ),
        .init(

            title: String(localized: "Location-Based Reminders"),

            description: String(localized: "Get notified when you arrive at a place. Associate a location with a task and receive a reminder automatically at the right moment."),

            icon: "mappin.and.ellipse",

            tint: .blue

        ),
        
            .init(
                title: String(localized: "Vault & Secure Credentials"),
                description: String(localized: "Store and organize personal credentials including usernames, email addresses, websites, passwords, PINs, OTP secrets, notes, and custom secrets. Organize credentials into categories, mark favorites, generate strong passwords, and protect access using your device authentication."),
                icon: "lock.shield",
                tint: .indigo
            ),

            .init(
                title: String(localized: "AutoFill Passwords"),
                description: String(localized: "Enable ForMemo in iOS Settings > General > AutoFill & Passwords to securely use your saved Vault credentials in supported apps and websites. Copied passwords can be cleared automatically from the clipboard."),
                icon: "key.fill",
                tint: .blue
            ),
        .init(
            title: String(localized: "Password Generator"),
            description: String(localized: "Create strong passwords directly while adding or editing Vault credentials. Generated passwords help improve the security of your accounts."),
            icon: "key.horizontal",
            tint: .green
        ),
        .init(
            title: String(localized: "Import and Export Credentials"),
            description: String(localized: "Import credentials from compatible password managers and, where supported, export credentials using Apple's credential exchange technologies. The fields transferred depend on format and app compatibility; custom fields and all metadata may not be included. Verify exported data and protect exported files."),
            icon: "square.and.arrow.down",
            tint: .blue
        ),
            .init(
                title: String(localized: "Overview"),
                description: String(localized: "See an at-a-glance summary of your tasks, documents, Wallet items, Checklists, and Vault data to quickly understand what needs your attention."),
                icon: "rectangle.3.group",
                tint: .teal
            ),

            .init(
                title: String(localized: "Make ForMemo Yours"),
                description: String(localized: "Open Settings > Appearance to personalize the app. Use Customize Task List to configure task rows, Customize Tab Bar to reorder tabs, and Tab Visibility to choose which tabs appear."),
                icon: "slider.horizontal.3",
                tint: .purple
            ),

            .init(
                title: String(localized: "Document Storage Location"),
                description: String(localized: "For each document, record where the original is physically stored, such as a drawer, cabinet, folder, or safe."),
                icon: "cabinet",
                tint: .brown
            ),

            .init(
                title: String(localized: "Snooze Overdue Tasks"),
                description: String(localized: "Manually snooze notifications for overdue tasks without changing the original task deadline."),
                icon: "clock.arrow.circlepath",
                tint: .orange
            ),
        
            .init(
                title: String(localized:"Customize your task list"),
                description: String(localized:"""
                            Customize your task list in Settings > Appearance > Customize Task List.

                            • Change the main task icon style
                            • Choose the days badge color
                            • Show or hide attachments, location and priority icons
                            • Configure critical task highlighting
                            • Preview changes before applying them
                            """),
                icon: "list.bullet.circle",
                tint: .indigo
            ),
        
            .init(
                title: String(localized:"Import Your Data"),
                description: String(localized:"Import tasks from Apple Reminders, Calendar or CSV files in Settings > Data Management > Import & Export. Avoid duplicates and keep everything in one place.\n\nNote: attachments are not included in imports."),
                icon: "arrow.down.circle",
                tint: .blue
            ),
        
            .init(
                title: String(localized:"Export Anywhere"),
                description: String(localized:"Export your tasks to Calendar, CSV or ICS format from Settings > Data Management > Import & Export to share or reuse them in other apps.\n\nNote: attachments are not included in exports."),
                icon: "arrow.up.circle",
                tint: .purple
            ),

        .init(
            title: String(localized:"Backup & Restore"),
            description: String(localized:"Create backups of supported data in Settings > Data Management > Backup & Restore. Depending on the options selected and the app version, a backup may include tasks, notes, reminders, attachments, cards, tickets, Checklists, documents, Vault items, and supported app settings. When a backup includes Vault data, a password protects the encrypted package containing the Vault encryption key; it does not encrypt the entire backup file. Restore supported data or selected sections on a compatible device, subject to backup integrity and compatibility. Before updating, create and check a recent independent backup; ForMemo recommends disabling automatic app updates and installing updates manually."),
            icon: "externaldrive.badge.timemachine",
            tint: .indigo
        ),
        .init(
            title: String(localized:"Settings Backup"),
            description: String(localized:"Your appearance preferences, navigation settings, badge settings and other supported preferences can be included in backups and restored independently from your data."),
            icon: "gearshape.2",
            tint: .gray
        ),
        .init(
            title: String(localized: "Free Personal Project and Important Use Limits"),
            description: String(localized: "ForMemo is a personal, non-commercial project provided free of charge, without advertising, subscriptions, in-app purchases, donations, or other financial compensation. Do not rely on it for emergencies or critical activities, or as the sole means of monitoring health, medication, safety, security, dependent persons or animals, or deadlines where a missed or delayed alert could cause harm. The developer does not provide professional support, guaranteed response times, or data recovery. Development, maintenance, updates, or distribution may be discontinued, subject to applicable law. Keep independent backups of important information."),
            icon: "exclamationmark.shield",
            tint: .orange
        ),
        .init(
            title: String(localized:"Explore the FAQs"),
            description: String(localized:"Find more information about ForMemo’s features and how to use them. Browse the frequently asked questions for detailed explanations and practical guidance."),
            icon: "questionmark.circle",
            tint: .blue
        )
    ]
    
    private var steps: [AppQuickGuide] { Self.stepsData }
    
    // MARK: - UI
    
    var body: some View {
        NavigationStack {
            ZStack {
                AppGlassBackground()

                TabView(selection: $selectedPage) {
                    ForEach(steps) { step in
                        let index = steps.firstIndex(where: { $0.id == step.id }) ?? 0

                        GeometryReader { geometry in
                            ScrollView(.vertical) {
                                VStack(spacing: 12) {
                                    Image(systemName: step.icon)
                                        .font(.system(size: 44))
                                        .foregroundStyle(step.tint)

                                    Text(step.title)
                                        .font(.system(size: 21, weight: .semibold))
                                        .multilineTextAlignment(.center)
                                        .fixedSize(horizontal: false, vertical: true)

                                    Text(step.description)
                                        .font(.system(size: 17))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(index == steps.count - 1 ? .leading : .center)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .padding(.horizontal, 24)

                                    if index == steps.count - 1 {
                                        Button {
                                            isFAQPresented = true
                                        } label: {
                                            Label("View FAQs", systemImage: "arrow.up.right")
                                                .font(.headline)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 12)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .padding(.horizontal, 40)
                                        .padding(.top, 8)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .center)
                                .offset(y: -20)
                            }
                            .scrollIndicators(.hidden)
                        }
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
            }
            .navigationTitle("Quick Guide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $isFAQPresented) {
                NavigationStack {
                    FAQView()
                }
            }
        }
    }
}
