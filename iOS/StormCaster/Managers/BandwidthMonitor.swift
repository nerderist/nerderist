import Foundation
import Network
import Combine

// MARK: - Bandwidth Monitor
final class BandwidthMonitor: ObservableObject {
    @Published var bandwidth: BandwidthInfo = .unknown
    @Published var isConnected = false

    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "live.stormcaster.bandwidth", qos: .utility)
    private var testTimer: Timer?
    private var bytesSentHistory: [(time: Date, bytes: Int64)] = []
    private var speedTestURL: URL? = URL(string: "\(Constants.App.websiteAPIBaseURL)/speedtest/upload")

    // Track stream bytes for upload rate estimation
    private var streamBytesLastSample: Int64 = 0
    private var streamBytesTotal: Int64 = 0
    private var lastSampleTime: Date = Date()

    // MARK: - Start / Stop
    func startMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isConnected = path.status == .satisfied
                self?.updateNetworkType(path: path)
            }
        }
        pathMonitor.start(queue: monitorQueue)

        testTimer = Timer.scheduledTimer(
            withTimeInterval: Constants.Streaming.bandwidthCheckInterval,
            repeats: true
        ) { [weak self] _ in
            self?.updateBandwidthFromStreamBytes()
        }
    }

    func stopMonitoring() {
        pathMonitor.cancel()
        testTimer?.invalidate()
        testTimer = nil
    }

    // MARK: - Update from Stream Bytes
    func reportBytesSent(_ bytes: Int64) {
        streamBytesTotal += bytes
    }

    private func updateBandwidthFromStreamBytes() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastSampleTime)
        guard elapsed > 0 else { return }
        let bytesDelta = streamBytesTotal - streamBytesLastSample
        let kbps = Double(bytesDelta * 8) / elapsed / 1000.0

        streamBytesLastSample = streamBytesTotal
        lastSampleTime = now

        // Keep rolling average (last 5 samples)
        bytesSentHistory.append((time: now, bytes: bytesDelta))
        if bytesSentHistory.count > 5 { bytesSentHistory.removeFirst() }

        let totalBytes = bytesSentHistory.reduce(0) { $0 + $1.bytes }
        let totalTime = bytesSentHistory.last.map { $0.time.timeIntervalSince(bytesSentHistory.first!.time) } ?? elapsed
        let avgKbps = totalTime > 0 ? Double(totalBytes * 8) / totalTime / 1000.0 : kbps

        DispatchQueue.main.async {
            self.bandwidth = BandwidthInfo(
                uploadKbps: max(avgKbps, 0),
                downloadKbps: self.bandwidth.downloadKbps,
                signalStrength: self.bandwidth.signalStrength,
                networkType: self.bandwidth.networkType
            )
        }
    }

    private func updateNetworkType(path: NWPath) {
        let networkType: String
        let signalStrength: Int
        if path.usesInterfaceType(.wifi) {
            networkType = "WiFi"
            signalStrength = 4
        } else if path.usesInterfaceType(.cellular) {
            // Detect 5G vs LTE via description
            networkType = path.debugDescription.contains("5G") ? "5G" : "LTE"
            signalStrength = 3
        } else if path.usesInterfaceType(.wiredEthernet) {
            networkType = "Ethernet"
            signalStrength = 4
        } else {
            networkType = path.status == .satisfied ? "Connected" : "Disconnected"
            signalStrength = path.status == .satisfied ? 2 : 0
        }
        DispatchQueue.main.async {
            self.bandwidth = BandwidthInfo(
                uploadKbps: self.bandwidth.uploadKbps,
                downloadKbps: self.bandwidth.downloadKbps,
                signalStrength: signalStrength,
                networkType: networkType
            )
        }
    }

    // MARK: - Active Speed Test (used at stream start)
    func runSpeedTest() async -> Double {
        guard let url = speedTestURL else { return 0 }
        // Upload a 500KB test payload to measure upload speed
        let testData = Data(repeating: 0x00, count: 512_000)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = testData
        request.timeoutInterval = 5.0

        let startTime = Date()
        do {
            let session = URLSession(configuration: .ephemeral, delegate: NetworkSecurityDelegate.shared, delegateQueue: nil)
            let (_, response) = try await session.data(for: request)
            let elapsed = Date().timeIntervalSince(startTime)
            if let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 {
                let kbps = Double(testData.count * 8) / elapsed / 1000.0
                DispatchQueue.main.async {
                    self.bandwidth = BandwidthInfo(
                        uploadKbps: kbps,
                        downloadKbps: self.bandwidth.downloadKbps,
                        signalStrength: self.bandwidth.signalStrength,
                        networkType: self.bandwidth.networkType
                    )
                }
                return kbps
            }
        } catch {
            // Fall back to simulated measurement
        }
        return bandwidth.uploadKbps
    }
}
