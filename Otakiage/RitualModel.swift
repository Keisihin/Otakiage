import SwiftUI
import Photos
import Combine
import UIKit

struct Paper: Identifiable {
    let id = UUID()
    var text = ""
}
struct OfferingPhoto: Identifiable {
    let asset: PHAsset
    let image: UIImage
    var id: String { asset.localIdentifier }
}

@MainActor
final class RitualModel: ObservableObject {
    enum Phase { case composing, deleting, burning, resting }
    @Published var papers = [Paper()]
    @Published var offerings: [OfferingPhoto] = []
    @Published var phase = Phase.composing
    @Published var message: String?
    @Published var photos: [PHAsset] = []
    @Published var selectedIDs: Set<String> = []
    @Published var showLibrary = false
    @Published var loadingPhotos = false
    @Published var burnStarted: Date?
    @Published var burnDuration: TimeInterval = 0
    @Published var burningPapers: [Paper] = []
    @Published var burningPhotos: [OfferingPhoto] = []
    var paperCount: Int { papers.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count }
    var totalCount: Int { paperCount + offerings.count }
    var hasContent: Bool { totalCount > 0 }
    let photoLimit = 20

    func openLibrary() async {
        guard !loadingPhotos, phase == .composing else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            message = "設定アプリで「Otakiage」の写真へのアクセスを許可してください。"
            return
        }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var items: [PHAsset] = []
        result.enumerateObjects { item, _, _ in items.append(item) }
        photos = items
        selectedIDs = Set(offerings.map(\.id))
        showLibrary = true
    }

    func toggle(_ asset: PHAsset) {
        if selectedIDs.contains(asset.localIdentifier) { selectedIDs.remove(asset.localIdentifier) }
        else if selectedIDs.count < photoLimit { selectedIDs.insert(asset.localIdentifier) }
    }

    private func preview(_ asset: PHAsset) async -> UIImage? {
        await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 640, height: 640), contentMode: .aspectFit, options: options) { image, info in
                guard !(info?[PHImageResultIsDegradedKey] as? Bool ?? false) else { return }
                continuation.resume(returning: image)
            }
        }
    }

    func applySelection() async {
        guard !loadingPhotos else { return }
        loadingPhotos = true
        showLibrary = false
        let selected = photos.filter { selectedIDs.contains($0.localIdentifier) }
        var loaded: [OfferingPhoto] = []
        var failed = 0
        for asset in selected {
            if let cached = offerings.first(where: { $0.id == asset.localIdentifier }) { loaded.append(cached) }
            else if let image = await preview(asset) { loaded.append(OfferingPhoto(asset: asset, image: image)) }
            else { failed += 1 }
        }
        // Commit only when every requested preview loaded: never silently alter the batch.
        if failed == 0 { offerings = loaded }
        else { message = "\(failed)枚の写真を読み込めませんでした。選択内容は変更していません。通信状態を確認して、もう一度選んでください。" }
        loadingPhotos = false
    }

    @discardableResult
    func release(paperIDs: Set<UUID>, photoIDs: Set<String>, contactDate: Date? = nil) async -> Bool {
        guard phase == .composing, hasContent, !loadingPhotos else { return false }
        let batchPapers = papers.filter { paperIDs.contains($0.id) && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let batchPhotos = offerings.filter { photoIDs.contains($0.id) }
        guard !batchPapers.isEmpty || !batchPhotos.isEmpty else { return false }
        phase = .deleting
        let ids = batchPhotos.map(\.id)
        if !ids.isEmpty {
            let current = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var deletable = current.count == ids.count
            current.enumerateObjects { item, _, _ in if !item.canPerform(.delete) { deletable = false } }
            guard deletable else {
                phase = .composing
                message = "削除できない写真が含まれています。写真を選び直してください。お焚き上げは実行していません。"
                return false
            }
            do {
                // One PhotoKit transaction for the exact confirmed batch.
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.deleteAssets(current)
                }
            } catch {
                phase = .composing
                message = "写真の削除は完了しませんでした。紙と写真はこの画面に残しています。"
                return false
            }
        }
        let now = contactDate ?? Date()
        let remaining = burnStarted.map { max(0, burnDuration - now.timeIntervalSince($0)) } ?? 0
        burnDuration = remaining + FireEnvelope.duration(papers: batchPapers.count, photos: batchPhotos.count)
        burnStarted = now
        burningPapers = batchPapers
        burningPhotos = batchPhotos
        phase = .burning
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        papers.removeAll { paperIDs.contains($0.id) }
        if papers.isEmpty { papers = [Paper()] }
        offerings.removeAll { photoIDs.contains($0.id) }
        photos.removeAll { photoIDs.contains($0.localIdentifier) }
        selectedIDs.subtract(photoIDs)
        burningPapers = []
        burningPhotos = []
        phase = hasContent ? .composing : .resting
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        return true
    }

    func restart() { phase = .composing }
}
