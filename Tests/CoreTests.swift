import Foundation
import CoreGraphics

@main
enum CoreTests {
    static var count = 0
    static func check(_ pass: Bool, _ message: String) {
        if !pass { fatalError(message) }
        count += 1
    }

    static func main() {
        let a = ProcessKey(pid: 5, launched: Date(timeIntervalSince1970: 1), bundleID: "example.first")
        let b = ProcessKey(pid: 6, launched: nil, bundleID: "example.second")
        let reboot = ProcessKey(pid: 5, launched: Date(timeIntervalSince1970: 2), bundleID: a.bundleID)
        let frame = CGRect(x: 10, y: 5, width: 600, height: 400)
        let second = frame.offsetBy(dx: -650, dy: 50)
        func window(_ rect: CGRect?, _ title: String = "same") -> WindowRow {
            WindowRow(id: UUID(), owner: a, title: title, frame: rect, minimized: false, hidden: false)
        }
        func surface(_ id: UInt32, _ rect: CGRect, title: String? = "same", pid: pid_t = 5) -> Surface {
            Surface(id: id, pid: pid, bounds: rect, title: title)
        }
        let one = window(frame), two = window(second), three = window(frame)
        let s = surface(1, frame), t = surface(2, second), other = surface(3, frame, pid: b.pid)
        check(Matcher.pair([one,two],[t,s,other]) == [one.id:1,two.id:2], "duplicate titles, different positions")
        check(Matcher.pair([one,three],[s]).isEmpty, "one surface claimed twice")
        check(Matcher.pair([one],[s,surface(6,frame)]).isEmpty, "overlap")
        check(Matcher.pair([one],[other]).isEmpty, "foreign process")
        check(Matcher.pair([window(nil)],[s]).isEmpty, "missing geometry")
        check(Matcher.pair([one],[surface(7,frame,title:"new")]).isEmpty, "title changed during lookup")
        let visible = Surface(id: 101, pid: a.pid, bounds: frame, title: "same",
                              visibility: .init(onScreen: true, active: true))
        let inactive = Surface(id: 102, pid: a.pid, bounds: frame, title: "same",
                               visibility: .init(onScreen: false, active: false))
        check(Matcher.pair([one], [visible, inactive])[one.id] == 101, "select visible backing window")
        check(Matcher.pair([one], [inactive, visible])[one.id] == 101, "reverse backing order")
        check(Matcher.pair([one,three], [visible,inactive]).isEmpty, "two AX handles remain ambiguous")
        check(Matcher.pair([one], [visible,s]).isEmpty, "unknown visibility is not inactive")
        var duplicate = inactive
        duplicate.visibility = .onScreen
        check(Matcher.pair([one], [visible,duplicate]).isEmpty, "two visible surfaces")
        duplicate.visibility = .init(onScreen: false, active: true)
        check(Matcher.pair([one], [visible,duplicate]).isEmpty, "active but offscreen")
        duplicate.visibility = .init(onScreen: true, active: false)
        check(Matcher.pair([one], [visible,duplicate]).isEmpty, "onscreen but inactive")
        duplicate = Surface(id: 102, pid: a.pid, bounds: frame, title: nil, visibility: .inactive)
        check(Matcher.pair([one], [visible,duplicate]).isEmpty, "no unlabelled tie break")
        let hidden = WindowRow(id: UUID(), owner:a, title:"same", frame:frame, minimized:false, hidden:true)
        let mini = WindowRow(id: UUID(), owner:a, title:"same", frame:frame, minimized:true, hidden:false)
        check(Matcher.pair([hidden], [visible,inactive]).isEmpty, "hidden tie break disabled")
        check(Matcher.pair([mini], [visible,inactive]).isEmpty, "minimized tie break disabled")
        let branded = Surface(id: 103, pid: a.pid, bounds: frame, title: "same", applicationName: "Sample Browser")
        check(Matcher.pair([window(frame, "same — Sample Browser")], [branded]).count == 1, "OS owner suffix")
        check(Matcher.pair([window(frame, "same – Sample Browser（无痕）")], [branded]).count == 1, "localized app suffix")
        check(Matcher.pair([window(frame, "same - Other Browser")], [branded]).isEmpty, "wrong app suffix")
        let chrome = ProcessKey(pid: a.pid, launched: a.launched, bundleID: "com.google.Chrome")
        func browser(_ rect: CGRect, _ name: String = "same - Google Chrome") -> WindowRow {
            WindowRow(id: UUID(), owner: chrome, title: name, frame: rect, minimized: false, hidden: false)
        }
        let tab = browser(frame)
        let tab2 = browser(second)
        check(Matcher.pair([tab, tab2], [t, s]) == [tab.id: 1, tab2.id: 2], "Chrome AX suffix with same-title windows")
        check(Matcher.pair([tab, browser(frame)], [s, surface(5, frame)]).isEmpty, "Chrome ambiguous geometry")
        check(Matcher.pair([tab], [other]).isEmpty, "Chrome candidate from wrong pid")
        check(Matcher.pair([window(frame, "same - Google Chrome")], [s]).isEmpty, "other application suffix")
        check(Matcher.pair([browser(frame, "new - Google Chrome")], [s]).isEmpty, "Chrome renamed page")
        check(Matcher.pair([tab], [t]).isEmpty, "Chrome suffix cannot override geometry")
        let profile = browser(frame,"Project - Google Chrome - Work")
        let privateA = browser(frame,"Chat - Google Chrome（无痕）")
        let privateB = browser(frame,"Chat: Docs - Google Chrome（无痕）")
        let privateC = browser(frame,"Research - Google Chrome (Incognito)")
        let sameSize = [surface(11,frame,title:"Project"), surface(12,frame,title:"Chat"),
                        surface(13,frame,title:"Chat: Docs"), surface(14,frame,title:"Research")]
        check(Matcher.pair([privateA, privateB, privateC, profile], sameSize.reversed()) ==
              [profile.id:11,privateA.id:12,privateB.id:13,privateC.id:14], "four overlapping Chrome windows")
        check(Matcher.pair([privateB],[sameSize[1]]).isEmpty, "no prefix-only private title match")
        check(Matcher.pair([privateA, browser(frame, "Chat - Google Chrome - User")],
                           [sameSize[1], surface(15,frame,title:"Chat")]).isEmpty, "same page across profiles stays ambiguous")
        check(Matcher.pair([browser(frame,"Project - Google Chrome extension")],[sameSize[0]]).isEmpty,
              "do not strip unrelated application text")
        check(Matcher.displayTitle(profile) == "Project · Work", "show profile hint")
        check(Matcher.displayTitle(privateA) == "Chat（无痕）", "retain privacy indicator")
        check(Matcher.chromeTitle("Google Chrome") == nil, "standalone name")
        check(Matcher.chromeTitle("Notes - Google Chrome - Google Chrome（无痕）")?.page == "Notes - Google Chrome",
              "preserve embedded application text in page title")
        let start = String(repeating: "A", count: 32), end = String(repeating: "文", count: 32)
        let page = start + "section" + end
        let longTab = browser(frame, page + " - Google Chrome")
        let shortened = start + "…" + end
        let shortSurface = surface(16, frame, title: shortened)
        check(Matcher.pair([longTab, privateA, privateB, privateC], [shortSurface] + sameSize.dropFirst()) ==
              [longTab.id:16,privateA.id:12,privateB.id:13,privateC.id:14], "Chrome shortened title among overlapping windows")
        check(Matcher.pair([longTab], [surface(17, frame, title: page)])[longTab.id] == 17, "long title still matches exactly")
        let alternateTab = browser(frame, start + "another" + end + " - Google Chrome（无痕）")
        check(Matcher.pair([longTab, alternateTab], [shortSurface]).isEmpty, "two pages share the shortened title")
        check(Matcher.pair([longTab], [shortSurface, surface(18, frame, title: shortened)]).isEmpty,
              "two surfaces share the shortened title")
        check(Matcher.pair([longTab], [surface(19, frame, title: start + "…" + start)]).isEmpty,
              "shortened title requires both ends")
        check(Matcher.pair([longTab], [surface(20, frame, title: start + "..." + end)]).isEmpty,
              "three literal dots are not a Chrome ellipsis")
        check(Matcher.pair([browser(frame, start + "x" + end + " - Google Chrome")], [shortSurface]).isEmpty,
              "same-length page with a different middle")
        check(Matcher.pair([window(frame, page + " - Google Chrome")], [shortSurface]).isEmpty,
              "shortened title matching is Chrome only")
        // Both lengths occur at the same window size as the page changes.
        let mixed = String(repeating: "文", count: 10) + String(repeating: "a", count: 54)
        let narrow = surface(23, frame, title: String(mixed.prefix(24)) + "…" + String(mixed.suffix(24)))
        let wide = String(repeating: "a", count: 33) + "omitted!" + end
        let uneven = surface(24, frame, title: String(wide.prefix(33)) + "…" + end)
        let mixedTab = browser(frame, mixed + " - Google Chrome - Work")
        let wideTab = browser(frame, wide + " - Google Chrome")
        check(Matcher.pair([mixedTab, wideTab, privateA], [uneven, sameSize[1], narrow]) ==
              [mixedTab.id:23, wideTab.id:24, privateA.id:12], "variable Chrome elision at 24/24 and 33/32")
        let unevenOtherSide = surface(27, frame, title: String(wide.prefix(24)) + "…" + String(wide.suffix(29)))
        check(Matcher.pair([wideTab], [unevenOtherSide])[wideTab.id] == 27, "both sides may retain different lengths")
        let sameEnds = String(mixed.prefix(24)) + "different middle" + String(mixed.suffix(24))
        check(Matcher.pair([mixedTab, browser(frame, sameEnds + " - Google Chrome")], [narrow]).isEmpty,
              "variable elision retains ambiguity checks")
        check(Matcher.pair([wideTab], [surface(25, frame, title: "aaa…文文文")]).isEmpty,
              "short fragments do not identify a Chrome window")
        check(Matcher.pair([wideTab], [surface(26, frame, title: "a…" + end)]).isEmpty,
              "one-sided ellipsis is not a match")
        let statusTab = browser(frame, mixed + " - 内存用量高 - 934 MB - Google Chrome - Work")
        check(Matcher.pair([statusTab], [narrow])[statusTab.id] == 23, "memory usage with variable elision")
        let memoryPage = "Editor - 内存用量高 - 824 MB"
        let memoryTab = browser(frame, memoryPage + " - Google Chrome - Work")
        let editor = surface(21, frame, title: "Editor")
        check(Matcher.pair([memoryTab, privateA, privateB, privateC], [editor] + sameSize.dropFirst()) ==
              [memoryTab.id:21,privateA.id:12,privateB.id:13,privateC.id:14], "Chrome AX memory usage among overlapping windows")
        let longMemoryTab = browser(frame, page + " - 内存用量 - 1.2 GB - Google Chrome（无痕）")
        check(Matcher.pair([longMemoryTab], [shortSurface])[longMemoryTab.id] == 16,
              "remove memory usage before comparing shortened Chrome title")
        for status in ["High memory usage - 1,234 MB", "Memory usage - 562\u{a0}MB", "高記憶體用量 - 1.1 GB"] {
            let withStatus = browser(frame, "Editor - " + status + " - Google Chrome")
            check(Matcher.pair([withStatus], [editor])[withStatus.id] == 21, "localized Chrome memory usage")
        }
        for suffix in ["内存用量高", "内存用量高 - bad MB", "内存用量 - 12 MB - more", "Quota - 824 MB"] {
            let otherPage = browser(frame, "Editor - " + suffix + " - Google Chrome")
            check(Matcher.pair([otherPage], [editor]).isEmpty, "do not strip unrelated Chrome title text")
        }
        let literal = surface(22, frame, title: memoryPage)
        check(Matcher.pair([memoryTab], [literal])[memoryTab.id] == 22, "retain literal memory-like page title")
        check(Matcher.pair([memoryTab], [editor, literal]).isEmpty, "ambiguous literal and stripped page")
        check(Matcher.pair([memoryTab, browser(frame, "Editor - Google Chrome")], [editor]).isEmpty,
              "different Chrome windows cannot claim one surface after removing memory usage")
        check(Matcher.pair([window(frame, memoryTab.title)], [editor]).isEmpty, "memory suffix is Chrome only")
        check(Matcher.pair([one],[surface(7,frame,title:nil)])[one.id] == 7, "SCK title missing")
        check(Matcher.pair([window(frame,"")],[s]).count == 1, "untitled")
        check(Matcher.pair([one],[surface(7,frame.offsetBy(dx: 3,dy:0))]).isEmpty, "moved")
        check(Matcher.pair([one],[surface(7,frame.offsetBy(dx: 1,dy:0))]).count == 1, "rounding")
        for n in [1, 5, 15] {
            let boxes = (0..<n).map { frame.offsetBy(dx: CGFloat(18 * $0),dy:0) }
            let ws = boxes.map { window($0) }
            let surfaces = boxes.enumerated().map { surface(UInt32($0.offset + 1),$0.element) }
            let bindings = Matcher.pair(ws, surfaces.reversed())
            check(ws.enumerated().allSatisfy { bindings[$0.element.id] == UInt32($0.offset+1) }, "order independence")
        }

        var hover = Hover()
        let icon = Anchor(process: a, frame: frame, edge: .bottom)
        let alternate = Anchor(process: b, frame: second, edge: .left)
        hover.enter(icon, now: 0, delay: 0.2)
        let first = hover.generation
        hover.enter(icon, now: 0.1, delay: 0.2)
        check(!hover.startIfReady(now: 0.199), "early deadline")
        check(hover.startIfReady(now: 0.2), "stable hover")
        check(!hover.startIfReady(now: 0.4), "duplicate scan")
        hover.exit(now: 1, delay: 0.18)
        hover.exit(now: 1.1, delay: 0.18)
        check(hover.hideAt == 1.18, "dismissal shouldn't drift")
        hover.keep()
        check(hover.hideAt == nil, "move into panel")
        hover.enter(alternate, now: 2, delay: 0.2)
        hover.enter(icon, now: 2.1, delay: 0.2)
        check(hover.generation != first && !hover.startIfReady(now: 2.2), "A-B-A")
        hover.exit(now: 2.2, delay: 0.1)
        check(hover.anchor == nil, "left during delay")
        hover.enter(icon, now: 3, delay: 0)
        hover.reset(suppress: true)
        hover.enter(icon, now: 3.1, delay: 0)
        check(hover.anchor == nil, "don't reopen on click")
        hover.exit(now: 3.2, delay: 0)
        hover.enter(icon, now: 3.3, delay: 0)
        check(hover.startIfReady(now: 3.3), "re-entry after click")
        let before = hover.generation
        hover.enter(Anchor(process: reboot,frame: frame,edge: .bottom),now: 4,delay: 0)
        check(hover.generation != before, "recycled PID")
        let intent = Intent()
        intent.cancel()
        check(!intent.active, "cancelled request")

        var cache = CostCache<Int, String>(limit: 10, maximum: 2)
        cache.put("a",for: 1,cost: 4,now: 0); cache.put("b",for: 2,cost: 4,now: 1)
        check(cache.value(1,now: 2,ttl: 2) == "a","cache hit")
        cache.put("c",for: 3,cost: 4,now: 3)
        check(cache.count == 2 && cache.value(2,now: 3,ttl: 9) == nil, "LRU")
        check(cache.value(1,now: 3,ttl: 2) == nil && cache.cost == 4,"time to live")
        cache.put("large",for: 7,cost: 9,now: 5)
        check(cache.count == 1 && cache.cost == 9,"cost cap")
        cache.put("too large",for: 7,cost: 11,now: 6)
        check(cache.cost == 0,"reject oversized")
        cache.put("x",for: 1,cost: 4,now: 8)
        cache.purge { _,_ in true }
        check(cache.count == 0,"permission revoked")
        var slots = Slots<CaptureTicket>(2)
        let x = CaptureTicket(token: UUID(), row: one.id)
        let y = CaptureTicket(token: UUID(), row: one.id)
        let z = CaptureTicket(token: UUID(), row: two.id)
        check(slots.begin(x) && !slots.begin(x), "deduplicate")
        check(slots.begin(y) && !slots.begin(z), "cancelled jobs still consume a slot")
        slots.finish(x)
        check(slots.begin(z) && slots.active.contains(y), "late completion")

        let area = CGRect(x: -1440, y: -300, width: 1440, height: 880)
        check(Geometry.flip(Geometry.flip(area,primaryTop: 900), primaryTop: 900) == area, "coordinate roundtrip")
        for edge: Edge in [.bottom, .left, .right] {
            let item = CGRect(x: edge == .left ? -1435 : -60, y: edge == .bottom ? -295 : 60, width: 50,height: 50)
            let result = Geometry.popup(icon: item, edge: edge, area: area, desired: CGSize(width: 800,height: 320))
            check(area.contains(result),"clamped bounds")
            check(Geometry.edge(dock:nil,icon:item,screen:area) == edge,"side inference")
            let p: CGPoint
            switch edge {
            case .bottom: p = CGPoint(x:item.midX, y:item.maxY+5)
            case .left: p = CGPoint(x:item.maxX+5, y:item.midY)
            case .right: p = CGPoint(x:item.minX-5, y:item.midY)
            }
            check(Geometry.bridge(p, icon:item,edge:edge,panel:result),"icon to panel corridor")
        }
        check(Geometry.popup(icon: frame,edge:.bottom,area:area,desired: CGSize(width:9999,height:9999)) == area,"oversized panel")
        print("\(count) core assertions passed")
    }
}
