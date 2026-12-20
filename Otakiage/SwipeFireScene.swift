import CoreGraphics
import SwiftUI
import UIKit

struct FireCard: Identifiable {
    let id: String
    let paperID: UUID?
    let photoID: String?
    let text: String?
    let image: UIImage?
}

struct SwipeFireScene: View {
    @ObservedObject var model: RitualModel
    @EnvironmentObject private var sound: FireSound
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var index = 0
    @State private var translation = CGSize.zero
    @State private var inFlight: FireCard?
    @State private var selection: Set<String> = []
    @State private var flyingBatch: [FireCard] = []
    @State private var contactDate: Date?
    @State private var contactDuration = 0.0
    @State private var consumed = false
    @State private var inspecting = false
    let cream = Color(red: 0.91, green: 0.86, blue: 0.76)

    private var cards: [FireCard] {
        model.papers.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map {
            FireCard(id: $0.id.uuidString, paperID: $0.id, photoID: nil, text: $0.text, image: nil)
        } + model.offerings.map {
            FireCard(id: $0.id, paperID: nil, photoID: $0.id, text: nil, image: $0.image)
        }
    }
    private var current: FireCard? {
        inFlight ?? (cards.isEmpty ? nil : cards[min(index, cards.count - 1)])
    }

    var body: some View {
        GeometryReader { geo in
            let width = min(250.0, geo.size.width - 60)
            let cardSize = CGSize(width: width, height: min(190, geo.size.height * 0.27))
            let fireCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.34)
            let cardCenter = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.73)
            let flame = CGRect(x: fireCenter.x - 55, y: fireCenter.y - 35, width: 110, height: 95)
            ZStack {
                Color(red: 0.055, green: 0.065, blue: 0.062).ignoresSafeArea()
                FireView(burnStarted: contactDate ?? model.burnStarted,
                         duration: contactDate == nil ? model.burnDuration : contactDuration,
                         paused: scenePhase != .active)
                    .frame(width: 260, height: 210).position(fireCenter)
                if let card = current {
                    ZStack {
                        ForEach(Array(displayBatch(card).reversed().enumerated()), id: \.element.id) { offset, item in
                            cardFace(item)
                                .frame(width: cardSize.width, height: cardSize.height)
                                .background(cream).clipShape(RoundedRectangle(cornerRadius: 4))
                                .rotationEffect(.degrees(Double(offset % 5) * 3))
                                .offset(x: Double(offset % 5) * 4, y: -Double(offset % 5) * 5)
                        }
                    }
                        .frame(width: cardSize.width, height: cardSize.height)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                        .scaleEffect(consumed ? 0.25 : 1).opacity(consumed ? 0 : 1)
                        .position(x: cardCenter.x + translation.width, y: cardCenter.y + translation.height)
                        .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("hearth"))
                            .onChanged { value in
                                guard inFlight == nil else { return }
                                translation = value.translation
                                let layers = Double(min(displayBatch(card).count - 1, 4))
                                let rect = CGRect(x: cardCenter.x + translation.width - cardSize.width / 2,
                                                  y: cardCenter.y + translation.height - cardSize.height / 2 - layers * 5,
                                                  width: cardSize.width + layers * 4, height: cardSize.height + layers * 5)
                                // Trigger during movement, not when the finger lifts.
                                if FireContact.intersects(card: rect, flame: flame) { touch(card) }
                            }
                            .onEnded { _ in
                                guard inFlight == nil else { return }
                                withAnimation(.spring(response: 0.35)) { translation = .zero }
                            })
                        .onTapGesture { if inFlight == nil { inspecting = true } }
                        .accessibilityLabel(displayBatch(card).count > 1 ? "選択した\(displayBatch(card).count)枚" : (card.text ?? "選んだ写真"))
                        .accessibilityHint("上の火まで指で滑らせます。タップすると内容を拡大します。")
                        .accessibilityAction(named: "火に入れる") { if inFlight == nil { touch(card) } }
                }
                VStack {
                    HStack {
                        Text("Otakiage").font(.system(size: 20, design: .serif))
                        Spacer()
                        Button { sound.isEnabled.toggle() } label: {
                            Image(systemName: sound.isEnabled ? "speaker.wave.2" : "speaker.slash").frame(width: 44, height: 44)
                        }.accessibilityLabel(sound.isEnabled ? "音を止める" : "音を鳴らす")
                        Button { model.restart(); dismiss() } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                        }.accessibilityLabel("紙・写真を追加").disabled(inFlight != nil)
                    }.padding(.horizontal, 24)
                    if model.phase == .deleting { ProgressView().padding().accessibilityLabel("写真を削除中") }
                    Spacer()
                    if !cards.isEmpty {
                        VStack(spacing: 8) {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(Array(cards.enumerated()), id: \.element.id) { position, card in
                                        Button {
                                            index = position
                                            if selection.contains(card.id) { selection.remove(card.id) }
                                            else { selection.insert(card.id) }
                                        } label: {
                                            cardFace(card).frame(width: 58, height: 65).background(cream).clipped()
                                                .overlay(alignment: .topTrailing) {
                                                    if selection.contains(card.id) {
                                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange).background(Circle().fill(.black))
                                                    }
                                                }
                                        }.accessibilityLabel(card.text ?? "写真")
                                            .accessibilityValue(selection.contains(card.id) ? "選択中" : "未選択")
                                    }
                                }.padding(.horizontal, 24)
                            }
                            HStack {
                                Button(selection.count == cards.count ? "解除" : "すべて") {
                                    selection = selection.count == cards.count ? [] : Set(cards.map(\.id))
                                }.frame(minWidth: 60, minHeight: 44)
                                Spacer()
                                Text("\(selection.isEmpty ? 1 : selection.count)枚").font(.caption).monospacedDigit()
                            }.padding(.horizontal, 24)
                        }.disabled(inFlight != nil)
                    }

                }.padding(.vertical, 12).foregroundStyle(cream)
            }.coordinateSpace(name: "hearth")
        }
        .preferredColorScheme(.dark)
        .onChange(of: sound.errorMessage) { _, message in
            if let message { model.message = message }
        }
        .alert("お知らせ", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("閉じる") { model.message = nil }
        } message: { Text(model.message ?? "") }
        .interactiveDismissDisabled(inFlight != nil)
        .sheet(isPresented: $inspecting) {
            if let card = current {
                ScrollView {
                    VStack(spacing: 24) {
                        ForEach(displayBatch(card)) { item in
                            cardFace(item).frame(minHeight: 160).padding(16)
                        }
                    }.padding(16)
                }.background(cream)
                    .presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder private func cardFace(_ card: FireCard) -> some View {
        if let image = card.image {
            Image(uiImage: image).resizable().scaledToFit().padding(10)
        } else {
            Text(card.text ?? "").font(.system(size: 18, design: .serif))
                .foregroundStyle(.black.opacity(0.8)).padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }



    private func displayBatch(_ card: FireCard) -> [FireCard] {
        if !flyingBatch.isEmpty { return flyingBatch }
        let selected = cards.filter { selection.contains($0.id) }
        return selected.isEmpty ? [card] : selected
    }

    private func touch(_ card: FireCard) {
        guard inFlight == nil else { return }
        let batch = displayBatch(card)
        flyingBatch = batch
        inFlight = card
        let paperIDs = Set(batch.compactMap(\.paperID))
        let photoIDs = Set(batch.compactMap(\.photoID))
        let now = Date()
        let remaining = model.burnStarted.map { max(0, model.burnDuration - now.timeIntervalSince($0)) } ?? 0
        contactDuration = remaining + FireEnvelope.duration(papers: paperIDs.count, photos: photoIDs.count)
        contactDate = now // Immediate contact feedback, independent of PhotoKit confirmation latency.
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        Task {
            let success = await model.release(paperIDs: paperIDs,
                                              photoIDs: photoIDs,
                                              contactDate: now)
            if success {
                withAnimation(.easeIn(duration: reduceMotion ? 0.15 : 0.65)) { consumed = true }
                try? await Task.sleep(nanoseconds: 700_000_000)
                selection.subtract(batch.map(\.id))
                flyingBatch = []
                index = min(index, max(0, cards.count - 1))
                translation = .zero
                consumed = false
                inFlight = nil
                contactDate = nil
            } else {
                flyingBatch = []
                contactDate = nil
                inFlight = nil
                withAnimation(.spring(response: 0.35)) { translation = .zero }
            }
        }
    }
}
