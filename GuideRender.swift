import SwiftUI

/// `--render-guide <dir>`: every tour and news page as `tour-<id>.png`, `tour-<id>-dark.png`, `news-<id>…`, after the
/// kit's content checks. Draws offscreen only: no status item, Accessibility, Sparkle, defaults or log.
@MainActor
func renderGuide(to dir: URL) -> Bool {
    _ = NSApplication.shared
    let all = GuideApp.tour + GuideApp.news
    var problems: [String] = []
    func check(_ ok: Bool, _ what: String) { if !ok { problems.append(what) } }
    let tourIDs = Set(GuideApp.tour.map(\.id))
    check(Set(GuideApp.tour.map(\.id)).count == GuideApp.tour.count && Set(GuideApp.news.map(\.id)).count == GuideApp.news.count, "unique ids")
    check(GuideApp.news.count <= 12, "at most 12 news pages")
    check(GuideApp.news.allSatisfy { $0.guide.map(tourIDs.contains) ?? true }, "Show in Guide points at a tour page")
    check(Set(all.map(\.art)) == Set(GuideArt.allCases), "every picture is used")
    check(GuideVersion(GuideApp.reviewedFor) != nil, "reviewedFor parses")
    for page in all {
        for stamp in [page.introduced] + (page.updated.map { [$0] } ?? []) { check(stamp == "NEXT" || GuideVersion(stamp) != nil, "\(page.id): stamp \(stamp)") }
        check((page.changed != nil) == (page.updated != nil), "\(page.id): changed exactly when updated")
        check(page.title.count <= 40 && page.text.count <= 240 && (page.changed?.count ?? 0) <= 90 && !page.picture.isEmpty, "\(page.id): copy lengths")
        let label = page.list == .news ? GuidePageLabel(badge: "Updated in 0.10.0", changed: page.changed) : GuidePageLabel(badge: "Updated")
        let text = NSHostingView(rootView: GuideText(page: page, label: label, isNews: page.list == .news)
            .frame(width: GuideText.area.width, alignment: .leading))
        check(text.fittingSize.height <= GuideText.area.height, "\(page.id): text fits (\(Int(text.fittingSize.height)) pt)")
    }
    guard problems.isEmpty else {
        FileHandle.standardError.write(Data("guide content: \(problems.joined(separator: "; "))\n".utf8))
        return false
    }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func pages(_ list: [GuidePage], _ prefix: String, labels: [GuidePageLabel]? = nil) -> Bool {
        list.indices.allSatisfy { i in
            [false, true].allSatisfy { dark in
                let model = GuideModel(pages: list, labels: labels, isNews: prefix == "news")
                model.page = i
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let host = NSHostingView(rootView: GuideView(model: model, close: {}).background(Color(nsColor: .windowBackgroundColor)))
                host.frame.size = host.fittingSize
                let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
                window.contentView = host
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))  // let SwiftUI settle before drawing
                host.layoutSubtreeIfNeeded()
                guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
                host.cacheDisplay(in: host.bounds, to: rep)
                let url = dir.appendingPathComponent("\(prefix)-\(list[i].id)\(dark ? "-dark" : "").png")
                return (try? rep.representation(using: .png, properties: [:])?.write(to: url)) != nil
            }
        }
    }
    let ok = pages(GuideApp.tour, "tour")
        && pages(GuideApp.news, "news", labels: GuideApp.news.map { GuidePageLabel(badge: GuideSchedule.badge($0, seen: "0").text) })
    if ok { print("wrote \(dir.path)") }
    return ok
}
