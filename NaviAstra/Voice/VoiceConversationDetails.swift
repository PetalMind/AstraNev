#if os(iOS)
import SwiftUI

/// Full text is available on demand, without occupying the navigation map.
struct VoiceConversationDetails: View {
    @Environment(\.dismiss) private var dismiss
    let assistant: VoiceAssistant

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if !assistant.transcript.isEmpty {
                        bubble("Ty", text: assistant.transcript, own: true)
                    }
                    bubble("Astra", text: assistant.response, own: false)
                    if assistant.isCapturingSpeech {
                        AstraActionButton("Zakończ wypowiedź", symbol: "checkmark", kind: .secondary) {
                            assistant.finishUtterance()
                        }
                        .padding(.top, 10)
                    }
                }
                .padding(18)
                .astraReadableColumn()
            }
            .astraSheet()
            .navigationTitle("Rozmowa z Astrą")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zamknij", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private func bubble(_ author: String, text: String, own: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(author)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(own ? Color.accentColor : Color.naviTextSecondary)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.body)
                .foregroundStyle(Color.naviTextPrimary)
                .textSelection(.enabled)
        }
        .padding(16)
        .astraPlate(in: UnevenRoundedRectangle(
            topLeadingRadius: 24, bottomLeadingRadius: own ? 24 : 6,
            bottomTrailingRadius: own ? 6 : 24, topTrailingRadius: 24, style: .continuous),
            tint: own ? .accentColor : nil)
        .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
        .padding(own ? .leading : .trailing, 36)
    }
}
#endif
