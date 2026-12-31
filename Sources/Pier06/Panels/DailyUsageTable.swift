import Pier06Core
import SwiftUI

struct UsagePage {
    static let size = 2
    let sources: ArraySlice<Platform>
    let index: Int
    let count: Int

    init(_ platforms: [Platform], page: Int) {
        let count = max(1, (platforms.count + Self.size - 1) / Self.size)
        self.count = count
        index = min(count - 1, max(0, page))
        sources = platforms.dropFirst(index * Self.size).prefix(Self.size)
    }
}

struct DailyUsageTable: View {
    let snapshot: Snapshot
    @State private var index = 0

    private var page: UsagePage { UsagePage(snapshot.metrics.platforms, page: index) }

    var body: some View {
        let page = page
        let columns = page.sources.map { snapshot.shownUsage($0) } + [snapshot.shownUsage()]
        return VStack(spacing: 0) {
            if page.count > 1 {
                HStack(spacing: 6) {
                    Text(L("usage.allHint"))
                    Spacer()
                    arrow(-1, page)
                    Text("\(page.index + 1) / \(page.count)")
                    arrow(1, page)
                }.font(.system(size: 11)).foregroundStyle(c(mist)).frame(height: 30)
            }
            HStack(spacing: 5) {
                Text("Token").frame(width: 104, alignment: .leading)
                ForEach(page.sources, id: \.self) { source in
                    HStack(spacing: 5) {
                        SourceBadge(platform: source)
                        Text(source.localizedName).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity, alignment: .trailing)
                }
                Text(page.count > 1 ? L("usage.all") : L("wall.total")).foregroundStyle(c(jade))
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 8).frame(height: 30)
            c(jade).opacity(0.25).frame(height: 1)
            row(L("usage.input"), \.input, columns)
            row(L("usage.read"), \.cacheRead, columns, detail: true)
            row(L("usage.write"), \.cacheWrite, columns, detail: true)
            c(jade).opacity(0.25).frame(height: 1).padding(.top, 5)
            row(L("usage.output"), \.output, columns, color: amber)
            row(L("usage.reason"), \.reasoning, columns, detail: true)
            row(L("usage.total"), \.total, columns, color: jade)
                .background(c(jade).opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(c(jade).opacity(0.33), lineWidth: 0.8))
                .padding(.top, 7)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("usage.formula"))
                Text(L("usage.key"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .font(.system(size: 11)).foregroundStyle(c(mist))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 7).padding(.top, 10)
        }
        .onChange(of: snapshot.metrics.platforms) { _, _ in index = 0 }
    }

    private func arrow(_ offset: Int, _ page: UsagePage) -> some View {
        let target = page.index + offset
        let enabled = (0..<page.count).contains(target)
        return Button { index = target } label: {
            Image(systemName: offset > 0 ? "chevron.right" : "chevron.left")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(LinkStyle())
        .disabled(!enabled).opacity(enabled ? 1 : 0.35)
        .help(offset > 0 ? L("usage.next") : L("usage.previous"))
    }

    private func row(_ title: String, _ field: KeyPath<DailyUsage, TokenSum>, _ columns: [DailyUsage?],
                     detail: Bool = false, color: Ink = foam) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: 5) {
                if detail { Image(systemName: "arrow.turn.down.right").font(.system(size: 9)) }
                Text(title).lineLimit(1).minimumScaleFactor(0.72)
            }.frame(width: 104, alignment: .leading)
            ForEach(columns.indices, id: \.self) { i in
                let amount = columns[i]?[keyPath: field]
                let value = Display.number(amount?.value)
                let partial = amount?.partial == true
                Text(value + (partial ? "*" : ""))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .foregroundStyle(c(amount?.value == nil || detail ? mist : color))
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                    .help(partial ? L("usage.partial") : (amount?.value == nil ? L("usage.empty") : value + " tok"))
            }
        }
        .font(.system(size: detail ? 11.5 : 13, weight: detail ? .medium : .bold))
        .foregroundStyle(c(detail ? mist : color))
        .padding(.horizontal, 8).frame(height: detail ? 24 : 32)
    }
}
