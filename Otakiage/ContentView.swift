import SwiftUI
import Photos
import UIKit

private struct PaperEditorSelection: Identifiable {
    let id: UUID
}

private struct PaperWritingView: View {
    @State private var draft: String
    @FocusState private var focused: Bool
    let finish: (String) -> Void

    init(text: String, finish: @escaping (String) -> Void) {
        _draft = State(initialValue: text)
        self.finish = finish
    }

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .font(.system(size: 18, design: .serif))
                .foregroundStyle(.black.opacity(0.8))
                .scrollContentBackground(.hidden)
                .padding(18)
                .background(Color(red: 0.89, green: 0.86, blue: 0.78))
                .focused($focused)
                .accessibilityLabel("手放したい言葉")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("入力を終える") { finish(draft) }
                    }
                }
                .onAppear { focused = true }
        }
        .interactiveDismissDisabled()
    }
}

struct ContentView: View {
    @StateObject private var model = RitualModel()
    @EnvironmentObject private var sound: FireSound
    @State private var showHearth = false
    @State private var editing = false
    @State private var draggingPaper: UUID?
    @State private var dragOffset: CGSize = .zero
    @State private var burningPaper: UUID?
    @State private var burned = false
    @State private var editingPaper: PaperEditorSelection?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let cream = Color(red: 0.91, green: 0.86, blue: 0.76)
    private let amber = Color(red: 0.87, green: 0.48, blue: 0.24)
    private let background = Color(red: 0.055, green: 0.065, blue: 0.062)

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            RadialGradient(colors: [amber.opacity(0.16), .clear], center: .bottom, startRadius: 10, endRadius: 470).ignoresSafeArea()
            if editing {
                composer
            } else {
                home
            }
        }
        .foregroundStyle(cream).preferredColorScheme(.dark)
        .onChange(of: sound.errorMessage) { _, message in
            if let message { model.message = message }
        }
        .sheet(isPresented: $model.showLibrary) { library }
        .alert("お知らせ", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("閉じる") { model.message = nil }
        } message: { Text(model.message ?? "") }
    }

    private var home: some View {
        GeometryReader { geometry in
            let fireHeight = min(geometry.size.height * 0.57, 480.0)
            VStack(spacing: 0) {
                header.padding(.horizontal, 24)
                FireView(burn: model.burn, paused: scenePhase != .active)
                    .frame(height: fireHeight)
                    .frame(maxWidth: .infinity)
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(model.papers.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { paper in
                            paperTile(paper)
                        }
                        ForEach(model.offerings) { photo in
                            photoTile(photo)
                        }
                        Button {
                            if model.phase == .resting { model.restart() }
                            if !model.papers.contains(where: { $0.text.isEmpty }) {
                                model.papers.append(Paper())
                            }
                            editing = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 26, weight: .light))
                                .frame(maxWidth: .infinity, minHeight: 80)
                                .background(Color.gray.opacity(0.45))
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                        }
                        .accessibilityLabel("紙を追加")
                    }
                    .padding(.horizontal, 28)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
        }
    }

    private func paperTile(_ paper: Paper) -> some View {
        Text(paper.text)
            .lineLimit(3)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .padding(18)
            .foregroundStyle(.black.opacity(0.8))
            .background(Color.gray.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .offset(draggingPaper == paper.id ? dragOffset : .zero)
            .gesture(DragGesture().onChanged { value in
                draggingPaper = paper.id
                dragOffset = value.translation
            }.onEnded { value in
                if value.translation.height < -100 {
                    Task { await model.release(paperIDs: [paper.id], photoIDs: []) }
                }
                draggingPaper = nil
                dragOffset = .zero
            })
            .onTapGesture {
                editingPaper = PaperEditorSelection(id: paper.id)
                editing = true
            }
            .accessibilityAction(named: "火に入れる") {
                Task { await model.release(paperIDs: [paper.id], photoIDs: []) }
            }
    }

    private func photoTile(_ photo: OfferingPhoto) -> some View {
        Image(uiImage: photo.image)
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 110)
            .background(Color.gray.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .gesture(DragGesture().onEnded { value in
                if value.translation.height < -100 {
                    Task { await model.release(paperIDs: [], photoIDs: [photo.id]) }
                }
            })
            .accessibilityAction(named: "火に入れる") {
                Task { await model.release(paperIDs: [], photoIDs: [photo.id]) }
            }
    }

    private var composer: some View {
        VStack(spacing: 12) {
            HStack {
                Button { editingPaper = nil; editing = false } label: {
                    Image(systemName: "arrow.left").frame(width: 44, height: 44)
                }.accessibilityLabel("ホームに戻る")
                Spacer()
                Text("紙と写真").font(.headline)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 18)
            ScrollView {
                editor.padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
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
                                model.papers.removeAll { $0.id == paper.id }
                            } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                                .accessibilityLabel("この紙を外す")
                        }
                    }.foregroundStyle(.black.opacity(0.5))
                    TextEditor(text: $paper.text)
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(.black.opacity(0.8))
                    .tint(.brown)
                    .font(.system(size: 17, design: .serif))
                    .frame(height: 160)
                    .accessibilityLabel("手放したい言葉")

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
                Button { Task { await model.openLibrary() } } label: {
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
                    Button { showHearth = true } label: {
                        Image(systemName: "flame")
                            .frame(maxWidth: .infinity).padding(.vertical, 17)
                            .background(amber.opacity(model.hasContent ? 1 : 0.3)).clipShape(Capsule())
                    }.disabled(!model.hasContent || model.loadingPhotos).accessibilityLabel("焚き火を開く")

                    Text(model.offerings.isEmpty ? "" : "写真は元のライブラリから削除されます。")
                        .font(.caption2).foregroundStyle(.secondary)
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
