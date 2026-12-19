import SwiftUI
import AppKit

public struct UMLDiagramView: View {
    @EnvironmentObject var appState: AppState

    @State private var nodePositions: [String: CGPoint] = [:]
    @State private var dragOffsets: [String: CGSize] = [:]
    @State private var selectedNode: String?
    @State private var zoom: CGFloat = 0.92
    @State private var panOffset: CGSize = .zero
    @State private var activePanDrag: CGSize = .zero
    @State private var showManyToManyArcs: Bool = true
    @State private var showCreateTableSheet = false

    private let cardWidth: CGFloat = 266
    private let headerHeight: CGFloat = 42
    private let rowHeight: CGFloat = 26

    private let oneToOneColor = Color(red: 0.22, green: 0.74, blue: 0.97)   // Sky Cyan
    private let manyToManyColor = Color(red: 0.72, green: 0.45, blue: 0.98) // Neon Violet

    /// Logical M:N pairs inferred from Junction Tables
    private struct ManyToManyLink: Identifiable {
        let id: String
        let junctionTable: String
        let tableA: String
        let tableB: String
    }

    private var manyToManyLinks: [ManyToManyLink] {
        var links: [ManyToManyLink] = []
        for table in appState.tables where table.isJunctionTable {
            let targets = Array(Set(table.foreignKeys.map(\.toTable))).sorted()
            if targets.count >= 2 {
                for i in 0..<targets.count {
                    for j in (i + 1)..<targets.count {
                        links.append(ManyToManyLink(
                            id: "\(table.name)::\(targets[i])::\(targets[j])",
                            junctionTable: table.name,
                            tableA: targets[i],
                            tableB: targets[j]
                        ))
                    }
                }
            }
        }
        return links
    }

    private var compositeKeyTableCount: Int {
        appState.tables.filter(\.hasCompositePrimaryKey).count
    }

    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rectangle().fill(DataXTheme.border).frame(height: 1)

            if appState.tables.isEmpty {
                ContentUnavailableView(
                    "UML Diyagramı İçin Tablo Yok",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text("Bir SQLite veritabanı açın veya yeni tablolar oluşturun.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DataXTheme.bgDeep)
            } else {
                GeometryReader { geo in
                    ZStack {
                        DataXTheme.bgDeep
                        RadialGradient(
                            colors: [DataXTheme.emerald.opacity(0.06), .clear],
                            center: .center,
                            startRadius: 20,
                            endRadius: 560
                        )
                        .allowsHitTesting(false)

                        // Hardware-accelerated dot grid + 1:1, 1:N, M:N relationship curves & badges
                        Canvas { context, size in
                            drawDotGrid(context: &context, size: size)
                            if showManyToManyArcs {
                                drawManyToManyRelationships(context: &context)
                            }
                            drawPhysicalRelationships(context: &context)
                        }
                        .gesture(
                            DragGesture()
                                .onChanged { val in activePanDrag = val.translation }
                                .onEnded { val in
                                    panOffset.width += val.translation.width
                                    panOffset.height += val.translation.height
                                    activePanDrag = .zero
                                }
                        )
                        .onTapGesture {
                            selectedNode = nil
                        }

                        // Draggable Obsidian UML Entity Cards
                        ForEach(appState.tables) { table in
                            let pos = screenPosition(for: table.name)
                            let isHighlighted = isTableHighlighted(table.name)

                            UMLEntityCard(
                                table: table,
                                isSelected: selectedNode == table.name,
                                isDimmed: selectedNode != nil && !isHighlighted,
                                cardWidth: cardWidth,
                                headerHeight: headerHeight,
                                rowHeight: rowHeight,
                                manyToManyColor: manyToManyColor,
                                onOpenTable: {
                                    appState.selectTable(table.name)
                                    appState.activeMode = .browser
                                }
                            )
                            .scaleEffect(zoom)
                            .position(pos)
                            .gesture(
                                DragGesture()
                                    .onChanged { val in
                                        dragOffsets[table.name] = CGSize(
                                            width: val.translation.width / zoom,
                                            height: val.translation.height / zoom
                                        )
                                    }
                                    .onEnded { val in
                                        let base = nodePositions[table.name] ?? CGPoint(x: 200, y: 200)
                                        nodePositions[table.name] = CGPoint(
                                            x: base.x + val.translation.width / zoom,
                                            y: base.y + val.translation.height / zoom
                                        )
                                        dragOffsets[table.name] = .zero
                                    }
                            )
                            .onTapGesture {
                                selectedNode = (selectedNode == table.name) ? nil : table.name
                            }
                        }

                        // Floating legend pill
                        VStack {
                            Spacer()
                            HStack {
                                legendPill
                                Spacer()
                            }
                            .padding(14)
                        }
                    }
                    .clipped()
                    .onAppear {
                        if nodePositions.isEmpty {
                            autoLayout(in: geo.size)
                        }
                    }
                    .onChange(of: appState.tables.map(\.name)) { _, _ in
                        autoLayout(in: geo.size)
                    }
                }
            }
        }
        .background(DataXTheme.bgDeep)
        .sheet(isPresented: $showCreateTableSheet) {
            CreateRelatedTableSheet()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(DataXTheme.emerald)
                Text("UML / ER Diyagramı")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(DataXTheme.textPrimary)
            }

            EmeraldStatusPill(text: "\(appState.tables.count) tablo · \(appState.allForeignKeys.count) FK · \(manyToManyLinks.count) M:N · \(compositeKeyTableCount) CPK")

            Spacer()

            Button {
                showManyToManyArcs.toggle()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(manyToManyColor)
                        .frame(width: 6, height: 6)
                    Text("M:N Bağları")
                }
            }
            .buttonStyle(ObsidianGhostButtonStyle(isActive: showManyToManyArcs))
            .help("Ara tablolar üzerinden Many-to-Many (M:N) doğrudan ilişki eğrilerini göster/gizle")

            Button {
                showCreateTableSheet = true
            } label: {
                Label("Yeni İlişkili Tablo", systemImage: "plus.rectangle.on.rectangle")
            }
            .buttonStyle(EmeraldPrimaryButtonStyle())

            Button {
                autoLayout(in: CGSize(width: 1180, height: 740))
                panOffset = .zero
                zoom = 0.92
            } label: {
                Label("Otomatik Yerleştir", systemImage: "square.grid.2x2")
            }
            .buttonStyle(ObsidianGhostButtonStyle())

            HStack(spacing: 4) {
                Button {
                    zoom = max(0.45, zoom - 0.12)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(ObsidianGhostButtonStyle())

                Text("\(Int(zoom * 100))%")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(DataXTheme.textSecondary)
                    .frame(width: 44)

                Button {
                    zoom = min(1.8, zoom + 0.12)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(ObsidianGhostButtonStyle())
            }

            Button {
                exportDiagramPNG()
            } label: {
                Label("PNG", systemImage: "photo.badge.arrow.down")
            }
            .buttonStyle(ObsidianGhostButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DataXTheme.bgSurface)
    }

    private var legendPill: some View {
        HStack(spacing: 13) {
            HStack(spacing: 4) {
                Image(systemName: "key.fill").foregroundStyle(DataXTheme.amber)
                Text("PK / CPK (PK1, PK2)")
            }
            HStack(spacing: 4) {
                Image(systemName: "link").foregroundStyle(DataXTheme.emerald)
                Text("FK")
            }
            HStack(spacing: 4) {
                Text("1:1").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(oneToOneColor)
                Text("Bire-Bir")
            }
            HStack(spacing: 4) {
                Text("1:N").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(DataXTheme.emerald)
                Text("Bire-Çok")
            }
            HStack(spacing: 4) {
                Text("M:N").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(manyToManyColor)
                Text("Çoka-Çok")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(DataXTheme.textSecondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(DataXTheme.bgSurface.opacity(0.94), in: Capsule())
        .overlay(Capsule().stroke(DataXTheme.border, lineWidth: 1))
    }

    // MARK: - Coordinate & Layout Math
    private func logicalPosition(for name: String) -> CGPoint {
        let base = nodePositions[name] ?? CGPoint(x: 220, y: 200)
        let drag = dragOffsets[name] ?? .zero
        return CGPoint(x: base.x + drag.width, y: base.y + drag.height)
    }

    private func screenPosition(for name: String) -> CGPoint {
        let p = logicalPosition(for: name)
        return CGPoint(
            x: p.x * zoom + panOffset.width + activePanDrag.width,
            y: p.y * zoom + panOffset.height + activePanDrag.height
        )
    }

    private func cardHeight(for table: TableInfo) -> CGFloat {
        headerHeight + CGFloat(max(1, table.columns.count)) * rowHeight + 12
    }

    private func isTableHighlighted(_ name: String) -> Bool {
        guard let sel = selectedNode else { return true }
        if sel == name { return true }
        let directFK = appState.allForeignKeys.contains {
            ($0.fromTable == sel && $0.toTable == name) ||
            ($0.toTable == sel && $0.fromTable == name)
        }
        if directFK { return true }
        return manyToManyLinks.contains {
            ($0.tableA == sel && $0.tableB == name) ||
            ($0.tableB == sel && $0.tableA == name)
        }
    }

    private func autoLayout(in size: CGSize) {
        let tables = appState.tables
        guard !tables.isEmpty else { return }

        let referencedCounts = Dictionary(grouping: appState.allForeignKeys, by: \.toTable).mapValues(\.count)
        let sorted = tables.sorted { a, b in
            let ra = referencedCounts[a.name] ?? 0
            let rb = referencedCounts[b.name] ?? 0
            if ra != rb { return ra > rb }
            return a.name < b.name
        }

        let cols = max(2, min(4, Int(ceil(sqrt(Double(sorted.count))))))
        let spacingX: CGFloat = 355
        let spacingY: CGFloat = 310
        let startX: CGFloat = 220
        let startY: CGFloat = 175

        var positions: [String: CGPoint] = [:]
        for (idx, table) in sorted.enumerated() {
            let col = idx % cols
            let row = idx / cols
            positions[table.name] = CGPoint(
                x: startX + CGFloat(col) * spacingX,
                y: startY + CGFloat(row) * spacingY
            )
        }
        nodePositions = positions
    }

    // MARK: - Canvas Rendering
    private func drawDotGrid(context: inout GraphicsContext, size: CGSize) {
        let step = 28 * zoom
        guard step >= 10 else { return }
        let offsetX = (panOffset.width + activePanDrag.width).truncatingRemainder(dividingBy: step)
        let offsetY = (panOffset.height + activePanDrag.height).truncatingRemainder(dividingBy: step)

        var path = Path()
        var x = offsetX
        while x < size.width {
            var y = offsetY
            while y < size.height {
                path.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                y += step
            }
            x += step
        }
        context.fill(path, with: .color(DataXTheme.emerald.opacity(0.11)))
    }

    private func cubicBezierMidpoint(p0: CGPoint, p1: CGPoint, p2: CGPoint, p3: CGPoint) -> CGPoint {
        let t: CGFloat = 0.5
        let u: CGFloat = 1.0 - t
        let x = u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x
        let y = u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
        return CGPoint(x: x, y: y)
    }

    private func drawCardinalityBadge(context: inout GraphicsContext, at point: CGPoint, text: String, color: Color, active: Bool) {
        let fontSize = max(8.5, 10 * zoom)
        let padX = 7 * zoom
        let padY = 3 * zoom
        let estW = CGFloat(text.count) * fontSize * 0.68 + padX * 2
        let estH = fontSize + padY * 2
        let rect = CGRect(x: point.x - estW / 2, y: point.y - estH / 2, width: estW, height: estH)
        let pill = Path(roundedRect: rect, cornerRadius: estH / 2)

        context.fill(pill, with: .color(DataXTheme.bgDeep.opacity(active ? 0.95 : 0.75)))
        context.stroke(pill, with: .color(color.opacity(active ? 0.85 : 0.3)), lineWidth: 1.2)

        let resolved = context.resolve(
            Text(text)
                .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                .foregroundColor(active ? color : DataXTheme.textMuted)
        )
        context.draw(resolved, at: point, anchor: .center)
    }

    private func drawCrowFoot(context: inout GraphicsContext, at pt: CGPoint, dir: CGFloat, color: Color, lineWidth: CGFloat) {
        var crow = Path()
        let spread = 7 * zoom
        let len = 12 * zoom
        crow.move(to: CGPoint(x: pt.x + dir * len, y: pt.y))
        crow.addLine(to: CGPoint(x: pt.x, y: pt.y - spread))
        crow.move(to: CGPoint(x: pt.x + dir * len, y: pt.y))
        crow.addLine(to: CGPoint(x: pt.x, y: pt.y + spread))
        crow.move(to: CGPoint(x: pt.x + dir * len, y: pt.y))
        crow.addLine(to: CGPoint(x: pt.x, y: pt.y))
        context.stroke(crow, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }

    private func drawOneTick(context: inout GraphicsContext, at pt: CGPoint, dir: CGFloat, color: Color, lineWidth: CGFloat) {
        var tick = Path()
        let h = 6.5 * zoom
        let x1 = pt.x - dir * 8 * zoom
        let x2 = pt.x - dir * 13 * zoom
        tick.move(to: CGPoint(x: x1, y: pt.y - h))
        tick.addLine(to: CGPoint(x: x1, y: pt.y + h))
        tick.move(to: CGPoint(x: x2, y: pt.y - h))
        tick.addLine(to: CGPoint(x: x2, y: pt.y + h))
        context.stroke(tick, with: .color(color), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
    }

    /// Draws physical 1:1 and 1:N Foreign Key relationships
    private func drawPhysicalRelationships(context: inout GraphicsContext) {
        let tableMap = Dictionary(uniqueKeysWithValues: appState.tables.map { ($0.name, $0) })

        for fk in appState.allForeignKeys {
            guard let fromTable = tableMap[fk.fromTable],
                  let toTable = tableMap[fk.toTable] else { continue }

            let card = fromTable.cardinality(for: fk)
            let baseColor = (card == .oneToOne) ? oneToOneColor : DataXTheme.emerald

            let fromCenter = screenPosition(for: fk.fromTable)
            let toCenter = screenPosition(for: fk.toTable)

            let halfW = (cardWidth * zoom) / 2
            let fromH = cardHeight(for: fromTable) * zoom
            let toH = cardHeight(for: toTable) * zoom

            let fromColIdx = fromTable.columns.firstIndex(where: { $0.name == fk.fromColumn }) ?? 0
            let toColIdx = toTable.columns.firstIndex(where: { $0.name == fk.toColumn }) ?? 0

            let fromY = fromCenter.y - fromH / 2 + (headerHeight + CGFloat(fromColIdx) * rowHeight + rowHeight / 2 + 4) * zoom
            let toY = toCenter.y - toH / 2 + (headerHeight + CGFloat(toColIdx) * rowHeight + rowHeight / 2 + 4) * zoom

            let goRight = toCenter.x >= fromCenter.x
            let startPt = CGPoint(x: fromCenter.x + (goRight ? halfW : -halfW), y: fromY)
            let endPt = CGPoint(x: toCenter.x + (goRight ? -halfW : halfW), y: toY)

            let dx = max(72 * zoom, abs(endPt.x - startPt.x) * 0.45)
            let ctrl1 = CGPoint(x: startPt.x + (goRight ? dx : -dx), y: startPt.y)
            let ctrl2 = CGPoint(x: endPt.x + (goRight ? -dx : dx), y: endPt.y)

            let isActive = selectedNode == nil || selectedNode == fk.fromTable || selectedNode == fk.toTable
            let strokeColor = isActive ? baseColor : DataXTheme.borderBright.opacity(0.35)
            let lineWidth: CGFloat = (selectedNode != nil && isActive) ? 2.4 : 1.7

            var curve = Path()
            curve.move(to: startPt)
            curve.addCurve(to: endPt, control1: ctrl1, control2: ctrl2)

            if isActive {
                context.stroke(curve, with: .color(baseColor.opacity(0.20)), style: StrokeStyle(lineWidth: lineWidth + 5, lineCap: .round))
            }
            context.stroke(curve, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            let dir: CGFloat = goRight ? 1 : -1
            if card == .oneToOne {
                // 1 : 1 -> One ticks on both ends
                drawOneTick(context: &context, at: startPt, dir: -dir, color: strokeColor, lineWidth: lineWidth)
                drawOneTick(context: &context, at: endPt, dir: dir, color: strokeColor, lineWidth: lineWidth)
            } else {
                // 1 : N -> Crow's Foot at child FK side, One tick at parent PK side
                drawCrowFoot(context: &context, at: startPt, dir: dir, color: strokeColor, lineWidth: lineWidth)
                drawOneTick(context: &context, at: endPt, dir: dir, color: strokeColor, lineWidth: lineWidth)
            }

            let mid = cubicBezierMidpoint(p0: startPt, p1: ctrl1, p2: ctrl2, p3: endPt)
            drawCardinalityBadge(context: &context, at: mid, text: card.rawValue, color: baseColor, active: isActive)
        }
    }

    /// Draws logical Many-to-Many (M:N) dashed violet arcs between entities linked via a junction table
    private func drawManyToManyRelationships(context: inout GraphicsContext) {
        let tableMap = Dictionary(uniqueKeysWithValues: appState.tables.map { ($0.name, $0) })

        for link in manyToManyLinks {
            guard let tA = tableMap[link.tableA], let tB = tableMap[link.tableB] else { continue }
            let cA = screenPosition(for: link.tableA)
            let cB = screenPosition(for: link.tableB)
            let halfW = (cardWidth * zoom) / 2
            let hA = cardHeight(for: tA) * zoom
            let hB = cardHeight(for: tB) * zoom

            // Connect from top-side of headers with a sweeping arc so it doesn't overlap physical 1:N lines
            let goRight = cB.x >= cA.x
            let startPt = CGPoint(x: cA.x + (goRight ? halfW : -halfW), y: cA.y - hA / 2 + 20 * zoom)
            let endPt = CGPoint(x: cB.x + (goRight ? -halfW : halfW), y: cB.y - hB / 2 + 20 * zoom)

            let arcLift = 95 * zoom
            let ctrl1 = CGPoint(x: startPt.x + (goRight ? 80 * zoom : -80 * zoom), y: min(startPt.y, endPt.y) - arcLift)
            let ctrl2 = CGPoint(x: endPt.x + (goRight ? -80 * zoom : 80 * zoom), y: min(startPt.y, endPt.y) - arcLift)

            let isActive = selectedNode == nil || selectedNode == link.tableA || selectedNode == link.tableB || selectedNode == link.junctionTable
            let strokeColor = isActive ? manyToManyColor : DataXTheme.borderBright.opacity(0.28)
            let lineWidth: CGFloat = (selectedNode != nil && isActive) ? 2.4 : 1.7

            var curve = Path()
            curve.move(to: startPt)
            curve.addCurve(to: endPt, control1: ctrl1, control2: ctrl2)

            if isActive {
                context.stroke(curve, with: .color(manyToManyColor.opacity(0.18)), style: StrokeStyle(lineWidth: lineWidth + 4, lineCap: .round, dash: [6, 5]))
            }
            context.stroke(curve, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [6, 5]))

            // Crow's Foot on BOTH ends for M:N
            let dir: CGFloat = goRight ? 1 : -1
            drawCrowFoot(context: &context, at: startPt, dir: dir, color: strokeColor, lineWidth: lineWidth)
            drawCrowFoot(context: &context, at: endPt, dir: -dir, color: strokeColor, lineWidth: lineWidth)

            let mid = cubicBezierMidpoint(p0: startPt, p1: ctrl1, p2: ctrl2, p3: endPt)
            drawCardinalityBadge(context: &context, at: mid, text: "M:N (\(link.junctionTable))", color: manyToManyColor, active: isActive)
        }
    }

    // MARK: - Export PNG
    private func exportDiagramPNG() {
        let panel = NSSavePanel()
        panel.title = "UML Diyagramını PNG Olarak Kaydet"
        panel.nameFieldStringValue = "\(appState.metadata?.fileName ?? "dataX")_uml.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let exportView = ZStack {
            DataXTheme.bgDeep
            Canvas { context, _ in
                if showManyToManyArcs {
                    drawManyToManyRelationships(context: &context)
                }
                drawPhysicalRelationships(context: &context)
            }
            ForEach(appState.tables) { table in
                UMLEntityCard(
                    table: table,
                    isSelected: false,
                    isDimmed: false,
                    cardWidth: cardWidth,
                    headerHeight: headerHeight,
                    rowHeight: rowHeight,
                    manyToManyColor: manyToManyColor,
                    onOpenTable: {}
                )
                .position(logicalPosition(for: table.name))
            }
        }
        .frame(width: 1550, height: 1050)
        .preferredColorScheme(.dark)

        let renderer = ImageRenderer(content: exportView)
        renderer.scale = 2.0
        if let cgImage = renderer.cgImage {
            let rep = NSBitmapImageRep(cgImage: cgImage)
            if let png = rep.representation(using: .png, properties: [:]) {
                do {
                    try png.write(to: url)
                    appState.statusMessage = "UML diyagramı kaydedildi: \(url.lastPathComponent)"
                } catch {
                    appState.errorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct UMLEntityCard: View {
    let table: TableInfo
    let isSelected: Bool
    let isDimmed: Bool
    let cardWidth: CGFloat
    let headerHeight: CGFloat
    let rowHeight: CGFloat
    let manyToManyColor: Color
    let onOpenTable: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Top accent bar (Amber/Violet for CPK/Junction, Emerald for standard)
            Rectangle()
                .fill(
                    table.hasCompositePrimaryKey
                        ? DataXTheme.amber
                        : (table.isJunctionTable ? manyToManyColor : (isSelected ? DataXTheme.emerald : DataXTheme.emerald.opacity(0.65)))
                )
                .frame(height: 2.8)

            // UML Entity Header
            HStack(spacing: 6) {
                Image(systemName: table.type == "view" ? "eye.fill" : "tablecells.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(table.hasCompositePrimaryKey ? DataXTheme.amber : DataXTheme.emerald)

                Text(table.name)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.textPrimary)
                    .lineLimit(1)

                Spacer()

                if table.hasCompositePrimaryKey {
                    Text("CPK(\(table.primaryKeyColumns.count))")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(DataXTheme.amber)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(DataXTheme.amber.opacity(0.16), in: Capsule())
                        .help("Composite Primary Key: \(table.primaryKeyColumns.map(\.name).joined(separator: ", "))")
                }

                if table.isJunctionTable {
                    Text("M:N")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(manyToManyColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(manyToManyColor.opacity(0.16), in: Capsule())
                        .help("Many-to-Many Ara Tablo (Junction Table)")
                }

                Text("\(table.rowCount)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(DataXTheme.emerald)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(DataXTheme.emeraldSoft, in: Capsule())

                Button(action: onOpenTable) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11))
                        .foregroundStyle(DataXTheme.textSecondary)
                }
                .buttonStyle(.plain)
                .help("Tablo verilerini aç")
            }
            .padding(.horizontal, 10)
            .frame(height: headerHeight - 2.8)
            .background(DataXTheme.bgElevated)

            Rectangle().fill(DataXTheme.border).frame(height: 1)

            // UML Attributes (Columns)
            VStack(spacing: 0) {
                ForEach(table.columns) { col in
                    let isFK = table.isForeignKey(col.name)
                    let isCompositePart = table.hasCompositePrimaryKey && col.isPrimaryKey

                    HStack(spacing: 5) {
                        // Key icons: show both PK & FK if column is a PFK (e.g. in 1:1 or Composite PK!)
                        HStack(spacing: 2) {
                            if col.isPrimaryKey {
                                Image(systemName: "key.fill").foregroundStyle(DataXTheme.amber)
                            }
                            if isFK {
                                Image(systemName: "link").foregroundStyle(DataXTheme.emerald)
                            }
                            if !col.isPrimaryKey && !isFK {
                                Circle().fill(DataXTheme.textMuted).frame(width: 4.5, height: 4.5)
                            }
                        }
                        .font(.system(size: 9.5))
                        .frame(minWidth: 16, alignment: .leading)

                        Text(col.name)
                            .font(.system(size: 11.5, weight: col.isPrimaryKey ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(col.isPrimaryKey ? DataXTheme.textPrimary : DataXTheme.textSecondary)
                            .lineLimit(1)

                        Spacer()

                        if isCompositePart {
                            Text("PK\(col.pkIndex)")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(DataXTheme.amber)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(DataXTheme.amber.opacity(0.16), in: RoundedRectangle(cornerRadius: 3))
                        }

                        if col.isUnique && !col.isPrimaryKey {
                            Text("UQ")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(red: 0.22, green: 0.74, blue: 0.97))
                        }

                        Text(col.type)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(isFK ? DataXTheme.emerald : DataXTheme.textMuted)

                        if col.notNull {
                            Text("NN")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(DataXTheme.amber.opacity(0.85))
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: rowHeight)
                    .background(
                        isCompositePart
                            ? DataXTheme.amber.opacity(0.08)
                            : (isFK ? DataXTheme.emerald.opacity(0.06) : Color.clear)
                    )
                }
            }
            .padding(.vertical, 5)
            .background(DataXTheme.bgSurface)
        }
        .frame(width: cardWidth)
        .clipShape(RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(
                    isSelected
                        ? DataXTheme.emerald
                        : (table.hasCompositePrimaryKey ? DataXTheme.amber.opacity(0.45) : DataXTheme.border),
                    lineWidth: isSelected ? 1.8 : 1
                )
        )
        .shadow(
            color: isSelected ? DataXTheme.emerald.opacity(0.28) : Color.black.opacity(0.45),
            radius: isSelected ? 16 : 8,
            y: 4
        )
        .opacity(isDimmed ? 0.30 : 1.0)
    }
}

private struct CreateRelatedTableSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss

    enum NewRelationType: String, CaseIterable, Identifiable {
        case oneToMany = "1:N (Bire-Çok)"
        case oneToOne = "1:1 (Bire-Bir)"
        case manyToMany = "M:N (Composite PK Ara Tablo)"
        var id: String { rawValue }
    }

    @State private var tableName = ""
    @State private var relType: NewRelationType = .oneToMany
    @State private var targetTableA = ""
    @State private var targetTableB = ""
    @State private var extraColumn = "title"
    @State private var errorMsg: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "plus.rectangle.on.rectangle")
                    .foregroundStyle(DataXTheme.emerald)
                Text("Yeni İlişkili Tablo Oluştur")
                    .font(.headline)
                    .foregroundStyle(DataXTheme.textPrimary)
            }

            Form {
                TextField("Yeni Tablo Adı (örn. product_suppliers)", text: $tableName)

                Picker("İlişki Türü", selection: $relType) {
                    ForEach(NewRelationType.allCases) { rt in
                        Text(rt.rawValue).tag(rt)
                    }
                }

                Picker(relType == .manyToMany ? "1. Tablo (FK + PK1)" : "Bağlanacağı Tablo (FK)", selection: $targetTableA) {
                    Text("Seçin...").tag("")
                    ForEach(appState.tables) { t in Text(t.name).tag(t.name) }
                }

                if relType == .manyToMany {
                    Picker("2. Tablo (FK + PK2)", selection: $targetTableB) {
                        Text("Seçin...").tag("")
                        ForEach(appState.tables) { t in Text(t.name).tag(t.name) }
                    }
                } else {
                    TextField("Ek Sütun Adı (TEXT)", text: $extraColumn)
                }
            }
            .formStyle(.grouped)

            if let errorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundStyle(DataXTheme.danger)
            }

            HStack {
                Spacer()
                Button("İptal") { dismiss() }
                    .buttonStyle(ObsidianGhostButtonStyle())
                Button("Oluştur") {
                    Task { await createTable() }
                }
                .buttonStyle(EmeraldPrimaryButtonStyle())
                .disabled(tableName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 450)
        .background(DataXTheme.bgSurface)
    }

    private func createTable() async {
        let name = tableName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        var cols: [String] = []
        switch relType {
        case .oneToMany:
            cols.append("id INTEGER PRIMARY KEY AUTOINCREMENT")
            cols.append("\(SQLiteEngine.quoteIdent(extraColumn.isEmpty ? "name" : extraColumn)) TEXT NOT NULL")
            if !targetTableA.isEmpty {
                let fkCol = "\(targetTableA)_id"
                let pk = appState.tables.first(where: { $0.name == targetTableA })?.primaryKeyColumns.first?.name ?? "id"
                cols.append("\(SQLiteEngine.quoteIdent(fkCol)) INTEGER NOT NULL")
                cols.append("FOREIGN KEY (\(SQLiteEngine.quoteIdent(fkCol))) REFERENCES \(SQLiteEngine.quoteIdent(targetTableA))(\(SQLiteEngine.quoteIdent(pk))) ON DELETE CASCADE")
            }

        case .oneToOne:
            guard !targetTableA.isEmpty else {
                errorMsg = "1:1 ilişki için hedef tablo seçin."
                return
            }
            let fkCol = "\(targetTableA)_id"
            let pk = appState.tables.first(where: { $0.name == targetTableA })?.primaryKeyColumns.first?.name ?? "id"
            cols.append("\(SQLiteEngine.quoteIdent(fkCol)) INTEGER PRIMARY KEY")
            cols.append("\(SQLiteEngine.quoteIdent(extraColumn.isEmpty ? "details" : extraColumn)) TEXT")
            cols.append("FOREIGN KEY (\(SQLiteEngine.quoteIdent(fkCol))) REFERENCES \(SQLiteEngine.quoteIdent(targetTableA))(\(SQLiteEngine.quoteIdent(pk))) ON DELETE CASCADE")

        case .manyToMany:
            guard !targetTableA.isEmpty, !targetTableB.isEmpty, targetTableA != targetTableB else {
                errorMsg = "M:N için iki farklı tablo seçmelisiniz."
                return
            }
            let fkA = "\(targetTableA)_id"
            let fkB = "\(targetTableB)_id"
            let pkA = appState.tables.first(where: { $0.name == targetTableA })?.primaryKeyColumns.first?.name ?? "id"
            let pkB = appState.tables.first(where: { $0.name == targetTableB })?.primaryKeyColumns.first?.name ?? "id"
            cols.append("\(SQLiteEngine.quoteIdent(fkA)) INTEGER NOT NULL")
            cols.append("\(SQLiteEngine.quoteIdent(fkB)) INTEGER NOT NULL")
            cols.append("created_at TEXT DEFAULT CURRENT_TIMESTAMP")
            cols.append("PRIMARY KEY (\(SQLiteEngine.quoteIdent(fkA)), \(SQLiteEngine.quoteIdent(fkB)))")
            cols.append("FOREIGN KEY (\(SQLiteEngine.quoteIdent(fkA))) REFERENCES \(SQLiteEngine.quoteIdent(targetTableA))(\(SQLiteEngine.quoteIdent(pkA))) ON DELETE CASCADE")
            cols.append("FOREIGN KEY (\(SQLiteEngine.quoteIdent(fkB))) REFERENCES \(SQLiteEngine.quoteIdent(targetTableB))(\(SQLiteEngine.quoteIdent(pkB))) ON DELETE CASCADE")
        }

        let sql = "CREATE TABLE \(SQLiteEngine.quoteIdent(name)) (\n  \(cols.joined(separator: ",\n  "))\n);"
        do {
            _ = try await appState.engine.executeScript(sql)
            await appState.refreshSchema(selectFirstIfNeeded: false)
            appState.statusMessage = "'\(name)' (\(relType.rawValue)) oluşturuldu"
            dismiss()
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}
