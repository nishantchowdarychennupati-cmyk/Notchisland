import AppKit
import Network
import SwiftUI

/// Files and text to and from a phone, whatever make it is: NotchIsland shows a code, the phone opens a page over your own
/// Wi-Fi. No app on the phone and no account. It's only there while the window is open.
final class PhoneDrop: ObservableObject {
    static let shared = PhoneDrop()
    @Published private(set) var address: String?
    @Published private(set) var problem: String?
    @Published fileprivate(set) var got: [String] = []
    private var listener: NWListener?
    private var open: [ObjectIdentifier: NWConnection] = [:]
    private let queue = DispatchQueue(label: "notchisland.phone", qos: .userInitiated)
    /// Only who has seen the code knows this.
    private var word = ""
    private var files: [URL] = []
    private static let most: Int64 = 20_000_000_000

    func show() {
        start()
        ToolWindow.show("phone", "Phone", NSSize(width: 560, height: 320), onEnd: { self.stop() }) { PhoneView(drop: self) }
    }

    private func start() {
        guard listener == nil else { return }
        (got, problem) = ([], nil)
        word = (0..<20).map { _ in String("abcdefghijkmnpqrstuvwxyz23456789".randomElement()!) }.joined()
        let setup = NWParameters.tcp
        setup.allowLocalEndpointReuse = true
        guard let host = Self.here() else { return problem = "This Mac isn’t in a network" }
        guard let listener = try? NWListener(using: setup) else { return problem = "No connection can be opened" }
        listener.newConnectionHandler = { [weak self] in self?.meet($0) }
        listener.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                guard let self, self.listener === listener else { return }
                if case .ready = state, let port = listener.port { self.address = "http://\(host):\(port.rawValue)/\(self.word)" }
                if case .failed(let error) = state { self.problem = error.localizedDescription; self.stop() }
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }
    private func stop() {
        listener?.cancel()
        (listener, address) = (nil, nil)
        queue.async { self.open.values.forEach { $0.cancel() }; self.open = [:] }
    }

    /// This Mac's address in the Wi-Fi or on the cable.
    private static func here() -> String? {
        var first: UnsafeMutablePointer<ifaddrs>?, found: [String: String] = [:]
        guard getifaddrs(&first) == 0 else { return nil }
        defer { freeifaddrs(first) }
        for item in sequence(first: first!, next: { $0.pointee.ifa_next }) {
            guard let address = item.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_INET), item.pointee.ifa_flags & UInt32(IFF_LOOPBACK) == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found[String(cString: item.pointee.ifa_name)] = String(cString: host)
        }
        return found.filter { $0.key.hasPrefix("en") }.min { $0.key < $1.key }?.value ?? found["bridge100"]
    }

    // MARK: A very small web server

    private func meet(_ line: NWConnection) {
        open[ObjectIdentifier(line)] = line
        line.stateUpdateHandler = { [weak self, weak line] state in
            guard let line else { return }
            switch state { case .failed, .cancelled: self?.open[ObjectIdentifier(line)] = nil; default: break }
        }
        line.start(queue: queue)
        head(line, Data())
    }

    private func head(_ line: NWConnection, _ so: Data) {
        line.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isOver, error in
            guard let self, error == nil, let data else { return line.cancel() }
            let all = so + data
            guard let end = all.range(of: Data("\r\n\r\n".utf8)) else { return all.count > 32_768 || isOver ? line.cancel() : self.head(line, all) }
            let lines = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), first = lines[0].components(separatedBy: " ")
            var fields: [String: String] = [:]
            for text in lines.dropFirst() { if let colon = text.firstIndex(of: ":") { fields[text[..<colon].lowercased()] = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces) } }
            guard first.count > 1 else { return line.cancel() }
            self.answer(line, first[0], first[1].components(separatedBy: "/").filter { !$0.isEmpty }, fields, Data(all[end.upperBound...]))
        }
    }

    private func answer(_ line: NWConnection, _ method: String, _ path: [String], _ fields: [String: String], _ rest: Data) {
        guard path.first == word else { return reply(line, "404 Not Found", "text/plain", Data("Nothing here".utf8)) }
        let length = Int64(fields["content-length"] ?? "") ?? 0
        switch (method, path.dropFirst().first) {
        case ("GET", nil):
            MainLoop.perform {
                let model = Toolbox.shared.model, files = Array((model?.shelf.items ?? []).filter { !$0.hasDirectoryPath }.prefix(40)), text = NSPasteboard.general.string(forType: .string) ?? ""
                self.queue.async { self.files = files; self.reply(line, "200 OK", "text/html; charset=utf-8", Data(Self.page(files.map(\.lastPathComponent), String(text.prefix(20_000))).utf8)) }
            }
        case ("GET", "file"):
            guard let n = path.last.flatMap(Int.init), files.indices.contains(n), let from = try? FileHandle(forReadingFrom: files[n]), let size = try? from.seekToEnd() else { return reply(line, "404 Not Found", "text/plain", Data()) }
            try? from.seek(toOffset: 0)
            let name = CloudPlace.escape(files[n].lastPathComponent)
            line.send(content: Data("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: \(size)\r\nContent-Disposition: attachment; filename*=UTF-8''\(name)\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in self.send(from, line) })
        case ("POST", "text"):
            guard length < 2_000_000 else { return line.cancel() }
            gather(line, rest, Int(length)) { data in
                let text = String(decoding: data, as: UTF8.self)
                DispatchQueue.main.async { ToolWindow.copy(text); self.got.insert("Text copied", at: 0); Toolbox.shared.say("iphone", "Text from your phone copied") }
                self.reply(line, "200 OK", "text/plain", Data("ok".utf8))
            }
        case ("POST", "file"):
            guard length > 0, length < Self.most else { return reply(line, "413 Too Large", "text/plain", Data()) }
            var name = (fields["x-name"]?.removingPercentEncoding ?? "File").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").filter { !$0.isNewline }
            while name.hasPrefix(".") { name.removeFirst() }
            if name.isEmpty { name = "File" }
            name = String(name.suffix(180))
            let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0], middle = folder.appendingPathComponent(".notchisland-\(UUID().uuidString)")
            guard FileManager.default.createFile(atPath: middle.path, contents: nil), let to = try? FileHandle(forWritingTo: middle) else { return reply(line, "500 Error", "text/plain", Data()) }
            take(line, rest, length, to) { ok in
                try? to.close()
                guard ok else { try? FileManager.default.removeItem(at: middle); return line.cancel() }
                var place = folder.appendingPathComponent(name), n = 2
                while FileManager.default.fileExists(atPath: place.path) { place = folder.appendingPathComponent((name as NSString).deletingPathExtension + " \(n)").appendingPathExtension((name as NSString).pathExtension); n += 1 }
                do { try FileManager.default.moveItem(at: middle, to: place) } catch { return self.reply(line, "500 Error", "text/plain", Data()) }
                DispatchQueue.main.async {
                    Toolbox.shared.model?.shelf.add([place])
                    self.got.insert(place.lastPathComponent, at: 0)
                    Toolbox.shared.card("phone", "iphone", .green, "From your phone", place.lastPathComponent, ["Show in Finder"], files: [place], for: 8) { if $0 == 0 { NSWorkspace.shared.activateFileViewerSelecting([place]) } }
                }
                self.reply(line, "200 OK", "text/plain", Data("ok".utf8))
            }
        default: reply(line, "404 Not Found", "text/plain", Data())
        }
    }

    private func gather(_ line: NWConnection, _ so: Data, _ length: Int, _ done: @escaping (Data) -> Void) {
        if so.count >= length { return done(so.prefix(length)) }
        line.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isOver, error in
            guard error == nil, let data, !data.isEmpty || !isOver else { return line.cancel() }
            self?.gather(line, so + data, length, done)
        }
    }
    /// Straight to the disk: a long film doesn't fit into memory.
    private func take(_ line: NWConnection, _ part: Data, _ left: Int64, _ to: FileHandle, _ done: @escaping (Bool) -> Void) {
        let use = part.prefix(Int(min(Int64(part.count), left)))
        do { try to.write(contentsOf: use) } catch { return done(false) }
        let left = left - Int64(use.count)
        guard left > 0 else { return done(true) }
        line.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isOver, error in
            guard let self, error == nil, let data, !data.isEmpty else { return done(false) }
            self.take(line, data, left, to, done)
        }
    }
    private func send(_ from: FileHandle, _ line: NWConnection) {
        guard let part = try? from.read(upToCount: 1 << 20), !part.isEmpty else { try? from.close(); return line.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in line.cancel() }) }
        line.send(content: part, completion: .contentProcessed { [weak self] error in if error == nil { self?.send(from, line) } else { try? from.close(); line.cancel() } })
    }
    private func reply(_ line: NWConnection, _ status: String, _ type: String, _ body: Data) {
        line.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n".utf8) + body, completion: .contentProcessed { _ in line.cancel() })
    }

    private static func safe(_ text: String) -> String { text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }

    private static func page(_ files: [String], _ text: String) -> String {
        """
        <!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><title>NotchIsland</title>
        <style>:root{color-scheme:dark}*{box-sizing:border-box}body{margin:0;padding:28px 20px 60px;background:#000;color:#fff;font:17px/1.45 -apple-system,system-ui,sans-serif;max-width:560px;margin:auto}h1{font-size:28px;margin:0 0 20px}h2{font-size:17px;margin:32px 0 10px}
        label.send,button{display:block;width:100%;border:0;border-radius:16px;padding:16px;font:600 17px -apple-system,system-ui,sans-serif;text-align:center;background:#0a84ff;color:#fff}button.soft{background:#1c1c1e;margin-top:10px}textarea{width:100%;height:120px;border:0;border-radius:16px;padding:14px;background:#1c1c1e;color:#fff;font:inherit}
        a{display:block;padding:14px 16px;background:#1c1c1e;color:#fff;text-decoration:none;border-radius:14px;margin-bottom:8px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#bar{height:6px;border-radius:3px;background:#1c1c1e;margin-top:14px;overflow:hidden}#bar i{display:block;height:100%;width:0;background:#30d158;transition:width .2s}p{color:#98989f;margin:10px 0 0}</style>
        <h1>To your Mac</h1><label class="send">Choose Photos or Files<input id="f" type="file" multiple hidden></label><div id="bar"><i></i></div><p id="say">They land in Downloads and on the shelf.</p>
        <h2>Text</h2><textarea id="t" placeholder="Write or paste something"></textarea><button class="soft" onclick="send()">Copy to the Mac</button>
        <h2>From your Mac</h2>\(files.isEmpty && text.isEmpty ? "<p>Put files on NotchIsland’s shelf, then load this page again.</p>" : "")\(files.enumerated().map { "<a href=\"file/\($0)\" download>\(safe($1))</a>" }.joined())\(text.isEmpty ? "" : "<textarea readonly id=\"c\">\(safe(text))</textarea><p>That’s what’s on the Mac’s clipboard.</p>")
        <script>const base=location.pathname.replace(/\\/$/,''),say=t=>document.getElementById('say').textContent=t,bar=document.querySelector('#bar i');
        document.querySelectorAll('a').forEach(a=>a.href=base+'/'+a.getAttribute('href'));
        function put(f){return new Promise((ok,no)=>{const x=new XMLHttpRequest();x.open('POST',base+'/file');x.setRequestHeader('X-Name',encodeURIComponent(f.name));x.upload.onprogress=e=>bar.style.width=100*e.loaded/e.total+'%';x.onload=()=>x.status==200?ok():no();x.onerror=no;x.send(f)})}
        document.getElementById('f').onchange=async e=>{let n=0;const all=[...e.target.files];for(const f of all){say('Sending '+f.name+'…');try{await put(f);n++}catch{say(f.name+' didn’t arrive. Try again.');return}}say(n==1?'It’s on your Mac.':n+' files are on your Mac.');e.target.value=''};
        async function send(){const t=document.getElementById('t');if(!t.value)return;const r=await fetch(base+'/text',{method:'POST',body:t.value});say(r.ok?'Copied to the Mac.':'That didn’t work.');if(r.ok)t.value=''}</script></html>
        """
    }
}

private struct PhoneView: View {
    @ObservedObject var drop: PhoneDrop
    var body: some View {
        HStack(spacing: 24) {
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white).frame(width: 210, height: 210)
                .overlay { if let address = drop.address, let image = WifiCard.code(address) { Image(nsImage: image).interpolation(.none).resizable().padding(12) } else if drop.problem == nil { ProgressView() } }
            VStack(alignment: .leading, spacing: 10) {
                Text("Point your phone’s camera at it").font(.title3.weight(.semibold))
                Text("The page that opens sends photos, files and text to this Mac, and shows what’s on your shelf and clipboard. iPhone and Android, without an app.").foregroundStyle(.secondary)
                if let problem = drop.problem { Label(problem, systemImage: "wifi.exclamationmark").foregroundStyle(.orange) }
                ForEach(Array(drop.got.prefix(3).enumerated()), id: \.offset) { Label($1, systemImage: "checkmark.circle.fill").foregroundStyle(.green).lineLimit(1).truncationMode(.middle) }
                Spacer(minLength: 0)
                Text("Both have to be in the same Wi-Fi. What’s sent isn’t encrypted, so use it in a network you trust. Close this window and the page is gone.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(26)
    }
}
