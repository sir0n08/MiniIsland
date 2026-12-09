import AppKit

struct SearchResult: Identifiable, Equatable {
    enum Kind { case app, file, suggestion, assistant }

    var id: String { url.absoluteString }
    let url: URL
    let name: String
    let subtitle: String
    /// 실기기처럼 부제 끝에 폴더 기호와 함께 붙는 상위 폴더 이름. 파일만.
    var folder: String? = nil
    let kind: Kind
    /// 파일·앱 아이콘. 추천 검색어는 nil이고 돋보기 기호를 쓴다. AI 항목은 그 앱 아이콘(없으면 nil).
    let icon: NSImage?
    /// icon이 없을 때 쓸 SF Symbol 이름.
    var symbol = "magnifyingglass"

    var isApp: Bool { kind == .app }
}

/// macOS Spotlight 인덱스(NSMetadataQuery)로 이름 검색을 하고, 웹 추천 검색어를 덧붙인다.
/// 검색어가 비어 있으면 최근에 쓴 앱을 추천한다(실기기 Spotlight의 "Siri 제안"처럼).
@Observable
final class SpotlightSearch {
    var query = "" { didSet { if query != oldValue { schedule() } } }
    private(set) var results: [SearchResult] = []
    var selection = 0

    static let maxResults = 6
    /// 추천 검색어가 들어갈 자리는 이만큼 남긴다.
    static let maxLocalWithSuggestions = 3

    @ObservationIgnored private let metadata = NSMetadataQuery()
    @ObservationIgnored private var debounce: DispatchWorkItem?
    @ObservationIgnored private var suggestTask: URLSessionDataTask?
    @ObservationIgnored private var local: [SearchResult] = []
    @ObservationIgnored private var suggestions: [SearchResult] = []
    /// ChatGPT 앱이 없을 때 쓰는 chatgpt.com 아이콘. 로고를 앱에 넣어 배포하지 않도록 처음 한 번 받아 캐시에 둔다.
    @ObservationIgnored private lazy var chatGPTIcon: NSImage? = Self.loadCachedSiteIcon()
    @ObservationIgnored private var fetchingChatGPTIcon = false

    init() {
        metadata.searchScopes = [NSMetadataQueryLocalComputerScope]
        metadata.sortDescriptors = [NSSortDescriptor(key: kMDItemLastUsedDate as String, ascending: false)]
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(forName: name, object: metadata, queue: .main) { [weak self] _ in
                self?.collect()
            }
        }
    }

    var selected: SearchResult? {
        results.indices.contains(selection) ? results[selection] : nil
    }

    /// 검색창에 회색으로 이어 보여줄 나머지 글자. 선택된 항목 이름이 검색어로 시작할 때만.
    var completion: String {
        guard let top = selected, !query.isEmpty,
              top.name.lowercased().hasPrefix(query.lowercased()) else { return "" }
        return String(top.name.dropFirst(query.count))
    }

    /// 검색을 열 때 부른다. 빈 검색어 상태의 추천 앱을 채운다.
    func begin() {
        schedule()
    }

    func reset() {
        query = ""
        debounce?.cancel()  // query를 바꾸며 잡힌 검색도 취소
        suggestTask?.cancel()
        metadata.stop()
        local = []
        suggestions = []
        results = []
        selection = 0
    }

    func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        selection = (selection + delta + results.count) % results.count
    }

    /// Tab: 회색 추천 글자를 받아들여 검색어로 채운다.
    func acceptCompletion() {
        if let selected { query = selected.name }
    }

    func openSelected() {
        if let selected { NSWorkspace.shared.open(selected.url) }
    }

    func revealSelected() {
        guard let selected else { return }
        if selected.kind == .suggestion || selected.kind == .assistant {
            NSWorkspace.shared.open(selected.url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([selected.url])
        }
    }

    // MARK: 검색

    /// 타자 칠 때마다 검색하지 않도록 잠깐 모았다가 실행한다.
    private func schedule() {
        debounce?.cancel()
        suggestTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespaces)
        suggestions = []
        if q.isEmpty { local = [] }
        let work = DispatchWorkItem { [weak self] in
            self?.start(q)
            if !q.isEmpty, AppSettings.shared.webSuggestions { self?.fetchSuggestions(q) }
        }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (q.isEmpty ? 0 : 0.12), execute: work)
    }

    private func start(_ q: String) {
        metadata.stop()
        if q.isEmpty {
            let monthAgo = Date().addingTimeInterval(-30 * 86400)
            metadata.predicate = NSPredicate(format: "%K == %@ AND %K > %@",
                                             kMDItemContentType as String, "com.apple.application-bundle",
                                             kMDItemLastUsedDate as String, monthAgo as NSDate)
        } else {
            // LIKE의 와일드카드 문자는 검색어에서 지운다.
            let term = q.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "?", with: "")
            metadata.predicate = NSPredicate(format: "%K LIKE[cd] %@", kMDItemDisplayName as String, "*\(term)*")
        }
        metadata.start()
    }

    private func collect() {
        metadata.disableUpdates()
        defer { metadata.enableUpdates() }

        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var ranked: [(score: Int, order: Int, url: URL, name: String, item: NSMetadataItem)] = []
        for i in 0..<min(metadata.resultCount, 300) {
            guard let item = metadata.result(at: i) as? NSMetadataItem,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !Self.isNoise(path) else { continue }
            let url = URL(fileURLWithPath: path)
            let isApp = path.hasSuffix(".app")
            var name = item.value(forAttribute: NSMetadataItemDisplayNameKey) as? String ?? url.lastPathComponent
            if isApp, name.hasSuffix(".app") { name = String(name.dropLast(4)) }

            var score = isApp ? 0 : 4
            if !q.isEmpty, name.lowercased().hasPrefix(q) { score -= 2 }
            ranked.append((score, i, url, name, item))
        }

        local = ranked
            .sorted { ($0.score, $0.order) < ($1.score, $1.order) }
            .prefix(Self.maxResults)
            .map { r in
                let isApp = r.url.pathExtension == "app"
                return SearchResult(
                    url: r.url,
                    name: r.name,
                    subtitle: isApp ? (q.isEmpty ? "최근 사용" : "응용 프로그램") : Self.modified(r.item),
                    folder: isApp ? nil : r.url.deletingLastPathComponent().lastPathComponent,
                    kind: isApp ? .app : .file,
                    icon: NSWorkspace.shared.icon(forFile: r.url.path)
                )
            }
        merge()
    }

    /// 로컬 결과를 앞에, 웹 추천 검색어를 뒤에 둔다.
    /// 로컬 결과가 검색어로 시작하지 않으면 추천 검색어를 맨 위로 올려 회색 자동완성에 쓴다.
    private func merge() {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let localCount = suggestions.isEmpty ? Self.maxResults : Self.maxLocalWithSuggestions
        var head = Array(local.prefix(localCount))
        var tail = Array(suggestions.prefix(Self.maxResults - head.count))
        let localPrefix = head.first.map { $0.name.lowercased().hasPrefix(q) } ?? false
        if !localPrefix, let i = tail.firstIndex(where: { $0.name.lowercased().hasPrefix(q) && $0.name.count > q.count }) {
            head.insert(tail.remove(at: i), at: 0)
        }
        results = head + tail
        // 검색어가 있으면 맨 아래에 설정에서 고른 AI에게 묻는 줄을 늘 둔다.
        if !q.isEmpty, let ask = askAssistant(query.trimmingCharacters(in: .whitespaces)) {
            results = Array(results.prefix(Self.maxResults - 1)) + [ask]
        }
        selection = min(selection, max(0, results.count - 1))
    }

    // MARK: 웹 추천 검색어

    /// Google 추천 검색어 API. 응답은 ["검색어", ["추천1", "추천2", ...], ...].
    private func fetchSuggestions(_ q: String) {
        var comps = URLComponents(string: "https://suggestqueries.google.com/complete/search")!
        comps.queryItems = [
            URLQueryItem(name: "client", value: "firefox"),
            URLQueryItem(name: "hl", value: Locale.current.language.languageCode?.identifier ?? "ko"),
            URLQueryItem(name: "q", value: q),
        ]
        guard let url = comps.url else { return }
        let task = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  json.count > 1, let terms = json[1] as? [String] else { return }
            DispatchQueue.main.async {
                guard let self, self.query.trimmingCharacters(in: .whitespaces) == q else { return }
                let lower = q.lowercased()
                self.suggestions = terms
                    .filter { $0.lowercased() != lower }
                    .prefix(Self.maxResults)
                    .compactMap { term in
                        Self.webSearchURL(term).map {
                            SearchResult(url: $0, name: term, subtitle: "웹에서 검색", kind: .suggestion, icon: nil)
                        }
                    }
                self.merge()
            }
        }
        suggestTask = task
        task.resume()
    }

    private static func webSearchURL(_ term: String) -> URL? {
        var comps = URLComponents(string: "https://www.google.com/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: term)]
        return comps.url
    }

    // MARK: AI에게 묻기

    /// 설정에서 고른 AI에게 질문을 넘기는 줄. 끄기면 nil.
    /// - Claude: 데스크톱 앱이 있으면 claude:// 링크로 새 대화를 열어 입력창에 질문을 채우고,
    ///   없으면 브라우저의 claude.ai로 연다. 보내기는 사용자가 누른다.
    /// - ChatGPT: 브라우저에서 chatgpt.com/?q= 를 연다. 질문이 바로 전송된다.
    private func askAssistant(_ question: String) -> SearchResult? {
        let assistant = AppSettings.shared.aiAssistant
        let base: String, extra: [URLQueryItem], app: URL?, symbol: String
        switch assistant {
        case .off:
            return nil
        case .claude:
            app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop")
            base = app == nil ? "https://claude.ai/new" : "claude://claude.ai/new"
            extra = app == nil ? [] : [URLQueryItem(name: "surface", value: "chat")]
            symbol = "sparkle"
        case .chatGPT:
            app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.chat")
            base = "https://chatgpt.com/"
            extra = []
            symbol = "bubble.left.and.text.bubble.right"
        }
        var comps = URLComponents(string: base)!
        comps.queryItems = [URLQueryItem(name: "q", value: question)] + extra
        guard let url = comps.url else { return nil }
        var icon = app.map { NSWorkspace.shared.icon(forFile: $0.path) }
        if icon == nil, assistant == .chatGPT {
            icon = chatGPTIcon
            if icon == nil { fetchChatGPTIcon() }
        }
        return SearchResult(url: url, name: question, subtitle: "\(assistant.title)에게 묻기", kind: .assistant,
                            icon: icon, symbol: symbol)
    }

    private static var siteIconCache: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("local.miniisland/chatgpt-icon.png")
    }

    private static func loadCachedSiteIcon() -> NSImage? {
        guard let path = siteIconCache, let logo = NSImage(contentsOf: path) else { return nil }
        return tile(logo)
    }

    /// chatgpt.com 첫 화면의 apple-touch-icon을 받는다. 파일 이름에 해시가 붙어 바뀌므로 주소를 고정하지 않는다.
    /// 검색어는 보내지 않는다. 실패하면 기호를 그대로 쓰고, 다음에 다시 검색할 때 또 시도한다.
    private func fetchChatGPTIcon() {
        guard !fetchingChatGPTIcon, let cache = Self.siteIconCache else { return }
        fetchingChatGPTIcon = true
        let site = URL(string: "https://chatgpt.com/")!
        var request = URLRequest(url: site)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        let finish: (Data?) -> Void = { [weak self] data in
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetchingChatGPTIcon = false
                guard let data, let logo = NSImage(data: data) else { return }
                try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cache)
                self.chatGPTIcon = Self.tile(logo)
                self.merge()
            }
        }
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data, let html = String(data: data, encoding: .utf8),
                  let pattern = try? Regex(#"rel="apple-touch-icon"[^>]*href="([^"]+)""#),
                  let href = html.firstMatch(of: pattern)?.output[1].substring,
                  let iconURL = URL(string: String(href), relativeTo: site) else { return finish(nil) }
            URLSession.shared.dataTask(with: iconURL) { data, response, _ in
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                finish(ok ? data : nil)
            }.resume()
        }.resume()
    }

    /// 웹 아이콘(흰 바탕의 로고)을 앱 아이콘처럼 둥근 판 위에, 앱 아이콘과 같은 여백으로 놓는다.
    private static func tile(_ logo: NSImage) -> NSImage {
        NSImage(size: NSSize(width: 128, height: 128), flipped: false) { rect in
            let body = rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1)
            let path = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
            NSColor.white.setFill()
            path.fill()
            path.addClip()
            logo.draw(in: body)
            return true
        }
    }

    // MARK: 도우미

    /// 시스템 내부 파일, 숨김 파일, 앱 번들 속 파일은 뺀다.
    private static func isNoise(_ path: String) -> Bool {
        if path.hasSuffix(".app") { return path.contains(".app/") }
        return path.hasPrefix("/System/") || path.hasPrefix("/Library/") || path.hasPrefix("/private/")
            || path.contains("/Library/") || path.contains("/.") || path.contains(".app/")
    }

    /// 수정 시각. 오늘이면 "오늘 오전 9:34", 아니면 날짜.
    private static func modified(_ item: NSMetadataItem) -> String {
        guard let date = item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date else { return "" }
        return Calendar.current.isDateInToday(date)
            ? "오늘 " + date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .omitted)
    }
}
