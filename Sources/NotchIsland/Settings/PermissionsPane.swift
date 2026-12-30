import SwiftUI

/// Everything NotchIsland may use, in one place, with a button that always leads somewhere.
struct PermissionsPane: View {
    @ObservedObject private var center = PermissionCenter.shared

    var body: some View {
        Form {
            if PermissionCenter.isMisplaced {
                Section {
                    Label("Move NotchIsland into your Applications folder and open it from there. Opened from the disk image or Downloads, macOS forgets what you allow.",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                row(.accessibility)
                row(.screenRecording)
                if center.needsRelaunch {
                    LabeledContent("Switched on Screen Recording? It counts from the next start.") {
                        Button("Reopen NotchIsland") { PermissionCenter.relaunch() }
                    }
                }
                if Permission.hasNewLists, center.isAllowed(.accessibility) {
                    LabeledContent {
                        Button("Open Settings…") { SystemSettingsLink.open("Privacy_Accessibility") }
                    } label: {
                        Text("The blue mark in the menu bar")
                        Text("macOS shows it while an app uses this permission. To hide it for NotchIsland, click ⓘ beside it in that list and switch Live Activities off.")
                    }
                }
            } header: {
                Text("For the most")
            } footer: {
                Note("Press Allow, and a small guide beside System Settings shows what to click. This page notices by itself, and what you’ve allowed stays when NotchIsland is updated.")
            }
            Section("When you use them") {
                ForEach([Permission.calendars, .reminders, .microphone, .speech, .systemAudio, .camera, .automation, .location, .bluetooth, .notifications, .fullDisk]) { row($0) }
            }
        }
        .onAppear { center.refresh() }
    }

    private func row(_ permission: Permission) -> some View {
        HStack(spacing: 12) {
            Image(systemName: Symbol.first(permission.symbol, "lock.fill"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(permission.title)
                Text(permission == .accessibility && center.isAllowedInPart ? "Allowed for a few apps only. It takes all of them." : permission.purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            PermissionButton(permission: permission)
        }
        .padding(.vertical, 2)
    }
}

/// "Allowed" with a tick, or the button that gets you there.
struct PermissionButton: View {
    let permission: Permission
    @ObservedObject private var center = PermissionCenter.shared

    var body: some View {
        let allowed = center.isAllowed(permission)
        ZStack(alignment: .trailing) {
            if allowed {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
            } else if center.waiting.contains(permission) {
                ProgressView().controlSize(.small).accessibilityLabel("Waiting for your answer").transition(.opacity)
            } else if permission == .automation, center.hasNoPlayer {
                Text("On first use").foregroundStyle(.secondary).transition(.opacity)
                    .help("macOS asks as soon as you play something in Music or Spotify")
            } else {
                // (About the players macOS can be made to ask as often as you like.)
                let isBeyondAsking = permission != .automation && (center.state(permission) == .denied || center.asked.contains(permission))
                Button(isBeyondAsking ? "Open Settings…" : "Allow…") { center.ask(permission) }
                    .transition(.opacity)
            }
        }
        .animation(Motion.move, value: allowed)
        .animation(Motion.move, value: center.waiting)
        .animation(Motion.move, value: center.hasNoPlayer)
    }
}

/// A line under a switch whose feature is waiting for a permission. It goes away by itself once that's given.
struct PermissionNote: View {
    let permission: Permission
    @ObservedObject private var center = PermissionCenter.shared

    var body: some View {
        if !center.isAllowed(permission) {
            LabeledContent {
                PermissionButton(permission: permission)
            } label: {
                Label("Needs \(permission.title)", systemImage: "hand.raised.fill").foregroundStyle(.orange)
            }
        }
    }
}
