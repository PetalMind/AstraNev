import SwiftUI

struct PlaceDetailsHeroSummary: View {
    let title: String
    let symbol: String
    let showsPOIIcon: Bool
    let categoryTitle: String?
    let travelSummary: String?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if showsPOIIcon { AstraIconTile(symbol: symbol, size: 54, filled: true) }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .textSelection(.enabled)
                    .accessibilityAddTraits(.isHeader)
                if let categoryTitle {
                    Text(categoryTitle)
                        .font(.subheadline)
                        .foregroundStyle(Color.naviTextSecondary)
                }
                if let travelSummary {
                    Label(travelSummary, systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlaceDetailsActionBar: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let primaryActionTitle: String
    let isNavigating: Bool
    let showsPrimaryAction: Bool
    let onPlanRoute: () -> Void
    let onRouteFromPlace: (() -> Void)?

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
            : AnyLayout(HStackLayout(spacing: 9))
        layout { actions }
    }

    @ViewBuilder
    private var actions: some View {
        if showsPrimaryAction {
            AstraActionButton(primaryActionTitle,
                              symbol: isNavigating ? "plus" : "arrow.triangle.turn.up.right.diamond.fill",
                              action: onPlanRoute)
        }
        if let onRouteFromPlace, !isNavigating {
            AstraActionButton("Trasa stąd", symbol: "arrowshape.turn.up.left", kind: .secondary, action: onRouteFromPlace)
                .accessibilityLabel("Wyznacz trasę z tego miejsca")
        }
    }
}

struct PlaceDetailsFavoriteButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isSaved: Bool
    let pulseScale: CGFloat
    let canRemove: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            AstraIconLabel(symbol: isSaved ? "heart.fill" : "heart",
                           tint: isSaved ? .astraDanger : .naviTextPrimary, size: 48)
                .contentTransition(.symbolEffect(.replace))
                .scaleEffect(reduceMotion ? 1 : pulseScale)
        }
        .buttonStyle(.astraPress)
        .accessibilityLabel(isSaved ? "Usuń z Ulubionych" : "Dodaj do Ulubionych")
        .accessibilityHint(isSaved ? "Wymaga potwierdzenia" : "Zapisz to miejsce na później")
        .disabled(isSaved && !canRemove)
    }
}

struct PlaceDetailsQuickContact: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let details: PlaceDetails
    var showsPhoneNumber = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 10))
            layout { contactLinks }
                .buttonStyle(.astraPress)

            if showsPhoneNumber, details.phoneURL != nil {
                Text("Telefon: \(details.phoneNumbers.joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(Color.naviTextSecondary)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var contactLinks: some View {
        if let url = details.phoneURL {
            Link(destination: url) {
                AstraActionLabel(title: "Zadzwoń", symbol: "phone.fill", kind: .secondary)
            }
            .accessibilityLabel("Zadzwoń: \(details.phoneNumbers.first ?? "")")
        }
        if let url = details.websiteURL {
            Link(destination: url) {
                AstraActionLabel(title: "Witryna", symbol: "globe", kind: .secondary)
            }
        }
        if let url = details.emailURL {
            Link(destination: url) {
                AstraActionLabel(title: "E-mail", symbol: "envelope.fill", kind: .secondary)
            }
        }
    }

}

enum PlaceCategoryPresentation {
    // Provider identifiers stay unchanged; only their visible names are localized.
    nonisolated static func title(_ category: String) -> String {
        let raw = category.split(separator: "=").last.map(String.init) ?? category
        let key = raw.lowercased().replacingOccurrences(of: "mkpoicategory", with: "")
            .filter { $0.isLetter || $0.isNumber }
        return labels[key] ?? genericTitle
    }

    nonisolated static let genericTitle = "Miejsce"

    /// One symbol for OSM (`charging_station`) and Apple (`MKPOICategoryEVCharger`) names.
    static func symbol(for category: String) -> String {
        if PlacePOIMapMarkerKind(category: category) == .parcels { return "shippingbox.fill" }
        let value = category.lowercased().replacingOccurrences(of: "mkpoicategory", with: "")
            .filter { $0.isLetter || $0.isNumber }
        func has(_ parts: String...) -> Bool { parts.contains { value.contains($0) } }
        if has("fuel", "gasstation") { return "fuelpump.fill" }
        if has("chargingstation", "evcharg") { return "bolt.car.fill" }
        if has("parking") { return "parkingsign.circle.fill" }
        if has("pharmacy") { return "cross.case.fill" }
        if has("hospital", "clinic", "doctor", "dentist", "health") { return "stethoscope" }
        if value == "atm" || value == "bank" || value == "bureaudechange" { return "banknote.fill" }
        // Before "food": a food market is a shop, not a restaurant.
        if has("market", "shop", "store", "convenience", "grocery", "bakery", "mall", "greengrocer") { return "cart.fill" }
        if has("museum", "historic", "castle", "fortress", "monument") { return "building.columns.fill" }
        if has("theatre", "theater", "cinema") { return "theatermasks.fill" }
        if has("hotel", "hostel", "motel", "guesthouse") { return "bed.double.fill" }
        if has("cafe", "coffee") { return "cup.and.saucer.fill" }
        if has("restaurant", "food", "pizza") { return "fork.knife" }
        if has("carrepair", "automotiverepair", "carwash") { return "car.fill" }
        if has("toilet", "restroom") { return "toilet.fill" }
        if has("busstation", "busstop") { return "bus.fill" }
        if has("station", "railway", "publictransport", "halt") { return "tram.fill" }
        if has("airport", "aerodrome") { return "airplane" }
        if has("park", "garden", "playground", "forest") { return "tree.fill" }
        if has("viewpoint", "attraction") { return "binoculars.fill" }
        return "mappin.circle.fill"
    }

    nonisolated private static let labels: [String: String] = [
        "food": "Jedzenie",
        "restaurant": "Restauracja",
        "fastfood": "Bar szybkiej obsługi",
        "cafe": "Kawiarnia",
        "bar": "Bar",
        "pub": "Pub",
        "icecream": "Lodziarnia",
        "bakery": "Piekarnia",
        "pastry": "Cukiernia",
        "confectionery": "Cukiernia",
        "biergarten": "Ogródek piwny",
        "brewery": "Browar",
        "distillery": "Destylarnia",
        "winery": "Winnica",
        "nightclub": "Klub nocny",
        "nightlife": "Klub nocny",
        "foodcourt": "Strefa gastronomiczna",
        "fuel": "Stacja paliw",
        "gasstation": "Stacja paliw",
        "parking": "Parking",
        "chargingstation": "Stacja ładowania",
        "evcharger": "Stacja ładowania",
        "evcharging": "Stacja ładowania",
        "carrental": "Wypożyczalnia samochodów",
        "automotiverepair": "Warsztat samochodowy",
        "carrepair": "Warsztat samochodowy",
        "automotivedealership": "Salon samochodowy",
        "car": "Salon samochodowy",
        "commercialvehicledealership": "Salon pojazdów użytkowych",
        "motorbikedealership": "Salon motocyklowy",
        "motorcycle": "Salon motocyklowy",
        "carwash": "Myjnia samochodowa",
        "tyres": "Wulkanizacja",
        "pizza": "Pizzeria",
        "waterpark": "Basen",
        "leisure": "Miejsce rekreacji",
        "clothesrepair": "Naprawa odzieży",
        "defibrillator": "Defibrylator",
        "craft": "Zakład rzemieślniczy",
        "emergency": "Punkt pomocy",
        "carparts": "Sklep z częściami samochodowymi",
        "restarea": "Miejsce obsługi podróżnych",
        "services": "Miejsce obsługi podróżnych",
        "store": "Sklep",
        "shop": "Sklep",
        "convenience": "Sklep spożywczy",
        "grocery": "Sklep spożywczy",
        "supermarket": "Supermarket",
        "mall": "Centrum handlowe",
        "shoppingcentre": "Centrum handlowe",
        "shoppingcenter": "Centrum handlowe",
        "foodmarket": "Sklep spożywczy",
        "marketplace": "Targowisko",
        "clothes": "Sklep odzieżowy",
        "clothing": "Sklep odzieżowy",
        "shoes": "Sklep obuwniczy",
        "books": "Księgarnia",
        "bookstore": "Księgarnia",
        "florist": "Kwiaciarnia",
        "electronics": "Sklep z elektroniką",
        "furniture": "Sklep meblowy",
        "hardware": "Sklep z narzędziami",
        "doityourself": "Sklep budowlany",
        "chemist": "Drogeria",
        "cosmetics": "Drogeria",
        "pet": "Sklep zoologiczny",
        "pets": "Sklep zoologiczny",
        "sports": "Sklep sportowy",
        "bicycle": "Sklep rowerowy",
        "jewelry": "Jubiler",
        "jewellery": "Jubiler",
        "optician": "Optyk",
        "alcohol": "Sklep z alkoholem",
        "beverages": "Sklep z alkoholem",
        "wine": "Sklep z alkoholem",
        "tobacco": "Sklep z tytoniem",
        "gift": "Sklep z upominkami",
        "toys": "Sklep z zabawkami",
        "stationery": "Sklep papierniczy",
        "mobilephone": "Sklep z telefonami",
        "secondhand": "Sklep z używanymi rzeczami",
        "charity": "Sklep charytatywny",
        "departmentstore": "Dom towarowy",
        "varietystore": "Sklep wielobranżowy",
        "butcher": "Sklep mięsny",
        "seafood": "Sklep rybny",
        "greengrocer": "Warzywniak",
        "deli": "Sklep z delikatesami",
        "delicatessen": "Sklep z delikatesami",
        "kiosk": "Kiosk",
        "newsagent": "Kiosk",
        "gardencentre": "Sklep z artykułami ogrodniczymi",
        "houseware": "Sklep z artykułami gospodarstwa domowego",
        "baby": "Sklep z artykułami dla dzieci",
        "medicalsupply": "Sklep z artykułami medycznymi",
        "pharmacy": "Apteka",
        "hospital": "Szpital",
        "clinic": "Przychodnia",
        "doctor": "Gabinet lekarski",
        "doctors": "Gabinet lekarski",
        "dentist": "Gabinet dentystyczny",
        "veterinary": "Gabinet weterynaryjny",
        "animalservice": "Usługi dla zwierząt",
        "health": "Ochrona zdrowia",
        "healthcare": "Ochrona zdrowia",
        "bank": "Bank",
        "atm": "Bankomat",
        "bureaudechange": "Kantor",
        "postoffice": "Poczta",
        "postbox": "Skrzynka pocztowa",
        "mailbox": "Skrzynka pocztowa",
        "police": "Policja",
        "firestation": "Straż pożarna",
        "toilets": "Toaleta",
        "toilet": "Toaleta",
        "restroom": "Toaleta",
        "drinkingwater": "Woda pitna",
        "fountain": "Fontanna",
        "bench": "Ławka",
        "shelter": "Schronienie",
        "recycling": "Punkt recyklingu",
        "vendingmachine": "Automat sprzedażowy",
        "parcellocker": "Paczkomat",
        "parcelpickup": "Punkt odbioru przesyłek",
        "telephone": "Telefon publiczny",
        "hotel": "Hotel",
        "hostel": "Hostel",
        "motel": "Motel",
        "guesthouse": "Pensjonat",
        "lodging": "Nocleg",
        "accommodation": "Nocleg",
        "campsite": "Kemping",
        "campground": "Kemping",
        "caravansite": "Pole kempingowe dla kamperów",
        "rvpark": "Pole kempingowe dla kamperów",
        "alpinehut": "Schronisko turystyczne",
        "wildernesshut": "Schronisko turystyczne",
        "apartment": "Apartament wakacyjny",
        "resort": "Ośrodek wypoczynkowy",
        "chalet": "Chata",
        "park": "Park",
        "nationalpark": "Park narodowy",
        "garden": "Ogród",
        "forest": "Las",
        "wood": "Las",
        "naturereserve": "Rezerwat przyrody",
        "beach": "Plaża",
        "playground": "Plac zabaw",
        "amusementpark": "Park rozrywki",
        "themepark": "Park rozrywki",
        "aquarium": "Akwarium",
        "zoo": "Ogród zoologiczny",
        "attraction": "Atrakcja turystyczna",
        "tourism": "Atrakcja turystyczna",
        "viewpoint": "Punkt widokowy",
        "scenicview": "Punkt widokowy",
        "landmark": "Zabytek",
        "historic": "Zabytek",
        "monument": "Pomnik",
        "nationalmonument": "Pomnik",
        "memorial": "Miejsce pamięci",
        "castle": "Zamek",
        "fortress": "Twierdza",
        "fort": "Twierdza",
        "ruins": "Ruiny",
        "archaeologicalsite": "Stanowisko archeologiczne",
        "museum": "Muzeum",
        "gallery": "Galeria sztuki",
        "artwork": "Dzieło sztuki",
        "theater": "Teatr",
        "theatre": "Teatr",
        "movietheater": "Kino",
        "cinema": "Kino",
        "musicvenue": "Sala koncertowa",
        "planetarium": "Planetarium",
        "conventioncenter": "Centrum wystawiennicze",
        "exhibitioncentre": "Centrum wystawiennicze",
        "fairground": "Teren targowy",
        "artscentre": "Dom kultury",
        "communitycentre": "Dom kultury",
        "library": "Biblioteka",
        "placeofworship": "Miejsce kultu",
        "church": "Kościół",
        "chapel": "Kaplica",
        "mosque": "Meczet",
        "synagogue": "Synagoga",
        "cemetery": "Cmentarz",
        "graveyard": "Cmentarz",
        "airport": "Lotnisko",
        "aerodrome": "Lotnisko",
        "airportterminal": "Terminal lotniska",
        "terminal": "Terminal lotniska",
        "publictransport": "Transport publiczny",
        "publictransportation": "Transport publiczny",
        "busstation": "Dworzec autobusowy",
        "bus": "Przystanek autobusowy",
        "busstop": "Przystanek autobusowy",
        "rail": "Stacja kolejowa",
        "railway": "Stacja kolejowa",
        "station": "Stacja kolejowa",
        "trainstation": "Stacja kolejowa",
        "tramstop": "Przystanek tramwajowy",
        "subway": "Stacja metra",
        "subwayentrance": "Stacja metra",
        "ferryterminal": "Terminal promowy",
        "halt": "Przystanek",
        "stopposition": "Przystanek",
        "platform": "Przystanek",
        "taxi": "Postój taksówek",
        "bicyclerental": "Wypożyczalnia rowerów",
        "bicycleparking": "Parking rowerowy",
        "marina": "Przystań",
        "harbour": "Port",
        "harbor": "Port",
        "helipad": "Lądowisko dla helikopterów",
        "heliport": "Lądowisko dla helikopterów",
        "school": "Szkoła",
        "university": "Uniwersytet",
        "college": "Szkoła wyższa",
        "kindergarten": "Przedszkole",
        "childcare": "Przedszkole",
        "drivingschool": "Szkoła jazdy",
        "government": "Urząd",
        "publicbuilding": "Urząd",
        "townhall": "Ratusz",
        "courthouse": "Sąd",
        "embassy": "Ambasada",
        "office": "Biuro",
        "travelagency": "Biuro podróży",
        "estateagent": "Pośrednictwo nieruchomości",
        "insurance": "Firma ubezpieczeniowa",
        "lawyer": "Kancelaria prawna",
        "accountant": "Biuro rachunkowe",
        "fitnesscenter": "Siłownia",
        "fitnesscentre": "Siłownia",
        "sportscentre": "Centrum sportowe",
        "sportscenter": "Centrum sportowe",
        "stadium": "Stadion",
        "pitch": "Boisko",
        "baseball": "Boisko do baseballu",
        "basketball": "Boisko do koszykówki",
        "soccer": "Boisko do piłki nożnej",
        "volleyball": "Boisko do siatkówki",
        "tennis": "Kort tenisowy",
        "golf": "Pole golfowe",
        "golfcourse": "Pole golfowe",
        "minigolf": "Minigolf",
        "gokart": "Tor kartingowy",
        "hiking": "Szlak pieszy",
        "fishing": "Łowisko",
        "kayaking": "Przystań kajakowa",
        "rockclimbing": "Ścianka wspinaczkowa",
        "swimming": "Basen",
        "swimmingpool": "Basen",
        "surfing": "Miejsce do surfowania",
        "skating": "Lodowisko",
        "icerink": "Lodowisko",
        "skiing": "Ośrodek narciarski",
        "skatepark": "Park do jazdy na deskorolce",
        "bowling": "Kręgielnia",
        "spa": "Ośrodek odnowy biologicznej",
        "beauty": "Salon kosmetyczny",
        "hairdresser": "Fryzjer",
        "laundry": "Pralnia",
        "drycleaning": "Pralnia",
        "sauna": "Sauna",
        "picnicarea": "Miejsce piknikowe",
        "picnicsite": "Miejsce piknikowe",
        "picnictable": "Stół piknikowy",
        "information": "Punkt informacji",
        "informationbooth": "Punkt informacji",
        "visitorcenter": "Centrum informacji turystycznej",
        "rangerstation": "Siedziba straży parku",
        "ticketoffice": "Kasa biletowa",
        "tower": "Wieża",
        "windmill": "Wiatrak",
        "lighthouse": "Latarnia morska",
        "peak": "Szczyt",
        "caveentrance": "Jaskinia",
        "waterfall": "Wodospad",
        "spring": "Źródło",
        "tree": "Drzewo",
        "stone": "Kamień",
        "saddle": "Przełęcz",
        "speedcamera": "Fotoradar",
        "trafficsignals": "Sygnalizacja świetlna",
        "surveillance": "Kamera monitoringu",
        "poi": "Miejsce",
        "yes": "Miejsce",
    ]
}
