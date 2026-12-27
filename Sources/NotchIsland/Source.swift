import AppKit

/// 지금 소리를 내고 있는 서비스.
enum Source: Equatable {
    case appleMusic
    case spotify
    case youtube
    case youtubeMusic
    case app(bundle: String, name: String)

    var name: String {
        switch self {
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .youtube: "YouTube"
        case .youtubeMusic: "YouTube Music"
        case .app(_, let name): name
        }
    }

    static func from(url: String) -> Source? {
        guard let host = URL(string: url)?.host()?.lowercased() else { return nil }
        if host == "music.youtube.com" { return .youtubeMusic }
        if host == "youtu.be" || host == "youtube.com" || host.hasSuffix(".youtube.com") { return .youtube }
        if host == "open.spotify.com" { return .spotify }
        if host == "music.apple.com" { return .appleMusic }
        return nil
    }
}

/// 브라우저는 재생 정보에 사이트를 알려주지 않으므로, 제목이 같은 탭의 주소로 알아낸다.
enum BrowserTabs {
    private static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.brave.Browser", "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi", "com.naver.Whale",
    ]
    private static let safari = "com.apple.Safari"
    private static let queue = DispatchQueue(label: "browser.tabs", qos: .userInitiated)

    static func supports(_ bundle: String) -> Bool { bundle == safari || chromium.contains(bundle) }

    /// 탭 주소를 찾는다. focus 가 true 면 그 탭을 앞으로 가져온다.
    static func find(title: String, in bundle: String, focus: Bool,
                     completion: @escaping (String?) -> Void) {
        guard supports(bundle) else { return completion(nil) }
        queue.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            // 제목은 코드가 아니라 인자로 넘긴다.
            p.arguments = ["-e", script(for: bundle), title, focus ? "1" : "0"]
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            var url: String?
            if (try? p.run()) != nil {
                let data = out.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if p.terminationStatus == 0, !text.isEmpty { url = text }
            }
            DispatchQueue.main.async { completion(url) }
        }
    }

    private static func script(for bundle: String) -> String {
        let isSafari = bundle == safari
        let titleProp = isSafari ? "name" : "title"
        let select = isSafari
            ? "set current tab of (window id wid) to tab n of (window id wid)"
            : "set active tab index of (window id wid) to n"
        return """
        on run argv
            set needle to item 1 of argv
            set wid to missing value
            set n to 0
            set found to ""
            set exact to false
            tell application id "\(bundle)"
                repeat with w in windows
                    set i to 0
                    repeat with t in tabs of w
                        set i to i + 1
                        set u to URL of t
                        if u is not missing value then
                            if (\(titleProp) of t) contains needle then
                                set wid to id of w
                                set n to i
                                set found to u
                                set exact to true
                                exit repeat
                            else if found is "" and (u contains "youtube.com/watch" or u contains "youtube.com/shorts" or u contains "open.spotify.com") then
                                set wid to id of w
                                set n to i
                                set found to u
                            end if
                        end if
                    end repeat
                    if exact then exit repeat
                end repeat
                if found is not "" and item 2 of argv is "1" then
                    \(select)
                    set index of (window id wid) to 1
                    activate
                end if
            end tell
            return found
        end run
        """
    }
}
