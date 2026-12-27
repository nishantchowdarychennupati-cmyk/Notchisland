import AppKit
let names = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init)
let missing = names.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
print("error-check symbols:", names.count, "missing:", missing)
