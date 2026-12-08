// Rex Zed Links: the Mac's default app for text and code files, built by
// setup-rex-links.sh.
//
// When you cmd+click a path in a Rex pane on another machine, the Rex app
// downloads the file to ~/Downloads/Rex/<host>/ and opens that copy in the
// default app. This app looks up where the copy came from and has Zed open
// the file itself on that machine over SSH remoting, so edits on either side
// show up on the other. Any other file goes to Zed as it is.
import AppKit

// Rex marks each copy with a JSON note of the file it was made from.
let remoteFileAttribute = "com.superlogical.rex.remote-file"

struct RemoteFile: Decodable {
    struct Source: Decodable {
        let path: String
    }
    let source: Source
}

// The zed:// URL of the file a Rex copy was made from, or nil for a file that
// isn't one. The folder that holds the copy is named after its host, which
// has to be a name `ssh` reaches from this Mac.
func remoteURL(for copy: URL) -> URL? {
    let size = getxattr(copy.path, remoteFileAttribute, nil, 0, 0, 0)
    guard size > 0 else { return nil }
    var note = Data(count: size)
    let read = note.withUnsafeMutableBytes {
        getxattr(copy.path, remoteFileAttribute, $0.baseAddress, size, 0, 0)
    }
    guard read == size,
          let remote = try? JSONDecoder().decode(RemoteFile.self, from: note),
          remote.source.path.hasPrefix("/")
    else { return nil }
    let host = copy.deletingLastPathComponent().lastPathComponent
    var url = URLComponents()
    url.scheme = "zed"
    url.host = "ssh"
    url.path = "/" + host + remote.source.path
    return url.url
}

final class Delegate: NSObject, NSApplicationDelegate {
    private var pending = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Files arrive just after launch. Without any, there is nothing to do.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if self.pending == 0 { NSApp.terminate(nil) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let zed = ["dev.zed.Zed", "dev.zed.Zed-Preview"].lazy
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .first
        let options = NSWorkspace.OpenConfiguration()
        for url in urls {
            pending += 1
            let done: (NSRunningApplication?, Error?) -> Void = { _, _ in
                DispatchQueue.main.async { self.finished() }
            }
            if let remote = remoteURL(for: url) {
                NSWorkspace.shared.open(remote, configuration: options, completionHandler: done)
            } else if let zed {
                NSWorkspace.shared.open(
                    [url], withApplicationAt: zed, configuration: options, completionHandler: done)
            } else {
                finished()
            }
        }
    }

    private func finished() {
        pending -= 1
        if pending == 0 { NSApp.terminate(nil) }
    }
}

let delegate = Delegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.run()
