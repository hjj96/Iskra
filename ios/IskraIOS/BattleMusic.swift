import AVFoundation
import Combine
import IskraCore
import UIKit

/// Loops are rendered from the original three scores at authoring time.
@MainActor
final class BattleMusic: ObservableObject {
    enum Track: String {
        case hangar, battle, boss
    }

    private var requested: Track?
    private var loaded: Track?
    private var player: AVAudioPlayer?
    private var fadingPlayer: AVAudioPlayer?
    private var fadeTask: Task<Void, Never>?
    private var foreground = false
    private var softened = false
    private var masterVolume = Float(GameSettings.defaultMusicVolume)

    func select(_ track: Track) {
        guard requested != track else { return }
        requested = track
        updatePlayback()
    }

    func setForeground(_ active: Bool) {
        guard foreground != active else { return }
        foreground = active
        if active {
            updatePlayback()
        } else {
            stopFade()
            player?.pause()
        }
    }

    func setSoftened(_ value: Bool) {
        guard softened != value else { return }
        softened = value
        player?.setVolume(volume, fadeDuration: 0.26)
    }

    func setVolume(_ value: Double) {
        let next = Float(value)
        guard masterVolume != next else { return }
        masterVolume = next
        if next == 0 {
            stopFade()
            player?.volume = 0
        } else {
            player?.setVolume(volume, fadeDuration: 0.12)
        }
    }

    private var volume: Float { masterVolume * (softened ? 0.45 : 1) }

    private func updatePlayback() {
        guard foreground, let requested else { return }
        if loaded == requested, let player {
            if !player.isPlaying {
                player.volume = 0
                player.play()
                player.setVolume(volume, fadeDuration: 0.24)
            }
            return
        }
        guard let asset = NSDataAsset(name: "music-\(requested.rawValue)"),
              let next = try? AVAudioPlayer(data: asset.data) else { return }
        stopFade()
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default)
        if let player, player.isPlaying {
            fadingPlayer = player
            player.setVolume(0, fadeDuration: 0.24)
            fadeTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
                self?.fadingPlayer?.stop()
                self?.fadingPlayer = nil
            }
        }
        loaded = requested
        player = next
        next.numberOfLoops = -1
        next.volume = 0
        next.play()
        next.setVolume(volume, fadeDuration: 0.24)
    }

    private func stopFade() {
        fadeTask?.cancel()
        fadeTask = nil
        fadingPlayer?.stop()
        fadingPlayer = nil
    }
}
