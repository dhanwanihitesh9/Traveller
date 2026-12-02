import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// One shared player for the iPhone UI and CarPlay. Owns the audio session,
/// Now Playing info and remote commands (required for a CarPlay audio app).
@Observable
@MainActor
final class AudioPlayer: NSObject {
    static let shared = AudioPlayer()

    enum State: Equatable { case idle, tuning, playing, paused, failed(String) }

    private(set) var state: State = .idle
    private(set) var station: Station?
    /// Song/show title from the stream's ICY metadata, when the broadcaster sends it.
    private(set) var streamTitle: String?
    private(set) var queue: [Station] = []
    private(set) var artwork: UIImage?

    var isActive: Bool { state == .playing || state == .tuning }
    var city: City? { station?.city }

    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var metadataOutput: AVPlayerItemMetadataOutput?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var duckTask: Task<Void, Never>?

    /// CarPlay sets this to show its own Now Playing artwork (the boarding-pass globe).
    /// Returning nil falls back to the city photo.
    @ObservationIgnored var nowPlayingArtwork: (@MainActor (Station) -> UIImage?)?
    /// Called when playback moves to a station in a different city: (from, to).
    @ObservationIgnored var onCityChange: (@MainActor (City?, City) -> Void)?

    private override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        configureRemoteCommands()
        timeControlObservation = player.observe(\.timeControlStatus) { [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in self?.timeControlChanged(status) }
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    // MARK: Playback

    func play(_ station: Station, queue: [Station]? = nil) {
        if let queue { self.queue = queue }
        if !self.queue.contains(where: { $0.id == station.id }) { self.queue.insert(station, at: 0) }
        guard let url = URL(string: station.streamURL) else { state = .failed("This station has no stream."); return }

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
        try? AVAudioSession.sharedInstance().setActive(true)

        let previousCity = self.station?.city
        self.station = station
        streamTitle = nil
        state = .tuning

        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(self, queue: .main)
        item.add(output)
        metadataOutput = output

        statusObservation = item.observe(\.status) { [weak self] item, _ in
            let failed = item.status == .failed
            Task { @MainActor in
                guard let self, failed else { return }
                self.state = .failed("This station isn't answering right now.")
                self.updateNowPlaying()
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        LibraryStore.shared.noteRecent(station)
        if let city = station.city {
            LibraryStore.shared.stamp(city)
            if city.id != previousCity?.id {
                onCityChange?(previousCity, city)
                SharedState.listening(in: city, station: station.displayName,
                                      utcOffset: AppModel.shared.weather[city.id]?.utcOffsetSeconds)
            }
        }
        Task { await RadioBrowser.shared.registerClick(station) }
        loadArtwork(for: station)
        updateNowPlaying()
    }

    func togglePlayPause() {
        switch state {
        case .playing, .tuning: pause()
        case .paused, .failed: resume()
        case .idle: break
        }
    }

    func pause() {
        player.pause()
        state = .paused
        updateNowPlaying()
    }

    func resume() {
        guard let station else { return }
        // Live radio: reconnect instead of resuming a stale buffer.
        play(station)
    }

    func stop() {
        player.replaceCurrentItem(with: nil)
        state = .idle
        station = nil
        streamTitle = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func skip(_ step: Int) {
        guard !queue.isEmpty else { return }
        let index = queue.firstIndex { $0.id == station?.id } ?? -step
        let next = queue[(index + step + queue.count) % queue.count]
        play(next)
    }

    /// Fades the radio out for an announcement (quickly), or back in afterwards (slowly),
    /// so the welcome and the station hand over smoothly instead of talking over each other.
    func duck(_ on: Bool) {
        duckTask?.cancel()
        let target: Float = on ? 0 : 1
        let duration = on ? 0.35 : 2.5
        duckTask = Task { [weak self] in
            guard let self else { return }
            let start = self.player.volume
            let steps = on ? 8 : 30
            for step in 1...steps {
                try? await Task.sleep(for: .seconds(duration / Double(steps)))
                if Task.isCancelled { return }
                let t = Float(step) / Float(steps)
                let eased = on ? t : t * t * (3 - 2 * t)   // smoothstep for the fade-in
                self.player.volume = start + (target - start) * eased
            }
        }
    }

    private func timeControlChanged(_ status: AVPlayer.TimeControlStatus) {
        guard station != nil else { return }
        switch status {
        case .playing: state = .playing
        case .waitingToPlayAtSpecifiedRate: if state != .paused { state = .tuning }
        case .paused: if case .failed = state { return }; if state != .idle { state = .paused }
        @unknown default: break
        }
        updateNowPlaying()
    }

    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        Task { @MainActor in
            if type == .began { self.pause() }
            else if let opts = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt,
                    AVAudioSession.InterruptionOptions(rawValue: opts).contains(.shouldResume) { self.resume() }
        }
    }

    // MARK: Now Playing + remote commands

    private func configureRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.stopCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stop() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.togglePlayPause() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(1) }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.skip(-1) }; return .success }
        c.skipForwardCommand.isEnabled = false
        c.skipBackwardCommand.isEnabled = false
        c.changePlaybackPositionCommand.isEnabled = false
    }

    /// Re-publishes Now Playing info, e.g. after the weather or the artwork changes.
    func refreshNowPlaying() { updateNowPlaying() }

    private func updateNowPlaying() {
        guard let station else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: streamTitle ?? station.displayName,
            MPMediaItemPropertyArtist: streamTitle == nil
                ? (station.city.map { "Live from \($0.name)" } ?? "Live radio")
                : station.displayName,
            MPMediaItemPropertyAlbumTitle: station.city.map(Self.placeLine) ?? (station.countryCode ?? ""),
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0,
        ]
        if let artwork = nowPlayingArtwork?(station) ?? artwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = state == .playing ? .playing : (state == .paused ? .paused : .interrupted)
    }

    /// "Lisbon, Portugal · 18° · 9:42 PM" once the weather is in.
    static func placeLine(_ city: City) -> String {
        var parts = ["\(city.name), \(city.country.name)"]
        if let w = AppModel.shared.weather[city.id] {
            parts.append(formatTemp(w.temperature))
            parts.append(localTime(w.utcOffsetSeconds))
        }
        return parts.joined(separator: " · ")
    }

    /// City photo first (it is what makes the car screen feel like a place), station logo as fallback.
    private func loadArtwork(for station: Station) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            var image: UIImage?
            if let city = station.city, let summary = try? await PlaceService.shared.summary(city.articleTitle), let url = summary.image {
                image = await ImageLoader.shared.image(url, maxPixel: 800)
            }
            if image == nil, let url = station.faviconURL {
                image = await ImageLoader.shared.image(url, maxPixel: 400)
            }
            guard !Task.isCancelled, let self, self.station?.id == station.id else { return }
            self.artwork = image
            self.updateNowPlaying()
        }
    }
}

extension AudioPlayer: AVPlayerItemMetadataOutputPushDelegate {
    nonisolated func metadataOutput(_ output: AVPlayerItemMetadataOutput,
                                    didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
                                    from track: AVPlayerItemTrack?) {
        let items = groups.flatMap(\.items)
        Task { @MainActor in
            for item in items where item.commonKey == .commonKeyTitle || item.identifier == .icyMetadataStreamTitle {
                if let value = try? await item.load(.stringValue) {
                    let title = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    self.streamTitle = title.isEmpty ? nil : title
                    self.updateNowPlaying()
                }
            }
        }
    }
}
