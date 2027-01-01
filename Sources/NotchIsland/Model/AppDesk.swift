import AppKit

/// Apps that come and go: one on a disk image you've opened, one you've dropped on the notch, one you want rid of.
extension IslandModel {
    // MARK: Going

    /// The Apps page, with this app and everything that belongs to it. Nothing goes before you've seen it and said so.
    func uninstall(_ app: URL) {
        if let objection = apps.remover.start(app) {
            showPeek(.info(symbol: "hand.raised.fill", text: objection), for: 2.8)
            // (Another one is still on its way, perhaps waiting for your answer to macOS. That's what you see then.)
            guard apps.remover.isBusy else { return }
        }
        open(tab: .apps)
        keyboardHold = true
    }

    func wireApps() {
        wireUpdates()
        apps.onUninstall = { [weak self] in self?.uninstall($0) }
        apps.remover.onDone = { [weak self] app, size in
            guard let self else { return }
            self.apps.forget(app.url)
            // (With the page in front of you, you've seen it.)
            guard !self.isOpen || self.tab != .apps else { return }
            self.notify(Notice(id: "uninstalled", symbol: "trash.fill", color: .red, title: "\(app.name) is gone", detail: "\(UninstallView.size(size)) in the Trash"), for: 4)
        }
    }

    // MARK: This one

    /// A newer NotchIsland. It asks once, and again after a few days if the answer was "Later".
    func wireUpdates() {
        updater.onFound = { [weak self] version in
            guard let self else { return }
            let store = UserDefaults.standard
            let asked = store.object(forKey: "updateAskedAt") as? Date ?? .distantPast
            guard store.string(forKey: "updateAskedFor") != version || Date().timeIntervalSince(asked) > 3 * 86_400 else { return }
            store.set(version, forKey: "updateAskedFor")
            store.set(Date(), forKey: "updateAskedAt")
            self.offerUpdate(to: version)
        }
    }

    private func offerUpdate(to version: String, trouble: String? = nil) {
        let card = trouble.map { Notice(id: "update", symbol: "exclamationmark.triangle.fill", color: .orange, title: "Not updated yet", detail: $0, choices: [.init(title: "Later"), .init(title: "Try Again", isMain: true)]) }
            ?? Notice(id: "update", symbol: "arrow.down.app.fill", color: .blue, title: "NotchIsland \(version) is here", detail: "Takes a few seconds. Everything stays as you set it.", choices: [.init(title: "Later"), .init(title: "Update", isMain: true)], app: Bundle.main.bundleURL)
        notify(card, for: 20) { [weak self] index in
            guard index == 1, let self else { return }
            self.notify(Notice(id: "update", symbol: "arrow.down.app.fill", color: .blue, title: "Updating NotchIsland…", detail: "It starts again by itself", app: Bundle.main.bundleURL, progress: self.updater.progress), for: 900)
            self.updater.install { [weak self] in self?.offerUpdate(to: version, trouble: $0) }
        }
    }

    // MARK: Coming

    /// A drive was plugged in, or a disk image opened. With an app on that one, the notch offers to put it in its place.
    func connected(_ drive: SystemWatch.Drive) {
        let tell = { [weak self] in
            guard let self, self.prefs.driveAlerts else { return }
            self.remember(drive)
            self.showPeek(.drive(name: drive.name), for: 6)
        }
        guard prefs.installOffers else { return tell() }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let offer = Installer.offer(on: drive.url)
            DispatchQueue.main.async { if let offer { self?.ask(about: offer) } else { tell() } }
        }
    }

    private func ask(about offer: Installer.Offer) {
        var card = Notice(id: "install", symbol: "arrow.down.app.fill", color: .blue, title: "Install \(offer.name)?", detail: offer.version.name.isEmpty ? "Puts it in Applications" : "Version \(offer.version.name)",
                          choices: [.init(title: "Not Now"), .init(title: "Install", isMain: true)], app: offer.app)
        let old = offer.oldVersion?.name ?? ""
        switch offer.verdict {
        case .new: break
        case .update:
            card.title = "Update \(offer.name)?"
            card.detail = old == offer.version.name ? "A newer build of \(old)" : "From \(old) to \(offer.version.name)"
            if offer.isOwn { card.detail += ". It starts again by itself." }
            card.choices[1] = .init(title: "Update", isMain: true)
        case .same, .older:
            card.title = offer.verdict == .same ? "\(offer.name) is up to date" : "Your \(offer.name) is newer"
            card.detail = offer.verdict == .same ? "You have \(old) already" : "You have \(old), this is \(offer.version.name)"
            card.choices = [.init(title: "Eject")]
            return notify(card, for: 9) { index in if index == 0, let volume = offer.volume { SystemWatch.eject(volume) { _ in } } }
        }
        notify(card, for: 20) { [weak self] index in if index == 1 { self?.install(offer) } }
    }

    /// An app dropped on the notch, from wherever it is.
    func install(_ app: URL) {
        if Installer.isInPlace(app) { return showPeek(.info(symbol: "checkmark.circle.fill", text: "It’s in Applications already"), for: 2.4) }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let offer = Installer.offer(for: app)
            DispatchQueue.main.async {
                guard let offer else { self?.showPeek(.info(symbol: "hand.raised.fill", text: "That app stays where it is"), for: 2.6); return }
                self?.install(offer)
            }
        }
    }

    private func install(_ offer: Installer.Offer) {
        let progress = Installer.Progress(), isUpdate = offer.old != nil
        let card = Notice(id: "install", symbol: "arrow.down.app.fill", color: .blue, title: "\(isUpdate ? "Updating" : "Installing") \(offer.name)…", detail: "Into Applications", app: offer.app, progress: progress)
        notify(card, for: 900)
        let say: (String) -> Void = { [weak self] words in DispatchQueue.main.async { var now = card; now.detail = words; self?.notify(now, for: 900) } }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var wasOpen = false
            let result = Result { () throws -> URL in
                try Installer.install(offer, tell: progress.tell) { old in
                    // Everything's ready; only now does the old one have to go.
                    wasOpen = DispatchQueue.main.sync { !Uninstaller.running(in: old).isEmpty }
                    guard wasOpen else { return true }
                    say("Closing the old one first…")
                    return Installer.close(old)
                } onQuestion: { say("macOS has a question for you") }
            }
            DispatchQueue.main.async { self?.installed(offer, result, wasOpen: wasOpen) }
        }
    }

    private func installed(_ offer: Installer.Offer, _ result: Result<URL, Error>, wasOpen: Bool) {
        switch result {
        case .failure(let error):
            if case .noFinder? = error as? Installer.Trouble {
                return notify(Notice(id: "install", symbol: "hand.raised.fill", color: .orange, title: "\(offer.name) isn’t installed", detail: error.localizedDescription, choices: [.init(title: "Allow…", isMain: true)]), for: 20) { if $0 == 0 { Permission.automation.openSettings() } }
            }
            let again = (error as? Installer.Trouble)?.canTryAgain == true
            notify(Notice(id: "install", symbol: "exclamationmark.triangle.fill", color: .orange, title: "\(offer.name) isn’t installed", detail: error.localizedDescription, choices: again ? [.init(title: "Try Again", isMain: true)] : []), for: again ? 20 : 8) { [weak self] index in
                if index == 0 { self?.install(offer) }
            }
        case .success(let place):
            if let volume = offer.volume { SystemWatch.eject(volume) { _ in } }
            if offer.isOwn { retract("install"); return Installer.startAgain(at: place) }
            if wasOpen { SearchIndex.launch(place) }
            apps.refresh()
            // What it came in has done its duty.
            let rest = offer.image ?? (offer.volume == nil ? offer.app : nil)
            var choices = [Notice.Choice(title: wasOpen ? "Done" : "Open", isMain: true)]
            if rest != nil { choices.insert(.init(title: offer.image == nil ? "Trash Original" : "Trash Image"), at: 0) }
            notify(Notice(id: "install", symbol: "checkmark", color: .green, title: offer.old == nil ? "\(offer.name) is installed" : "\(offer.name) is up to date", detail: offer.version.name.isEmpty ? "In Applications" : "Version \(offer.version.name)", choices: choices, app: place), for: 12) { [weak self] index in
                guard let index else { return }
                if index == choices.count - 1 { if !wasOpen { SearchIndex.launch(place) }; return }
                guard let rest else { return }
                NSWorkspace.shared.recycle([rest]) { _, error in
                    DispatchQueue.main.async { self?.showPeek(.info(symbol: error == nil ? "trash.fill" : "exclamationmark.triangle.fill", text: error == nil ? "In the Trash" : "It couldn’t be moved to the Trash"), for: 2.4) }
                }
            }
        }
    }
}
