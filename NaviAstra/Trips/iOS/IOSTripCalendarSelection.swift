#if os(iOS)
import SwiftUI

struct IOSTripCalendarSelection: View {
    let onBack: () -> Void
    let onSelect: (IOSTripCalendarEvent) -> Void
    @State private var model = IOSTripCalendarModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                AstraIconButton("Wróć do szkicu", symbol: "chevron.left", action: onBack)
                Text("Dojazd na wydarzenie").font(.title2.weight(.bold))
                    .foregroundStyle(Color.naviTextPrimary)
                    .accessibilityAddTraits(.isHeader)
            }.padding(.horizontal, 18).padding(.top, 12)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if model.loading { AstraLoadingRow(title: "Wczytuję wydarzenia…") }
                    if let message = model.message {
                        AstraEmptyState("Wydarzenia z kalendarza", message: message, symbol: "calendar") {
                            AstraActionButton("Wróć do planowania", kind: .secondary, action: onBack)
                        }
                    }
                    ForEach(model.events) { event in
                        Button { onSelect(event) } label: {
                            HStack(alignment: .top, spacing: 13) {
                                AstraIconTile(symbol: "calendar", size: 46)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(event.title).font(.headline).foregroundStyle(Color.naviTextPrimary)
                                    Text(PolishRegionalFormat.dateTime(event.date))
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                                    Text(event.location).font(.subheadline).foregroundStyle(Color.naviTextSecondary)
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                AstraChevron()
                            }
                            .astraCard(padding: 14)
                        }
                        .buttonStyle(.astraPress)
                        .accessibilityElement(children: .combine)
                        .accessibilityHint("Zaplanuj przyjazd na to wydarzenie")
                    }
                }
                .padding(18)
            }
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .astraReadableColumn()
        .task { await model.load() }
    }
}
#endif
