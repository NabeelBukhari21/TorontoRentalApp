//
//  DashboardView.swift
//  RentalApp (Purrperty)
//
//  Dashboard — Home, drawn as a manga. Purr hosts the day on stage, with a
//  mark for how things are; under him the month's rent, the day as a
//  four-panel strip from your numbers, quick actions, the week and plan,
//  and Toronto framed as a map panel. Open the map to explore the city
//  full screen: a pin per home, the paw's gauges down the side, one
//  search across the top.
//

import SwiftUI

struct DashboardView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.container) private var container
    @Environment(\.feedback) private var feedback
    @Environment(\.toasts) private var toasts
    @Environment(SessionViewModel.self) private var session

    @State private var model: HomeModel
    @State private var selection: String?
    @State private var picked: PawToe = .rent
    /// The gauge picked on the rail, if any; its homes light up.
    @State private var toe: PawToe?
    @State private var isExploring = false
    @State private var tapThrough: CGPoint?
    @State private var showsWardrobe = false
    @State private var showsPaidInFull = false
    /// The month the paid-in-full frame last played ("2026-11"), so it
    /// plays once a month on this phone.
    @AppStorage("purr.paidInFull.month") private var celebratedMonth = ""
    @State private var day = Date.now
    @State private var query = ""
    @FocusState private var isSearching: Bool

    /// Room the rail takes down the left of the map.
    private static let railWidth: CGFloat = 76
    /// The bar and the search over the top of the map.
    private static let topBars: CGFloat = 240
    /// Where the rail starts and ends, under the search.
    private static let railTop: CGFloat = 128
    private static let railBottom: CGFloat = railTop + 306

    /// Builds against the app's shared graph.
    init() {
        self.init(container: .shared)
    }

    init(container: AppContainer) {
        let dashboard = DashboardViewModel(
            dashboard: container.dashboard,
            notifications: container.notifications,
            payments: container.payments,
            weather: container.weather,
            wardrobe: container.wardrobe,
            preferences: container.preferences
        )
        _model = State(initialValue: HomeModel(dashboard: dashboard, container: container))
    }

    private var dashboard: DashboardViewModel { model.dashboard }
    private var search: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            if isExploring {
                explore.transition(.opacity)
            } else {
                dayPage.transition(.opacity)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationTitle("Home")
        .animation(DS.Motion.smooth, value: selection)
        .animation(DS.Motion.bouncy, value: toe)
        .animation(DS.Motion.smooth, value: search.isEmpty)
        .onChange(of: toe) { _, toe in
            selection = nil
            // The paw at the bottom follows the gauge picked up top.
            if let toe { picked = toe }
        }
        .task {
            await model.load()
            let month = Date.now.formatted(.iso8601.year().month())
            if model.isAllIn, celebratedMonth != month {
                celebratedMonth = month
                try? await Task.sleep(for: .seconds(1.6))
                showsPaidInFull = true
            }
            // An empty today: open the plan on the next day with something.
            let upcoming = dashboard.tasks.compactMap { HomeModel.date(of: $0) }.filter { $0 >= Calendar.current.startOfDay(for: .now) }.sorted()
            if let next = upcoming.first, !Calendar.current.isDateInToday(next) { day = next }
        }
        .sheet(isPresented: $showsWardrobe) { WardrobeView(wardrobe: dashboard.wardrobe) }
        .fullScreenCover(isPresented: $showsPaidInFull) {
            PaidInFullFrame(amount: model.dollars(model.roll.collected),
                            month: model.roll.month.formatted(.dateTime.month(.wide)),
                            homes: model.properties.count) { showsPaidInFull = false }
        }
        .onChange(of: dashboard.newOutfits) { _, outfits in
            guard !outfits.isEmpty else { return }
            feedback?.play(.celebrate)
            toasts.success(
                outfits.count == 1 ? "New outfit for Purr: \(outfits[0].title)" : "\(outfits.count) new outfits for Purr",
                mood: outfits[0].mood ?? .celebrate
            )
            dashboard.announcedOutfits()
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .properties) { await model.refresh() }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .maintenanceRequests) { await model.refresh() }
        }
        .liveUpdates(container.sync) {
            // Units added or filled change occupancy and the pins' rings.
            LiveList.reloadSubscription(topic: .units) { await model.refresh() }
        }
        .liveUpdates(container.sync) {
            LiveList.reloadSubscription(topic: .tenants) { await model.refresh() }
        }
        .liveUpdates(container.sync) {
            // Leases and the payments against them: rent collected.
            LiveList.reloadSubscription(topic: .leases) { await model.refresh() }
        }
    }

    // MARK: Day

    /// The day: Purr on stage with the brief, the month's rent, the
    /// day's strip, quick actions, the week and the plan, and the city.
    private var dayPage: some View {
        ZStack {
            DS.Colors.background.ignoresSafeArea()
            MangaTabPage(title: dashboard.greeting(for: session.session?.fullName), eyebrow: eyebrow,
                         mood: stageMood, mark: stageMark, game: isBare ? .keys : .coins, isRoomy: isBare, onRefresh: { await model.refresh() }) {
                SayBubble { Text(stageLine) }
            } trailing: {
                headerButtons
            } content: {
                if let error = dashboard.error {
                    DSErrorView(error: error) { await model.refresh() }.inkPanel()
                }
                if isBare {
                    SakugaButton(title: "Add Your First Home", symbol: "plus", isFullWidth: true) { router.present(.newProperty) }
                        .padding(.bottom, 6)
                }
                if model.hasLoaded {
                    HomeRentCard(model: model) { router.push(.rentCollection) }
                        .padding(.top, -10)
                    HomeStrip(model: model)
                } else {
                    // Pencilled in until the ink (the data) arrives.
                    DSSkeleton(shape: .rect(height: 210, cornerRadius: 16)).padding(.top, -10)
                    DSSkeleton(shape: .rect(height: 260, cornerRadius: 12))
                }
                HomeQuickActions()
                HomeWeekStrip(model: model, day: $day)
                HomeDayPlan(model: model, day: day)
                HomeMapPanel(model: model) { withAnimation(DS.Motion.smooth) { isExploring = true } }
            }
        }
    }

    /// Loaded, and not one home: a new account.
    private var isBare: Bool { model.hasLoaded && model.properties.isEmpty }

    private var eyebrow: String {
        var line = Date.now.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        if let weather = dashboard.weather { line += " · \(weather.summary), Open-Meteo" }
        return line
    }

    private var stageMood: PurrMood {
        if !model.hasLoaded { return .loading }
        if !model.urgentHomes.isEmpty { return .urgentIssue }
        if model.roll.owingCount > 0 { return .rentDue }
        return model.roll.rows.isEmpty ? .dashboard : .celebrate
    }

    private var stageMark: EmotionMark? {
        if !model.hasLoaded { return nil }
        if !model.urgentHomes.isEmpty { return .anger }
        if model.roll.owingCount > 0 { return .sweat }
        return model.roll.rows.isEmpty ? nil : .sparkles
    }

    private var stageLine: String {
        if !model.hasLoaded { return "One sec, sketching your day…" }
        if model.properties.isEmpty { return "Add your first home and I'll start keeping an eye on things." }
        let hour = Calendar.current.component(.hour, from: .now)
        let hello = hour < 12 ? "Morning!" : hour < 18 ? "Afternoon!" : "Evening!"
        return "\(hello) Here's your day in four panels."
    }

    private var headerButtons: some View {
        HStack(spacing: 8) {
            Menu {
                Button("New property", systemImage: AppSymbol.properties.rawValue) { router.present(.newProperty) }
                Button("New request", systemImage: AppSymbol.maintenance.rawValue) { router.present(.newMaintenanceRequest) }
                Button("Ask Copilot", systemImage: AppSymbol.assistant.rawValue) { router.push(.assistant) }
                Button("Purr's wardrobe", systemImage: "tshirt.fill") { showsWardrobe = true }
                Section("Go to") {
                    Button("Rent", systemImage: AppSymbol.rent.rawValue) { router.push(.rentCollection) }
                    Button("Tenants", systemImage: AppSymbol.tenants.rawValue) { router.push(.tenants) }
                    Button("Documents", systemImage: AppSymbol.documents.rawValue) { router.push(.documents) }
                }
            } label: {
                Image(systemName: "plus")
                    .font(DS.Typography.brandFixed(18, weight: .bold))
                    .foregroundStyle(DS.Colors.textOnBrand)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(DS.Colors.brand))
                    .overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2.5))
                    .background(Circle().fill(DS.Ink.line).offset(x: 2, y: 3))
            }
            .accessibilityLabel("New")
            InkIconButton(symbol: "bell.fill", label: "Notifications, \(dashboard.unreadNotifications) unread") { router.push(.notifications) }
                .overlay(alignment: .topTrailing) {
                    if dashboard.unreadNotifications > 0 {
                        Circle().fill(DS.Colors.brand).overlay(Circle().strokeBorder(DS.Ink.line, lineWidth: 2))
                            .frame(width: 13, height: 13).offset(x: 1, y: -1)
                            .allowsHitTesting(false)
                    }
                }
            InkIconButton(symbol: "person.fill", label: "Account and Settings") { router.push(.settings) }
        }
    }

    // MARK: Explore

    /// Toronto full screen: a pin per home, the gauges down the side, the
    /// search across the top.
    private var explore: some View {
        GeometryReader { proxy in
            let screen = proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            // The city gets most of the screen, and at least the rail's
            // length, so the day starts under the gauges and peeks in below.
            let clear = max(Self.railBottom + 16, proxy.size.height * 0.66)
            let underCards = screen - proxy.safeAreaInsets.top - clear + 20
            ZStack(alignment: .top) {
                HomeMap(
                    model: model, selection: $selection,
                    insets: EdgeInsets(top: Self.topBars, leading: Self.railWidth, bottom: isExploring ? 150 : underCards, trailing: 0),
                    tapThrough: tapThrough,
                    screenHeight: screen,
                    lens: toe?.lens,
                    focus: toe?.lens.map { model.homes($0).map(\.id) } ?? []
                )
                .ignoresSafeArea()

                exploreBar.transition(.move(edge: .bottom).combined(with: .opacity))
            }
            .overlay(alignment: .topLeading) { rail }
            .overlay(alignment: .top) {
                VStack(spacing: 10) {
                    HomeBar(model: model, onGlass: true) { showsWardrobe = true }
                    HomeSearchField(query: $query, isFocused: $isSearching)
                    if !search.isEmpty {
                        HomeSearchResults(model: model, query: search) { home in
                            isSearching = false
                            query = ""
                            selection = home.id
                        }
                        .transition(.scale(scale: 0.96, anchor: .top).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
            .overlay(alignment: .bottom) { popup.padding(.horizontal, 14).padding(.bottom, 10) }
        }
    }

    // MARK: Rail

    /// The gauges down the side of the map. They step aside while the
    /// search shows results, and fade as the day scrolls up over the map.
    @ViewBuilder private var rail: some View {
        let covered: CGFloat = 0
        if search.isEmpty {
            HomeToeRail(model: model, toe: $toe)
                .padding(.leading, 12)
                .padding(.top, Self.railTop)
                .opacity(1 - covered)
                .allowsHitTesting(covered < 0.5)
                .transition(.move(edge: .leading).combined(with: .opacity))
        }
    }

    /// The whole city, with the gauge you picked explained over it.
    private var exploreBar: some View {
        VStack(spacing: 10) {
            Spacer()
            if let toe, selection == nil {
                HomeToeCard(model: model, toe: toe) { self.toe = nil }
            }
            // Hidden while a home's card is open: lifted above the card it
            // sat on the very pin the map had just centred. The card's own
            // close button comes first.
            if selection == nil {
                Button { withAnimation(DS.Motion.smooth) { isExploring = false; selection = nil } } label: {
                    Label("Back to my day", systemImage: "chevron.up")
                        .font(DS.Typography.brand(.headline, weight: .semibold))
                        .foregroundStyle(DS.Colors.textPrimary)
                        .padding(.horizontal, 18).frame(height: 50)
                        .homeGlass(radius: 25)
                }
                .buttonStyle(SquishStyle())
                .padding(.bottom, 12)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14)
    }

    // MARK: Popup

    @ViewBuilder private var popup: some View {
        if let id = selection, let index = model.properties.firstIndex(where: { $0.id == id }) {
            let property = model.properties[index]
            PropertyPopup(
                property: property, accent: HomeMap.accents[index % HomeMap.accents.count],
                monthly: model.dollars(Int(property.monthlyRevenue * 1000)),
                onOpen: { router.push(.propertyDetail(propertyID: property.id)) },
                onClose: { selection = nil }
            )
            .id(property.id)
            .transition(.scale(scale: 0.9, anchor: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Previews

#Preview("Home") {
    RootNavigationView()
}
