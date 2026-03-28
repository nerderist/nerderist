import Foundation
import AVFoundation
import Network

// MARK: - RTSP Streamer
// RTSP requires a custom implementation since HaishinKit focuses on RTMP.
// Strategy: encode video to H264 NAL units and send over TCP/UDP RTP packets.
// For production, consider using a media server relay (nginx-rtmp -> RTSP conversion).

final class RTSPStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    private var destination: StreamDestination?
    private var quality: StreamQualitySettings = StreamQualitySettings()
    private var isAudioMuted = false

    // Network connection
    private var connection: NWConnection?
    private let sendQueue = DispatchQueue(label: "live.stormcaster.rtsp.send", qos: .userInteractive)

    // H264 encoder
    private var compressionSession: VTCompressionSession?
    private var frameCount: Int64 = 0
    private var sessionID: String = UUID().uuidString.prefix(8).lowercased() + ""
    private var ssrc: UInt32 = UInt32.random(in: 0..<UInt32.max)
    private var sequenceNumber: UInt16 = 0
    private var rtpTimestamp: UInt32 = 0

    // MARK: - Connect
    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async {
        self.destination = destination
        self.quality = quality

        onStateChanged?(.connecting)

        guard let url = URL(string: destination.fullStreamURL),
              let host = url.host else {
            onStateChanged?(.failed(reason: "Invalid RTSP URL"))
            return
        }

        let port = url.port.map { NWEndpoint.Port(integerLiteral: UInt16($0)) } ?? 554

        setupH264Encoder()

        connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: port,
            using: .tcp
        )

        connection?.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.sendRTSPSetup()
            case .failed(let error):
                self?.onStateChanged?(.failed(reason: error.localizedDescription))
            case .cancelled:
                self?.onStateChanged?(.stopped)
            default:
                break
            }
        }

        connection?.start(queue: sendQueue)
    }

    private func setupH264Encoder() {
        let res = quality.resolution
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: Int32(res.dimensions.width),
            height: Int32(res.dimensions.height),
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: nil,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: h264EncoderCallback,
            refcon: UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque()),
            compressionSessionOut: &compressionSession
        )

        guard status == noErr, let session = compressionSession else {
            onStateChanged?(.failed(reason: "Failed to create H264 encoder"))
            return
        }

        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate,
                             value: NSNumber(value: quality.videoBitrate))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval,
                             value: NSNumber(value: quality.frameRate.rawValue * quality.keyframeInterval))
        VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel,
                             value: kVTProfileLevel_H264_Main_AutoLevel)
        VTCompressionSessionPrepareToEncodeFrames(session)
    }

    // MARK: - RTSP Handshake
    private func sendRTSPSetup() {
        guard let url = destination.map({ URL(string: $0.fullStreamURL) }) as? URL else { return }

        // ANNOUNCE
        let sdp = buildSDP()
        let announce = """
ANNOUNCE \(url.absoluteString) RTSP/1.0\r
CSeq: 1\r
Content-Type: application/sdp\r
Content-Length: \(sdp.utf8.count)\r
\r
\(sdp)
"""
        sendRTSPMessage(announce) { [weak self] response in
            if response.contains("200 OK") {
                self?.sendSetup(url: url)
            } else {
                self?.onStateChanged?(.failed(reason: "RTSP ANNOUNCE failed"))
            }
        }
    }

    private func sendSetup(url: URL) {
        let setup = """
SETUP \(url.absoluteString)/trackID=0 RTSP/1.0\r
CSeq: 2\r
Transport: RTP/AVP/TCP;unicast;interleaved=0-1\r
\r

"""
        sendRTSPMessage(setup) { [weak self] response in
            if response.contains("200 OK") {
                self?.sendRecord(url: url)
            } else {
                self?.onStateChanged?(.failed(reason: "RTSP SETUP failed"))
            }
        }
    }

    private func sendRecord(url: URL) {
        let record = """
RECORD \(url.absoluteString) RTSP/1.0\r
CSeq: 3\r
Range: npt=0.000-\r
\r

"""
        sendRTSPMessage(record) { [weak self] response in
            if response.contains("200 OK") {
                self?.onStateChanged?(.live)
            } else {
                self?.onStateChanged?(.failed(reason: "RTSP RECORD failed"))
            }
        }
    }

    private func buildSDP() -> String {
        let res = quality.resolution
        return """
v=0\r
o=- 0 0 IN IP4 127.0.0.1\r
s=StormCaster Live\r
c=IN IP4 0.0.0.0\r
t=0 0\r
a=tool:StormCaster \(Constants.App.version)\r
m=video 0 RTP/AVP 96\r
a=rtpmap:96 H264/90000\r
a=fmtp:96 packetization-mode=1;profile-level-id=42e01e\r
a=control:trackID=0\r
m=audio 0 RTP/AVP 97\r
a=rtpmap:97 MPEG4-GENERIC/\(Int(quality.audioSampleRate))/2\r
a=control:trackID=1\r

"""
    }

    private func sendRTSPMessage(_ message: String, completion: @escaping (String) -> Void) {
        guard let data = message.data(using: .utf8) else { return }
        connection?.send(content: data, completion: .contentProcessed { [weak self] error in
            if error != nil {
                self?.onStateChanged?(.failed(reason: "Send error"))
                return
            }
            self?.connection?.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, _, _ in
                let response = data.map { String(data: $0, encoding: .utf8) ?? "" } ?? ""
                completion(response)
            }
        })
    }

    // MARK: - Disconnect
    func disconnect() {
        if let session = compressionSession {
            VTCompressionSessionInvalidate(session)
            compressionSession = nil
        }
        connection?.cancel()
        connection = nil
    }

    // MARK: - Send Video Frame
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        guard let session = compressionSession else { return }
        let flags = VTEncodeInfoFlags()
        var flagsOut = flags
        VTCompressionSessionEncodeFrame(session, imageBuffer: pixelBuffer, presentationTimeStamp: pts,
                                        duration: .invalid, frameProperties: nil,
                                        sourceFrameRefcon: nil, infoFlagsOut: &flagsOut)
    }

    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard !isAudioMuted else { return }
        // Encode audio to AAC and wrap in RTP, then send via interleaved RTSP channel 2
    }

    func setAudioMuted(_ muted: Bool) { isAudioMuted = muted }

    // MARK: - RTP Packetization
    private func sendH264NALUnit(_ nalData: Data, pts: CMTime) {
        // Fragment into RTP packets (max 1400 bytes each)
        let maxPayload = 1400
        if nalData.count <= maxPayload {
            sendRTPPacket(payload: nalData, pts: pts, marker: true)
        } else {
            // FU-A fragmentation
            let fuHeader: UInt8 = nalData[0]
            let payload = nalData.dropFirst()
            var offset = 0
            while offset < payload.count {
                let end = min(offset + maxPayload - 2, payload.count)
                let isFirst = offset == 0
                let isLast = end == payload.count
                var fuIndicator: UInt8 = (fuHeader & 0xE0) | 28
                var fuHeaderByte: UInt8 = (fuHeader & 0x1F)
                if isFirst { fuHeaderByte |= 0x80 }
                if isLast  { fuHeaderByte |= 0x40 }
                let chunk = Data([fuIndicator, fuHeaderByte]) + payload[offset..<end]
                sendRTPPacket(payload: chunk, pts: pts, marker: isLast)
                offset = end
            }
        }
    }

    private func sendRTPPacket(payload: Data, pts: CMTime, marker: Bool) {
        var header = Data(count: 12)
        header[0] = 0x80  // Version 2, no padding, no extension, 0 CSRC
        header[1] = marker ? (0x80 | 96) : 96  // Marker + payload type 96 (H264)
        let seq = sequenceNumber
        header[2] = UInt8(seq >> 8)
        header[3] = UInt8(seq & 0xFF)
        let ts = rtpTimestamp
        header[4] = UInt8(ts >> 24)
        header[5] = UInt8((ts >> 16) & 0xFF)
        header[6] = UInt8((ts >> 8) & 0xFF)
        header[7] = UInt8(ts & 0xFF)
        let s = ssrc
        header[8] = UInt8(s >> 24)
        header[9] = UInt8((s >> 16) & 0xFF)
        header[10] = UInt8((s >> 8) & 0xFF)
        header[11] = UInt8(s & 0xFF)

        sequenceNumber &+= 1
        rtpTimestamp &+= UInt32(90000 / quality.frameRate.rawValue)

        // RTSP interleaved frame header: $, channel 0, length
        let rtpPacket = header + payload
        var interleaved = Data(count: 4)
        interleaved[0] = 0x24  // $
        interleaved[1] = 0x00  // channel 0 (video)
        interleaved[2] = UInt8(rtpPacket.count >> 8)
        interleaved[3] = UInt8(rtpPacket.count & 0xFF)
        let packet = interleaved + rtpPacket

        connection?.send(content: packet, completion: .contentProcessed { [weak self] _ in
            self?.onBytesSent?(Int64(packet.count))
        })
    }
}

// MARK: - H264 Encoder Callback (C function pointer)
private func h264EncoderCallback(
    outputCallbackRefCon: UnsafeMutableRawPointer?,
    sourceFrameRefCon: UnsafeMutableRawPointer?,
    status: OSStatus,
    infoFlags: VTEncodeInfoFlags,
    sampleBuffer: CMSampleBuffer?
) {
    guard status == noErr,
          let sampleBuffer = sampleBuffer,
          let streamer = outputCallbackRefCon.map({ Unmanaged<RTSPStreamer>.fromOpaque($0).takeUnretainedValue() }) else { return }

    guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
          let isKeyFrame = attachments.first?[kCMSampleAttachmentKey_NotSync].map({ !($0 as! Bool) }) ?? true as Bool? else { return }

    guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
    var length = 0
    var dataPointer: UnsafeMutablePointer<Int8>?
    CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)
    guard let ptr = dataPointer else { return }

    var nalData = Data()
    var offset = 0
    while offset < length {
        let nalLength = Int(UInt32(bigEndian: ptr.advanced(by: offset).withMemoryRebound(to: UInt32.self, capacity: 1) { $0.pointee }))
        offset += 4
        if offset + nalLength > length { break }
        nalData = Data(bytes: ptr.advanced(by: offset), count: nalLength)
        offset += nalLength
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        streamer.sendH264NALUnit(nalData, pts: pts)
    }
}
