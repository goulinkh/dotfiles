// Makes one app the Mac's default for a list of file types; run by
// setup-rex-links.sh as: swift default-app.swift BUNDLE_ID TYPE...
// A TYPE is a type identifier such as public.plain-text, or an extension with
// its dot, such as .lua. Uses AppKit, since duti can't set extensions that
// have no type of their own.
//
// Prints "changed N", then "refused TYPE..." and fails if macOS kept another
// app for some.
import AppKit
import UniformTypeIdentifiers

let args = Array(CommandLine.arguments.dropFirst())
guard let bundleID = args.first,
      let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
else {
    print("refused everything: no app has that bundle ID")
    exit(2)
}

func isDefault(for type: UTType) -> Bool {
    let current = NSWorkspace.shared.urlForApplication(toOpen: type)
    return current?.standardizedFileURL.path == app.standardizedFileURL.path
}

var changed = 0
var failed: [String] = []
for name in args.dropFirst() {
    let type = name.hasPrefix(".")
        ? UTType(filenameExtension: String(name.dropFirst()))
        : UTType(name)
    guard let type else {
        failed.append(name)
        continue
    }
    if isDefault(for: type) { continue }
    try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpen: type)
    // macOS asks the user to confirm, then applies the change a moment later,
    // so wait for each to show before going on.
    var tries = 0
    while !isDefault(for: type) && tries < 600 {
        try? await Task.sleep(nanoseconds: 100_000_000)
        tries += 1
    }
    if isDefault(for: type) {
        changed += 1
    } else {
        failed.append(name)
    }
}
print("changed \(changed)")
if !failed.isEmpty {
    print("refused " + failed.joined(separator: " "))
    exit(1)
}
