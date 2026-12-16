import MapKit
import SwiftUI

struct JourneyMapView: View {
    @Environment(JourneyLibrary.self) private var library
    @State private var showsAllLibrary: Bool
    @State private var showsSidebar = true
    @State private var selectedPlaceID: String?
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var currentSpanMeters: Double = 3200

    let scopeJourneyID: String?
    let scopeDayID: String?
    let initialSpotName: String?
    let onOpenJourney: (String, String?) -> Void

    init(
        scopeJourneyID: String? = nil,
        scopeDayID: String? = nil,
        initialSpotName: String? = nil,
        onOpenJourney: @escaping (String, String?) -> Void
    ) {
        self.scopeJourneyID = scopeJourneyID
        self.scopeDayID = scopeDayID
        self.initialSpotName = initialSpotName
        self.onOpenJourney = onOpenJourney
        _showsAllLibrary = State(initialValue: scopeJourneyID == nil)
    }

    private var activeJourney: Journey? {
        scopeJourneyID.flatMap { library.journey(for: $0) }
    }

    private var places: [MapPlaceGroup] {
        if !showsAllLibrary, let journey = activeJourney {
            return library.mapPlaces(for: journey, dayID: scopeDayID)
        }
        return library.allMapPlaces()
    }

    private var selectedPlace: MapPlaceGroup? {
        places.first(where: { $0.id == selectedPlaceID }) ?? places.first
    }

    private var routeCoordinates: [CLLocationCoordinate2D] {
        guard !showsAllLibrary, places.count >= 2 else { return [] }
        return places.map(\.coordinate)
    }

    private var scopeTitle: String {
        if !showsAllLibrary, let journey = activeJourney {
            return library.title(for: journey)
        }
        return "全部拍摄地点"
    }

    var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 820
            Group {
                if isWide {
                    HStack(spacing: 0) {
                        mapCanvas
                        if showsSidebar {
                            Rectangle()
                                .fill(Darkroom.hairline)
                                .frame(width: Darkroom.hairlineWidth)
                            placesPanel
                                .frame(width: 326)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        mapCanvas
                        if showsSidebar {
                            Rectangle()
                                .fill(Darkroom.hairline)
                                .frame(height: Darkroom.hairlineWidth)
                            placesPanel
                                .frame(height: min(320, geo.size.height * 0.44))
                        }
                    }
                }
            }
            .animation(.snappy(duration: 0.22), value: showsSidebar)
        }
        .background(Darkroom.void)
        #if !os(visionOS)
        .navigationSubtitle(EditorialDate.join([scopeTitle, "\(places.count) 处拍摄地点"]))
        #endif
        .toolbar {
            if library.activeViewer == nil {
                mapToolbar
            }
        }
        .onAppear {
            selectInitialPlace()
        }
        .onChange(of: showsAllLibrary) {
            selectedPlaceID = places.first?.id
            withAnimation(.easeInOut(duration: 0.40)) {
                fitAllVisiblePlaces()
            }
        }
    }

    @ToolbarContentBuilder
    private var mapToolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu("地图选项", systemImage: "map") {
                if activeJourney != nil {
                    Picker("显示范围", selection: $showsAllLibrary) {
                        Text("只看本趟").tag(false)
                        Text("全部地点").tag(true)
                    }
                    Divider()
                }

                #if !os(macOS)
                Button("缩小地图", systemImage: "minus.magnifyingglass") { stepMapZoom(factor: 1.8) }
                Button("放大地图", systemImage: "plus.magnifyingglass") { stepMapZoom(factor: 0.55) }
                #endif
                Button("显示全部点位", systemImage: "arrow.up.left.and.down.right.magnifyingglass") {
                    withAnimation(.easeInOut(duration: 0.40)) {
                        fitAllVisiblePlaces()
                    }
                }
            }
        }

        ToolbarItem(placement: .primaryAction) {
            Button(
                showsSidebar ? "收起地点清单" : "展开地点清单",
                systemImage: "sidebar.right"
            ) {
                showsSidebar.toggle()
            }
        }
    }

    private var mapCanvas: some View {
        Map(position: $cameraPosition, selection: $selectedPlaceID) {
            if routeCoordinates.count >= 2 {
                MapPolyline(coordinates: routeCoordinates)
                    .stroke(
                        Darkroom.atlasAccent.opacity(0.86),
                        style: StrokeStyle(lineWidth: Darkroom.hairlineWidth, lineCap: .round, dash: [5, 5])
                    )
            }

            // Native vector focus halo on the selected stop so focus is 100% unmistakable on the map!
            if let selected = selectedPlace {
                MapCircle(center: selected.coordinate, radius: max(45, currentSpanMeters * 0.045))
                    .foregroundStyle(Darkroom.atlasAccent.opacity(0.22))
                    .stroke(Darkroom.atlasAccent, lineWidth: Darkroom.hairlineWidth)
            }

            ForEach(places) { place in
                let isSelected = place.id == selectedPlace?.id
                Marker(
                    "\(place.name)（\(place.photos.count)张）",
                    systemImage: isSelected ? "camera.fill" : "mappin",
                    coordinate: place.coordinate
                )
                .tint(isSelected ? Darkroom.atlasAccent : Darkroom.inkMuted)
                .tag(place.id)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .safeAreaPadding(.bottom, 36)
        .safeAreaPadding(.horizontal, 36)
        .mapControls {
            MapCompass()
            MapScaleView()
            #if os(macOS)
            MapZoomStepper()
            #endif
        }
        .onMapCameraChange { context in
            currentSpanMeters = context.region.span.latitudeDelta * 111_000
        }
    }

    private var placesPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let selected = selectedPlace {
                let alreadyInSameJourney = !showsAllLibrary && scopeJourneyID != nil && scopeJourneyID == selected.journeyID

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Darkroom.amber)
                                    .frame(width: 6.5, height: 6.5)
                                Text(selected.name)
                                    .font(.system(size: Darkroom.Typo.title, weight: .semibold))
                                    .foregroundStyle(Darkroom.ink)
                            }
                            Text(EditorialDate.join([selected.regionDisplay, selected.dayLabel, "\(selected.photos.count) 张"]))
                                .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                .foregroundStyle(Darkroom.inkSecondary)
                        }
                        Spacer()
                        if let jID = selected.journeyID {
                            if alreadyInSameJourney {
                                DarkroomCapsuleButton(
                                    title: "看大图",
                                    symbol: "photo",
                                    prominence: .subtle,
                                    isCompact: true
                                ) {
                                    if !selected.photos.isEmpty {
                                        library.openViewer(PhotoSelection(sequence: selected.photos, index: 0))
                                    }
                                }
                            } else {
                                let targetTitle = library.journey(for: jID).map { "进入《\(library.title(for: $0))》" } ?? "进入所属旅程"
                                DarkroomCapsuleButton(
                                    title: targetTitle,
                                    trailingSymbol: "chevron.right",
                                    prominence: .subtle,
                                    isCompact: true
                                ) {
                                    onOpenJourney(jID, selected.dayID)
                                }
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(selected.photos.enumerated()), id: \.element.id) { idx, ctx in
                                Button {
                                    withAnimation(.spring(duration: 0.30, bounce: 0.08)) {
                                        library.openViewer(PhotoSelection(sequence: selected.photos, index: idx))
                                    }
                                } label: {
                                    JourneyImage(
                                        source: ctx.photo.imageSource(archiveFolder: library.archiveFolder),
                                        limit: 360,
                                        recipe: library.recipe(for: ctx.id)
                                    )
                                    .frame(width: 112, height: 82)
                                    .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous).strokeBorder(Darkroom.hairline, lineWidth: Darkroom.hairlineWidth))
                                }
                                .buttonStyle(DarkroomPressStyle(scale: 0.98))
                            }
                        }
                    }
                }
                .padding(16)

                Rectangle()
                    .fill(Darkroom.hairline)
                    .frame(height: Darkroom.hairlineWidth)
            }

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(places) { place in
                        let isSelected = place.id == selectedPlace?.id
                        Button {
                            withAnimation(.snappy(duration: 0.24)) {
                                selectedPlaceID = place.id
                                focusCamera(on: place)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                JourneyImage(
                                    source: place.coverPhoto?.imageSource(archiveFolder: library.archiveFolder),
                                    limit: 160
                                )
                                .frame(width: 48, height: 36)
                                .clipShape(RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: Darkroom.Radius.small, style: .continuous)
                                        .strokeBorder(isSelected ? Darkroom.amber : Darkroom.hairline, lineWidth: Darkroom.hairlineWidth)
                                )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(place.name)
                                        .font(.system(size: Darkroom.Typo.caption, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(isSelected ? Darkroom.ink : Darkroom.inkSecondary)
                                        .lineLimit(1)
                                    Text(EditorialDate.join([place.regionDisplay, "\(place.photos.count) 张"]))
                                        .font(.system(size: Darkroom.Typo.caption).monospacedDigit())
                                        .foregroundStyle(Darkroom.inkMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if isSelected {
                                    Circle()
                                        .fill(Darkroom.amber)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(
                                isSelected ? Darkroom.control : Color.clear,
                                in: RoundedRectangle(cornerRadius: Darkroom.Radius.medium, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .background(Darkroom.surface)
    }

    // MARK: - Generous Padded Camera Framing (Never clips bottommost pin!)

    private func selectInitialPlace() {
        if let spotName = initialSpotName,
           let matched = places.first(where: { $0.name == spotName }) {
            selectedPlaceID = matched.id
            focusCamera(on: matched)
        } else if places.count == 1, let only = places.first {
            selectedPlaceID = only.id
            focusCamera(on: only)
        } else {
            selectedPlaceID = places.first?.id
            fitAllVisiblePlaces()
        }
    }

    private func fitAllVisiblePlaces() {
        guard !places.isEmpty else {
            cameraPosition = .automatic
            return
        }
        if places.count == 1, let only = places.first {
            focusCamera(on: only)
            return
        }
        let lats = places.map(\.latitude)
        let lons = places.map(\.longitude)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        let latSpan = max(0.012, (maxLat - minLat) * 1.95)
        let lonSpan = max(0.014, (maxLon - minLon) * 1.95)
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) * 0.5 + latSpan * 0.04,
            longitude: (minLon + maxLon) * 0.5
        )
        currentSpanMeters = max(1200, latSpan * 111_000)
        cameraPosition = .region(MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latSpan, longitudeDelta: lonSpan)
        ))
    }

    private func focusCamera(on place: MapPlaceGroup) {
        currentSpanMeters = 2400
        cameraPosition = .region(MKCoordinateRegion(
            center: place.coordinate,
            latitudinalMeters: currentSpanMeters,
            longitudinalMeters: currentSpanMeters
        ))
    }

    #if !os(macOS)
    private func stepMapZoom(factor: Double) {
        let targetCenter = selectedPlace?.coordinate ?? places.first?.coordinate ?? CLLocationCoordinate2D(latitude: 31.2, longitude: 121.4)
        currentSpanMeters = max(450, min(8_000_000, currentSpanMeters * factor))
        withAnimation(.easeInOut(duration: 0.28)) {
            cameraPosition = .region(MKCoordinateRegion(
                center: targetCenter,
                latitudinalMeters: currentSpanMeters,
                longitudinalMeters: currentSpanMeters
            ))
        }
    }
    #endif
}
