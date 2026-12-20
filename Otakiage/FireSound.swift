import AVFoundation
import Combine
import Foundation

/// One player for the app, independent of any particular screen or burning card.
@MainActor
final class FireSound: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "fireSoundEnabled")
            reconcile()
        }
    }
    @Published private(set) var errorMessage: String?
    private var player: AVAudioPlayer?
    private var interrupted = false
    private var sessionActive = false
    private var observers = Set<AnyCancellable>()

    init() {
        isEnabled = UserDefaults.standard.object(forKey: "fireSoundEnabled") as? Bool ?? true
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let options = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if raw == AVAudioSession.InterruptionType.began.rawValue {
                        self.interrupted = true
                        self.sessionActive = false
                        self.player?.pause()
                    } else if raw == AVAudioSession.InterruptionType.ended.rawValue {
                        self.interrupted = false
                        if AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume) {
                            self.reconcile()
                        }
                    }
                }
            }.store(in: &observers)
        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.player = nil
                    self.sessionActive = false
                    self.interrupted = false
                    self.reconcile()
                }
            }.store(in: &observers)
    }

    func reconcile() {
        guard isEnabled else {
            player?.pause()
            if sessionActive {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                sessionActive = false
            }
            return
        }
        guard !interrupted else { return }
        do {
            if player == nil {
                guard let url = Bundle.main.url(forResource: "fire-crackle", withExtension: "wav") else {
                    throw NSError(domain: "Otakiage.Audio", code: 1)
                }
                let prepared = try AVAudioPlayer(contentsOf: url)
                prepared.numberOfLoops = -1
                prepared.volume = 0.65
                prepared.prepareToPlay()
                player = prepared
            }
            if !sessionActive {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try AVAudioSession.sharedInstance().setActive(true)
                sessionActive = true
            }
            if player?.isPlaying != true {
                guard player?.play() == true else {
                    throw NSError(domain: "Otakiage.Audio", code: 2)
                }
            }
            errorMessage = nil
        } catch {
            errorMessage = "焚き火の音を再生できませんでした。音ボタンでもう一度お試しください。"
        }
    }
}
