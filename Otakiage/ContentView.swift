import SwiftUI
import Photos
import UIKit

struct ContentView: View {
    @StateObject private var model = RitualModel()
    @EnvironmentObject private var sound: FireSound
    @State private var showHearth = false
    @State private var burned = false
    @FocusState private var writing: UUID?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let cream = Color(red: 0.91, green: 0.86, blue: 0.76)
    private let amber = Color(red: 0.87, green: 0.48, blue: 0.24)
    private let background = Color(red: 0.055, green: 0.065, blue: 0.062)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            RadialGradient(colors: [amber.opacity(0.16), .clear], center: .bottom, startRadius: 10, endRadius: 470).ignoresSafeArea()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 24) {
                        header
                        Group {
                            if model.phase == .burning { burningStack }
                            else if model.phase == .resting { Color.clear.frame(height: 120) }
                            else { editor }
                            FireView(burnStarted: model.burnStarted, duration: model.burnDuration, paused: writing != nil || showHearth || scenePhase != .active)
                                .frame(height: 210).id("fire").accessibilityHidden(true)
                            if model.phase == .deleting { ProgressView("写真の削除を確認しています…").tint(cream) }

                        }
                    }.padding(.horizontal, 24).padding(.bottom, 20).frame(maxWidth: 560).frame(maxWidth: .infinity)
                }.scrollDismissesKeyboard(.interactively)
                    .onChange(of: model.phase) { _, phase in
                        if phase == .burning {
                            proxy.scrollTo("fire", anchor: .bottom)
                            withAnimation(.easeIn(duration: reduceMotion ? 0.6 : 3.8)) { burned = true }
                        } else if phase == .composing { burned = false }
                    }
            }
        }
        .foregroundStyle(cream).preferredColorScheme(.dark)
        .onChange(of: sound.errorMessage) { _, message in
            if let message { model.message = message }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $model.showLibrary) { library }
        .fullScreenCover(isPresented: $showHearth) { SwipeFireScene(model: model) }
        .alert("お知らせ", isPresented: Binding(get: { model.message != nil && !showHearth }, set: { if !$0 { model.message = nil } })) {
            Button("閉じる") { model.message = nil }
        } message: { Text(model.message ?? "") }
    }

    private var header: some View {
        HStack {
            Label("Otakiage", systemImage: "flame").font(.system(size: 18, weight: .medium, design: .serif))
            Spacer()
            Button { sound.isEnabled.toggle() } label: {
                Image(systemName: sound.isEnabled ? "speaker.wave.2" : "speaker.slash")
                    .font(.caption).frame(minWidth: 80, minHeight: 44)
            }.accessibilityLabel(sound.isEnabled ? "焚き火の音を止める" : "焚き火の音を鳴らす")
        }.padding(.top, 12)
    }

    private var editor: some View {
        VStack(spacing: 16) {
            ForEach($model.papers) { $paper in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("紙").font(.caption)
                        Spacer()
                        if model.papers.count > 1 {
                            Button {
                                if writing == paper.id { writing = nil }
                                model.papers.removeAll { $0.id == paper.id }
                            } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                                .accessibilityLabel("この紙を外す")
                        }
                    }.foregroundStyle(.black.opacity(0.5))
                    ZStack(alignment: .topLeading) {
                        if paper.text.isEmpty {
                            Text("書く…")
                                .foregroundStyle(.black.opacity(0.35))
                                .padding(.horizontal, 5).padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                        // A multiline editor: Return inserts a newline, never submits the paper.
                        TextEditor(text: $paper.text)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(.black.opacity(0.8)).tint(.brown)
                            .focused($writing, equals: paper.id)
                            .accessibilityLabel("手放したい言葉")
                            .id(paper.id)
                    }
                    .font(.system(size: 17, design: .serif))
                    .frame(height: 160)

                }.padding(18).background(Color(red: 0.89, green: 0.86, blue: 0.78))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            if !model.offerings.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], spacing: 12) {
                    ForEach(model.offerings) { photo in
                        VStack(spacing: 2) {
                            Image(uiImage: photo.image).resizable().scaledToFit().frame(height: 110)
                            Button("外す") { model.offerings.removeAll { $0.id == photo.id } }
                                .font(.caption).frame(minHeight: 44).accessibilityLabel("この写真を外す")
                        }.padding(6).background(cream.opacity(0.1)).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            HStack(spacing: 12) {
                Button { model.papers.append(Paper()) } label: {
                    Label("紙を追加", systemImage: "doc.badge.plus").frame(maxWidth: .infinity, minHeight: 48)
                }
                Button { writing = nil; Task { await model.openLibrary() } } label: {
                    Label("写真を選ぶ", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity, minHeight: 48)
                }
            }.font(.system(size: 14)).buttonStyle(.bordered)
            if model.loadingPhotos { ProgressView("写真を読み込んでいます…").tint(cream) }
        }.disabled(model.phase != .composing || model.loadingPhotos)
    }

    private var burningStack: some View {
        ZStack {
            ForEach(Array(model.burningPapers.enumerated()), id: \.element.id) { index, paper in
                Text(paper.text).font(.system(size: 14, design: .serif)).foregroundStyle(.black.opacity(0.75))
                    .lineLimit(4).padding(14).frame(width: 145, height: 100)
                    .background(cream).rotationEffect(.degrees(Double(index % 5 - 2) * 9))
            }
            ForEach(Array(model.burningPhotos.enumerated()), id: \.element.id) { index, photo in
                Image(uiImage: photo.image).resizable().scaledToFit().frame(width: 130, height: 100)
                    .padding(6).background(cream).rotationEffect(.degrees(Double(index % 5 - 2) * 12))
            }
        }.frame(height: 120).opacity(burned ? 0 : 1)
            .scaleEffect(burned ? 0.35 : 1).offset(y: burned && !reduceMotion ? 100 : 0)
    }

    @ViewBuilder private var bottomBar: some View {
        if model.phase == .composing {
            VStack(spacing: 8) {
                if writing != nil {
                    HStack { Spacer(); Button("入力を終える") { writing = nil }.frame(minHeight: 44) }
                } else {
                    Button { writing = nil; showHearth = true } label: {
                        Image(systemName: "flame")
                            .frame(maxWidth: .infinity).padding(.vertical, 17)
                            .background(amber.opacity(model.hasContent ? 1 : 0.3)).clipShape(Capsule())
                    }.disabled(!model.hasContent || model.loadingPhotos).accessibilityLabel("焚き火を開く")

                    Text(model.offerings.isEmpty ? "" : "写真は元のライブラリから削除されます。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: 520).padding(.horizontal, 24).padding(.vertical, 10)
                .frame(maxWidth: .infinity).background(background)
        } else if model.phase == .resting {
            Button("追加") { model.restart() }
                .font(.system(size: 14)).frame(minHeight: 48)
                .padding(.horizontal, 24).padding(.vertical, 10)
                .frame(maxWidth: .infinity).background(background)
        }
    }

    private var library: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("最大20枚").font(.caption).foregroundStyle(.secondary)
                    if model.photos.isEmpty { Text("写真がありません。設定アプリでアクセス範囲を確認してください。") }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 95))], spacing: 5) {
                        ForEach(model.photos, id: \.localIdentifier) { asset in
                            let selected = model.selectedIDs.contains(asset.localIdentifier)
                            Button { model.toggle(asset) } label: {
                                AssetThumbnail(asset: asset)
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                            .font(.title2).foregroundStyle(selected ? .orange : .white)
                                            .shadow(radius: 3).padding(6)
                                    }
                                    .overlay { Rectangle().stroke(selected ? Color.orange : .clear, lineWidth: 3) }
                            }
                            .disabled(!selected && model.selectedIDs.count >= model.photoLimit)
                            .accessibilityLabel("写真 \(asset.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "日付なし")")
                            .accessibilityValue(selected ? "選択済み" : "未選択")
                        }
                    }
                }.padding()
            }.navigationTitle("\(model.selectedIDs.count)枚を選択中").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { model.showLibrary = false } }
                    ToolbarItem(placement: .confirmationAction) { Button("決定") { Task { await model.applySelection() } } }
                }
        }.preferredColorScheme(.dark)
    }


}

struct AssetThumbnail: View {
    let asset: PHAsset
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.white.opacity(0.08)
                if let image { Image(uiImage: image).resizable().scaledToFill() }
                else { Image(systemName: "photo").foregroundStyle(.secondary) }
            }.frame(width: geometry.size.width, height: 110).clipped()
        }.frame(height: 110)
            .onAppear {
                request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 240, height: 240), contentMode: .aspectFill, options: nil) { image, _ in
                    Task { @MainActor in self.image = image }
                }
            }
            .onDisappear { if let request { PHImageManager.default().cancelImageRequest(request) } }
    }
}

#Preview { ContentView().environmentObject(FireSound()).preferredColorScheme(.dark) }
