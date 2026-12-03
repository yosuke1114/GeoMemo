import SwiftUI
import MapKit
import SwiftData
// Phosphor icons loaded from local Assets.xcassets

// Brand colors and Color(hex:) are defined in Theme.swift

struct MemoDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let memo: GeoMemo
    
    @AppStorage("mapStyle") private var mapStyleRaw: String = GeoMapStyle.mono.rawValue
    // edit / share / paywall は同時に開かないので enum + .sheet(item:) に集約する。
    // 3 個の Bool だと同一 runloop で複数が true になると片方が phantom 化する。
    @State private var activeSheet: DetailSheet?
    @State private var cameraPosition: MapCameraPosition
    @State private var suggestedTags: [PresetTag] = []
    @State private var listItems: [ListItem] = []
    @ObservedObject private var store = StoreKitManager.shared

    private enum DetailSheet: String, Identifiable {
        case edit, share, paywall
        var id: String { rawValue }
    }

    private var currentMapStyle: GeoMapStyle {
        GeoMapStyle(rawValue: mapStyleRaw) ?? .mono
    }

    private var memoColor: Color {
        MemoColor(rawValue: memo.colorIndex)?.color ?? Brand.blue
    }
    
    init(memo: GeoMemo) {
        self.memo = memo
        _cameraPosition = State(initialValue: .camera(
            MapCamera(centerCoordinate: memo.coordinate, distance: 1000)
        ))
        _listItems = State(initialValue: memo.listItems)
    }
    
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                // Map Section (160px height)
                ZStack(alignment: .bottomLeading) {
                    Map(position: $cameraPosition, interactionModes: []) {
                        if memo.isRouteTrigger {
                            // Route mode: ウェイポイントピン + ライン
                            let waypoints = memo.routeWaypoints
                            if waypoints.count >= 2 {
                                MapPolyline(coordinates: waypoints.map { $0.coordinate })
                                    .stroke(memoColor.opacity(0.7), style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                            }
                            ForEach(Array(waypoints.enumerated()), id: \.element.id) { index, wp in
                                Annotation("", coordinate: wp.coordinate) {
                                    ZStack {
                                        Circle()
                                            .fill(memoColor)
                                            .frame(width: 22, height: 22)
                                        Text("\(index + 1)")
                                            .font(.caption2.weight(.bold))
                                            .foregroundColor(.white)
                                    }
                                }
                            }
                        } else {
                            // Normal mode: 半径円 + 中心マーカー
                            MapCircle(center: CLLocationCoordinate2D(
                                latitude: memo.latitude,
                                longitude: memo.longitude),
                                radius: memo.radius)
                                .foregroundStyle(memoColor.opacity(0.08))
                                .stroke(memoColor, lineWidth: 1.5)

                            Annotation("", coordinate: memo.coordinate) {
                                ZStack {
                                    Circle()
                                        .fill(memoColor)
                                        .frame(width: 12, height: 12)
                                    Circle()
                                        .stroke(Brand.background, lineWidth: 2)
                                        .frame(width: 12, height: 12)
                                }
                            }
                        }
                    }
                    .mapStyle(currentMapStyle == .satellite
                        ? .imagery
                        : .standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
                    .grayscale(currentMapStyle == .mono && colorScheme != .dark ? 1.0 : 0)
                    .id(mapStyleRaw)
                    .frame(height: 160)
                    
                    // Location Badge (Pill-shaped)
                    HStack(spacing: 4) {
                        Image("ph-map-pin-fill")
                            .resizable()
                            .frame(width: 14, height: 14)
                            .foregroundColor(Brand.blue)
                        Text(memo.locationName.isEmpty ? String(localized: "Unknown Location") : memo.locationName)
                            .font(.footnote.weight(.medium))
                            .foregroundColor(Brand.primaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Brand.surface)
                    .cornerRadius(12)
                    .shadow(color: Brand.primaryText.opacity(0.1), radius: 4, x: 0, y: 2)
                    .padding(.leading, 16)
                    .padding(.bottom, 12)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(memo.locationName.isEmpty ? String(localized: "Unknown Location") : memo.locationName) map")
                
                // Content Section
                VStack(alignment: .leading, spacing: 16) {
                    // Title
                    HStack(spacing: 8) {
                        if memo.colorIndex != 0 {
                            Circle()
                                .fill(memoColor)
                                .frame(width: 10, height: 10)
                        }
                        if memo.isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.subheadline)
                                .foregroundColor(Color(hex: "E5484D"))
                        }
                        Text(memo.displayTitle)
                            .font(.title2.weight(memo.isUntitled ? .regular : .bold))
                            .foregroundColor(memo.isUntitled ? Brand.tertiaryText : Brand.primaryText)
                            .italic(memo.isUntitled)
                            .accessibilityIdentifier("detail.title")
                        Spacer()
                    }
                    
                    // Note or Checklist
                    if memo.isListMode {
                        checklistSection
                    } else if !memo.note.isEmpty {
                        Text(memo.note)
                            .font(.body)
                            .foregroundColor(Brand.primaryText)
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    
                    // Attached Image (if exists)
                    if memo.imageData != nil {
                        AsyncImageView(imageData: memo.imageData, maxWidth: 800)
                            .frame(maxWidth: .infinity)
                            .frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityLabel("Attached image")
                    }

                    // Tags
                    let presetTags = memo.tags.compactMap { PresetTag(rawValue: $0) }
                    if !presetTags.isEmpty || !memo.customTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(presetTags) { tag in
                                    TagChip(
                                        label: tag.localizedName,
                                        iconName: tag.iconName,
                                        isSelected: true,
                                        isSuggested: false,
                                        onTap: {}
                                    )
                                }
                                ForEach(memo.customTags, id: \.self) { tag in
                                    TagChip(
                                        label: tag,
                                        iconName: nil,
                                        isSelected: true,
                                        isSuggested: false,
                                        onTap: {}
                                    )
                                }
                            }
                        }
                    }

                    // Suggested Tags (AI)
                    if !suggestedTags.isEmpty {
                        HStack(alignment: .center, spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.caption2)
                                .foregroundColor(Brand.blue)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(suggestedTags) { tag in
                                        TagChip(
                                            label: tag.localizedName,
                                            iconName: tag.iconName,
                                            isSelected: false,
                                            isSuggested: true,
                                            onTap: {
                                                HapticManager.selection()
                                                memo.tags.append(tag.rawValue)
                                                suggestedTags.removeAll { $0 == tag }
                                            }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)

                // Divider
                Rectangle()
                    .fill(Brand.primaryText.opacity(0.1))
                    .frame(height: 1)
                    .padding(.horizontal, 16)
                    .padding(.top, 24)
                
                // Settings Section
                VStack(spacing: 0) {
                    if memo.isRouteTrigger {
                        // ROUTE TRIGGER Rows
                        HStack {
                            Text("ROUTE TRIGGER")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.tertiaryText)
                                .tracking(0.5)
                            Spacer()
                            Image("ph-check-bold")
                                .resizable()
                                .frame(width: 18, height: 18)
                                .foregroundColor(Brand.blue)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)

                        ForEach(Array(memo.routeWaypoints.enumerated()), id: \.element.id) { index, wp in
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(memoColor)
                                        .frame(width: 22, height: 22)
                                    Text("\(index + 1)")
                                        .font(.caption2.weight(.bold))
                                        .foregroundColor(.white)
                                }
                                Text(wp.name.isEmpty
                                    ? String(format: String(localized: "Waypoint %d"), index + 1)
                                    : wp.name)
                                    .font(.subheadline)
                                    .foregroundColor(Brand.primaryText)
                                    .lineLimit(1)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }

                        HStack {
                            Text("DETECTION RADIUS")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.tertiaryText)
                                .tracking(0.5)
                            Spacer()
                            Text(formatRadius(memo.radius))
                                .font(.body)
                                .foregroundColor(Brand.tertiaryText)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)

                    } else {
                        // RADIUS Row
                        HStack {
                            Text("RADIUS")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.tertiaryText)
                                .tracking(0.5)

                            Spacer()

                            Text(formatRadius(memo.radius))
                                .font(.body)
                                .foregroundColor(Brand.tertiaryText)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)

                        // ON ENTRY Row
                        HStack {
                            Text("ON ENTRY")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.primaryText)
                                .tracking(0.5)

                            Spacer()

                            if memo.notifyOnEntry {
                                Image("ph-check-bold")
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                    .foregroundColor(Brand.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)

                        // DWELL TIME Row
                        if memo.notifyOnEntry, let dwell = memo.dwellMinutes {
                            timerRow(label: "DWELL TIME", minutes: dwell)
                        }

                        // ON EXIT Row
                        HStack {
                            Text("ON EXIT")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.primaryText)
                                .tracking(0.5)

                            Spacer()

                            if memo.notifyOnExit {
                                Image("ph-check-bold")
                                    .resizable()
                                    .frame(width: 18, height: 18)
                                    .foregroundColor(Brand.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)

                        // EXIT DELAY Row
                        if memo.notifyOnExit, let delay = memo.exitDelayMinutes {
                            timerRow(label: "EXIT DELAY", minutes: delay)
                        }
                    }
                }
                .padding(.top, 8)

                // Trigger Conditions Section
                if memo.deadline != nil || memo.timeWindowStart != nil || memo.activeDays != nil {
                    Rectangle()
                        .fill(Brand.primaryText.opacity(0.1))
                        .frame(height: 1)
                        .padding(.horizontal, 16)

                    VStack(spacing: 0) {
                        HStack {
                            Text("TRIGGER CONDITIONS")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(Brand.tertiaryText)
                                .tracking(0.5)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        // 期限
                        if let deadline = memo.deadline {
                            HStack {
                                Text("EXPIRY")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(Brand.primaryText)
                                    .tracking(0.5)
                                Spacer()
                                Text(deadline, style: .date)
                                    .font(.body)
                                    .foregroundColor(Brand.tertiaryText)
                                    .environment(\.locale, .autoupdatingCurrent)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }

                        // 時間帯
                        if let start = memo.timeWindowStart, let end = memo.timeWindowEnd {
                            HStack {
                                Text("TIME WINDOW")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(Brand.primaryText)
                                    .tracking(0.5)
                                Spacer()
                                Text("\(String(format: "%02d:%02d", start / 60, start % 60)) 〜 \(String(format: "%02d:%02d", end / 60, end % 60))")
                                    .font(.body)
                                    .foregroundColor(Brand.tertiaryText)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }

                        // 曜日
                        if let days = memo.activeDays {
                            HStack {
                                Text("DAYS")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(Brand.primaryText)
                                    .tracking(0.5)
                                Spacer()
                                HStack(spacing: 6) {
                                    ForEach([
                                        (1, String(localized: "Mon")), (2, String(localized: "Tue")), (3, String(localized: "Wed")),
                                        (4, String(localized: "Thu")), (5, String(localized: "Fri")), (6, String(localized: "Sat")), (0, String(localized: "Sun"))
                                    ], id: \.0) { day, label in
                                        Text(label)
                                            .font(.caption.weight(.medium))
                                            .frame(width: 28, height: 28)
                                            .background(
                                                days.contains(day)
                                                    ? Brand.blue
                                                    : Brand.secondaryBackground
                                            )
                                            .foregroundColor(
                                                days.contains(day)
                                                    ? .white
                                                    : Brand.secondaryText
                                            )
                                            .cornerRadius(6)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                    }
                }
                
                Spacer(minLength: 40)
            }
            // 展開した折りたたみ iPhone / iPad など regular 幅では、本文が横に間延びしないよう
            // 可読幅に制限して中央寄せする（compact では従来どおり全幅）。
            .frame(maxWidth: horizontalSizeClass == .regular ? 720 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button(action: { dismiss() }) {
                    Image("ph-arrow-left")
                        .resizable()
                        .frame(width: 18, height: 18)
                        .foregroundColor(Brand.primaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "Back"))
                .accessibilityIdentifier("detail.back")
            }
            
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 0) {
                    Button(action: {
                        HapticManager.impact(.light)
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) {
                            memo.isFavorite.toggle()
                        }
                        // バックグラウンド遷移直後の autosave 抜けを防ぐ。
                        try? modelContext.save()
                    }) {
                        Image(systemName: memo.isFavorite ? "heart.fill" : "heart")
                            .font(.body)
                            .foregroundColor(memo.isFavorite ? Color(hex: "E5484D") : Brand.primaryText)
                            .scaleEffect(memo.isFavorite ? 1.15 : 1.0)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(memo.isFavorite ? "Remove from favorites" : "Add to favorites")
                    .accessibilityIdentifier("detail.favorite")

                    ShareLink(item: shareText, subject: Text(memo.displayTitle)) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body)
                            .foregroundColor(Brand.primaryText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Share memo")

                    // 依頼するボタン（Pro限定）
                    Button {
                        HapticManager.impact(.light)
                        activeSheet = store.isPro ? .share : .paywall
                    } label: {
                        Image(systemName: store.isPro ? "person.wave.2" : "person.wave.2")
                            .font(.body)
                            .foregroundColor(store.isPro ? Brand.primaryText : Brand.secondaryText.opacity(0.5))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(String(localized: "依頼する"))

                    Button(action: { activeSheet = .edit }) {
                        Text("EDIT")
                            .font(.body.weight(.semibold))
                            .foregroundColor(Brand.blue)
                            .padding(.leading, 8)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("detail.edit")
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share:
                ShareMemoSheet(memo: memo)
            case .paywall:
                PaywallView()
            case .edit:
                MemoEditorView(mode: MemoEditorMode.edit(memo), onDelete: {
                    dismiss()
                })
            }
        }
        .onAppear {
            refreshSuggestions()
        }
        .onChange(of: memo.tags) {
            refreshSuggestions()
        }
    }

    // MARK: - Checklist Section

    private var checklistSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header row with RESET button
            HStack {
                Text("LIST")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(Brand.tertiaryText)
                    .tracking(0.5)
                Spacer()
                let checkedCount = listItems.filter { $0.isChecked }.count
                if checkedCount > 0 {
                    Button(action: {
                        HapticManager.selection()
                        for i in listItems.indices {
                            listItems[i].isChecked = false
                        }
                        memo.listItems = listItems
                        try? modelContext.save()
                    }) {
                        Text(String(localized: "RESET"))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(Brand.blue)
                    }
                }
            }
            .padding(.bottom, 8)

            ForEach($listItems) { $item in
                Button(action: {
                    HapticManager.selection()
                    item.isChecked.toggle()
                    memo.listItems = listItems
                    try? modelContext.save()
                }) {
                    HStack(spacing: 12) {
                        Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundColor(item.isChecked ? Brand.blue : Brand.primaryText.opacity(0.25))
                        Text(item.text)
                            .font(.body)
                            .foregroundColor(item.isChecked ? Brand.tertiaryText : Brand.primaryText)
                            .strikethrough(item.isChecked, color: Brand.tertiaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .multilineTextAlignment(.leading)
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: listItems.map { $0.isChecked })
    }

    private func refreshSuggestions() {
        let all = AutoTagEngine.suggest(title: memo.title, note: memo.note, locationName: memo.locationName)
        suggestedTags = all.filter { !memo.tags.contains($0.rawValue) }
    }
    
    // MARK: - Share

    private var shareText: String {
        var parts: [String] = []

        // タイトル
        parts.append("📍 \(memo.displayTitle)")

        // 場所名
        if !memo.locationName.isEmpty {
            parts.append(memo.locationName)
        }

        // メモ本文
        if !memo.note.isEmpty {
            parts.append("")
            parts.append(memo.note)
        }

        // タグ
        let presetTags = memo.tags.compactMap { PresetTag(rawValue: $0) }.map { "#\($0.localizedName)" }
        let customTags = memo.customTags.map { "#\($0)" }
        let allTags = presetTags + customTags
        if !allTags.isEmpty {
            parts.append("")
            parts.append(allTags.joined(separator: " "))
        }

        // ルートウェイポイント
        if memo.isRouteTrigger {
            let waypoints = memo.routeWaypoints
            if !waypoints.isEmpty {
                parts.append("")
                parts.append(String(localized: "Route:"))
                for (i, wp) in waypoints.enumerated() {
                    let name = wp.name.isEmpty ? String(format: String(localized: "Waypoint %d"), i + 1) : wp.name
                    parts.append("  \(i + 1). \(name)")
                }
            }
        }

        // 地図リンク
        let lat = memo.latitude
        let lon = memo.longitude
        let encodedTitle = memo.displayTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        parts.append("")
        parts.append("🗺 Apple Maps: https://maps.apple.com/?q=\(encodedTitle)&ll=\(lat),\(lon)")
        parts.append("🌍 Google Maps: https://www.google.com/maps/search/?api=1&query=\(lat),\(lon)")

        return parts.joined(separator: "\n")
    }

    private func formatRadius(_ radius: Double) -> String {
        if radius >= 1000 {
            let km = radius / 1000
            return String(format: "%.1fKM", km)
        } else {
            return "\(Int(radius))M"
        }
    }

    private func formatMinutes(_ minutes: Int) -> String {
        minutes >= 60
            ? String(localized: "1 hour")
            : String(localized: "\(minutes) min")
    }

    @ViewBuilder
    private func timerRow(label: String, minutes: Int) -> some View {
        HStack {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundColor(Brand.primaryText)
                .tracking(0.5)
            Spacer()
            Text(formatMinutes(minutes))
                .font(.footnote)
                .foregroundColor(Brand.secondaryText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
    }
}

// MARK: - Async Image View (downsampled)

private struct AsyncImageView: View {
    let imageData: Data?
    let maxWidth: CGFloat
    @State private var image: UIImage?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(Brand.subtleFill)
                    .overlay(ProgressView())
            }
        }
        .task(id: imageData?.hashValue) {
            guard let data = imageData else { return }
            let cacheKey = "\(data.hashValue)_\(Int(maxWidth))" as NSString

            // キャッシュヒット → 即返却
            if let cached = ImageCache.shared.image(forKey: cacheKey) {
                image = cached
                return
            }

            // バックグラウンドでデコード
            let scale = displayScale
            let decoded = await Task.detached(priority: .userInitiated) {
                downsample(data: data, maxWidth: maxWidth, scale: scale)
            }.value

            if let decoded {
                ImageCache.shared.store(decoded, forKey: cacheKey)
                image = decoded
            }
        }
    }

    private nonisolated func downsample(data: Data, maxWidth: CGFloat, scale: CGFloat) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else {
            return UIImage(data: data)
        }
        let maxPixelSize = maxWidth * scale
        let downsampleOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - Preview
#Preview {
    NavigationStack {
        MemoDetailView(memo: GeoMemo(
            title: "Corner Coffee Thoughts",
            note: "The way the light hits the brick wall at 8:45am is something else. It creates these long, rhythmic shadows that make the alley feel twice as deep.",
            latitude: 35.6585,
            longitude: 139.7454,
            radius: 100,
            locationName: "SHIBUYA, TOKYO",
            deadline: Calendar.current.date(byAdding: .day, value: 7, to: Date()),
            timeWindowStart: 600,
            timeWindowEnd: 1200,
            activeDays: [1, 2, 3, 4, 5]
        ))
    }
}
