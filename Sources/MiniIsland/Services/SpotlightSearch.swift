import AppKit

struct SearchResult: Identifiable, Equatable {
    enum Kind { case app, file, suggestion }

    var id: String { url.absoluteString }
    let url: URL
    let name: String
    let subtitle: String
    /// 실기기처럼 부제 끝에 폴더 기호와 함께 붙는 상위 폴더 이름. 파일만.
    var folder: String? = nil
    let kind: Kind
    /// 파일·앱 아이콘. 추천 검색어는 nil이고 돋보기 기호를 쓴다.
    let icon: NSImage?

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
        if selected.kind == .suggestion {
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
