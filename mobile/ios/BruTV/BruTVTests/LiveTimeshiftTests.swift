import XCTest
@testable import BruTV

final class LiveTimeshiftTests: XCTestCase {
    private let base = URL(string: "https://provider.example/live/user/token/index.m3u8")!

    private func parse(_ text: String) throws -> LiveHLSPlaylist {
        guard case .media(let value) = try LiveHLSParser.parse(Data(text.utf8), baseURL: base) else {
            throw LiveTimeshiftError.invalidPlaylist
        }
        return value
    }

    private func segment(_ sequence: Int64, duration: Double = 2, discontinuity: Int64 = 0) -> RecordedHLSSegment {
        RecordedHLSSegment(sequence: sequence, discontinuity: discontinuity, duration: duration,
                           url: base.appendingPathComponent("\(sequence).ts"), programDateTime: nil, gap: false)
    }

    func testRelativeSegmentsAndTimelineMetadataAreParsed() throws {
        let playlist = try parse("""
        #EXTM3U
        #EXT-X-TARGETDURATION:4
        #EXT-X-MEDIA-SEQUENCE:200
        #EXT-X-DISCONTINUITY-SEQUENCE:3
        #EXT-X-PROGRAM-DATE-TIME:2026-10-12T10:00:00Z
        #EXTINF:4,
        ../../200.ts?token=private
        #EXT-X-DISCONTINUITY
        #EXTINF:4,
        201.ts
        """)
        XCTAssertEqual(playlist.segments.map(\.sequence), [200, 201])
        XCTAssertEqual(playlist.segments.map(\.discontinuity), [3, 4])
        XCTAssertEqual(playlist.segments[0].url.absoluteString, "https://provider.example/live/200.ts?token=private")
        XCTAssertEqual(playlist.segments[0].programDateTime, "2026-10-12T10:00:00Z")
    }

    func testMasterVariantSelectionAndSeparateRenditions() throws {
        let master = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=18000000,CODECS="avc1.640028,mp4a.40.2"
        4k.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=6000000
        hd.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=1000000
        low.m3u8
        """
        guard case .variant(let url) = try LiveHLSParser.parse(Data(master.utf8), baseURL: base) else {
            return XCTFail("Expected a master variant")
        }
        XCTAssertEqual(url.lastPathComponent, "hd.m3u8")
        XCTAssertThrowsError(try LiveHLSParser.parse(Data((master + "\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",URI=\"audio.m3u8\"\n").utf8), baseURL: base))
    }

    func testUnsupportedAndMalformedPlaylistsFailBeforeRecording() {
        let prefix = "#EXTM3U\n#EXT-X-TARGETDURATION:2\n"
        for tag in ["#EXT-X-KEY:METHOD=AES-128,URI=\"key.bin\"", "#EXT-X-MAP:URI=\"init.mp4\"",
                    "#EXT-X-BYTERANGE:20@0", "#EXT-X-SKIP:SKIPPED-SEGMENTS=2"] {
            XCTAssertThrowsError(try parse(prefix + tag + "\n#EXTINF:2,\n1.ts\n"))
        }
        for text in ["#EXTM3U\n#EXTINF:\n1.ts", prefix + "#EXTINF:NaN,\n1.ts",
                     prefix + "#EXTINF:2,\nfile:///tmp/secret", prefix + "#EXTINF:2,"] {
            XCTAssertThrowsError(try parse(text))
        }
        XCTAssertThrowsError(try LiveHLSParser.parse(Data(repeating: 0, count: 11), baseURL: base, limit: 10))
    }

    func testRingKeepsCapturedContentBeyondUpstreamWindowAndStopsCleanly() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory, limits: LiveTimeshiftLimits(seconds: 10, bytes: 1024, segmentBytes: 100))
        defer { ring.stop() }
        // The recording loop runs independently of any playback or pause flag.
        for sequence in 0..<8 {
            try ring.append(segment(Int64(sequence)), data: Data(repeating: 1, count: 10), target: 2, now: Double(sequence * 2))
        }
        XCTAssertEqual(ring.snapshot.duration, 10)
        XCTAssertEqual(ring.entries.count, 5)
        let manifest = String(data: try ring.playlist(now: 16), encoding: .utf8)!
        XCTAssertTrue(manifest.contains("#EXT-X-MEDIA-SEQUENCE:3"))
        XCTAssertTrue(manifest.contains("segment-3.ts"))
        XCTAssertTrue(manifest.contains("segment-7.ts"))
        XCTAssertFalse(manifest.contains("PLAYLIST-TYPE"))
        ring.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        XCTAssertThrowsError(try ring.append(segment(9), data: Data([1]), target: 2, now: 18))
    }

    func testByteBudgetIncludesRetiredManifestLeases() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory,
                                         limits: LiveTimeshiftLimits(seconds: 10, bytes: 80, segmentBytes: 20))
        defer { ring.stop() }
        for sequence in 0..<2 {
            try ring.append(segment(Int64(sequence)), data: Data(repeating: 1, count: 20), target: 2, now: 0)
        }
        _ = try ring.playlist(now: 0)
        try ring.append(segment(2), data: Data(repeating: 1, count: 20), target: 2, now: 2)
        try ring.append(segment(3), data: Data(repeating: 1, count: 20), target: 2, now: 4)
        XCTAssertEqual(ring.totalBytes, 80)
        XCTAssertNotNil(ring.file(named: "segment-0.ts"))
        try ring.append(segment(4), data: Data(repeating: 1, count: 20), target: 2, now: 6)
        XCTAssertLessThanOrEqual(ring.totalBytes, 80)
        XCTAssertNil(ring.file(named: "segment-0.ts"))
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        let bytes = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        XCTAssertEqual(bytes, ring.totalBytes)
        XCTAssertThrowsError(try ring.append(segment(5), data: Data(repeating: 1, count: 21), target: 2, now: 7))
    }

    func testSequenceGapAndSourceDiscontinuityRemainVisible() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory)
        defer { ring.stop() }
        try ring.append(segment(10), data: Data([1]), target: 2, now: 0)
        try ring.append(segment(14), data: Data([2]), target: 2, now: 2)
        try ring.append(segment(15, discontinuity: 1), data: Data([3]), target: 2, now: 4)
        let manifest = String(data: try ring.playlist(now: 4), encoding: .utf8)!
        XCTAssertEqual(manifest.components(separatedBy: "#EXT-X-DISCONTINUITY\n").count - 1, 2)
        XCTAssertNotNil(ring.snapshot.notice)
    }

    func testSeekClampAndGoLiveUseAvailableRangeAndHoldback() {
        XCTAssertEqual(LiveTimeshiftSeekPolicy.clamp(10, start: 30, end: 100), 30)
        XCTAssertEqual(LiveTimeshiftSeekPolicy.clamp(110, start: 30, end: 100) ?? 0, 99.95, accuracy: 0.001)
        XCTAssertEqual(LiveTimeshiftSeekPolicy.livePosition(start: 30, end: 100, targetDuration: 2), 94)
        XCTAssertNil(LiveTimeshiftSeekPolicy.clamp(.nan, start: 30, end: 100))
        XCTAssertNil(LiveTimeshiftSeekPolicy.livePosition(start: 100, end: 100, targetDuration: 2))
    }

    func testExpiredLocalSegmentCanRetryWithoutTreatingProviderExpiryAsTransient() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory,
                                         limits: LiveTimeshiftLimits(seconds: 4, bytes: 1024))
        defer { ring.stop() }
        try ring.append(segment(0), data: Data([1]), target: 2, now: 0)
        try ring.append(segment(1), data: Data([2]), target: 2, now: 2)
        _ = try ring.playlist(now: 4)
        try ring.append(segment(2), data: Data([3]), target: 2, now: 6)
        try ring.append(segment(3), data: Data([4]), target: 2, now: 12)
        XCTAssertNil(ring.file(named: "segment-0.ts"))

        // The local HTTP server returns 410 for an expired recorded segment.
        let localFailure = try XCTUnwrap(PlaybackPolicy.networkFailure(for: nil, httpStatus: 410,
                                                                      localLiveRecording: true))
        XCTAssertEqual(localFailure, .transient)
        var recovery = PlaybackRecoveryPolicy()
        XCTAssertEqual(recovery.nextRetryDelay(for: localFailure), 1.5)
        XCTAssertEqual(PlaybackPolicy.networkFailure(for: nil, httpStatus: 410), .notFound)
        XCTAssertEqual(PlaybackPolicy.networkFailure(for: nil, httpStatus: 404), .notFound)
    }
}

private actor MovingHLSFixture {
    var head: Int64 = 2
    var window: Int64 = 3
    var segmentDuration: Int = 2
    var segmentRequests: [Int64] = []

    init(head: Int64 = 2, window: Int64 = 3, segmentDuration: Int = 2) {
        self.head = head
        self.window = window
        self.segmentDuration = segmentDuration
    }

    func resetHead(to newHead: Int64) { head = newHead }

    func fetch(_ url: URL, maximumBytes: Int) throws -> (Data, URL) {
        if url.pathExtension == "m3u8" {
            let first = max(0, head - window + 1)
            var text = "#EXTM3U\n#EXT-X-TARGETDURATION:\(segmentDuration)\n#EXT-X-MEDIA-SEQUENCE:\(first)\n"
            for sequence in first...head { text += "#EXTINF:\(segmentDuration),\n\(sequence).ts\n" }
            head += 1
            return (Data(text.utf8), url)
        }
        let sequence = Int64(url.deletingPathExtension().lastPathComponent)!
        segmentRequests.append(sequence)
        return (Data(repeating: UInt8(sequence), count: 10), url)
    }
}

extension LiveTimeshiftTests {
    func testRecorderFetchesForwardWithoutPlaybackAndRetainsPastUpstreamExpiry() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = MovingHLSFixture()
        let recorder = try LiveTimeshiftRecorder(limits: LiveTimeshiftLimits(seconds: 30, bytes: 1024),
                                                directory: directory, fetch: { try await source.fetch($0, maximumBytes: $1) })
        let url = URL(string: "https://provider.example/live.m3u8")!
        for _ in 0..<6 { _ = try await recorder.capture(url) }
        let snapshot = await recorder.snapshot()
        XCTAssertEqual(snapshot.duration, 16)
        XCTAssertEqual(snapshot.targetDuration, 2)
        let manifest = String(data: try await recorder.playlist(), encoding: .utf8)!
        XCTAssertTrue(manifest.contains("segment-0.ts"))
        let requests = await source.segmentRequests
        XCTAssertEqual(requests, [0, 1, 2, 3, 4, 5, 6, 7])
        // Upstream exposes only sequences 5,6,7; earlier capture remains on disk.
        let first = try await recorder.segment(named: "segment-0.ts")
        XCTAssertEqual(first, Data(repeating: 0, count: 10))
        await recorder.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testCancellationCannotPublishAfterSessionCleanup() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recorder = try LiveTimeshiftRecorder(directory: directory, fetch: { _, _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
            throw LiveTimeshiftError.invalidPlaylist
        })
        let task = Task { try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!) }
        await Task.yield()
        task.cancel()
        await recorder.stop()
        do { _ = try await task.value; XCTFail("Expected cancellation") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
        let snapshot = await recorder.snapshot()
        XCTAssertEqual(snapshot.bytes, 0)
    }
}

extension LiveTimeshiftTests {
    func testRetryMapsRecordedAnchorWhenNativeItemTimelineRebases() {
        // Original native time80/end100 corresponds to recording second180/end200.
        // During retry recording grows to210 and the new native item has range0...60.
        XCTAssertEqual(LiveTimeshiftSeekPolicy.restoredPosition(recordedPosition: 180, recordedEnd: 210,
                                                               seekableStart: 0, seekableEnd: 60), 30)
        XCTAssertEqual(LiveTimeshiftSeekPolicy.restoredPosition(recordedPosition: 100, recordedEnd: 210,
                                                               seekableStart: 20, seekableEnd: 60), 20)
    }

    func testLocalPlaylistHasStableDatesForNativeItemRetryWithoutProviderDates() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory)
        defer { ring.stop() }
        try ring.append(segment(1), data: Data([1]), target: 2, now: 1000)
        try ring.append(segment(2), data: Data([2]), target: 2, now: 1004)
        let first = try parse(String(data: try ring.playlist(now: 1004), encoding: .utf8)!)
        try ring.append(segment(3), data: Data([3]), target: 2, now: 1006)
        let second = try parse(String(data: try ring.playlist(now: 1006), encoding: .utf8)!)
        XCTAssertEqual(first.segments.map(\.programDateTime), Array(second.segments.prefix(2)).map(\.programDateTime))
        XCTAssertTrue(second.segments.allSatisfy { $0.programDateTime != nil })
        XCTAssertEqual(ring.snapshot.recordedEnd, 6)
    }
}

extension LiveTimeshiftTests {
    func testCodecFallbackOnlyConsumesOneUnsupportedRecordedVariantPerSession() {
        var policy = LiveTimeshiftCodecFallback()
        XCTAssertFalse(policy.consume(for: .unauthorized, recording: true))
        XCTAssertFalse(policy.consume(for: .transient, recording: true))
        XCTAssertFalse(policy.consume(for: .unsupported, recording: false))
        XCTAssertTrue(policy.consume(for: .unsupported, recording: true))
        XCTAssertFalse(policy.consume(for: .unsupported, recording: true))
        policy = LiveTimeshiftCodecFallback()
        XCTAssertTrue(policy.consume(for: .unsupported, recording: true))
    }
}

extension LiveTimeshiftTests {
    func testTinySegmentsAndOversizedSegmentListsAreRejected() throws {
        XCTAssertThrowsError(try parse("#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:0.000001,\n1.ts\n"))
        let text = "#EXTM3U\n#EXT-X-TARGETDURATION:1\n" + (0..<4).map { "#EXTINF:0.25,\n\($0).ts\n" }.joined()
        XCTAssertThrowsError(try LiveHLSParser.parse(Data(text.utf8), baseURL: base, segmentLimit: 3))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory, limits: LiveTimeshiftLimits(segmentCount: 4))
        defer { ring.stop() }
        for sequence in 0..<8 {
            try ring.append(segment(Int64(sequence)), data: Data([1]), target: 2, now: Double(sequence * 2))
        }
        XCTAssertEqual(ring.entries.count, 2)
        XCTAssertLessThanOrEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 4)
    }

    func testActiveReadersKeepExpiredFilesCountedUntilClose() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let ring = try LiveTimeshiftRing(directory: directory,
                                         limits: LiveTimeshiftLimits(seconds: 10, bytes: 80, segmentBytes: 20))
        defer { ring.stop() }
        try ring.append(segment(0), data: Data(repeating: 1, count: 20), target: 2, now: 0)
        let url = try XCTUnwrap(ring.acquireFile(named: "segment-0.ts"))
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        for sequence in 1..<4 {
            try ring.append(segment(Int64(sequence)), data: Data(repeating: 1, count: 20), target: 2, now: Double(sequence * 2))
        }
        ring.reap(now: 100)
        XCTAssertEqual(ring.totalBytes, 60)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try handle.readToEnd(), Data(repeating: 1, count: 20))
        ring.stop()
        XCTAssertEqual(ring.totalBytes, 20)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path))
        try handle.close()
        ring.releaseFile(named: "segment-0.ts", now: 100)
        XCTAssertEqual(ring.totalBytes, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}

extension LiveTimeshiftTests {
    func testStartupDeadlineCancelsAnInFlightSegmentDownload() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recorder = try LiveTimeshiftRecorder(directory: directory, fetch: { url, _ in
            if url.pathExtension == "m3u8" {
                return (Data("#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:2,\n1.ts\n".utf8), url)
            }
            try await Task.sleep(nanoseconds: 10_000_000_000)
            return (Data([1]), url)
        })
        let started = Date()
        do {
            _ = try await recorder.capture(base, timeout: 0.05)
            XCTFail("Expected the startup deadline to cancel the download")
        } catch {
            XCTAssertEqual(error as? LiveTimeshiftError, .startupTimeout)
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        let snapshot = await recorder.snapshot()
        XCTAssertEqual(snapshot.duration, 0)
        await recorder.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testRecorderStartsNearLiveWithoutDownloadingWholeProviderArchive() async throws {
        let source = MovingHLSFixture(head: 50, window: 50)
        let recorder = try LiveTimeshiftRecorder(fetch: { try await source.fetch($0, maximumBytes: $1) })
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)
        let requests = await source.segmentRequests
        XCTAssertEqual(requests, [48, 49, 50])
        let snapshot = await recorder.snapshot()
        XCTAssertEqual(snapshot.duration, 6)
        XCTAssertTrue(snapshot.canRewind)
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)
        let later = await source.segmentRequests
        XCTAssertEqual(later, [48, 49, 50, 51])
        await recorder.stop()
    }

    func testRecorderRecoversAcrossProviderSequenceResetWithoutDroppingBuffer() async throws {
        let source = MovingHLSFixture(head: 20, window: 2)
        let recorder = try LiveTimeshiftRecorder(fetch: { try await source.fetch($0, maximumBytes: $1) })
        let url = URL(string: "https://provider.example/live.m3u8")!
        _ = try await recorder.capture(url)
        let initial = await recorder.snapshot()
        XCTAssertEqual(initial.duration, 4)
        XCTAssertTrue(initial.canRewind)

        // Simulate upstream provider restarting its HLS media sequence back to 1
        await source.resetHead(to: 1)
        _ = try await recorder.capture(url)
        let recovered = await recorder.snapshot()
        XCTAssertEqual(recovered.duration, 8)
        let manifest = String(data: try await recorder.playlist(), encoding: .utf8)!
        XCTAssertTrue(manifest.contains("#EXT-X-DISCONTINUITY"))
        await recorder.stop()
    }

    func testParserAcceptsUTF8BOMFractionalTargetDurationAndSlightOvershoot() throws {
        let bomPlaylist = "\u{FEFF}#EXTM3U\r\n"
            + "#EXT-X-TARGETDURATION: 6.4\r\n"
            + "#EXT-X-MEDIA-SEQUENCE: 10\r\n"
            + "#EXTINF: 7.350,\r\n"
            + "10.ts\r\n"
            + "#EXTINF:6.100,\r\n"
            + "11.ts\r\n"
        let parsed = try parse(bomPlaylist)
        XCTAssertEqual(parsed.targetDuration, 8) // ceil(7.350) = 8 > ceil(6.4) = 7
        XCTAssertEqual(parsed.segments.map(\.sequence), [10, 11])
        XCTAssertEqual(parsed.segments[0].duration, 7.35, accuracy: 0.001)

        // Upper bound (>120s) and tiny (<0.25s) must still be rejected.
        XCTAssertThrowsError(try parse("#EXTM3U\n#EXT-X-TARGETDURATION:121\n#EXTINF:2,\n1.ts\n"))
        XCTAssertThrowsError(try parse("#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:121,\n1.ts\n"))
        XCTAssertThrowsError(try parse("#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXTINF:0.1,\n1.ts\n"))
    }

    func testRecorderClearsLatestURLOnErrorAndReResolvesOriginalEntry() async throws {
        let original = URL(string: "https://provider.example/live/u/p/42.m3u8")!
        let edge1 = URL(string: "https://edge1.example/token1/variant.m3u8")!
        let edge2 = URL(string: "https://edge2.example/token2/variant.m3u8")!
        let state = RedirectFixture(original: original, edge1: edge1, edge2: edge2)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recorder = try LiveTimeshiftRecorder(directory: directory, fetch: { url, _ in
            try await state.fetch(url)
        })

        // Poll 1: original master redirects to edge1 variant, succeeds.
        _ = try await recorder.capture(original)
        // Poll 2: cached edge1 returns HTTP 403 (expired edge token) -> throws and MUST clear latestURL!
        do {
            _ = try await recorder.capture(original)
            XCTFail("Expected HTTP 403 error from expired edge URL")
        } catch let error as LiveTimeshiftError {
            XCTAssertEqual(error, .network(403))
        }
        // Poll 3: MUST re-resolve from `original` (receiving fresh edge2), NOT hammer expired edge1!
        _ = try await recorder.capture(original)
        let requestedManifests = await state.manifestRequests
        XCTAssertEqual(requestedManifests, [original, edge1, edge1, original, edge2])
        await recorder.stop()
    }

    func testRecorderDetectsFrozenMediaSequenceAndReResolvesOriginalURL() async throws {
        let original = URL(string: "https://provider.example/live/u/p/frozen.m3u8")!
        let edge = URL(string: "https://edge.example/live/frozen-variant.m3u8")!
        let clock = TestableClock(now: 100)
        let state = StalePlaylistFixture(original: original, edge: edge)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recorder = try LiveTimeshiftRecorder(
            directory: directory,
            fetch: { url, _ in try await state.fetch(url) },
            clock: { clock.now }
        )

        // First poll populates segments 10, 11 (targetDuration = 4 -> stale threshold = max(20, 12) = 20s).
        _ = try await recorder.capture(original)
        clock.advance(by: 10)
        // Unchanged media sequence at +10s is still within stale threshold.
        _ = try await recorder.capture(original)
        clock.advance(by: 11)
        // At +21s with unchanged media sequence, recorder must clear latestURL and throw `.stalePlaylist`.
        do {
            _ = try await recorder.capture(original)
            XCTFail("Expected stalePlaylist after unchanged media sequence past threshold")
        } catch let error as LiveTimeshiftError {
            XCTAssertEqual(error, .stalePlaylist)
        }
        // Consecutive poll while still frozen must keep throwing `.stalePlaylist` (no 0/1 oscillation)
        // and re-resolve from `original`.
        clock.advance(by: 2)
        do {
            _ = try await recorder.capture(original)
            XCTFail("Expected consecutive stalePlaylist while playlist remains frozen")
        } catch let error as LiveTimeshiftError {
            XCTAssertEqual(error, .stalePlaylist)
        }
        // Next poll after unfreezing must succeed from `original`, not stale `edge`.
        await state.unfreeze()
        clock.advance(by: 2)
        _ = try await recorder.capture(original)
        let manifests = await state.manifestRequests
        XCTAssertEqual(manifests, [original, edge, edge, edge, original, edge, original, edge])
        await recorder.stop()
    }

    func testRecorderCapsInitialStartupWindowForLongSegments() async throws {
        let source = MovingHLSFixture(head: 50, window: 6, segmentDuration: 10)
        let recorder = try LiveTimeshiftRecorder(fetch: { try await source.fetch($0, maximumBytes: $1) })
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)
        let requests = await source.segmentRequests
        // With 10s segments, initial blocking capture must download just 1 segment (10s >= 8s cap), not 3 (30s).
        XCTAssertEqual(requests, [50])
        await recorder.stop()
    }

    func testRemoveStaleSessionsPreservesActiveRecorderDirectory() async throws {
        let stale = LiveTimeshiftRecorder.temporaryRoot.appendingPathComponent("stale-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        let recorder = try LiveTimeshiftRecorder(fetch: { _, _ in throw LiveTimeshiftError.stopped })
        LiveTimeshiftRecorder.removeStaleSessions()
        XCTAssertFalse(FileManager.default.fileExists(atPath: stale.path))
        // Active recorder can still stop cleanly without losing its directory prematurely.
        await recorder.stop()
    }

    func testRingO1EvictionHeadCompactionAndFileIndexLookup() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-o1-\(UUID().uuidString)")
        let ring = try LiveTimeshiftRing(
            directory: directory,
            limits: LiveTimeshiftLimits(seconds: 20, bytes: 100 * 1024, segmentBytes: 1024, segmentCount: 400)
        )
        defer { ring.stop() }

        // Append 150 segments so head-index compaction triggers multiple times.
        for seq in 0..<150 {
            try ring.append(segment(Int64(seq), duration: 2), data: Data(repeating: UInt8(seq & 0xFF), count: 64), target: 2, now: Double(seq * 2))
        }
        XCTAssertEqual(ring.entries.count, 10)
        XCTAssertEqual(ring.activeDuration, 20, accuracy: 0.001)
        XCTAssertEqual(ring.activeBytes, 640)
        XCTAssertEqual(ring.snapshot.duration, 20, accuracy: 0.001)
        XCTAssertNotNil(ring.file(named: "segment-149.ts"))
        XCTAssertNil(ring.file(named: "segment-0.ts"))
        XCTAssertEqual(ring.entries.first?.name, "segment-140.ts")
    }

    func testRecorderWaitForFirstSegmentWakesImmediatelyOnArrival() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wait-ready-\(UUID().uuidString)")
        let source = MovingHLSFixture(head: 5, window: 2)
        let recorder = try LiveTimeshiftRecorder(
            directory: directory,
            fetch: { try await source.fetch($0, maximumBytes: $1) }
        )
        defer { Task { await recorder.stop() } }

        let waiter = Task {
            try await recorder.waitForFirstSegment(timeout: 5.0)
        }
        try await Task.sleep(nanoseconds: 40_000_000)
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)

        let started = Date()
        let snap = try await waiter.value
        XCTAssertGreaterThan(snap.duration, 0)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0)
        await recorder.stop()
    }

    func testRingReclaimsOldestUnreferencedRetiredSegmentsOnBitrateSpikeInsteadOfFailing() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-reclaim-\(UUID().uuidString)")
        // 100-byte total budget -> 50-byte active window.
        let ring = try LiveTimeshiftRing(
            directory: directory,
            limits: LiveTimeshiftLimits(seconds: 60, bytes: 100, segmentBytes: 50)
        )
        defer { ring.stop() }
        // Fill active window (50 bytes) and advertise leases so segments stay leased until t=62.
        try ring.append(segment(0, duration: 2), data: Data(repeating: 1, count: 25), target: 2, now: 0)
        try ring.append(segment(1, duration: 2), data: Data(repeating: 2, count: 25), target: 2, now: 2)
        _ = try ring.playlist(now: 2)
        // Push both into retired while leases are still valid (totalBytes reaches 100).
        try ring.append(segment(2, duration: 2), data: Data(repeating: 3, count: 25), target: 2, now: 4)
        try ring.append(segment(3, duration: 2), data: Data(repeating: 4, count: 25), target: 2, now: 6)
        XCTAssertEqual(ring.totalBytes, 100)
        // A 40-byte bitrate spike arrives at t=8 while retired leases haven't expired yet.
        // Instead of throwing `.bufferLimit` and aborting playback, unreferenced retired segments are reclaimed.
        try ring.append(segment(4, duration: 2), data: Data(repeating: 5, count: 40), target: 2, now: 8)
        XCTAssertLessThanOrEqual(ring.totalBytes, 100)
        XCTAssertNotNil(ring.file(named: "segment-4.ts"))
        XCTAssertNil(ring.file(named: "segment-0.ts"))
    }

    func testRingCapsRetiredLeaseDurationForLongWindows() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-lease-cap-\(UUID().uuidString)")
        let ring = try LiveTimeshiftRing(
            directory: directory,
            limits: LiveTimeshiftLimits(seconds: 120, bytes: 100 * 1024, segmentBytes: 1024, segmentCount: 400)
        )
        defer { ring.stop() }
        for seq in 0..<60 {
            try ring.append(segment(Int64(seq), duration: 2), data: Data(repeating: 1, count: 100), target: 2, now: Double(seq * 2))
        }
        // Playlist duration is 120s, but lease horizon is capped at 60s + segmentDuration (62s).
        _ = try ring.playlist(now: 120)
        // Retire segment-0 at t=122.
        try ring.append(segment(60, duration: 2), data: Data(repeating: 1, count: 100), target: 2, now: 122)
        XCTAssertNotNil(ring.file(named: "segment-0.ts"))
        // At t=182 (62s after playlist at t=120), segment-0 is reaped instead of waiting 122s.
        ring.reap(now: 182)
        XCTAssertNil(ring.file(named: "segment-0.ts"))
    }

    func testWaitForInitialBufferWaitsForMinimumDurationAndSupportsEarlyFallback() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wait-prebuf-\(UUID().uuidString)")
        let source = MovingHLSFixture(head: 5, window: 1, segmentDuration: 2)
        let recorder = try LiveTimeshiftRecorder(
            directory: directory,
            fetch: { try await source.fetch($0, maximumBytes: $1) }
        )
        defer { Task { await recorder.stop() } }

        // First capture adds 1 segment (2s), below 4s target -> fallbackAfter should release early with 2s buffered.
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)
        let early = try await recorder.waitForInitialBuffer(minimumDuration: 4.0, timeout: 5.0, fallbackAfter: 0.15)
        XCTAssertEqual(early.duration, 2.0, accuracy: 0.001)

        // Second capture reaches 4s -> returns immediately without waiting.
        _ = try await recorder.capture(URL(string: "https://provider.example/live.m3u8")!)
        let started = Date()
        let full = try await recorder.waitForInitialBuffer(minimumDuration: 4.0, timeout: 5.0, fallbackAfter: 2.0)
        XCTAssertEqual(full.duration, 4.0, accuracy: 0.001)
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.5)
        await recorder.stop()
    }

    func testPlaylistEmitsClampedStartOffsetWhenPreferredHoldbackIsSet() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-start-offset-\(UUID().uuidString)")
        let ring = try LiveTimeshiftRing(directory: directory, preferredStartOffset: 10.0)
        defer { ring.stop() }
        for seq in 0..<3 {
            try ring.append(segment(Int64(seq), duration: 2), data: Data([1]), target: 3, now: Double(seq * 2))
        }
        let shortManifest = String(data: try ring.playlist(now: 6), encoding: .utf8)!
        XCTAssertTrue(shortManifest.contains("#EXT-X-START:TIME-OFFSET=-5.0,PRECISE=NO"), shortManifest)
        for seq in 3..<8 {
            try ring.append(segment(Int64(seq), duration: 2), data: Data([1]), target: 3, now: Double(seq * 2))
        }
        let fullManifest = String(data: try ring.playlist(now: 16), encoding: .utf8)!
        XCTAssertTrue(fullManifest.contains("#EXT-X-START:TIME-OFFSET=-10.0,PRECISE=NO"), fullManifest)
    }

    func testBufferFullNoticeIsHiddenNearLiveAndShownWhenRewoundOrPaused() {
        var fullSnapshot = LiveTimeshiftSnapshot(duration: 1800, bytes: 1024, notice: LiveTimeshiftRing.bufferFullNotice)
        XCTAssertNil(fullSnapshot.visibleNotice(isBehindLive: false))
        XCTAssertEqual(fullSnapshot.visibleNotice(isBehindLive: true), LiveTimeshiftRing.bufferFullNotice)

        fullSnapshot.notice = "Capture resumed after a stream gap; unavailable content was not recorded."
        XCTAssertEqual(fullSnapshot.visibleNotice(isBehindLive: false), fullSnapshot.notice)
        XCTAssertEqual(fullSnapshot.visibleNotice(isBehindLive: true), fullSnapshot.notice)
    }
}

private final class TestableClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval

    init(now: TimeInterval) { self.current = now }

    var now: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by delta: TimeInterval) {
        lock.lock()
        current += delta
        lock.unlock()
    }
}

private actor RedirectFixture {
    let original: URL
    let edge1: URL
    let edge2: URL
    var manifestRequests: [URL] = []
    private var originalHits = 0
    private var edge1Hits = 0

    init(original: URL, edge1: URL, edge2: URL) {
        self.original = original
        self.edge1 = edge1
        self.edge2 = edge2
    }

    func fetch(_ url: URL) throws -> (Data, URL) {
        if url.pathExtension == "m3u8" {
            manifestRequests.append(url)
            if url == original {
                originalHits += 1
                let variant = originalHits == 1 ? edge1 : edge2
                let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000000\n\(variant.absoluteString)\n"
                return (Data(master.utf8), url)
            }
            if url == edge1 {
                edge1Hits += 1
                if edge1Hits >= 2 {
                    throw LiveTimeshiftError.network(403)
                }
                let media = "#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:1\n#EXTINF:2,\n1.ts\n"
                return (Data(media.utf8), url)
            }
            let media = "#EXTM3U\n#EXT-X-TARGETDURATION:2\n#EXT-X-MEDIA-SEQUENCE:2\n#EXTINF:2,\n2.ts\n"
            return (Data(media.utf8), url)
        }
        return (Data(repeating: 7, count: 10), url)
    }
}

private actor StalePlaylistFixture {
    let original: URL
    let edge: URL
    var manifestRequests: [URL] = []
    private var head: Int64 = 11

    init(original: URL, edge: URL) {
        self.original = original
        self.edge = edge
    }

    func unfreeze() { head = 12 }

    func fetch(_ url: URL) throws -> (Data, URL) {
        if url.pathExtension == "m3u8" {
            manifestRequests.append(url)
            if url == original {
                let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000000\n\(edge.absoluteString)\n"
                return (Data(master.utf8), url)
            }
            let media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:\(head - 1)\n"
                + "#EXTINF:4,\n\(head - 1).ts\n#EXTINF:4,\n\(head).ts\n"
            return (Data(media.utf8), url)
        }
        return (Data(repeating: 9, count: 10), url)
    }
}
