# Test only: says aloud what is sent to players and what comes back. Changes no behaviour.
B='Sources/NotchIsland/Services/'
def edit(p,reps):
    s=open(B+p).read()
    for a,b in reps:
        assert s.count(a)>=1,(p,a[:90]); s=s.replace(a,b)
    open(B+p,'w').write(s)
edit('MediaController.swift',[
 ('    private func send(_ command: String) {\n','    private func send(_ command: String) {\n        niSay("SEND \\(command) source=\\(current?.source.rawValue ?? "nil") app=\\(current?.appBundleID ?? "")")\n'),
 ('to \\(command)")?.executeAndReturnError(&error)','to \\(command)")?.executeAndReturnError(&error)\n            niSay("SCRIPT \\(command) error=\\(error?[NSAppleScript.errorNumber] ?? 0) \\(error?[NSAppleScript.errorMessage] ?? "")")'),
 ('        guard let output = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue,\n','        let answer = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue\n        niSay("QUERY \\(source.rawValue) error=\\(error?[NSAppleScript.errorNumber] ?? 0) \\(answer ?? "-")")\n        guard let output = answer,\n'),
 ('        if current != pick { current = pick }','        if current != pick { current = pick; niSay("NOW \\(pick?.source.rawValue ?? "nil") \\(pick?.appBundleID ?? "") playing=\\(pick?.isPlaying ?? false) \\(pick?.title ?? "")") }'),
])
s=open(B+'MediaController.swift').read()+'\nfunc niSay(_ s: String) { FileHandle.standardError.write("\\(Date().timeIntervalSince1970) \\(s)\\n".data(using: .utf8)!) }\n'; open(B+'MediaController.swift','w').write(s)
edit('SystemNowPlaying.swift',[
 ('            p.standardError = FileHandle.nullDevice\n            try? p.run()','            let said = Pipe(); p.standardError = said\n            try? p.run(); p.waitUntilExit()\n            niSay("HELPER \\(args) exit=\\(p.terminationStatus) \\(String(data: said.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "")")'),
])
